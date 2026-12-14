let connection = null;
let databaseDialect = '';
let connectionId = '';
let connectionCatalog = '';
const { execFileSync } = require('node:child_process');
const os = require('node:os');

exports.listDrivers = () => {
  if (process.platform === 'win32') {
    const registryPaths = [
      'HKLM\\SOFTWARE\\ODBC\\ODBCINST.INI\\ODBC Drivers',
      'HKCU\\SOFTWARE\\ODBC\\ODBCINST.INI\\ODBC Drivers'
    ];
    const drivers = registryPaths.flatMap((registryPath) => {
      try {
        return execFileSync('reg', ['query', registryPath], { encoding: 'utf8', windowsHide: true })
          .split(/\r?\n/)
          .map((line) => line.match(/^\s+(.+?)\s+REG_\w+\s+Installed\s*$/i)?.[1]?.trim())
          .filter(Boolean);
      } catch (_) {
        return [];
      }
    });
    return [...new Set(drivers)];
  }
  try {
    return execFileSync('odbcinst', ['-q', '-d'], { encoding: 'utf8' })
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter((line) => line.startsWith('[') && line.endsWith(']'))
      .map((line) => line.slice(1, -1));
  } catch (_) {
    return [];
  }
};

const value = (row, name) => {
  const key = Object.keys(row || {}).find((candidate) => candidate.toLowerCase() === name.toLowerCase());
  return key ? row[key] : null;
};

const connectionStringCatalog = (raw) => {
  const match = String(raw || '').match(/(?:^|;)\s*(?:DATABASE|DB|CATALOG|INITIAL\s+CATALOG)\s*=\s*(\{(?:[^}]|}})*\}|[^;]*)/i);
  const attribute = String(match?.[1] || '').trim();
  return attribute.startsWith('{') && attribute.endsWith('}')
    ? attribute.slice(1, -1).replaceAll('}}', '}').trim()
    : attribute;
};

const resolveCurrentCatalog = async (conn, dialect) => {
  const queryByDialect = {
    mysql: 'SELECT DATABASE() AS database_name',
    mariadb: 'SELECT DATABASE() AS database_name',
    postgresql: 'SELECT current_database() AS database_name',
    sqlserver: 'SELECT DB_NAME() AS database_name'
  };
  const query = queryByDialect[String(dialect || '').toLowerCase()];
  if (!query) return '';
  try {
    const rows = await conn.query(query);
    return String(value(Array.isArray(rows) ? rows[0] : null, 'database_name') || '').trim();
  } catch (_) {
    return '';
  }
};

const quoteIdentifier = (name, dialect) => {
  const text = String(name || '');
  if (!text || text.includes('\0')) throw new Error('Invalid database identifier.');
  const quote = /mysql|maria/i.test(dialect) ? '`' : '"';
  return `${quote}${text.replaceAll(quote, quote + quote)}${quote}`;
};

const getOdbc = () => {
  try {
    return require('odbc');
  } catch (error) {
    if (error?.code === 'ERR_DLOPEN_FAILED') {
      throw new Error('The ODBC runtime is missing. Install unixODBC and an ODBC driver for your database.');
    }
    throw new Error('The ODBC package is unavailable. Reinstall the app dependencies.');
  }
};

const requireConnection = () => {
  if (!connection) throw new Error('Connect to a database first.');
  return connection;
};

const requireConnectionId = (provided) => {
  requireConnection();
  if (!provided || provided !== connectionId) throw new Error('The database connection changed. Reconnect and try again.');
};

const tableMetadata = async (conn, target) => {
  const tables = await conn.tables(target.catalog || null, target.schema || null, target.table, null);
  const table = tables.find((row) => value(row, 'TABLE_NAME') === target.table
    && (value(row, 'TABLE_SCHEM') || '') === (target.schema || '')
    && (value(row, 'TABLE_CAT') || '') === (target.catalog || ''));
  if (!table) throw new Error('That table is not available on this connection. Refresh the table list.');
  return table;
};

// Some ODBC drivers return no SQLPrimaryKeys metadata even when a table has a key.
const fetchPrimaryKeysFallback = async (conn, target, dialect) => {
  try {
    const dbName = target.catalog || connectionCatalog || '';
    const schemaName = target.schema || '';
    const tableName = target.table || '';
    if (!tableName) return [];
    let sql;
    let params;
    if (/mysql|maria/i.test(dialect)) {
      sql = 'SELECT COLUMN_NAME, ORDINAL_POSITION AS KEY_SEQ FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE WHERE TABLE_NAME = ? AND CONSTRAINT_NAME = \'PRIMARY\'';
      params = [tableName];
      if (dbName) {
        sql += ' AND TABLE_SCHEMA = ?';
        params.push(dbName);
      }
      sql += ' ORDER BY ORDINAL_POSITION';
    } else if (/postgres|sqlserver/i.test(dialect)) {
      sql = `SELECT kcu.COLUMN_NAME, kcu.ORDINAL_POSITION AS KEY_SEQ
        FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS AS tc
        JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
          ON kcu.CONSTRAINT_CATALOG = tc.CONSTRAINT_CATALOG
          AND kcu.CONSTRAINT_SCHEMA = tc.CONSTRAINT_SCHEMA
          AND kcu.CONSTRAINT_NAME = tc.CONSTRAINT_NAME
          AND kcu.TABLE_CATALOG = tc.TABLE_CATALOG
          AND kcu.TABLE_SCHEMA = tc.TABLE_SCHEMA
          AND kcu.TABLE_NAME = tc.TABLE_NAME
        WHERE tc.CONSTRAINT_TYPE = 'PRIMARY KEY' AND kcu.TABLE_NAME = ?`;
      params = [tableName];
      if (schemaName) {
        sql += ' AND kcu.TABLE_SCHEMA = ?';
        params.push(schemaName);
      }
      if (dbName) {
        sql += ' AND kcu.TABLE_CATALOG = ?';
        params.push(dbName);
      }
      sql += ' ORDER BY kcu.ORDINAL_POSITION';
    } else {
      return [];
    }
    const rows = await conn.query(sql, params);
    return (Array.isArray(rows) ? rows : [])
      .map((row) => String(value(row, 'COLUMN_NAME') || ''))
      .filter(Boolean);
  } catch (_) {
    return [];
  }
};

