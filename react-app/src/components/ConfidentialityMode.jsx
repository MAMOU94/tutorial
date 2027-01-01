import React from 'react';

const isEmpty = (value) => value === null || value === undefined || (typeof value === 'string' && value.trim() === '');
const NUMERIC_TEXT_RE = /^[-+]?\d+(?:\.\d+)?$/;
const DATE_TEXT_RE = /^\d{4}[-/]\d{1,2}[-/]\d{1,2}/;

function makeGenerator(seed) {
  let state = seed >>> 0 || 1;
  return () => {
    state = (1664525 * state + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

export function createConfidentialityDataset(rows, columns, columnTypes = {}, categoricalColumns = []) {
  const sourceRows = Array.isArray(rows) ? rows : [];
  const rowCount = sourceRows.length;

  // Collect columns without allocating a giant flatMap array across all rows.
  const columnSet = new Set();
  if (Array.isArray(columns)) {
    for (let i = 0; i < columns.length; i += 1) {
      columnSet.add(String(columns[i]));
    }
  }
  if (columnSet.size === 0) {
    const sampleLimit = Math.min(rowCount, 50);
    for (let r = 0; r < sampleLimit; r += 1) {
      const row = sourceRows[r];
      if (!row || typeof row !== 'object') continue;
      const keys = Object.keys(row);
      for (let k = 0; k < keys.length; k += 1) columnSet.add(keys[k]);
    }
  }
  const sourceColumns = Array.from(columnSet);
  const colCount = sourceColumns.length;

  const random = makeGenerator(Date.now() ^ rowCount ^ colCount);
  const categoricalColumnSet = new Set(Array.isArray(categoricalColumns) ? categoricalColumns.map(String) : []);
  const aliasesByValue = new Map();
  const usedAliases = new Set();
  const aliasValues = new Map();

  // Precompute per-column metadata ONCE in a single pass instead of inside the row loop.
  const columnConfigs = new Array(colCount);
  for (let c = 0; c < colCount; c += 1) {
    const column = sourceColumns[c];
    const declaredType = String(columnTypes?.[column] || '').toLowerCase();
    const explicitlyCategorical = ['nominal', 'ordinal', 'binary', 'identifier'].includes(declaredType);
    const explicitlyNumeric = ['continuous', 'discrete'].includes(declaredType);
    const detectedAsCategorical = !explicitlyNumeric && categoricalColumnSet.has(column);

    let allNumeric = !explicitlyCategorical;
    let allDateLike = true;
    let hasNonEmpty = false;
    const seenKeys = new Map(); // valueKey -> alias (or date index)

    // Fast path: if explicitly numeric, we don't need to collect distinct levels at all!
    if (explicitlyNumeric) {
      columnConfigs[c] = {
        column,
        kind: 'numeric',
        seenKeys: null
      };
      continue;
    }

    let levelCount = 0;
    for (let r = 0; r < rowCount; r += 1) {
      const value = sourceRows[r]?.[column];
      if (isEmpty(value)) continue;
      hasNonEmpty = true;

      if (allNumeric) {
        if (typeof value === 'number') {
          // numeric
        } else if (typeof value === 'string') {
          if (!NUMERIC_TEXT_RE.test(value.trim())) allNumeric = false;
        } else {
          allNumeric = false;
        }
      }

      if (allDateLike) {
        if (value instanceof Date) {
          // date
        } else if (typeof value === 'string') {
          const text = value.trim();
          if (!DATE_TEXT_RE.test(text) || !Number.isFinite(Date.parse(text))) allDateLike = false;
        } else {
          allDateLike = false;
        }
      }

      // Track unique levels for categorical/date aliasing.
      if (!allNumeric || detectedAsCategorical || explicitlyCategorical) {
        const valueKey = `${typeof value}:${String(value)}`;
        if (!seenKeys.has(valueKey)) {
          seenKeys.set(valueKey, levelCount);
          levelCount += 1;
        }
      } else if (allNumeric && !detectedAsCategorical && !explicitlyCategorical) {
        // Only check remaining rows for type consistency; no need to store levels if purely numeric.
        continue;
      }
    }

    const isNumeric = !explicitlyCategorical && (explicitlyNumeric || (!detectedAsCategorical && hasNonEmpty && allNumeric));
    if (isNumeric) {
      columnConfigs[c] = {
        column,
        kind: 'numeric',
        seenKeys: null
      };
    } else if (hasNonEmpty && allDateLike) {
      // Build O(1) date offset lookup map.
      const dateMap = new Map();
      if (seenKeys.size > 0) {
        for (const [valueKey, idx] of seenKeys.entries()) {
          dateMap.set(valueKey, new Date(Date.UTC(2020, 0, 1) + idx * 86400000));
        }
      }
      columnConfigs[c] = {
        column,
        kind: 'date',
        dateMap
      };
    } else {
      // Pre-assign stable 1-to-1 aliases for every distinct level in this column.
      const aliasMap = new Map();
      for (const valueKey of seenKeys.keys()) {
        let alias = aliasesByValue.get(valueKey);
        if (!alias) {
          do {
            alias = `group_${Math.floor(random() * 0x1000000).toString(36).padStart(5, '0')}`;
          } while (usedAliases.has(alias));
          usedAliases.add(alias);
          aliasesByValue.set(valueKey, alias);
        }
        aliasMap.set(valueKey, alias);
      }
      columnConfigs[c] = {
        column,
        kind: 'alias',
        aliasMap,
        fallback: `level_${c + 1}`
      };
    }
  }

  // Second pass: O(1) per-cell replacement with zero regex or linear searches.
  const syntheticRows = new Array(rowCount);
  for (let r = 0; r < rowCount; r += 1) {
    const sourceRow = sourceRows[r];
    const syntheticRow = { ...sourceRow };

    for (let c = 0; c < colCount; c += 1) {
      const cfg = columnConfigs[c];
      const column = cfg.column;
      const value = sourceRow?.[column];
      if (isEmpty(value)) continue;

      if (typeof value === 'boolean') {
        syntheticRow[column] = random() >= 0.5;
        continue;
      }

      if (cfg.kind === 'numeric') {
        const numeric = typeof value === 'number' ? value : Number(value);
        const safeNumber = Number.isInteger(numeric)
          ? Math.floor(random() * 1000)
          : Number((random() * 100).toFixed(4));
        syntheticRow[column] = typeof value === 'string' ? String(safeNumber) : safeNumber;
      } else if (cfg.kind === 'date' || value instanceof Date) {
        const valueKey = `${typeof value}:${String(value)}`;
        let date = cfg.dateMap?.get(valueKey);
        if (!date) {
          date = new Date(Date.UTC(2020, 0, 1));
          if (cfg.dateMap) cfg.dateMap.set(valueKey, date);
        }
        syntheticRow[column] = value instanceof Date ? date : date.toISOString().slice(0, 10);
      } else {
        const valueKey = `${typeof value}:${String(value)}`;
        const alias = cfg.aliasMap.get(valueKey) || cfg.fallback;
        syntheticRow[column] = alias;
        if (!aliasValues.has(alias)) aliasValues.set(alias, value);
      }
    }

    syntheticRows[r] = syntheticRow;
  }

  return {
    rows: syntheticRows,
    aliases: Array.from(aliasValues, ([alias, value]) => ({ alias, value }))
  };
}

export default function ConfidentialityMode({ enabled, onChange, disabled = false }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={enabled}
      aria-label="Confidentiality mode"
      title={disabled
        ? 'Open a file or active dataset in Data Explorer (DEM) to use confidentiality mode.'
        : enabled
          ? 'Confidentiality mode is on. DEM values are synthetic; click to restore the original data.'
          : 'Replace DEM values with synthetic values while confidentiality mode is on.'}
      disabled={disabled}
      onClick={() => onChange?.(!enabled)}
      className="inline-flex h-[24px] shrink-0 items-center gap-1.5 rounded-[4px] px-2 text-[11.5px] font-normal text-[#c4c4c4] hover:text-[#ececec] transition-colors cursor-pointer whitespace-nowrap hover:bg-[#222222] disabled:cursor-not-allowed disabled:opacity-45 disabled:hover:bg-transparent disabled:hover:text-[#c4c4c4]"
    >
      <span
        className={`h-1.5 w-1.5 rounded-full ${enabled ? 'bg-[#4ec9b0] animate-pulse' : 'bg-[#f14c4c]'}`}
      />
      <span>Confidentiality {enabled ? 'On' : 'Off'}</span>
    </button>
  );
}
