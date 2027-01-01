import React from 'react';

const isEmpty = (value) => value === null || value === undefined || (typeof value === 'string' && value.trim() === '');
const NUMERIC_TEXT_RE = /^[-+]?\d+(?:\.\d+)?$/;
const DATE_TEXT_RE = /^\d{4}[-/]\d{1,2}[-/]\d{1,2}/;

// Known ordinal rank keywords (lower index = lower rank) for preserving text ordinal order.
const ORDINAL_RANK_MAP = new Map([
  ['none', 0], ['zero', 0], ['absent', 0], ['never', 0],
  ['very low', 1], ['lowest', 1], ['minimal', 1], ['very poor', 1], ['strongly disagree', 1], ['rarely', 1], ['grade 0', 1], ['stage 0', 1],
  ['low', 2], ['poor', 2], ['mild', 2], ['minor', 2], ['disagree', 2], ['sometimes', 2], ['small', 2], ['bad', 2], ['grade 1', 2], ['grade i', 2], ['stage 1', 2], ['stage i', 2],
  ['below average', 3], ['somewhat disagree', 3], ['light', 3],
  ['medium', 4], ['moderate', 4], ['neutral', 4], ['average', 4], ['fair', 4], ['intermediate', 4], ['often', 4], ['mid', 4], ['grade 2', 4], ['grade ii', 4], ['stage 2', 4], ['stage ii', 4],
  ['above average', 5], ['somewhat agree', 5], ['good', 5], ['major', 5],
  ['high', 6], ['severe', 6], ['strong', 6], ['agree', 6], ['usually', 6], ['large', 6], ['very good', 6], ['grade 3', 6], ['grade iii', 6], ['stage 3', 6], ['stage iii', 6],
  ['very high', 7], ['highest', 7], ['extreme', 7], ['critical', 7], ['excellent', 7], ['strongly agree', 7], ['always', 7], ['grade 4', 7], ['grade iv', 7], ['stage 4', 7], ['stage iv', 7],
]);