// Retrieve primary keys via ODBC metadata, then query the dialect's information schema.
const getPrimaryKeys = async (conn, target, dialect) => {
  try {
    const odbcKeys = await conn.primaryKeys(target.catalog || null, target.schema || null, target.table);
    const keys = (Array.isArray(odbcKeys) ? odbcKeys : [])
      .sort((a, b) => Number(value(a, 'KEY_SEQ')) - Number(value(b, 'KEY_SEQ')))
      .map((row) => value(row, 'COLUMN_NAME'))
      .filter(Boolean);
    if (keys.length > 0) return keys;
  } catch (_) { /* fall through to SQL fallback */ }
  return fetchPrimaryKeysFallback(conn, target, dialect);
};

const MAX_DATABASE_PREVIEW_ROWS = 100000;
const MAX_DATABASE_PREVIEW_BYTES = 96 * 1024 * 1024;
const MIN_DATABASE_PREVIEW_BYTES = 16 * 1024 * 1024;
const DATABASE_PAGE_SIZE = 1000;

const getDatabasePreviewByteLimit = () => Math.max(
  MIN_DATABASE_PREVIEW_BYTES,
  Math.min(MAX_DATABASE_PREVIEW_BYTES, Math.floor(os.freemem() * 0.02))
);

const serializePreviewRow = (row) => {
  let omittedBinaryValue = false;
  const serialized = {};
  let estimatedBytes = 2;
  for (const [key, rawCell] of Object.entries(row || {})) {
    let cell = rawCell;
    if (Buffer.isBuffer(cell) || ArrayBuffer.isView(cell)) {
      const byteLength = Buffer.isBuffer(cell) ? cell.length : cell.byteLength;
      cell = `[Binary data omitted: ${byteLength} bytes]`;
      omittedBinaryValue = true;
    } else if (typeof cell === 'bigint') {
      cell = String(cell);
    } else if (cell instanceof Date) {
      cell = cell.toISOString();
    }
    serialized[key] = cell;
    estimatedBytes += Buffer.byteLength(key, 'utf8') + 8;
    if (typeof cell === 'string') estimatedBytes += Buffer.byteLength(cell, 'utf8');
    else if (typeof cell === 'number' || typeof cell === 'boolean') estimatedBytes += 8;
    else if (cell !== null && cell !== undefined) estimatedBytes += 64;
  }
  return { row: serialized, estimatedBytes, omittedBinaryValue };
};

const getQueryResultColumnNames = (result, firstRow = null) => {
  const metadataColumns = Array.isArray(result?.columns)
    ? result.columns.map((column) => String(typeof column === 'string' ? column : column?.name || '').trim()).filter(Boolean)
    : [];
  if (metadataColumns.length) return metadataColumns;
  if (Array.isArray(firstRow)) return firstRow.map((_, index) => String(index + 1));
  return firstRow && typeof firstRow === 'object' ? Object.keys(firstRow) : [];
};

const serializeQueryResultRow = (row, columns) => {
  if (!Array.isArray(row)) return serializePreviewRow(row).row;
  const serialized = {};
  columns.forEach((column, index) => {
    serialized[column] = serializePreviewRow({ value: row[index] }).row.value;
  });
  return serialized;
};

const countMatchingRows = async (conn, tableName, predicate, params) => {
  const result = await conn.query(
    `SELECT COUNT(*) AS affected_count FROM ${tableName} WHERE ${predicate}`,
    params
  );
  const rawCount = value(Array.isArray(result) ? result[0] : null, 'affected_count');
  if (rawCount === null || rawCount === undefined || rawCount === '') return null;
  const count = Number(rawCount);
  return Number.isFinite(count) ? count : null;
};

const ensureAffectedRows = async (conn, result, expected, verify, errorMessage) => {
  const count = result?.count === null || result?.count === undefined || result?.count === ''
    ? Number.NaN
    : Number(result.count);
  if (Number.isInteger(count) && count === expected) return;
  if (!verify || !(await verify())) throw new Error(errorMessage);
};

exports.connect = async (connectionString, dialectHint = '') => {
  const raw = String(connectionString || '').trim();
  if (!raw || raw.length > 4096) throw new Error('Enter a connection string (maximum 4096 characters).');
  const next = await getOdbc().connect(raw);
  const nextDialect = ['mysql', 'mariadb', 'postgresql', 'sqlserver', 'other'].includes(dialectHint)
    ? dialectHint
    : (/maria/i.test(raw) ? 'mariadb' : (/mysql/i.test(raw) ? 'mysql' : (/postgres/i.test(raw) ? 'postgresql' : (/sql\s*server|microsoft/i.test(raw) ? 'sqlserver' : ''))));
  const nextCatalog = connectionStringCatalog(raw) || await resolveCurrentCatalog(next, nextDialect);
  const previous = connection;
  connection = next;
  const detectedDialect = /maria/i.test(raw) ? 'mariadb'
    : (/mysql/i.test(raw) ? 'mysql' : (/postgres/i.test(raw) ? 'postgresql' : (/sql\s*server|microsoft/i.test(raw) ? 'sqlserver' : '')));
  databaseDialect = nextDialect || detectedDialect;
  connectionCatalog = nextCatalog;
  connectionId = require('crypto').randomUUID();
  if (previous) await previous.close().catch(() => {});
  return { success: true, connectionId };
};

