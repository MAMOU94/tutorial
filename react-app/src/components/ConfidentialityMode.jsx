import React from 'react';

const isEmpty = (value) => value === null || value === undefined || String(value).trim() === '';

function makeGenerator(seed) {
  let state = seed >>> 0 || 1;
  return () => {
    state = (1664525 * state + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

export function createConfidentialityDataset(rows, columns, columnTypes = {}, categoricalColumns = []) {
  const sourceRows = Array.isArray(rows) ? rows : [];
  const sourceColumns = Array.from(new Set([
    ...(Array.isArray(columns) ? columns.map(String) : []),
    ...sourceRows.flatMap((row) => Object.keys(row || {}))
  ]));
  const random = makeGenerator(Date.now() ^ sourceRows.length ^ sourceColumns.length);
  const levelsByColumn = new Map();

  sourceColumns.forEach((column) => {
    const levels = [];
    const seen = new Set();
    sourceRows.forEach((row) => {
      const value = row?.[column];
      if (isEmpty(value)) return;
      const key = `${typeof value}:${String(value)}`;
      if (!seen.has(key)) {
        seen.add(key);
        levels.push(value);
      }
    });
    levelsByColumn.set(column, levels);
  });
  const aliasesByColumn = new Map();
  const categoricalColumnSet = new Set(Array.isArray(categoricalColumns) ? categoricalColumns.map(String) : []);
  const aliasesByValue = new Map();
  const usedAliases = new Set();
  levelsByColumn.forEach((levels, column) => {
    const aliases = new Map();
    levels.forEach((value) => {
      const valueKey = `${typeof value}:${String(value)}`;
      let alias = aliasesByValue.get(valueKey);
      if (!alias) {
        do {
          alias = `group_${Math.floor(random() * 0x1000000).toString(36).padStart(5, '0')}`;
        } while (usedAliases.has(alias));
        usedAliases.add(alias);
        aliasesByValue.set(valueKey, alias);
      }
      aliases.set(valueKey, alias);
    });
    aliasesByColumn.set(column, aliases);
  });

  const aliasValues = new Map();
  const syntheticRows = sourceRows.map((row) => {
    const syntheticRow = { ...row };
    sourceColumns.forEach((column, columnIndex) => {
      const value = row?.[column];
      if (isEmpty(value)) return;
      const levels = levelsByColumn.get(column) || [];
      const numericValues = levels.filter((level) => typeof level === 'number' || /^[-+]?\d+(?:\.\d+)?$/.test(String(level).trim()));
      const declaredType = String(columnTypes?.[column] || '').toLowerCase();
      const explicitlyCategorical = ['nominal', 'ordinal', 'binary', 'identifier'].includes(declaredType);
      const explicitlyNumeric = ['continuous', 'discrete'].includes(declaredType);
      const detectedAsCategorical = !explicitlyNumeric && categoricalColumnSet.has(column);
      const isNumeric = !explicitlyCategorical
        && (explicitlyNumeric || (!detectedAsCategorical && numericValues.length > 0 && numericValues.length === levels.length));
      const isDateLike = levels.length > 0 && levels.every((level) => {
        const text = String(level).trim();
        return /^\d{4}[-/]\d{1,2}[-/]\d{1,2}/.test(text) && Number.isFinite(Date.parse(text));
      });
      if (isNumeric) {
        const numeric = Number(value);
        const safeNumber = Number.isInteger(numeric)
          ? Math.floor(random() * 1000)
          : Number((random() * 100).toFixed(4));
        syntheticRow[column] = typeof value === 'string' ? String(safeNumber) : safeNumber;
      } else if (typeof value === 'boolean') {
        // Keep the boolean schema while replacing every source value independently.
        syntheticRow[column] = random() >= 0.5;
      } else if (isDateLike || value instanceof Date) {
        const levelIndex = levels.findIndex((level) => `${typeof level}:${String(level)}` === `${typeof value}:${String(value)}`);
        const date = new Date(Date.UTC(2020, 0, 1) + Math.max(levelIndex, 0) * 86400000);
        syntheticRow[column] = value instanceof Date ? date : date.toISOString().slice(0, 10);
      } else {
        // A stable one-to-one alias keeps group membership, repeated values, and row order intact.
        const valueKey = `${typeof value}:${String(value)}`;
        const alias = aliasesByColumn.get(column)?.get(valueKey) || `level_${columnIndex + 1}`;
        syntheticRow[column] = alias;
        if (!aliasValues.has(alias)) aliasValues.set(alias, value);
      }
    });
    return syntheticRow;
  });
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