function makeGenerator(seed) {
  let state = seed >>> 0 || 1;
  return () => {
    state = (1664525 * state + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

function makeNormalSampler(random) {
  let spare = null;
  return (mean, std) => {
    if (!Number.isFinite(std) || std <= 0) return mean;
    if (spare !== null) {
      const value = spare;
      spare = null;
      return mean + std * value;
    }
    let u = 0;
    let v = 0;
    while (u === 0) u = random();
    while (v === 0) v = random();
    const mag = Math.sqrt(-2.0 * Math.log(u));
    spare = mag * Math.sin(2.0 * Math.PI * v);
    return mean + std * mag * Math.cos(2.0 * Math.PI * v);
  };
}

function getDecimalPlaces(value) {
  const str = typeof value === 'string' ? value.trim() : String(value);
  const dot = str.indexOf('.');
  if (dot === -1) return 0;
  return Math.min(6, str.length - dot - 1);
}

function sortOrdinalKeys(entries) {
  // entries: array of { key, raw }
  const allNumeric = entries.every((e) => {
    if (typeof e.raw === 'number') return Number.isFinite(e.raw);
    if (typeof e.raw === 'string') return NUMERIC_TEXT_RE.test(e.raw.trim());
    return false;
  });
  if (allNumeric) {
    return entries.slice().sort((a, b) => Number(a.raw) - Number(b.raw));
  }
  const allRanked = entries.every((e) => ORDINAL_RANK_MAP.has(String(e.raw).trim().toLowerCase()));
  if (allRanked) {
    return entries.slice().sort(
      (a, b) =>
        ORDINAL_RANK_MAP.get(String(a.raw).trim().toLowerCase()) -
        ORDINAL_RANK_MAP.get(String(b.raw).trim().toLowerCase())
    );
  }
  return entries.slice().sort((a, b) =>
    String(a.raw).localeCompare(String(b.raw), undefined, { numeric: true, sensitivity: 'base' })
  );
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
  const sampleNormal = makeNormalSampler(random);
  const categoricalColumnSet = new Set(Array.isArray(categoricalColumns) ? categoricalColumns.map(String) : []);
  const aliasesByValue = new Map();
  const usedAliases = new Set();
  const aliasValues = new Map();

  const makeUniqueAlias = (prefix, width = 5) => {
    let alias;
    do {
      alias = `${prefix}_${Math.floor(random() * 0x1000000).toString(36).padStart(width, '0')}`;
    } while (usedAliases.has(alias));
    usedAliases.add(alias);
    return alias;
  };

  // Precompute per-column metadata & statistics ONCE in a single pass.
  const columnConfigs = new Array(colCount);
  for (let c = 0; c < colCount; c += 1) {
    const column = sourceColumns[c];
    const declaredType = String(columnTypes?.[column] || '').toLowerCase();
    const isDeclaredContinuous = declaredType === 'continuous';
    const isDeclaredDiscrete = declaredType === 'discrete';
    const isDeclaredOrdinal = declaredType === 'ordinal';
    const isDeclaredBinary = declaredType === 'binary';
    const isDeclaredIdentifier = declaredType === 'identifier';
    const isDeclaredNominal = declaredType === 'nominal';
    const explicitlyCategorical = isDeclaredNominal || isDeclaredOrdinal || isDeclaredBinary || isDeclaredIdentifier;
    const explicitlyNumeric = isDeclaredContinuous || isDeclaredDiscrete;
    const detectedAsCategorical = !explicitlyNumeric && categoricalColumnSet.has(column);

    let allNumeric = true;
    let allBoolean = true;
    let allDateLike = true;
    let allInteger = true;
    let hasNonEmpty = false;
    let numCount = 0;
    let numMin = Infinity;
    let numMax = -Infinity;
    let numSum = 0;
    let numSumSq = 0;
    let maxDecimals = 0;
    let seenLevels = new Map(); // valueKey -> { raw, count }
    let tooManyLevels = false;
    const LEVEL_TRACK_LIMIT = isDeclaredIdentifier ? Infinity : 2000;

    for (let r = 0; r < rowCount; r += 1) {
      const value = sourceRows[r]?.[column];
      if (isEmpty(value)) continue;
      hasNonEmpty = true;

      if (allBoolean && typeof value !== 'boolean') {
        allBoolean = false;
      }

      if (allNumeric) {
        let parsed = NaN;
        if (typeof value === 'number') {
          parsed = value;
        } else if (typeof value === 'string') {
          const text = value.trim();
          if (NUMERIC_TEXT_RE.test(text)) parsed = Number(text);
        }
        if (Number.isFinite(parsed)) {
          numCount += 1;
          if (parsed < numMin) numMin = parsed;
          if (parsed > numMax) numMax = parsed;
          numSum += parsed;
          numSumSq += parsed * parsed;
          if (!Number.isInteger(parsed)) allInteger = false;
          const dec = getDecimalPlaces(value);
          if (dec > maxDecimals) maxDecimals = dec;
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

      if (!tooManyLevels && (explicitlyCategorical || detectedAsCategorical || !allNumeric || allDateLike)) {
        const valueKey = `${typeof value}:${String(value)}`;
        const entry = seenLevels.get(valueKey);
        if (entry) {
          entry.count += 1;
        } else if (seenLevels.size < LEVEL_TRACK_LIMIT) {
          seenLevels.set(valueKey, { raw: value, count: 1 });
        } else {
          tooManyLevels = true;
        }
      }
    }

    if (!hasNonEmpty) {
      columnConfigs[c] = { column, kind: 'empty' };
      continue;
    }

    // 1. Boolean
    if (allBoolean) {
      columnConfigs[c] = { column, kind: 'boolean' };
      continue;
    }

    // 2. Date (preserve chronological order + relative spacing with a shifted origin)
    if (allDateLike && !explicitlyNumeric) {
      const sortedDates = Array.from(seenLevels.entries())
        .map(([key, info]) => ({
          key,
          ms: info.raw instanceof Date ? info.raw.getTime() : Date.parse(String(info.raw).trim())
        }))
        .sort((a, b) => a.ms - b.ms);
      const baseMs = sortedDates.length > 0 ? sortedDates[0].ms : Date.UTC(2020, 0, 1);
      // Shift by a fixed random offset between 1 and 5 years so real dates are masked while intervals stay identical.
      const shiftDays = 365 + Math.floor(random() * 1460);
      const newOriginMs = Date.UTC(2020, 0, 1) + shiftDays * 86400000;
      const dateMap = new Map();
      for (let i = 0; i < sortedDates.length; i += 1) {
        const delta = sortedDates[i].ms - baseMs;
        dateMap.set(sortedDates[i].key, new Date(newOriginMs + delta));
      }
      columnConfigs[c] = { column, kind: 'date', dateMap, fallbackDate: new Date(newOriginMs) };
      continue;
    }

    // 3. Identifier (preserve unique ID nature, sequential zero-padded IDs)
    if (isDeclaredIdentifier) {
      const pad = Math.max(3, String(seenLevels.size).length);
      const aliasMap = new Map();
      let idx = 1;
      for (const valueKey of seenLevels.keys()) {
        let alias = `ID_${String(idx).padStart(pad, '0')}`;
        while (usedAliases.has(alias)) {
          idx += 1;
          alias = `ID_${String(idx).padStart(pad, '0')}`;
        }
        usedAliases.add(alias);
        aliasMap.set(valueKey, alias);
        idx += 1;
      }
      columnConfigs[c] = { column, kind: 'alias', aliasMap, fallback: `ID_${c + 1}` };
      continue;
    }

    // 4. Binary (preserve exact binary nature: 0/1 numeric stays numeric 0/1; text stays 2 levels)
    if (isDeclaredBinary || (!explicitlyNumeric && !isDeclaredOrdinal && seenLevels.size === 2 && !allNumeric)) {
      if (allNumeric && numCount > 0 && seenLevels.size === 2) {
        const values = Array.from(seenLevels.values()).map((e) => Number(e.raw)).sort((a, b) => a - b);
        const total = Array.from(seenLevels.values()).reduce((s, e) => s + e.count, 0);
        const firstCount = Array.from(seenLevels.values()).find((e) => Number(e.raw) === values[0])?.count || 0;
        const pFirst = total > 0 ? firstCount / total : 0.5;
        columnConfigs[c] = { column, kind: 'binary_numeric', values, pFirst };
        continue;
      }
      if (seenLevels.size === 2) {
        const aliasMap = new Map();
        const entries = Array.from(seenLevels.keys());
        for (let i = 0; i < entries.length; i += 1) {
          const valueKey = entries[i];
          let alias = aliasesByValue.get(valueKey);
          if (!alias) {
            alias = makeUniqueAlias(i === 0 ? 'binA' : 'binB', 4);
            aliasesByValue.set(valueKey, alias);
          }
          aliasMap.set(valueKey, alias);
        }
        columnConfigs[c] = { column, kind: 'alias', aliasMap, fallback: 'binA' };
        continue;
      }
    }

    // 5. Ordinal (preserve ordering! numeric ordinal stays numeric with same ordered levels; text ordinal becomes level_01, level_02...)
    if (isDeclaredOrdinal) {
      const entries = Array.from(seenLevels.entries()).map(([key, info]) => ({
        key,
        raw: info.raw,
        count: info.count
      }));
      const sorted = sortOrdinalKeys(entries);
      if (allNumeric && numCount > 0) {
        // Build cumulative distribution over the exact sorted numeric levels to keep the same ordinal scale & shape.
        const values = sorted.map((e) => Number(e.raw));
        const total = sorted.reduce((s, e) => s + e.count, 0);
        const cdf = [];
        let acc = 0;
        for (let i = 0; i < sorted.length; i += 1) {
          acc += sorted[i].count;
          cdf.push(total > 0 ? acc / total : (i + 1) / sorted.length);
        }
        columnConfigs[c] = { column, kind: 'ordinal_numeric', values, cdf };
        continue;
      }
      // Text ordinal: assign strictly ordered labels (level_01, level_02, ...) matching their real rank order.
      const pad = Math.max(2, String(sorted.length).length);
      const aliasMap = new Map();
      for (let i = 0; i < sorted.length; i += 1) {
        const alias = `level_${String(i + 1).padStart(pad, '0')}`;
        // Ensure uniqueness across different ordinal columns only if needed; keep ordered prefix.
        aliasMap.set(sorted[i].key, alias);
      }
      columnConfigs[c] = { column, kind: 'alias', aliasMap, fallback: `level_${'1'.padStart(pad, '0')}` };
      continue;
    }

    // 6. Continuous / Discrete Numeric (preserve min/max, mean/std, integer vs decimal precision!)
    const isNumeric = !explicitlyCategorical && (explicitlyNumeric || (!detectedAsCategorical && allNumeric && numCount > 0));
    if (isNumeric && numCount > 0) {
      const mean = numSum / numCount;
      const variance = Math.max(0, numSumSq / numCount - mean * mean);
      const std = Math.sqrt(variance);
      const isDiscrete = isDeclaredDiscrete || (!isDeclaredContinuous && allInteger);
      columnConfigs[c] = {
        column,
        kind: isDiscrete ? 'discrete' : 'continuous',
        min: numMin,
        max: numMax,
        mean,
        std,
        decimals: isDiscrete ? 0 : Math.max(1, maxDecimals)
      };
      continue;
    }

    // 7. Nominal (default fallback: stable 1-to-1 group aliases preserving exact cardinality & grouping)
    const aliasMap = new Map();
    for (const valueKey of seenLevels.keys()) {
      let alias = aliasesByValue.get(valueKey);
      if (!alias) {
        alias = makeUniqueAlias('group', 5);
        aliasesByValue.set(valueKey, alias);
      }
      aliasMap.set(valueKey, alias);
    }
    columnConfigs[c] = {
      column,
      kind: 'alias',
      aliasMap,
      fallback: `group_${c + 1}`
    };
  }

  // Second pass: O(1) per-cell synthetic generation matching each column's exact data nature.
  const syntheticRows = new Array(rowCount);
  for (let r = 0; r < rowCount; r += 1) {
    const sourceRow = sourceRows[r];
    const syntheticRow = { ...sourceRow };

    for (let c = 0; c < colCount; c += 1) {
      const cfg = columnConfigs[c];
      if (cfg.kind === 'empty') continue;
      const column = cfg.column;
      const value = sourceRow?.[column];
      if (isEmpty(value)) continue;

      if (cfg.kind === 'boolean') {
        syntheticRow[column] = random() >= 0.5;
        continue;
      }

      if (cfg.kind === 'binary_numeric') {
        const picked = random() < cfg.pFirst ? cfg.values[0] : cfg.values[1];
        syntheticRow[column] = typeof value === 'string' ? String(picked) : picked;
        continue;
      }

      if (cfg.kind === 'ordinal_numeric') {
        const u = random();
        let chosen = cfg.values[cfg.values.length - 1];
        for (let i = 0; i < cfg.cdf.length; i += 1) {
          if (u <= cfg.cdf[i]) {
            chosen = cfg.values[i];
            break;
          }
        }
        syntheticRow[column] = typeof value === 'string' ? String(chosen) : chosen;
        continue;
      }

      if (cfg.kind === 'discrete') {
        const raw = sampleNormal(cfg.mean, cfg.std);
        const clamped = Math.min(cfg.max, Math.max(cfg.min, Math.round(raw)));
        syntheticRow[column] = typeof value === 'string' ? String(clamped) : clamped;
        continue;
      }

      if (cfg.kind === 'continuous') {
        const raw = sampleNormal(cfg.mean, cfg.std);
        const clamped = Math.min(cfg.max, Math.max(cfg.min, raw));
        const rounded = Number(clamped.toFixed(cfg.decimals));
        syntheticRow[column] = typeof value === 'string' ? rounded.toFixed(cfg.decimals) : rounded;
        continue;
      }

      if (cfg.kind === 'date' || value instanceof Date) {
        const valueKey = `${typeof value}:${String(value)}`;
        let date = cfg.dateMap?.get(valueKey) || cfg.fallbackDate;
        syntheticRow[column] = value instanceof Date ? date : date.toISOString().slice(0, 10);
        continue;
      }

      // Nominal / Identifier / Text-Ordinal / Text-Binary
      const valueKey = `${typeof value}:${String(value)}`;
      const alias = cfg.aliasMap.get(valueKey) || cfg.fallback;
      syntheticRow[column] = alias;
      if (!aliasValues.has(alias)) aliasValues.set(alias, value);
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