exports.listTables = async (id) => {
  requireConnectionId(id);
  const conn = requireConnection();
  const tables = await conn.tables(connectionCatalog || null, null, null, 'TABLE,VIEW');
  return tables.map((row) => ({
    catalog: value(row, 'TABLE_CAT') || '',
    schema: value(row, 'TABLE_SCHEM') || '',
    table: value(row, 'TABLE_NAME') || '',
    type: value(row, 'TABLE_TYPE') || 'TABLE'
  })).filter((row) => row.table
    && (!connectionCatalog || String(row.catalog || '').toLowerCase() === connectionCatalog.toLowerCase()));
};

exports.readTable = async (target) => {
  requireConnectionId(target?.connectionId);
  const conn = requireConnection();
  await tableMetadata(conn, target || {});
  const columns = await conn.columns(target.catalog || null, target.schema || null, target.table, null);
  const columnNames = columns
    .sort((a, b) => Number(value(a, 'ORDINAL_POSITION')) - Number(value(b, 'ORDINAL_POSITION')))
    .map((row) => value(row, 'COLUMN_NAME'))
    .filter(Boolean);
  const configuredDialect = databaseDialect && databaseDialect !== 'other' ? databaseDialect : '';
  const dialect = configuredDialect || conn.dbmsName || databaseDialect || '';
  const keys = await getPrimaryKeys(conn, target, dialect);
  const quote = (part) => quoteIdentifier(part, dialect);
  const nameParts = [target.catalog, target.schema, target.table].filter(Boolean);
  if (/postgres/i.test(dialect) && nameParts.length > 1) nameParts.shift();
  const parts = nameParts.map(quote);
  const sql = `SELECT * FROM ${parts.join('.')}`;
  const rows = [];
  let estimatedBytes = 0;
  const previewByteLimit = getDatabasePreviewByteLimit();
  let truncated = false;
  let omittedBinaryValues = false;
  const appendPreviewRows = (chunk) => {
    for (const rawRow of chunk) {
      if (rows.length >= MAX_DATABASE_PREVIEW_ROWS) {
        truncated = true;
        return false;
      }
      const preview = serializePreviewRow(rawRow);
      if (estimatedBytes + preview.estimatedBytes > previewByteLimit) {
        truncated = true;
        return false;
      }
      rows.push(preview.row);
      estimatedBytes += preview.estimatedBytes;
      omittedBinaryValues ||= preview.omittedBinaryValue;
    }
    return true;
  };

  if (/mysql|maria|postgres/i.test(dialect)) {
    const stableOrder = keys.length > 0 ? ` ORDER BY ${keys.map(quote).join(', ')}` : '';
    let offset = 0;
    while (rows.length < MAX_DATABASE_PREVIEW_ROWS) {
      const chunk = await conn.query(`${sql}${stableOrder} LIMIT ${DATABASE_PAGE_SIZE} OFFSET ${offset}`);
      if (!appendPreviewRows(chunk)) break;
      if (chunk.length === 0) break;
      offset += chunk.length;
      if (rows.length >= MAX_DATABASE_PREVIEW_ROWS) {
        truncated = true;
        break;
      }
    }
  } else if (/sqlserver/i.test(dialect)) {
    const orderBy = keys.length > 0
      ? keys.map(quote).join(', ')
      : '(SELECT NULL)';
    let offset = 0;
    while (rows.length < MAX_DATABASE_PREVIEW_ROWS) {
      const chunk = await conn.query(`${sql} ORDER BY ${orderBy} OFFSET ${offset} ROWS FETCH NEXT ${DATABASE_PAGE_SIZE} ROWS ONLY`);
      if (!appendPreviewRows(chunk)) break;
      if (chunk.length === 0) break;
      offset += chunk.length;
      if (rows.length >= MAX_DATABASE_PREVIEW_ROWS) {
        truncated = true;
        break;
      }
    }
  } else {
    const cursor = await conn.query(sql, { cursor: true, fetchSize: DATABASE_PAGE_SIZE });
    try {
      while (!cursor.noData && rows.length < MAX_DATABASE_PREVIEW_ROWS) {
        const chunk = await cursor.fetch();
        if (!appendPreviewRows(chunk)) break;
      }
      if (rows.length >= MAX_DATABASE_PREVIEW_ROWS && !cursor.noData) truncated = true;
    } finally {
      await cursor.close();
    }
  }
  truncated ||= omittedBinaryValues;
  return { columns: columnNames, rows, primaryKeys: keys, truncated, omittedBinaryValues, dialect };
};

const splitSqlStatements = (sql) => {
  let quote = '';
  let lineComment = false;
  let blockComment = false;
  let start = 0;
  const statements = [];
  for (let index = 0; index < sql.length; index += 1) {
    const current = sql[index];
    const next = sql[index + 1];
    if (lineComment) {
      if (current === '\n') lineComment = false;
      continue;
    }
    if (blockComment) {
      if (current === '*' && next === '/') { blockComment = false; index += 1; }
      continue;
    }
    if (quote) {
      if (current === quote && next === quote) { index += 1; continue; }
      if (current === quote) quote = '';
      else if (current === '\\' && quote === "'" && next) index += 1;
      continue;
    }
    if (current === '-' && next === '-') { lineComment = true; index += 1; continue; }
    if (current === '/' && next === '*') { blockComment = true; index += 1; continue; }
    if (current === "'" || current === '"' || current === '`') { quote = current; continue; }
    if (current === '[') { quote = ']'; continue; }
    if (current === ';') {
      const statement = sql.slice(start, index).trim();
      if (statement) statements.push(statement);
      start = index + 1;
    }
  }
  const finalStatement = sql.slice(start).trim();
  if (finalStatement) statements.push(finalStatement);
  return statements;
};

const unquoteSqlIdentifier = (part) => {
  const text = String(part || '').trim();
  if (text.startsWith('`') && text.endsWith('`')) return text.slice(1, -1).replaceAll('``', '`');
  if (text.startsWith('"') && text.endsWith('"')) return text.slice(1, -1).replaceAll('""', '"');
  if (text.startsWith('[') && text.endsWith(']')) return text.slice(1, -1).replaceAll(']]', ']');
  return text;
};

const getDemSqlTargetParts = (sql) => {
  const identifier = '(?:`(?:[^`]|``)*`|"(?:[^"]|"")*"|\\[(?:[^\\]]|\\]\\])*\\]|[A-Za-z_][A-Za-z0-9_$]*)';
  const qualifiedName = `${identifier}(?:\\s*\\.\\s*${identifier}){0,2}`;
  const match = String(sql || '').match(new RegExp(
    `^(?:UPDATE\\s+(${qualifiedName})\\s+SET\\b|DELETE\\s+FROM\\s+(${qualifiedName})\\b|INSERT\\s+INTO\\s+(${qualifiedName})\\b)`,
    'i'
  ));
  const rawTarget = match?.slice(1).find(Boolean);
  if (!rawTarget) return null;
  return rawTarget.split(/\s*\.\s*/).map(unquoteSqlIdentifier);
};

exports.executeDataExplorerSql = async ({ connectionId: id, accessMode, target, selectionKeys, sql: rawSql } = {}) => {
  requireConnectionId(id);
  if (accessMode !== 'read-write') throw new Error('Enable Data Explorer Read / write mode before running database edits.');
  const sql = String(rawSql || '').trim();
  if (!sql || sql.length > 1000000) throw new Error('Enter a SQL statement under 1 MB.');
  const statements = splitSqlStatements(sql);
  if (statements.length !== 1) throw new Error('The Data Explorer SQL agent must produce one statement per edit.');
  let statement = statements[0];
  const queryType = statement.replace(/^(?:(?:--[^\r\n]*|\/\*[\s\S]*?\*\/)\s*)*/, '').trim();
  const command = /^(UPDATE|DELETE|INSERT)\b/i.exec(queryType)?.[1]?.toUpperCase();
  if (!command) throw new Error('The Data Explorer SQL agent can run INSERT, UPDATE, or DELETE statements only.');
  const conn = requireConnection();
  const tableInfo = await tableMetadata(conn, target || {});
  if (!/^(?:BASE\s+)?TABLE$/i.test(String(value(tableInfo, 'TABLE_TYPE') || '').trim())) {
    throw new Error('AI database edits are available only for database tables, not views.');
  }
  const dialect = databaseDialect || conn.dbmsName || '';
  const primaryKeys = await getPrimaryKeys(conn, target || {}, dialect);
  const actualTargetParts = getDemSqlTargetParts(queryType);
  if (!actualTargetParts || actualTargetParts.at(-1)?.toLowerCase() !== String(target?.table || '').toLowerCase()) {
    throw new Error('The SQL statement must target the table currently loaded in Data Explorer.');
  }
  const expectedParts = [target?.catalog, target?.schema, target?.table].filter(Boolean).map(String);
  const targetMatches = actualTargetParts.length <= expectedParts.length
    && actualTargetParts.every((part, index) => part.toLowerCase() === expectedParts[expectedParts.length - actualTargetParts.length + index].toLowerCase());
  if (!targetMatches) throw new Error('The SQL statement must target the table currently loaded in Data Explorer.');

  const selectionMarker = '__DEM_SELECTED_ROWS__';
  const selectedRows = Array.isArray(selectionKeys) ? selectionKeys : [];
  const maxSelectedRows = Math.min(400, Math.floor(900 / Math.max(1, primaryKeys.length)));
  const hasSelectionMarker = statement.includes(selectionMarker);
  const params = [];
  if ((command === 'UPDATE' || command === 'DELETE') && selectedRows.length > 0 && !hasSelectionMarker) {
    throw new Error(`Use ${selectionMarker} in the WHERE clause so the edit stays within the selected rows.`);
  }
  if (hasSelectionMarker) {
    if (command !== 'UPDATE' && command !== 'DELETE') {
      throw new Error(`${selectionMarker} can be used only with UPDATE or DELETE.`);
    }
    if (!new RegExp(`\\bWHERE\\s*\\(?\\s*${selectionMarker}\\s*\\)?\\s*$`, 'i').test(statement)) {
      throw new Error(`Use ${selectionMarker} as the complete WHERE condition so the edit cannot escape the selected rows.`);
    }
    if (!selectedRows.length || !primaryKeys.length || selectedRows.length > maxSelectedRows) {
      throw new Error(`A valid selection of at most ${maxSelectedRows} rows with primary keys is required for this SQL edit.`);
    }
    if (statement.includes('?')) throw new Error('Do not add SQL placeholders; the selected row keys are bound automatically.');
    const quote = (name) => quoteIdentifier(name, dialect);
    const selectedPredicate = selectedRows.map((row) => {
      if (!row || primaryKeys.some((key) => row[key] === null || row[key] === undefined)) {
        throw new Error('Every selected row must have a non-empty primary key before SQL edits can run.');
      }
      primaryKeys.forEach((key) => params.push(row[key]));
      return `(${primaryKeys.map((key) => `${quote(key)} = ?`).join(' AND ')})`;
    }).join(' OR ');
    statement = statement.replaceAll(selectionMarker, `(${selectedPredicate})`);
  } else if (statement.includes('?')) {
    throw new Error('AI-generated database SQL cannot contain unbound placeholders.');
  }
  if ((command === 'UPDATE' || command === 'DELETE') && !/\bWHERE\b/i.test(statement)) {
    throw new Error('Add a WHERE clause before running UPDATE or DELETE.');
  }

  const result = params.length ? await conn.query(statement, params) : await conn.query(statement);
  const rawRows = Array.isArray(result) ? result : [];
  const columns = getQueryResultColumnNames(result, rawRows[0]);
  const rows = rawRows.slice(0, 200).map((row) => serializeQueryResultRow(row, columns));
  const resultSets = columns.length || rows.length
    ? [{ columns: columns.length ? columns : Object.keys(rows[0] || {}), rows, returnedRows: rawRows.length, truncated: rawRows.length > rows.length, label: 'Result #1' }]
    : [];
  const affectedRows = Number(result?.count ?? result?.rowCount ?? result?.affectedRows) || 0;
  return {
    success: true,
    resultSets,
    messages: resultSets.length ? [] : [`SQL edit completed${affectedRows ? `; ${affectedRows} row(s) affected` : ''}.`],
    databaseChanged: true
  };
};

exports.executeSql = async ({ connectionId: id, sql: rawSql } = {}) => {
  requireConnectionId(id);
  const sql = String(rawSql || '').trim();
  if (!sql || sql.length > 1000000) throw new Error('Enter a SQL statement under 1 MB.');
  const withoutLeadingComments = sql.replace(/^(?:(?:--[^\r\n]*|\/\*[\s\S]*?\*\/)\s*)*/, '').trim();
  if (!withoutLeadingComments) throw new Error('Enter a SQL statement.');
  const conn = requireConnection();
  const statements = splitSqlStatements(sql);
  const resultSets = [];
  const messages = [];
  let databaseChanged = false;
  for (const [index, statement] of statements.entries()) {
    const queryType = statement.replace(/^(?:(?:--[^\r\n]*|\/\*[\s\S]*?\*\/)\s*)*/, '').trim();
    if (!/^(?:SELECT|SHOW|DESCRIBE|DESC|EXPLAIN|PRAGMA)\b/i.test(queryType)) databaseChanged = true;
    const returnsRows = /^(?:SELECT|WITH|SHOW|DESCRIBE|DESC|EXPLAIN|PRAGMA)\b/i.test(queryType);
    let result = null;
    let rawRows = [];
    let columns = [];
    let truncated = false;
    if (returnsRows) {
      const cursor = await conn.query(statement, { cursor: true, fetchSize: 201 });
      try {
        while (!cursor.noData && rawRows.length <= 200) {
          const chunk = await cursor.fetch();
          if (!columns.length) columns = getQueryResultColumnNames(chunk, chunk?.[0]);
          rawRows.push(...chunk.slice(0, 201 - rawRows.length));
        }
        truncated = rawRows.length > 200 || !cursor.noData;
      } finally {
        await cursor.close();
      }
    } else {
      result = await conn.query(statement);
      rawRows = Array.isArray(result) ? result : [];
      columns = getQueryResultColumnNames(result, rawRows[0]);
    }
    const resultColumns = columns.length ? columns : getQueryResultColumnNames(null, rawRows[0]);
    const rows = rawRows.slice(0, 200).map((row) => serializeQueryResultRow(row, resultColumns));
    if (resultColumns.length || rows.length) {
      resultSets.push({
        columns: resultColumns,
        rows,
        returnedRows: rawRows.length,
        truncated: truncated || rawRows.length > rows.length,
        label: `Result #${resultSets.length + 1}`
      });
    } else {
      const affectedRows = Number(result?.count ?? result?.rowCount ?? result?.affectedRows) || 0;
      messages.push(`Statement ${index + 1} completed${affectedRows ? `; ${affectedRows} row(s) affected` : ''}.`);
    }
  }
  const firstResult = resultSets[0] || { rows: [], returnedRows: 0, truncated: false };
  return {
    success: true,
    rows: firstResult.rows,
    returnedRows: firstResult.returnedRows,
    truncated: firstResult.truncated,
    resultSets,
    messages,
    databaseChanged
  };
};

exports.applyCellEdits = async ({ target, originalRows, rows, columns: requestedColumns }) => {
  requireConnectionId(target?.connectionId);
  const conn = requireConnection();
  await tableMetadata(conn, target || {});
  const dialect2 = databaseDialect || conn.dbmsName || '';
  const primaryKeys = await getPrimaryKeys(conn, target, dialect2);  if (!Array.isArray(primaryKeys) || primaryKeys.length === 0) {
    throw new Error('This table has no primary key, so safe updates are unavailable.');
  }
  const metadataColumns = await conn.columns(target.catalog || null, target.schema || null, target.table, null);
  const columns = metadataColumns.map((row) => value(row, 'COLUMN_NAME')).filter(Boolean);
  const validRows = (input) => Array.isArray(input) && input.every((row) => row && typeof row === 'object' && !Array.isArray(row));
  if (!Array.isArray(originalRows) || !Array.isArray(rows) || originalRows.length !== rows.length
      || !validRows(originalRows) || !validRows(rows)
      || !Array.isArray(requestedColumns) || requestedColumns.length !== columns.length
      || columns.some((column) => !requestedColumns.includes(column))
      || (originalRows[0] && columns.some((column) => !(column in originalRows[0])))) {
    // shortcut: database writeback covers edits to existing cells; support row and schema operations with separately audited SQL paths.
    throw new Error('Only cell edits can be applied. Row and column structure must stay unchanged.');
  }
  const originalByKey = new Map(originalRows.map((row) => [JSON.stringify(primaryKeys.map((key) => row[key])), row]));
  if (originalByKey.size !== originalRows.length || originalRows.some((row) => primaryKeys.some((key) => row[key] === null || row[key] === undefined))) {
    throw new Error('Rows need unique, non-null primary keys before changes can be applied.');
  }
  const quote = (part) => quoteIdentifier(part, databaseDialect || conn.dbmsName || '');
  const tableName = [target.catalog, target.schema, target.table].filter(Boolean).map(quote).join('.');
  const edits = [];
  for (const row of rows) {
    const key = JSON.stringify(primaryKeys.map((name) => row[name]));
    const original = originalByKey.get(key);
    if (!original) throw new Error('Primary key values cannot be changed. Reload the table to continue.');
    const changes = columns.filter((column) => !primaryKeys.includes(column)
      && !Object.is(original[column], row[column]));
    if (changes.length) edits.push({ original, row, changes });
  }
  if (edits.length === 0) return { success: true, updated: 0 };

  await conn.beginTransaction();
  try {
    let updated = 0;
    for (const { original, row, changes } of edits) {
      const predicates = primaryKeys.map((key) => `${quote(key)} = ?`);
      const params = primaryKeys.map((key) => original[key]);
      for (const column of changes) {
        if (original[column] == null) predicates.push(`${quote(column)} IS NULL`);
        else {
          predicates.push(`${quote(column)} = ?`);
          params.push(original[column]);
        }
      }
      const assignments = changes.map((column) => `${quote(column)} = ?`);
      const result = await conn.query(
        `UPDATE ${tableName} SET ${assignments.join(', ')} WHERE ${predicates.join(' AND ')}`,
        [...changes.map((column) => row[column]), ...params]
      );
      const verify = async () => {
        const verifyPredicates = primaryKeys.map((key) => `${quote(key)} = ?`);
        const verifyParams = primaryKeys.map((key) => row[key]);
        for (const column of changes) {
          if (row[column] == null) verifyPredicates.push(`${quote(column)} IS NULL`);
          else {
            verifyPredicates.push(`${quote(column)} = ?`);
            verifyParams.push(row[column]);
          }
        }
        return await countMatchingRows(conn, tableName, verifyPredicates.join(' AND '), verifyParams) === 1;
      };
      await ensureAffectedRows(
        conn,
        result,
        1,
        verify,
        'A row changed in the database since it was loaded. No edits were applied. Reload and try again.'
      );
      updated += 1;
    }
    await conn.commit();
    return { success: true, updated };
  } catch (error) {
    await conn.rollback().catch(() => {});
    throw error;
  }
};

const toDatabaseValue = (input, dialect = '') => {
  if (input === undefined || input === null) return null;
  if (typeof input === 'bigint') return String(input);
  if (typeof input === 'boolean' && !/postgres|sqlserver/i.test(dialect)) return input ? 1 : 0;
  if (input instanceof Date) return input.toISOString();
  if (typeof input === 'object') return JSON.stringify(input);
  if (typeof input === 'number' && !Number.isFinite(input)) return String(input);
  return input;
};

const columnSqlType = (values, dialect) => {
  const present = values.filter((item) => item !== null && item !== undefined);
  if (present.length && present.every((item) => typeof item === 'boolean')) {
    return /postgres/i.test(dialect) ? 'BOOLEAN' : (/sqlserver/i.test(dialect) ? 'BIT' : 'SMALLINT');
  }
  if (present.length && present.every((item) => typeof item === 'number' && Number.isFinite(item))) {
    if (present.every(Number.isSafeInteger)) return 'BIGINT';
    return /sqlserver/i.test(dialect) ? 'FLOAT' : (/mysql|maria/i.test(dialect) ? 'DOUBLE' : 'DOUBLE PRECISION');
  }

  const maxLength = present.reduce((maximum, item) => Math.max(maximum, String(toDatabaseValue(item, dialect)).length), 1);
  if (/mysql|maria/i.test(dialect)) return 'LONGTEXT';
  if (/postgres/i.test(dialect)) return 'TEXT';
  if (/sqlserver/i.test(dialect)) return 'NVARCHAR(MAX)';
  if (maxLength > 4000) throw new Error('A text value is longer than this database driver’s portable 4,000 character limit. Use a supported MySQL, PostgreSQL, or SQL Server driver.');
  return `VARCHAR(${Math.min(maxLength, 4000)})`;
};

exports.applyChanges = async ({ target, originalColumns, originalRows, columns, rows }) => {
  requireConnectionId(target?.connectionId);
  const conn = requireConnection();
  const table = await tableMetadata(conn, target || {});
  if (!/^(?:BASE\s+)?TABLE$/i.test(String(value(table, 'TABLE_TYPE') || '').trim())) {
    throw new Error('Read/write mode is available only for database tables, not views.');
  }

  const validColumns = (items) => Array.isArray(items)
    && items.length > 0
    && items.length <= 1799
    && items.every((column) => typeof column === 'string' && column.trim() && !column.includes('\0'))
    && new Set(items.map((column) => column.toLowerCase())).size === items.length;
  const validRows = (items) => Array.isArray(items)
    && items.length <= 100000
    && items.every((row) => row && typeof row === 'object' && !Array.isArray(row));
  if (!validColumns(originalColumns) || !validColumns(columns)
      || !validRows(originalRows) || !validRows(rows)
      || (originalRows[0] && originalColumns.some((column) => !(column in originalRows[0])))
      || rows.some((row) => columns.some((column) => !(column in row)))) {
    throw new Error('The live database edit could not be matched to the loaded table shape. Reload the table and try again.');
  }

  const dialect = databaseDialect || conn.dbmsName || '';
  const primaryKeys = await getPrimaryKeys(conn, target, dialect);
  if (primaryKeys.length === 0) throw new Error('Read/write mode requires a primary key so edits can target rows safely.');
  if (primaryKeys.some((column) => !originalColumns.includes(column) || !columns.includes(column))) {
    throw new Error('Primary key columns cannot be removed or renamed while connected to this table.');
  }

  const columnMetadata = await conn.columns(target.catalog || null, target.schema || null, target.table, null);
  const databaseColumns = columnMetadata.map((row) => value(row, 'COLUMN_NAME')).filter(Boolean);
  if (databaseColumns.length !== originalColumns.length
      || databaseColumns.some((column) => !originalColumns.includes(column))) {
    throw new Error('The database table schema changed outside DEM. Reload the table before writing more changes.');
  }

  const quote = (identifier) => quoteIdentifier(identifier, dialect);
  const tableName = [target.catalog, target.schema, target.table].filter(Boolean).map(quote).join('.');
  const addedColumns = columns.filter((column) => !originalColumns.includes(column));
  const removedColumns = originalColumns.filter((column) => !columns.includes(column));
  const generatedRows = rows.map((row) => ({ ...row }));
  const keyFor = (row) => JSON.stringify(primaryKeys.map((key) => row[key]));
  const originalKeys = new Set(originalRows.map(keyFor));
  if (originalKeys.size !== originalRows.length) throw new Error('Loaded rows contain duplicate primary keys. Reload before editing.');

  const missingKeyRows = generatedRows.filter((row) => primaryKeys.some((key) => row[key] === null || row[key] === undefined));
  if (missingKeyRows.length > 0) {
    const generatedKey = primaryKeys.find((key) => /^_*data_explorer_row_id$/i.test(key));
    if (!generatedKey || generatedRows.length <= originalRows.length) {
      return { success: true, pending: true, message: `Enter a value for primary key${primaryKeys.length > 1 ? 's' : ''} ${primaryKeys.join(', ')} before the new row can be written.` };
    }
    const maxResult = await conn.query(`SELECT MAX(${quote(generatedKey)}) AS max_id FROM ${tableName}`);
    const maximum = Number(value(Array.isArray(maxResult) ? maxResult[0] : null, 'max_id') || 0);
    if (!Number.isSafeInteger(maximum)) throw new Error(`Could not generate a safe ${generatedKey} value for the new row.`);
    let nextId = maximum + 1;
    generatedRows.forEach((row) => {
      if (row[generatedKey] === null || row[generatedKey] === undefined) {
        row[generatedKey] = nextId++;
      }
    });
  }

  const currentByKey = new Map(generatedRows.map((row) => [keyFor(row), row]));
  if (currentByKey.size !== generatedRows.length) throw new Error('Rows need unique primary keys before they can be written.');
  const originalByKey = new Map(originalRows.map((row) => [keyFor(row), row]));
  const insertedRows = generatedRows.filter((row) => !originalByKey.has(keyFor(row)));
  const deletedRows = originalRows.filter((row) => !currentByKey.has(keyFor(row)));
  const changedRows = generatedRows.flatMap((row) => {
    const original = originalByKey.get(keyFor(row));
    if (!original) return [];
    const changedColumns = columns.filter((column) => !primaryKeys.includes(column)
      && !Object.is(original[column], row[column]));
    return changedColumns.length > 0 ? [{ original, row, changedColumns }] : [];
  });
  if (removedColumns.some((column) => primaryKeys.includes(column))) {
    throw new Error('Primary key columns cannot be removed while connected to this table.');
  }
  if (addedColumns.length === 0 && removedColumns.length === 0
      && insertedRows.length === 0 && deletedRows.length === 0 && changedRows.length === 0) {
    return { success: true, updated: 0, inserted: 0, deleted: 0, addedColumns: [], removedColumns: [], rows: generatedRows };
  }

  await conn.beginTransaction();
  try {
    for (const column of addedColumns) {
      const columnType = columnSqlType(generatedRows.map((row) => row[column]), dialect);
      await conn.query(`ALTER TABLE ${tableName} ADD ${quote(column)} ${columnType}`);
    }
    for (const { original, row, changedColumns } of changedRows) {
      const predicates = primaryKeys.map((key) => `${quote(key)} = ?`);
      const params = primaryKeys.map((key) => toDatabaseValue(original[key], dialect));
      for (const column of changedColumns) {
        if (original[column] == null) predicates.push(`${quote(column)} IS NULL`);
        else {
          predicates.push(`${quote(column)} = ?`);
          params.push(toDatabaseValue(original[column], dialect));
        }
      }
      const assignments = changedColumns.map((column) => `${quote(column)} = ?`).join(', ');
      const result = await conn.query(
        `UPDATE ${tableName} SET ${assignments} WHERE ${predicates.join(' AND ')}`,
        [...changedColumns.map((column) => toDatabaseValue(row[column], dialect)), ...params]
      );
      const verify = async () => {
        const verifyPredicates = primaryKeys.map((key) => `${quote(key)} = ?`);
        const verifyParams = primaryKeys.map((key) => toDatabaseValue(row[key], dialect));
        for (const column of changedColumns) {
          if (row[column] == null) verifyPredicates.push(`${quote(column)} IS NULL`);
          else {
            verifyPredicates.push(`${quote(column)} = ?`);
            verifyParams.push(toDatabaseValue(row[column], dialect));
          }
        }
        return await countMatchingRows(conn, tableName, verifyPredicates.join(' AND '), verifyParams) === 1;
      };
      await ensureAffectedRows(
        conn,
        result,
        1,
        verify,
        'A row changed in the database since it was loaded. No edits were applied. Reload and try again.'
      );
    }
    if (insertedRows.length > 0) {
      const insertColumns = columns;
      // Batch inserts to avoid per-row IPC overhead on large datasets.
      // MySQL/MariaDB supports multi-row VALUES; fall back to single-row for
      // other dialects that may not. Use a batch size that keeps the parameter
      // list inside the ODBC driver's safe range (~1800 params total).
      const batchSize = Math.max(1, Math.floor(1800 / Math.max(1, insertColumns.length)));
      const useBatch = /mysql|maria/i.test(dialect) && insertedRows.length > 1;
      if (useBatch) {
        for (let start = 0; start < insertedRows.length; start += batchSize) {
          const batch = insertedRows.slice(start, start + batchSize);
          const valuesSql = batch.map(() => `(${insertColumns.map(() => '?').join(', ')})`).join(', ');
          const params = batch.flatMap((row) => insertColumns.map((column) => toDatabaseValue(row[column], dialect)));
          const result = await conn.query(
            `INSERT INTO ${tableName} (${insertColumns.map(quote).join(', ')}) VALUES ${valuesSql}`,
            params
          );
          const verify = async () => {
            const keyParams = [];
            const keyPredicates = batch.map((row) => {
              const rowPredicates = primaryKeys.map((key) => `${quote(key)} = ?`);
              keyParams.push(...primaryKeys.map((key) => toDatabaseValue(row[key], dialect)));
              return `(${rowPredicates.join(' AND ')})`;
            });
            return await countMatchingRows(conn, tableName, keyPredicates.join(' OR '), keyParams) === batch.length;
          };
          await ensureAffectedRows(conn, result, batch.length, verify, 'The database did not confirm all inserted rows.');
        }
      } else {
        for (const row of insertedRows) {
          const result = await conn.query(
            `INSERT INTO ${tableName} (${insertColumns.map(quote).join(', ')}) VALUES (${insertColumns.map(() => '?').join(', ')})`,
            insertColumns.map((column) => toDatabaseValue(row[column], dialect))
          );
          const verify = async () => {
            const predicates = primaryKeys.map((key) => `${quote(key)} = ?`);
            const params = primaryKeys.map((key) => toDatabaseValue(row[key], dialect));
            return await countMatchingRows(conn, tableName, predicates.join(' AND '), params) === 1;
          };
          await ensureAffectedRows(conn, result, 1, verify, 'The database did not confirm the inserted row.');
        }
      }
    }
    for (const row of deletedRows) {
      const predicates = primaryKeys.map((key) => `${quote(key)} = ?`);
      const params = primaryKeys.map((key) => toDatabaseValue(row[key], dialect));
      const result = await conn.query(`DELETE FROM ${tableName} WHERE ${predicates.join(' AND ')}`, params);
      const verify = async () => await countMatchingRows(conn, tableName, predicates.join(' AND '), params) === 0;
      await ensureAffectedRows(
        conn,
        result,
        1,
        verify,
        'A row changed in the database since it was loaded. No edits were applied. Reload and try again.'
      );
    }
    for (const column of removedColumns) {
      await conn.query(`ALTER TABLE ${tableName} DROP COLUMN ${quote(column)}`);
    }
    await conn.commit();
    return {
      success: true,
      updated: changedRows.length,
      inserted: insertedRows.length,
      deleted: deletedRows.length,
      addedColumns,
      removedColumns,
      rows: generatedRows
    };
  } catch (error) {
    await conn.rollback().catch(() => {});
    throw error;
  }
};

exports.saveDataset = async ({ connectionId: id, tableName: rawTableName, columns, rows }) => {
  requireConnectionId(id);
  const conn = requireConnection();
  const tableName = String(rawTableName || '').trim();
  if (!/^[A-Za-z_][A-Za-z0-9_]{0,62}$/.test(tableName)) {
    throw new Error('Use a table name beginning with a letter or underscore, followed by letters, numbers, or underscores (63 characters max).');
  }
  if (!Array.isArray(columns) || columns.length === 0 || columns.length > 1799
      || columns.some((column) => typeof column !== 'string' || !column.trim())
      || new Set(columns.map((column) => column.toLowerCase())).size !== columns.length) {
    throw new Error('The dataset must have unique, non-empty column names.');
  }
  if (!Array.isArray(rows) || rows.length === 0 || rows.length > 100000
      || rows.some((row) => !row || typeof row !== 'object' || Array.isArray(row))) {
    throw new Error('Choose a dataset with 1 to 100,000 rows.');
  }

  const existingTables = await conn.tables(null, null, null, 'TABLE,VIEW');
  if (existingTables.some((row) => String(value(row, 'TABLE_NAME') || '').toLowerCase() === tableName.toLowerCase())) {
    throw new Error(`A table or view named "${tableName}" already exists. Choose a new name; existing tables are never overwritten.`);
  }

  const dialect = databaseDialect || conn.dbmsName || '';
  const quote = (identifier) => quoteIdentifier(identifier, dialect);
  const table = quote(tableName);
  let rowIdColumn = 'data_explorer_row_id';
  while (columns.some((column) => column.toLowerCase() === rowIdColumn.toLowerCase())) rowIdColumn = `_${rowIdColumn}`;
  const sqlColumns = columns.map((column) => {
    const values = rows.map((row) => row[column]);
    return `${quote(column)} ${columnSqlType(values, dialect)}`;
  });
  sqlColumns.unshift(`${quote(rowIdColumn)} INTEGER PRIMARY KEY`);

  await conn.beginTransaction();
  try {
    await conn.query(`CREATE TABLE ${table} (${sqlColumns.join(', ')})`);
    const insertedColumns = [rowIdColumn, ...columns];
    const batchSize = Math.max(1, Math.floor(1800 / insertedColumns.length));
    const columnSql = insertedColumns.map(quote).join(', ');
    let inserted = 0;
    for (let start = 0; start < rows.length; start += batchSize) {
      const batch = rows.slice(start, start + batchSize);
      const valuesSql = batch.map(() => `(${insertedColumns.map(() => '?').join(', ')})`).join(', ');
      const params = batch.flatMap((row, index) => [start + index + 1, ...columns.map((column) => toDatabaseValue(row[column], dialect))]);
      await conn.query(`INSERT INTO ${table} (${columnSql}) VALUES ${valuesSql}`, params);
      inserted += batch.length;
    }
    const persistedCount = await countMatchingRows(conn, table, '1 = 1', []);
    if (persistedCount !== null && persistedCount !== rows.length) {
      throw new Error(`Only ${persistedCount} of ${rows.length} rows were stored. The save was rolled back.`);
    }
    await conn.commit();
    return { success: true, tableName, inserted: persistedCount ?? inserted, primaryKey: rowIdColumn };
  } catch (error) {
    await conn.rollback().catch(() => {});
    throw new Error(`${error?.message || 'The dataset could not be saved.'} If this database commits table creation separately, an empty table named "${tableName}" may remain.`);
  }
};

exports.disconnect = async () => {
  const current = connection;
  connection = null;
  databaseDialect = '';
  connectionId = '';
  connectionCatalog = '';
  if (current) await current.close();
  return { success: true };
};
