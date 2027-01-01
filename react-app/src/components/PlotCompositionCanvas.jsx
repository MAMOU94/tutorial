import React, { useEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import InlineSvgPlot, {
  clearSvgElementOutline,
  encodeSvgToDataUrl,
  isEditableSvgSource,
  readSvgElementInfo,
  serializeCleanSvg,
  setSvgScale,
  setSvgTranslate
} from './InlineSvgPlot.jsx';
import { normalizeSvgDataUrl, splitCompoundPathElement } from '../utils/svgNormalizer.js';
import {
  AlignCenter,
  AlignCenterHorizontal,
  AlignCenterVertical,
  AlignLeft,
  AlignRight,
  ArrowDown,
  ArrowUp,
  Bold,
  ChevronDown,
  Copy,
  Download,
  Eye,
  GripVertical,
  Italic,
  Lock,
  Minus,
  Move,
  Play,
  Plus,
  RefreshCw,
  Trash2,
  Scissors,
  Type,
  Underline,
  Unlock,
  Upload,
  X
} from 'lucide-react';

const DEFAULT_CANVAS_WIDTH = 1000;
const DEFAULT_CANVAS_HEIGHT = 700;
const TEXT_FONT_OPTIONS = [
  { label: 'Arial', value: 'Arial, sans-serif' },
  { label: 'Georgia', value: 'Georgia, serif' },
  { label: 'Times New Roman', value: '"Times New Roman", serif' },
  { label: 'Courier New', value: '"Courier New", monospace' },
  { label: 'Verdana', value: 'Verdana, sans-serif' }
];
const TEXT_COLOR_SWATCHES = ['#111827', '#ffffff', '#ef4444', '#2563eb', '#059669', '#d97706', '#7c3aed'];
const TEXT_BG_SWATCHES = ['transparent', '#ffffff', '#fef3c7', '#dbeafe', '#dcfce7', '#fce7f3', '#18181b'];
const LEGEND_COLOR_SWATCHES = ['#2563eb', '#ef4444', '#059669', '#d97706', '#7c3aed', '#111827', '#71717a'];
const LEGEND_PALETTE_SWATCHES = [
  '#111827', '#52525b', '#71717a', '#a1a1aa', '#ffffff',
  '#ef4444', '#f97316', '#d97706', '#eab308',
  '#22c55e', '#059669', '#06b6d4', '#2563eb', '#4f46e5', '#7c3aed', '#ec4899'
];
const LEGEND_SYMBOLS = [
  { id: 'dot', label: 'Circle', glyph: '●' },
  { id: 'hollow-dot', label: 'Hollow circle', glyph: '○' },
  { id: 'square', label: 'Square', glyph: '■' },
  { id: 'hollow-square', label: 'Hollow square', glyph: '□' },
  { id: 'triangle', label: 'Up triangle', glyph: '▲' },
  { id: 'tri-down', label: 'Down triangle', glyph: '▼' },
  { id: 'diamond', label: 'Diamond', glyph: '◆' },
  { id: 'plus', label: 'Cross', glyph: '+' },
  { id: 'star', label: 'Star', glyph: '★' },
  { id: 'line', label: 'Solid line', glyph: '—' },
  { id: 'dashed', label: 'Dashed line', glyph: '╌' },
  { id: 'dotted', label: 'Dotted line', glyph: '⋯' },
  { id: 'arrow', label: 'Arrow', glyph: '→' },
  { id: 'double-arrow', label: 'Double arrow', glyph: '↔' },
  { id: 'bracket', label: 'Bracket', glyph: '⊓' },
  { id: 'bar', label: 'Color bar', glyph: '▬' },
  { id: 'mean', label: 'Mean', glyph: '◇' },
  { id: 'median', label: 'Median', glyph: '―' },
  { id: 'ci', label: 'Confidence interval', glyph: 'I' },
  { id: 'outlier', label: 'Outlier', glyph: '⊙' },
  { id: 'regression', label: 'Regression line', glyph: '╱' }
];

const DATA_SCIENCE_ELEMENTS = [
  // Panel & Significance annotations
  { label: 'Panel A', kind: 'panel', value: 'A' },
  { label: 'Panel B', kind: 'panel', value: 'B' },
  { label: 'Panel C', kind: 'panel', value: 'C' },
  { label: 'Panel D', kind: 'panel', value: 'D' },
  { label: 'Panel E', kind: 'panel', value: 'E' },
  { label: 'Panel F', kind: 'panel', value: 'F' },
  { label: 'Significant *', kind: 'sig', value: '*' },
  { label: 'Significant **', kind: 'sig', value: '**' },
  { label: 'Significant ***', kind: 'sig', value: '***' },
  { label: 'Not sig (ns)', kind: 'sig', value: 'ns' },
  { label: 'p < 0.05', kind: 'sig', value: 'p < 0.05' },
  { label: 'p < 0.01', kind: 'sig', value: 'p < 0.01' },
  { label: 'p < 0.001', kind: 'sig', value: 'p < 0.001' },
  { label: 'FDR < 0.05', kind: 'sig', value: 'FDR < 0.05' },
  { label: 'log₂FC ≥ 1', kind: 'sig', value: 'log₂FC ≥ 1' },
  { label: 'Sample size (n)', kind: 'sig', value: 'n = 0' },
  // Graph legends
  { label: 'Boxplot', kind: 'legend', symbol: 'boxplot', color: '#2563eb', value: 'Boxplot' },
  { label: 'Violin plot', kind: 'legend', symbol: 'violin', color: '#7c3aed', value: 'Violin plot' },
  { label: 'Scatter points', kind: 'legend', symbol: 'dot', color: '#2563eb', value: 'Scatter points' },
  { label: 'Bar chart', kind: 'legend', symbol: 'bar', color: '#059669', value: 'Bar chart' },
  { label: 'Line plot', kind: 'legend', symbol: 'line', color: '#2563eb', value: 'Line plot' },
  { label: 'Error bar', kind: 'legend', symbol: 'ci', color: '#111827', value: 'Error bar' },
  { label: 'Histogram', kind: 'legend', symbol: 'histogram', color: '#0ea5e9', value: 'Histogram' },
  { label: 'Area chart', kind: 'legend', symbol: 'area', color: '#059669', value: 'Area chart' },
  { label: 'Density curve', kind: 'legend', symbol: 'density', color: '#7c3aed', value: 'Density curve' },
  { label: 'Heatmap', kind: 'legend', symbol: 'heatmap', color: '#ef4444', value: 'Heatmap' },
  { label: 'ROC curve', kind: 'legend', symbol: 'roc', color: '#2563eb', value: 'ROC curve' },
  { label: 'Random (AUC=0.5)', kind: 'legend', symbol: 'dashed', color: '#71717a', value: 'Random (AUC = 0.5)' },
  { label: 'Survival curve', kind: 'legend', symbol: 'survival', color: '#059669', value: 'Survival curve' },
  { label: 'Censored event', kind: 'legend', symbol: 'censor', color: '#111827', value: 'Censored' },
  { label: 'Peak / Signal', kind: 'legend', symbol: 'peak', color: '#0ea5e9', value: 'Signal peak' },
  { label: 'Cluster', kind: 'legend', symbol: 'cluster', color: '#7c3aed', value: 'Cluster' },
  // Statistics legends
  { label: 'Mean', kind: 'legend', symbol: 'mean', color: '#ef4444', value: 'Mean' },
  { label: 'Median', kind: 'legend', symbol: 'median', color: '#111827', value: 'Median' },
  { label: 'Mean ± SD', kind: 'legend', symbol: 'ci', color: '#2563eb', value: 'Mean ± SD' },
  { label: 'Mean ± SEM', kind: 'legend', symbol: 'ci', color: '#059669', value: 'Mean ± SEM' },
  { label: '95% CI', kind: 'legend', symbol: 'ci', color: '#7c3aed', value: '95% CI' },
  { label: 'Confidence band', kind: 'legend', symbol: 'bar', color: '#93c5fd', value: 'Confidence band' },
  { label: 'IQR (Q1–Q3)', kind: 'legend', symbol: 'boxplot', color: '#71717a', value: 'IQR (Q1–Q3)' },
  { label: 'Whiskers (1.5×IQR)', kind: 'legend', symbol: 'whisker', color: '#52525b', value: '1.5×IQR whiskers' },
  { label: 'Outlier', kind: 'legend', symbol: 'outlier', color: '#ef4444', value: 'Outlier' },
  { label: 'Regression line', kind: 'legend', symbol: 'regression', color: '#d97706', value: 'Regression line' },
  { label: 'Correlation (r)', kind: 'legend', symbol: 'line', color: '#0ea5e9', value: 'r = 0.00' },
  // Biological / Omics / Experimental Groups
  { label: 'Up-regulated ▲', kind: 'legend', symbol: 'triangle', color: '#ef4444', value: 'Up-regulated' },
  { label: 'Down-regulated ▼', kind: 'legend', symbol: 'tri-down', color: '#2563eb', value: 'Down-regulated' },
  { label: 'Unchanged ●', kind: 'legend', symbol: 'dot', color: '#71717a', value: 'Not significant' },
  { label: 'Enriched pathway', kind: 'legend', symbol: 'dot', color: '#f97316', value: 'Enriched pathway' },
  { label: 'Gene / Feature', kind: 'legend', symbol: 'diamond', color: '#06b6d4', value: 'Gene / Feature' },
  { label: 'Fold change cutoff', kind: 'legend', symbol: 'dashed', color: '#ef4444', value: 'FC cutoff' },
  { label: 'Threshold ╌', kind: 'legend', symbol: 'dashed', color: '#71717a', value: 'Cutoff' },
  { label: 'Control ■', kind: 'legend', symbol: 'square', color: '#111827', value: 'Control' },
  { label: 'Treated ◆', kind: 'legend', symbol: 'diamond', color: '#059669', value: 'Treated' },
  { label: 'Vehicle / Placebo', kind: 'legend', symbol: 'hollow-square', color: '#71717a', value: 'Vehicle' },
  { label: 'Baseline (t=0)', kind: 'legend', symbol: 'hollow-dot', color: '#52525b', value: 'Baseline (t=0)' },
  { label: 'Low dose', kind: 'legend', symbol: 'dot', color: '#38bdf8', value: 'Low dose' },
  { label: 'High dose', kind: 'legend', symbol: 'dot', color: '#1d4ed8', value: 'High dose' },
  { label: 'Positive control', kind: 'legend', symbol: 'square', color: '#059669', value: 'Positive control' },
  { label: 'Negative control', kind: 'legend', symbol: 'square', color: '#a1a1aa', value: 'Negative control' },
  { label: 'Replicate', kind: 'legend', symbol: 'hollow-dot', color: '#2563eb', value: 'Replicate' },
  { label: 'Reference group', kind: 'legend', symbol: 'square', color: '#475569', value: 'Reference' },
  // Arrows, brackets & scales
  { label: 'Arrow →', kind: 'legend', symbol: 'arrow', color: '#111827', value: 'Shift' },
  { label: 'Double arrow ↔', kind: 'legend', symbol: 'double-arrow', color: '#111827', value: 'Range' },
  { label: 'Bracket ⊓', kind: 'legend', symbol: 'bracket', color: '#111827', value: 'p < 0.05' },
  { label: 'Color bar ▬', kind: 'legend', symbol: 'bar', color: '#2563eb', value: 'Low → High' }
];

const renderLegendSymbolSvg = (symbol, color, cx, cy, size = 14) => {
  const half = size / 2;
  if (symbol === 'hollow-dot') {
    return <circle cx={cx} cy={cy} r={half - 1} fill="none" stroke={color} strokeWidth="2.2" />;
  }
  if (symbol === 'square') {
    return <rect x={cx - half} y={cy - half} width={size} height={size} rx="2" fill={color} />;
  }
  if (symbol === 'hollow-square') {
    return <rect x={cx - half + 1} y={cy - half + 1} width={size - 2} height={size - 2} rx="2" fill="none" stroke={color} strokeWidth="2.2" />;
  }
  if (symbol === 'triangle') {
    return <polygon points={`${cx},${cy - half} ${cx + half},${cy + half} ${cx - half},${cy + half}`} fill={color} />;
  }
  if (symbol === 'tri-down') {
    return <polygon points={`${cx - half},${cy - half} ${cx + half},${cy - half} ${cx},${cy + half}`} fill={color} />;
  }
  if (symbol === 'diamond') {
    return <polygon points={`${cx},${cy - half} ${cx + half},${cy} ${cx},${cy + half} ${cx - half},${cy}`} fill={color} />;
  }
  if (symbol === 'plus') {
    return <path d={`M${cx - half} ${cy}H${cx + half}M${cx} ${cy - half}V${cy + half}`} stroke={color} strokeWidth="2.8" strokeLinecap="round" />;
  }
  if (symbol === 'star') {
    return <polygon points={`${cx},${cy - half} ${cx + half * 0.3},${cy - half * 0.25} ${cx + half},${cy - half * 0.2} ${cx + half * 0.45},${cy + half * 0.25} ${cx + half * 0.65},${cy + half} ${cx},${cy + half * 0.55} ${cx - half * 0.65},${cy + half} ${cx - half * 0.45},${cy + half * 0.25} ${cx - half},${cy - half * 0.2} ${cx - half * 0.3},${cy - half * 0.25}`} fill={color} />;
  }
  if (symbol === 'line') {
    return <line x1={cx - half - 4} y1={cy} x2={cx + half + 4} y2={cy} stroke={color} strokeWidth="3" strokeLinecap="round" />;
  }
  if (symbol === 'dashed') {
    return <line x1={cx - half - 4} y1={cy} x2={cx + half + 4} y2={cy} stroke={color} strokeWidth="3" strokeDasharray="5 3" strokeLinecap="round" />;
  }
  if (symbol === 'dotted') {
    return <line x1={cx - half - 4} y1={cy} x2={cx + half + 4} y2={cy} stroke={color} strokeWidth="3" strokeDasharray="1.5 4" strokeLinecap="round" />;
  }
  if (symbol === 'arrow') {
    return (
      <g stroke={color} strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" fill="none">
        <line x1={cx - half - 3} y1={cy} x2={cx + half + 2} y2={cy} />
        <polyline points={`${cx + half - 2},${cy - 4} ${cx + half + 3},${cy} ${cx + half - 2},${cy + 4}`} />
      </g>
    );
  }
  if (symbol === 'double-arrow') {
    return (
      <g stroke={color} strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" fill="none">
        <line x1={cx - half - 2} y1={cy} x2={cx + half + 2} y2={cy} />
        <polyline points={`${cx - half + 2},${cy - 4} ${cx - half - 3},${cy} ${cx - half + 2},${cy + 4}`} />
        <polyline points={`${cx + half - 2},${cy - 4} ${cx + half + 3},${cy} ${cx + half - 2},${cy + 4}`} />
      </g>
    );
  }
  if (symbol === 'bracket') {
    return <path d={`M${cx - half - 3} ${cy + 4}V${cy - 4}H${cx + half + 3}V${cy + 4}`} stroke={color} strokeWidth="2.2" fill="none" strokeLinecap="round" strokeLinejoin="round" />;
  }
  if (symbol === 'bar') {
    return <rect x={cx - half - 4} y={cy - 4.5} width={size + 8} height="9" rx="2" fill={color} />;
  }
  if (symbol === 'mean') {
    return (
      <g>
        <polygon points={`${cx},${cy - half} ${cx + half},${cy} ${cx},${cy + half} ${cx - half},${cy}`} fill={color} />
        <circle cx={cx} cy={cy} r={1.7} fill="#ffffff" />
      </g>
    );
  }
  if (symbol === 'median') {
    return (
      <g>
        <line x1={cx - half - 3} y1={cy} x2={cx + half + 3} y2={cy} stroke={color} strokeWidth="3.2" strokeLinecap="round" />
      </g>
    );
  }
  if (symbol === 'ci') {
    return (
      <g stroke={color} strokeWidth="2.1" strokeLinecap="round">
        <line x1={cx} y1={cy - half - 1} x2={cx} y2={cy + half + 1} />
        <line x1={cx - 4.5} y1={cy - half - 1} x2={cx + 4.5} y2={cy - half - 1} />
        <line x1={cx - 4.5} y1={cy + half + 1} x2={cx + 4.5} y2={cy + half + 1} />
        <circle cx={cx} cy={cy} r="2.2" fill={color} stroke="none" />
      </g>
    );
  }
  if (symbol === 'outlier') {
    return (
      <g>
        <circle cx={cx} cy={cy} r={half} fill="none" stroke={color} strokeWidth="1.9" />
        <circle cx={cx} cy={cy} r={2.2} fill={color} />
      </g>
    );
  }
  if (symbol === 'regression') {
    return (
      <g stroke={color} strokeWidth="2.6" strokeLinecap="round">
        <line x1={cx - half - 3} y1={cy + half - 1} x2={cx + half + 3} y2={cy - half + 1} />
      </g>
    );
  }
  if (symbol === 'boxplot') {
    return (
      <g stroke={color} strokeWidth="1.6" fill="none">
        <line x1={cx} y1={cy - half - 1} x2={cx} y2={cy - 3} />
        <line x1={cx} y1={cy + 3} x2={cx} y2={cy + half + 1} />
        <line x1={cx - 3} y1={cy - half - 1} x2={cx + 3} y2={cy - half - 1} />
        <line x1={cx - 3} y1={cy + half + 1} x2={cx + 3} y2={cy + half + 1} />
        <rect x={cx - 4.5} y={cy - 3.5} width="9" height="7" fill={color} fillOpacity="0.28" stroke={color} />
        <line x1={cx - 4.5} y1={cy} x2={cx + 4.5} y2={cy} strokeWidth="2" />
      </g>
    );
  }
  if (symbol === 'violin') {
    return <path d={`M${cx} ${cy - half - 1} C${cx + 6} ${cy - 3} ${cx + 6} ${cy + 3} ${cx} ${cy + half + 1} C${cx - 6} ${cy + 3} ${cx - 6} ${cy - 3} ${cx} ${cy - half - 1} Z`} fill={color} fillOpacity="0.4" stroke={color} strokeWidth="1.5" />;
  }
  if (symbol === 'histogram') {
    return (
      <g fill={color}>
        <rect x={cx - 7} y={cy + 1} width="3.8" height="6" />
        <rect x={cx - 2.2} y={cy - 6} width="4.4" height="13" />
        <rect x={cx + 3.2} y={cy - 2} width="3.8" height="9" />
      </g>
    );
  }
  if (symbol === 'area') {
    return <path d={`M${cx - 8} ${cy + 6} L${cx - 4} ${cy - 2} L${cx + 1} ${cy + 1} L${cx + 8} ${cy - 6} L${cx + 8} ${cy + 6} Z`} fill={color} fillOpacity="0.42" stroke={color} strokeWidth="1.5" strokeLinejoin="round" />;
  }
  if (symbol === 'density') {
    return <path d={`M${cx - 8} ${cy + 5} C${cx - 4} ${cy + 5} ${cx - 3} ${cy - 6} ${cx} ${cy - 6} C${cx + 3} ${cy - 6} ${cx + 4} ${cy + 5} ${cx + 8} ${cy + 5}`} fill={color} fillOpacity="0.28" stroke={color} strokeWidth="1.8" strokeLinecap="round" />;
  }
  if (symbol === 'heatmap') {
    return (
      <g>
        <rect x={cx - 7} y={cy - 6} width="4.4" height="5.6" fill={color} fillOpacity="0.35" />
        <rect x={cx - 2.2} y={cy - 6} width="4.4" height="5.6" fill={color} fillOpacity="0.7" />
        <rect x={cx + 2.6} y={cy - 6} width="4.4" height="5.6" fill={color} />
        <rect x={cx - 7} y={cy + 0.2} width="4.4" height="5.6" fill={color} fillOpacity="0.8" />
        <rect x={cx - 2.2} y={cy + 0.2} width="4.4" height="5.6" fill={color} fillOpacity="0.25" />
        <rect x={cx + 2.6} y={cy + 0.2} width="4.4" height="5.6" fill={color} fillOpacity="0.6" />
      </g>
    );
  }
  if (symbol === 'roc') {
    return (
      <g fill="none" strokeLinecap="round" strokeLinejoin="round">
        <line x1={cx - 7} y1={cy + 6} x2={cx + 7} y2={cy - 6} stroke="#94a3b8" strokeWidth="1.2" strokeDasharray="2 2" />
        <path d={`M${cx - 7} ${cy + 6} Q${cx - 6} ${cy - 5} ${cx + 7} ${cy - 6}`} stroke={color} strokeWidth="2.1" />
      </g>
    );
  }
  if (symbol === 'survival') {
    return <path d={`M${cx - 8} ${cy - 5} H${cx - 3} V${cy - 1} H${cx + 2} V${cy + 3} H${cx + 8}`} fill="none" stroke={color} strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />;
  }
  if (symbol === 'censor') {
    return (
      <g stroke={color} strokeWidth="2" strokeLinecap="round">
        <line x1={cx - 7} y1={cy} x2={cx + 7} y2={cy} />
        <line x1={cx} y1={cy - 4.5} x2={cx} y2={cy + 4.5} />
      </g>
    );
  }
  if (symbol === 'peak') {
    return <path d={`M${cx - 8} ${cy + 5} L${cx - 3} ${cy + 5} L${cx} ${cy - 6} L${cx + 3} ${cy + 5} L${cx + 8} ${cy + 5}`} fill={color} fillOpacity="0.3" stroke={color} strokeWidth="1.8" strokeLinejoin="round" />;
  }
  if (symbol === 'cluster') {
    return (
      <g fill={color}>
        <circle cx={cx - 4} cy={cy - 2.5} r="2.6" />
        <circle cx={cx + 3.5} cy={cy - 1.5} r="2.4" />
        <circle cx={cx - 0.5} cy={cy + 3.5} r="2.5" />
      </g>
    );
  }
  if (symbol === 'whisker') {
    return (
      <g stroke={color} strokeWidth="1.8" strokeLinecap="round">
        <line x1={cx - 6} y1={cy} x2={cx + 6} y2={cy} />
        <line x1={cx - 6} y1={cy - 4} x2={cx - 6} y2={cy + 4} />
        <line x1={cx + 6} y1={cy - 4} x2={cx + 6} y2={cy + 4} />
      </g>
    );
  }
  return <circle cx={cx} cy={cy} r={half} fill={color} />;
};

const getLegendSymbolXml = (symbol, color, cx, cy, size = 14) => {
  const half = size / 2;
  const safeColor = escapeXml(color);
  if (symbol === 'hollow-dot') {
    return `<circle cx="${cx}" cy="${cy}" r="${half - 1}" fill="none" stroke="${safeColor}" stroke-width="2.2"/>`;
  }
  if (symbol === 'square') {
    return `<rect x="${cx - half}" y="${cy - half}" width="${size}" height="${size}" rx="2" fill="${safeColor}"/>`;
  }
  if (symbol === 'hollow-square') {
    return `<rect x="${cx - half + 1}" y="${cy - half + 1}" width="${size - 2}" height="${size - 2}" rx="2" fill="none" stroke="${safeColor}" stroke-width="2.2"/>`;
  }
  if (symbol === 'triangle') {
    return `<polygon points="${cx},${cy - half} ${cx + half},${cy + half} ${cx - half},${cy + half}" fill="${safeColor}"/>`;
  }
  if (symbol === 'tri-down') {
    return `<polygon points="${cx - half},${cy - half} ${cx + half},${cy - half} ${cx},${cy + half}" fill="${safeColor}"/>`;
  }
  if (symbol === 'diamond') {
    return `<polygon points="${cx},${cy - half} ${cx + half},${cy} ${cx},${cy + half} ${cx - half},${cy}" fill="${safeColor}"/>`;
  }
  if (symbol === 'plus') {
    return `<path d="M${cx - half} ${cy}H${cx + half}M${cx} ${cy - half}V${cy + half}" stroke="${safeColor}" stroke-width="2.8" stroke-linecap="round"/>`;
  }
  if (symbol === 'star') {
    return `<polygon points="${cx},${cy - half} ${cx + half * 0.3},${cy - half * 0.25} ${cx + half},${cy - half * 0.2} ${cx + half * 0.45},${cy + half * 0.25} ${cx + half * 0.65},${cy + half} ${cx},${cy + half * 0.55} ${cx - half * 0.65},${cy + half} ${cx - half * 0.45},${cy + half * 0.25} ${cx - half},${cy - half * 0.2} ${cx - half * 0.3},${cy - half * 0.25}" fill="${safeColor}"/>`;
  }
  if (symbol === 'line') {
    return `<line x1="${cx - half - 4}" y1="${cy}" x2="${cx + half + 4}" y2="${cy}" stroke="${safeColor}" stroke-width="3" stroke-linecap="round"/>`;
  }
  if (symbol === 'dashed') {
    return `<line x1="${cx - half - 4}" y1="${cy}" x2="${cx + half + 4}" y2="${cy}" stroke="${safeColor}" stroke-width="3" stroke-dasharray="5 3" stroke-linecap="round"/>`;
  }
  if (symbol === 'dotted') {
    return `<line x1="${cx - half - 4}" y1="${cy}" x2="${cx + half + 4}" y2="${cy}" stroke="${safeColor}" stroke-width="3" stroke-dasharray="1.5 4" stroke-linecap="round"/>`;
  }
  if (symbol === 'arrow') {
    return `<g stroke="${safeColor}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" fill="none"><line x1="${cx - half - 3}" y1="${cy}" x2="${cx + half + 2}" y2="${cy}"/><polyline points="${cx + half - 2},${cy - 4} ${cx + half + 3},${cy} ${cx + half - 2},${cy + 4}"/></g>`;
  }
  if (symbol === 'double-arrow') {
    return `<g stroke="${safeColor}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" fill="none"><line x1="${cx - half - 2}" y1="${cy}" x2="${cx + half + 2}" y2="${cy}"/><polyline points="${cx - half + 2},${cy - 4} ${cx - half - 3},${cy} ${cx - half + 2},${cy + 4}"/><polyline points="${cx + half - 2},${cy - 4} ${cx + half + 3},${cy} ${cx + half - 2},${cy + 4}"/></g>`;
  }
  if (symbol === 'bracket') {
    return `<path d="M${cx - half - 3} ${cy + 4}V${cy - 4}H${cx + half + 3}V${cy + 4}" stroke="${safeColor}" stroke-width="2.2" fill="none" stroke-linecap="round" stroke-linejoin="round"/>`;
  }
  if (symbol === 'bar') {
    return `<rect x="${cx - half - 4}" y="${cy - 4.5}" width="${size + 8}" height="9" rx="2" fill="${safeColor}"/>`;
  }
  if (symbol === 'mean') {
    return `<g><polygon points="${cx},${cy - half} ${cx + half},${cy} ${cx},${cy + half} ${cx - half},${cy}" fill="${safeColor}"/><circle cx="${cx}" cy="${cy}" r="1.7" fill="#ffffff"/></g>`;
  }
  if (symbol === 'median') {
    return `<line x1="${cx - half - 3}" y1="${cy}" x2="${cx + half + 3}" y2="${cy}" stroke="${safeColor}" stroke-width="3.2" stroke-linecap="round"/>`;
  }
  if (symbol === 'ci') {
    return `<g stroke="${safeColor}" stroke-width="2.1" stroke-linecap="round"><line x1="${cx}" y1="${cy - half - 1}" x2="${cx}" y2="${cy + half + 1}"/><line x1="${cx - 4.5}" y1="${cy - half - 1}" x2="${cx + 4.5}" y2="${cy - half - 1}"/><line x1="${cx - 4.5}" y1="${cy + half + 1}" x2="${cx + 4.5}" y2="${cy + half + 1}"/><circle cx="${cx}" cy="${cy}" r="2.2" fill="${safeColor}" stroke="none"/></g>`;
  }
  if (symbol === 'outlier') {
    return `<g><circle cx="${cx}" cy="${cy}" r="${half}" fill="none" stroke="${safeColor}" stroke-width="1.9"/><circle cx="${cx}" cy="${cy}" r="2.2" fill="${safeColor}"/></g>`;
  }
  if (symbol === 'regression') {
    return `<line x1="${cx - half - 3}" y1="${cy + half - 1}" x2="${cx + half + 3}" y2="${cy - half + 1}" stroke="${safeColor}" stroke-width="2.6" stroke-linecap="round"/>`;
  }
  if (symbol === 'boxplot') {
    return `<g stroke="${safeColor}" stroke-width="1.6" fill="none"><line x1="${cx}" y1="${cy - half - 1}" x2="${cx}" y2="${cy - 3}"/><line x1="${cx}" y1="${cy + 3}" x2="${cx}" y2="${cy + half + 1}"/><line x1="${cx - 3}" y1="${cy - half - 1}" x2="${cx + 3}" y2="${cy - half - 1}"/><line x1="${cx - 3}" y1="${cy + half + 1}" x2="${cx + 3}" y2="${cy + half + 1}"/><rect x="${cx - 4.5}" y="${cy - 3.5}" width="9" height="7" fill="${safeColor}" fill-opacity="0.28" stroke="${safeColor}"/><line x1="${cx - 4.5}" y1="${cy}" x2="${cx + 4.5}" y2="${cy}" stroke-width="2"/></g>`;
  }
  if (symbol === 'violin') {
    return `<path d="M${cx} ${cy - half - 1} C${cx + 6} ${cy - 3} ${cx + 6} ${cy + 3} ${cx} ${cy + half + 1} C${cx - 6} ${cy + 3} ${cx - 6} ${cy - 3} ${cx} ${cy - half - 1} Z" fill="${safeColor}" fill-opacity="0.4" stroke="${safeColor}" stroke-width="1.5"/>`;
  }
  if (symbol === 'histogram') {
    return `<g fill="${safeColor}"><rect x="${cx - 7}" y="${cy + 1}" width="3.8" height="6"/><rect x="${cx - 2.2}" y="${cy - 6}" width="4.4" height="13"/><rect x="${cx + 3.2}" y="${cy - 2}" width="3.8" height="9"/></g>`;
  }
  if (symbol === 'area') {
    return `<path d="M${cx - 8} ${cy + 6} L${cx - 4} ${cy - 2} L${cx + 1} ${cy + 1} L${cx + 8} ${cy - 6} L${cx + 8} ${cy + 6} Z" fill="${safeColor}" fill-opacity="0.42" stroke="${safeColor}" stroke-width="1.5" stroke-linejoin="round"/>`;
  }
  if (symbol === 'density') {
    return `<path d="M${cx - 8} ${cy + 5} C${cx - 4} ${cy + 5} ${cx - 3} ${cy - 6} ${cx} ${cy - 6} C${cx + 3} ${cy - 6} ${cx + 4} ${cy + 5} ${cx + 8} ${cy + 5}" fill="${safeColor}" fill-opacity="0.28" stroke="${safeColor}" stroke-width="1.8" stroke-linecap="round"/>`;
  }
  if (symbol === 'heatmap') {
    return `<g><rect x="${cx - 7}" y="${cy - 6}" width="4.4" height="5.6" fill="${safeColor}" fill-opacity="0.35"/><rect x="${cx - 2.2}" y="${cy - 6}" width="4.4" height="5.6" fill="${safeColor}" fill-opacity="0.7"/><rect x="${cx + 2.6}" y="${cy - 6}" width="4.4" height="5.6" fill="${safeColor}"/><rect x="${cx - 7}" y="${cy + 0.2}" width="4.4" height="5.6" fill="${safeColor}" fill-opacity="0.8"/><rect x="${cx - 2.2}" y="${cy + 0.2}" width="4.4" height="5.6" fill="${safeColor}" fill-opacity="0.25"/><rect x="${cx + 2.6}" y="${cy + 0.2}" width="4.4" height="5.6" fill="${safeColor}" fill-opacity="0.6"/></g>`;
  }
  if (symbol === 'roc') {
    return `<g fill="none" stroke-linecap="round" stroke-linejoin="round"><line x1="${cx - 7}" y1="${cy + 6}" x2="${cx + 7}" y2="${cy - 6}" stroke="#94a3b8" stroke-width="1.2" stroke-dasharray="2 2"/><path d="M${cx - 7} ${cy + 6} Q${cx - 6} ${cy - 5} ${cx + 7} ${cy - 6}" stroke="${safeColor}" stroke-width="2.1"/></g>`;
  }
  if (symbol === 'survival') {
    return `<path d="M${cx - 8} ${cy - 5} H${cx - 3} V${cy - 1} H${cx + 2} V${cy + 3} H${cx + 8}" fill="none" stroke="${safeColor}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>`;
  }
  if (symbol === 'censor') {
    return `<g stroke="${safeColor}" stroke-width="2" stroke-linecap="round"><line x1="${cx - 7}" y1="${cy}" x2="${cx + 7}" y2="${cy}"/><line x1="${cx}" y1="${cy - 4.5}" x2="${cx}" y2="${cy + 4.5}"/></g>`;
  }
  if (symbol === 'peak') {
    return `<path d="M${cx - 8} ${cy + 5} L${cx - 3} ${cy + 5} L${cx} ${cy - 6} L${cx + 3} ${cy + 5} L${cx + 8} ${cy + 5}" fill="${safeColor}" fill-opacity="0.3" stroke="${safeColor}" stroke-width="1.8" stroke-linejoin="round"/>`;
  }
  if (symbol === 'cluster') {
    return `<g fill="${safeColor}"><circle cx="${cx - 4}" cy="${cy - 2.5}" r="2.6"/><circle cx="${cx + 3.5}" cy="${cy - 1.5}" r="2.4"/><circle cx="${cx - 0.5}" cy="${cy + 3.5}" r="2.5"/></g>`;
  }
  if (symbol === 'whisker') {
    return `<g stroke="${safeColor}" stroke-width="1.8" stroke-linecap="round"><line x1="${cx - 6}" y1="${cy}" x2="${cx + 6}" y2="${cy}"/><line x1="${cx - 6}" y1="${cy - 4}" x2="${cx - 6}" y2="${cy + 4}"/><line x1="${cx + 6}" y1="${cy - 4}" x2="${cx + 6}" y2="${cy + 4}"/></g>`;
  }
  return `<circle cx="${cx}" cy="${cy}" r="${half}" fill="${safeColor}"/>`;
};

const escapeXml = (value) => String(value ?? '').replace(/[&<>"']/g, (character) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;'
}[character]));

const getPlotSource = (plot) => {
  const raw = String(plot?.vectorUrl || plot?.url || plot?.base64 || plot?.src || '').trim();
  return raw.toLowerCase().startsWith('data:image/svg+xml') ? normalizeSvgDataUrl(raw) : raw;
};
const isImageFile = (file) => Boolean(file) && (
  String(file.type || '').toLowerCase().startsWith('image/')
  || /\.(avif|bmp|gif|jpe?g|png|svg|tiff?|webp)$/i.test(String(file.name || ''))
);

const wrapNoteLines = (value, maxWidth = 240, fontSize = 20) => {
  const approxChars = Math.max(10, Math.floor((Math.max(120, maxWidth) - 16) / Math.max(6, fontSize * 0.56)));
  return String(value || '').split('\n').flatMap((line) => {
    const words = line.split(/\s+/).filter(Boolean);
    if (!words.length) return [''];
    const wrapped = [];
    let current = '';
    words.forEach((word) => {
      const next = current ? `${current} ${word}` : word;
      if (current && next.length > approxChars) {
        wrapped.push(current);
        current = '';
      }
      const characters = Array.from(word);
      while (characters.length > approxChars) {
        wrapped.push(characters.splice(0, approxChars).join(''));
      }
      current = current ? `${current} ${characters.join('')}` : characters.join('');
    });
    if (current) wrapped.push(current);
    return wrapped;
  });
};

const CombineListSelect = ({ value, options, onChange, placeholder, label, className = '', onOptionColorChange = null }) => {
  const [isOpen, setIsOpen] = useState(false);
  const rootRef = useRef(null);
  const triggerRef = useRef(null);
  const menuRef = useRef(null);
  const optionRefs = useRef([]);
  const [menuStyle, setMenuStyle] = useState(null);
  const selected = options.find((option) => option.value === value);

  const updateMenuPosition = () => {
    const trigger = triggerRef.current;
    if (!trigger) return;
    const rect = trigger.getBoundingClientRect();
    const width = Math.max(rect.width, 160);
    const left = Math.max(8, Math.min(window.innerWidth - width - 8, rect.left));
    setMenuStyle({
      position: 'fixed',
      top: Math.round(rect.bottom + 4),
      left: Math.round(left),
      width: Math.round(width),
      zIndex: 9999
    });
  };

  useEffect(() => {
    if (!isOpen) return undefined;
    updateMenuPosition();
    const closeOnOutsideClick = (event) => {
      if (!rootRef.current?.contains(event.target) && !menuRef.current?.contains(event.target)) {
        setIsOpen(false);
      }
    };
    const closeOnEscape = (event) => {
      if (event.key !== 'Escape') return;
      setIsOpen(false);
      triggerRef.current?.focus();
    };
    const handleScrollOrResize = () => updateMenuPosition();
    document.addEventListener('mousedown', closeOnOutsideClick);
    document.addEventListener('keydown', closeOnEscape);
    window.addEventListener('scroll', handleScrollOrResize, true);
    window.addEventListener('resize', handleScrollOrResize);
    return () => {
      document.removeEventListener('mousedown', closeOnOutsideClick);
      document.removeEventListener('keydown', closeOnEscape);
      window.removeEventListener('scroll', handleScrollOrResize, true);
      window.removeEventListener('resize', handleScrollOrResize);
    };
  }, [isOpen]);

  const focusOption = (index) => {
    const targetIndex = (index + options.length) % options.length;
    optionRefs.current[targetIndex]?.focus();
  };

  return (
    <div ref={rootRef} className={`relative min-w-0 shrink-0 ${className}`}>
      <button
        ref={triggerRef}
        type="button"
        className="flex h-[28px] w-full items-center justify-between gap-2 rounded-[5px] border border-[#2a2a2e] bg-[#1a1a1d] px-2.5 text-left text-[11.5px] text-[#c4c4c8] outline-none transition-colors hover:border-[#3a3a40] hover:bg-[#222226] hover:text-[#f4f4f5] focus-visible:ring-1 focus-visible:ring-white/20"
        aria-label={label}
        aria-haspopup="listbox"
        aria-expanded={isOpen}
        onClick={() => setIsOpen((open) => !open)}
        onKeyDown={(event) => {
          if (event.key !== 'ArrowDown' || !options.length) return;
          event.preventDefault();
          setIsOpen(true);
          requestAnimationFrame(() => focusOption(Math.max(0, options.findIndex((option) => option.value === value))));
        }}
      >
        <span className="truncate">{selected?.label || placeholder}</span>
        <ChevronDown size={12} className={`shrink-0 text-[#8a8a92] transition-transform ${isOpen ? 'rotate-180' : ''}`} />
      </button>
      {isOpen && menuStyle && createPortal(
        <div
          ref={menuRef}
          role="listbox"
          aria-label={label}
          style={menuStyle}
          className="max-h-60 overflow-y-auto rounded-[6px] border border-[#2a2a2e] bg-[#1a1a1d] py-1 shadow-[0_14px_32px_rgba(0,0,0,0.65)] custom-scrollbar"
        >
          {options.map((option, index) => {
            const isSelected = option.value === value;
            return (
              <div
                key={option.value}
                className={`flex h-[32px] w-full items-center gap-2 px-2.5 text-[12px] font-normal transition-colors ${isSelected ? 'bg-[#2a2a2f] text-[#f4f4f5]' : 'text-[#a1a1aa] hover:bg-[#232328] hover:text-[#f4f4f5]'}`}
              >
                <button
                  ref={(node) => { optionRefs.current[index] = node; }}
                  type="button"
                  role="option"
                  aria-selected={isSelected}
                  className="flex min-w-0 flex-1 items-center gap-2 text-left focus:outline-none"
                  onClick={() => {
                    onChange(option.value);
                    setIsOpen(false);
                    triggerRef.current?.focus();
                  }}
                  onKeyDown={(event) => {
                    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
                    event.preventDefault();
                    focusOption(index + (event.key === 'ArrowDown' ? 1 : -1));
                  }}
                >
                  {option.symbol && (
                    <svg width="20" height="16" viewBox="0 0 24 18" className="shrink-0" aria-hidden="true">
                      {renderLegendSymbolSvg(option.symbol, option.color || '#2563eb', 12, 9, 10)}
                    </svg>
                  )}
                  <span className="truncate">{option.label}</span>
                </button>
                {onOptionColorChange && option.color && (
                  <input
                    type="color"
                    aria-label={`Color for ${option.label}`}
                    value={/^#[0-9a-f]{6}$/i.test(option.color) ? option.color : '#2563eb'}
                    onClick={(event) => event.stopPropagation()}
                    onChange={(event) => onOptionColorChange(option.value, event.target.value)}
                    className="circle-color-picker h-3.5 w-3.5 shrink-0"
                    title={`Change ${option.label} color`}
                  />
                )}
              </div>
            );
          })}
        </div>,
        document.body
      )}
    </div>
  );
};

const ToolDivider = () => (
  <span className="mx-1 h-4 w-px shrink-0 bg-[#2a2a2e]" aria-hidden="true" />
);

export default function PlotCompositionCanvas({ plots = [], currentPlot, onClose, embedded = false, rightSidebar = null, onContentTopChange = null, onActivePlotChange = null, onApplyPreview = null, isApplyingPreview = false }) {
  const svgRef = useRef(null);
  const canvasViewportRef = useRef(null);
  const uploadInputRef = useRef(null);
  const floatingToolsPosRef = useRef(null);
  const floatingDragRef = useRef(null);
  const [floatingToolsPos, setFloatingToolsPos] = useState(null);
  const [viewportSize, setViewportSize] = useState({ width: 0, height: 0 });
  const [canvasSizeDraft, setCanvasSizeDraft] = useState({ width: '1000', height: '700' });
  const [selectedPlotId, setSelectedPlotId] = useState('');
  useEffect(() => {
    floatingToolsPosRef.current = null;
    setFloatingToolsPos(null);
  }, [selectedPlotId]);
  const [selectedNoteId, setSelectedNoteId] = useState('');
  const [selectedLegendId, setSelectedLegendId] = useState('');
  const [fullEdit, setFullEdit] = useState(false);
  const [placedPlots, setPlacedPlots] = useState([]);
  const syncedPlotIdRef = useRef('');
  const lastSyncedSourceRef = useRef('');
  const [notes, setNotes] = useState([]);
  const [legends, setLegends] = useState([]);
  const [elementColors, setElementColors] = useState({});
  const [legendColorPalette, setLegendColorPalette] = useState(null);
  const legendPaletteRef = useRef(null);
  useEffect(() => {
    if (!legendColorPalette) return undefined;
    const onDown = (event) => {
      if (!legendPaletteRef.current?.contains(event.target)) setLegendColorPalette(null);
    };
    const onKey = (event) => {
      if (event.key === 'Escape') setLegendColorPalette(null);
    };
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [legendColorPalette]);
  const [lockAspectRatio, setLockAspectRatio] = useState(true);
  const [isExportPreview, setIsExportPreview] = useState(false);
  const [dragging, setDragging] = useState(null);
  const [alignmentGuides, setAlignmentGuides] = useState({ vertical: [], horizontal: [] });
  const [workspacePlots, setWorkspacePlots] = useState([]);
  const [selectedSvgElementInfo, setSelectedSvgElementInfo] = useState(null);
  const selectedSvgElRef = useRef(null);
  const selectedSvgRootRef = useRef(null);
  const selectedSvgPlotIdRef = useRef('');
  const svgNodesRef = useRef(new Map());
  const [status, setStatus] = useState('');

  const clearSelectedSvgElement = () => {
    if (selectedSvgElRef.current) {
      clearSvgElementOutline(selectedSvgElRef.current);
    }
    selectedSvgElRef.current = null;
    selectedSvgRootRef.current = null;
    selectedSvgPlotIdRef.current = '';
    setSelectedSvgElementInfo(null);
  };

  const commitInlineSvgUpdate = (plotId, svgRoot) => {
    if (!plotId || !svgRoot) return;
    const nextUrl = encodeSvgToDataUrl(serializeCleanSvg(svgRoot));
    svgRoot.__ngrCommittedSource = nextUrl;
    setPlacedPlots((items) => items.map((item) => item.id === plotId ? { ...item, source: nextUrl } : item));
  };

  const mutateSelectedSvgElement = (mutator) => {
    const el = selectedSvgElRef.current;
    const root = selectedSvgRootRef.current;
    const plotId = selectedSvgPlotIdRef.current;
    if (!el || !root || !plotId) return;
    mutator(el);
    setSelectedSvgElementInfo(readSvgElementInfo(el));
    commitInlineSvgUpdate(plotId, root);
  };

  useEffect(() => {
    let cancelled = false;
    if (!window.electronAPI?.listWorkspacePlots) return undefined;
    window.electronAPI.listWorkspacePlots()
      .then((res) => {
        if (!cancelled && res?.success && Array.isArray(res.plots)) {
          setWorkspacePlots(res.plots);
        }
      })
      .catch(() => { });
    return () => { cancelled = true; };
  }, []);

  const canvasWidth = Math.max(420, Math.min(10000, Math.round(Number(canvasSizeDraft.width) || DEFAULT_CANVAS_WIDTH)));
  const canvasHeight = Math.max(294, Math.min(10000, Math.round(Number(canvasSizeDraft.height) || DEFAULT_CANVAS_HEIGHT)));

  const keepPartVisible = (position, itemSize, canvasSize) => Math.max(40 - itemSize, Math.min(canvasSize - 40, position));

  useEffect(() => {
    const viewport = canvasViewportRef.current;
    if (!viewport || typeof ResizeObserver === 'undefined') return undefined;
    const measure = () => {
      setViewportSize({ width: viewport.clientWidth, height: viewport.clientHeight });
      if (typeof onContentTopChange === 'function') {
        const container = viewport.closest('.plot-editor-container');
        if (container) {
          const top = Math.max(44, Math.round(viewport.getBoundingClientRect().top - container.getBoundingClientRect().top));
          onContentTopChange(top);
        }
      }
    };
    const observer = new ResizeObserver(measure);
    observer.observe(viewport);
    const rootHeader = viewport.closest('.plot-editor-container');
    if (rootHeader) observer.observe(rootHeader);
    measure();
    window.addEventListener('resize', measure);
    return () => {
      observer.disconnect();
      window.removeEventListener('resize', measure);
    };
  }, [onContentTopChange]);

  // Compute crisp aspect-preserving display size for the centered Canva-style artboard
  const artboardDisplaySize = useMemo(() => {
    const padX = 48;
    const padY = 40;
    const availW = Math.max(240, (viewportSize.width || 1000) - padX);
    const availH = Math.max(180, (viewportSize.height || 700) - padY);
    const scale = Math.min(availW / canvasWidth, availH / canvasHeight);
    return {
      width: Math.max(200, Math.round(canvasWidth * scale)),
      height: Math.max(140, Math.round(canvasHeight * scale)),
      scale: scale || 1
    };
  }, [viewportSize.width, viewportSize.height, canvasWidth, canvasHeight]);

  // Keep handle sizes visually consistent regardless of canvas zoom/resolution
  const handleScale = 1 / Math.max(0.15, artboardDisplaySize.scale);
  const cornerRadius = 5.5 * handleScale;
  const strokeUnit = 1.5 * handleScale;

  const handleCanvasSizeChange = (axis, value) => setCanvasSizeDraft((current) => ({ ...current, [axis]: value }));
  const normalizeCanvasSizeDraft = (axis) => {
    setCanvasSizeDraft((current) => ({
      ...current,
      [axis]: String(axis === 'width' ? canvasWidth : canvasHeight)
    }));
    setPlacedPlots((items) => items.map((plot) => ({
      ...plot,
      x: keepPartVisible(plot.x, plot.width, canvasWidth),
      y: keepPartVisible(plot.y, plot.height, canvasHeight)
    })));
    setNotes((items) => items.map((note) => ({
      ...note,
      x: keepPartVisible(note.x, note.width || 240, canvasWidth),
      y: keepPartVisible(note.y, note.height || 76, canvasHeight)
    })));
  };

  // Auto-place `currentPlot` when opening the Plot Editor directly in Combine mode,
  // and live-sync any sidebar tool edits (palette, labels, theme, etc.) right into it.
  useEffect(() => {
    const nextSource = getPlotSource(currentPlot);
    if (!nextSource) return;
    if (lastSyncedSourceRef.current === nextSource && placedPlots.some((item) => item.id === syncedPlotIdRef.current)) {
      return;
    }
    const existingTargetId = syncedPlotIdRef.current;
    const existingTarget = placedPlots.find((item) => item.id === existingTargetId);
    if (existingTarget) {
      lastSyncedSourceRef.current = nextSource;
      setPlacedPlots((items) => items.map((item) => (
        item.id === existingTargetId
          ? { ...item, source: nextSource, title: String(currentPlot?.title || item.title) }
          : item
      )));
      return;
    }
    if (placedPlots.length === 0) {
      const id = `current_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`;
      syncedPlotIdRef.current = id;
      lastSyncedSourceRef.current = nextSource;
      const width = Math.min(Math.round(canvasWidth * 0.82), 820);
      const height = Math.min(Math.round(canvasHeight * 0.82), 574);
      setPlacedPlots([{
        id,
        source: nextSource,
        title: String(currentPlot?.title || 'Plot 1'),
        x: Math.round((canvasWidth - width) / 2),
        y: Math.round((canvasHeight - height) / 2),
        width,
        height
      }]);
      setSelectedPlotId(`placed:${id}`);
    }
  }, [currentPlot?.url, currentPlot?.vectorUrl, currentPlot?.title, canvasWidth, canvasHeight, placedPlots]);

  const availablePlots = useMemo(() => {
    const galleryPlots = [...plots, ...(currentPlot ? [currentPlot] : [])];
    const seen = new Set();
    const merged = [];
    galleryPlots.forEach((plot) => {
      const src = getPlotSource(plot);
      const identity = String(plot?.url || plot?.base64 || plot?.src || src).trim();
      if (!src || seen.has(identity) || (!/^data:image\//i.test(src) && !/^blob:/i.test(src) && !/^https?:/i.test(src))) return;
      seen.add(identity);
      merged.push(plot);
    });
    workspacePlots.forEach((plot) => {
      const key = String(plot.absolutePath || plot.id || '').trim();
      if (!key || seen.has(key)) return;
      seen.add(key);
      merged.push(plot);
    });
    return merged;
  }, [plots, currentPlot, workspacePlots]);

  const getCanvasPoint = (event) => {
    const svg = svgRef.current;
    if (!svg) return { x: 0, y: 0 };
    const point = svg.createSVGPoint();
    point.x = event.clientX;
    point.y = event.clientY;
    const matrix = svg.getScreenCTM();
    if (matrix) {
      const canvasPoint = point.matrixTransform(matrix.inverse());
      return { x: canvasPoint.x, y: canvasPoint.y };
    }
    const rect = svg.getBoundingClientRect();
    if (!rect.width || !rect.height) return { x: 0, y: 0 };
    return {
      x: ((event.clientX - rect.left) / rect.width) * canvasWidth,
      y: ((event.clientY - rect.top) / rect.height) * canvasHeight
    };
  };

  const addPlot = async () => {
    const plot = availablePlots.find((item) => String(item.id || getPlotSource(item)) === selectedPlotId);
    if (!plot) return;
    let source = getPlotSource(plot);
    if (!source && plot.isWorkspaceFile && plot.absolutePath && window.electronAPI?.readWorkspacePlotDataUrl) {
      setStatus(`Loading ${plot.name || plot.title}…`);
      const res = await window.electronAPI.readWorkspacePlotDataUrl(plot.absolutePath);
      if (!res?.success || !res.dataUrl) {
        setStatus(res?.error || 'Could not load that plot from disk.');
        return;
      }
      source = res.dataUrl;
    }
    if (!source) return;
    const placedId = placePlot(source, plot.name || plot.title || `Plot ${placedPlots.length + 1}`, {
      x: canvasWidth / 2,
      y: canvasHeight / 2
    });
    // Activate the Plot Editor sidebar tools for the newly opened plot from the list.
    if (typeof onActivePlotChange === 'function' && (plot.plotKey || plot.analysisResultId || plot.url || plot.base64)) {
      if (placedId) syncedPlotIdRef.current = placedId;
      lastSyncedSourceRef.current = source;
      onActivePlotChange(plot);
    }
  };

  const placePlot = (source, title, point = null) => {
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    const offset = (placedPlots.length % 5) * 28;
    const width = 420;
    const height = 294;
    setPlacedPlots((items) => [...items, {
      id,
      source,
      title: String(title || `Plot ${items.length + 1}`),
      x: point ? Math.max(0, Math.min(canvasWidth - width, point.x - width / 2)) : 80 + offset,
      y: point ? Math.max(0, Math.min(canvasHeight - height, point.y - height / 2)) : 70 + offset,
      width,
      height
    }]);
    setSelectedNoteId('');
    setSelectedLegendId('');
    clearSelectedSvgElement();
    setSelectedPlotId(`placed:${id}`);
    setStatus('');
    return id;
  };

  const duplicateSelectedPlot = () => {
    const source = placedPlots.find((item) => `placed:${item.id}` === selectedPlotId);
    if (!source) return;
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    setPlacedPlots((items) => [...items, {
      ...source,
      id,
      x: keepPartVisible(source.x + 28, source.width, canvasWidth),
      y: keepPartVisible(source.y + 28, source.height, canvasHeight)
    }]);
    setSelectedNoteId('');
    setSelectedPlotId(`placed:${id}`);
  };

  const moveSelectedPlotLayer = (direction) => {
    const targetId = selectedPlotId.replace(/^placed:/, '');
    if (!targetId) return;
    setPlacedPlots((items) => {
      const idx = items.findIndex((item) => item.id === targetId);
      if (idx === -1) return items;
      const nextIdx = direction === 'forward' ? Math.min(items.length - 1, idx + 1) : Math.max(0, idx - 1);
      if (nextIdx === idx) return items;
      const copy = [...items];
      const [moved] = copy.splice(idx, 1);
      copy.splice(nextIdx, 0, moved);
      return copy;
    });
  };

  const alignSelectedPlot = (axis) => {
    const targetId = selectedPlotId.replace(/^placed:/, '');
    if (!targetId) return;
    setPlacedPlots((items) => items.map((plot) => {
      if (plot.id !== targetId) return plot;
      if (axis === 'horizontal') return { ...plot, x: Math.round((canvasWidth - plot.width) / 2) };
      if (axis === 'vertical') return { ...plot, y: Math.round((canvasHeight - plot.height) / 2) };
      return plot;
    }));
  };

  const addImageFile = (file, point = null) => {
    if (!isImageFile(file)) {
      setStatus('Choose an image file to add a plot.');
      return;
    }
    const reader = new FileReader();
    reader.onload = () => {
      if (typeof reader.result !== 'string' || !reader.result.startsWith('data:image/')) {
        setStatus('Could not load that image. Try PNG, JPG, SVG, or WebP.');
        return;
      }
      placePlot(reader.result, file.name || 'Uploaded plot', point || {
        x: canvasWidth / 2,
        y: canvasHeight / 2
      });
    };
    reader.onerror = () => setStatus('Could not read that image file.');
    reader.readAsDataURL(file);
  };

  const handlePaste = (event) => {
    const pastedFile = Array.from(event.clipboardData?.items || [])
      .find((item) => item.type.startsWith('image/'))?.getAsFile();
    if (!pastedFile) return;
    event.preventDefault();
    addImageFile(pastedFile);
  };

  const addNote = () => {
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    setNotes((items) => [...items, {
      id,
      x: Math.min(canvasWidth - 260, Math.round(canvasWidth / 2 - 120) + (items.length % 5) * 18),
      y: Math.min(canvasHeight - 100, Math.round(canvasHeight / 2 - 38) + (items.length % 5) * 18),
      width: 240,
      height: 76,
      text: 'Text box',
      fontFamily: 'Arial, sans-serif',
      fontSize: 20,
      fontWeight: 'normal',
      fontStyle: 'normal',
      textDecoration: 'none',
      textAlign: 'left',
      color: '#111827',
      backgroundColor: 'transparent'
    }]);
    setSelectedPlotId('');
    setSelectedNoteId(id);
  };

  const duplicateSelectedNote = () => {
    const source = notes.find((item) => item.id === selectedNoteId);
    if (!source) return;
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    setNotes((items) => [...items, {
      ...source,
      id,
      x: keepPartVisible(source.x + 24, source.width || 240, canvasWidth),
      y: keepPartVisible(source.y + 24, source.height || 76, canvasHeight)
    }]);
    setSelectedNoteId(id);
  };

  const addLegend = (symbolOverride = null) => {
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    const nextColor = LEGEND_COLOR_SWATCHES[legends.length % LEGEND_COLOR_SWATCHES.length];
    const nextSymbol = (typeof symbolOverride === 'string' && symbolOverride)
      ? symbolOverride
      : LEGEND_SYMBOLS[legends.length % LEGEND_SYMBOLS.length].id;
    setLegends((items) => [...items, {
      id,
      x: Math.min(canvasWidth - 170, Math.round(canvasWidth - 190)),
      y: Math.min(canvasHeight - 50, 48 + (items.length % 10) * 34),
      width: 150,
      height: 30,
      symbol: nextSymbol,
      color: nextColor,
      label: `Group ${String.fromCharCode(65 + (items.length % 26))}`,
      textColor: '#111827',
      fontSize: 15
    }]);
    setSelectedPlotId('');
    setSelectedNoteId('');
    setSelectedLegendId(id);
  };

  const duplicateSelectedLegend = () => {
    const source = legends.find((item) => item.id === selectedLegendId);
    if (!source) return;
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    setLegends((items) => [...items, {
      ...source,
      id,
      x: keepPartVisible(source.x, source.width || 150, canvasWidth),
      y: keepPartVisible(source.y + 34, source.height || 30, canvasHeight)
    }]);
    setSelectedLegendId(id);
  };

  const addSciElement = (presetValue) => {
    const preset = DATA_SCIENCE_ELEMENTS.find((item) => item.label === presetValue);
    if (!preset) return;
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    if (preset.kind === 'legend') {
      setLegends((items) => [...items, {
        id,
        x: Math.min(canvasWidth - 180, Math.round(canvasWidth - 200)),
        y: Math.min(canvasHeight - 50, 48 + (items.length % 12) * 34),
        width: 165,
        height: 30,
        symbol: preset.symbol,
        color: elementColors[preset.label] || preset.color,
        label: preset.value,
        textColor: '#111827',
        fontSize: 15
      }]);
      setSelectedPlotId('');
      setSelectedNoteId('');
      setSelectedLegendId(id);
      return;
    }
    const isPanel = preset.kind === 'panel';
    setNotes((items) => [...items, {
      id,
      x: isPanel ? 28 + (items.length % 4) * 30 : Math.round(canvasWidth / 2 - 55),
      y: isPanel ? 24 + (items.length % 4) * 24 : 42 + (items.length % 6) * 24,
      width: isPanel ? 68 : 110,
      height: isPanel ? 52 : 44,
      text: preset.value,
      fontFamily: 'Arial, sans-serif',
      fontSize: isPanel ? 28 : 18,
      fontWeight: 'bold',
      fontStyle: 'normal',
      textDecoration: 'none',
      textAlign: 'center',
      color: '#111827',
      backgroundColor: 'transparent'
    }]);
    setSelectedPlotId('');
    setSelectedLegendId('');
    setSelectedNoteId(id);
  };

  const updateLegend = (id, patch) => setLegends((items) => items.map((item) => item.id === id ? { ...item, ...patch } : item));

  const startDrag = (event, type, id) => {
    if (isExportPreview || event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    event.currentTarget.focus?.();
    svgRef.current?.setPointerCapture?.(event.pointerId);
    const point = getCanvasPoint(event);
    const list = type === 'plot' ? placedPlots : (type === 'note' ? notes : legends);
    const item = list.find((entry) => entry.id === id);
    if (!item) return;
    setDragging({
      type,
      id,
      offsetX: point.x - item.x,
      offsetY: point.y - item.y,
      startClientX: event.clientX,
      startClientY: event.clientY,
      moved: false
    });
    if (type === 'plot') {
      setSelectedNoteId('');
      setSelectedLegendId('');
      setSelectedPlotId(`placed:${id}`);
    } else if (type === 'note') {
      setSelectedPlotId('');
      setSelectedLegendId('');
      setSelectedNoteId(id);
    } else {
      setSelectedPlotId('');
      setSelectedNoteId('');
      setSelectedLegendId(id);
    }
  };

  const startPlotResize = (event, id, corner) => {
    if (isExportPreview || event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    svgRef.current?.setPointerCapture?.(event.pointerId);
    const point = getCanvasPoint(event);
    const item = placedPlots.find((entry) => entry.id === id);
    if (!item) return;
    setSelectedNoteId('');
    setSelectedPlotId(`placed:${id}`);
    setDragging({
      type: 'plot-resize',
      id,
      corner,
      startX: point.x,
      startY: point.y,
      originX: item.x,
      originY: item.y,
      startWidth: item.width,
      startHeight: item.height,
      aspect: item.height > 0 ? item.width / item.height : 420 / 294
    });
  };

  const startNoteResize = (event, id, handle) => {
    if (isExportPreview || event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    svgRef.current?.setPointerCapture?.(event.pointerId);
    const point = getCanvasPoint(event);
    const item = notes.find((entry) => entry.id === id);
    if (!item) return;
    setSelectedPlotId('');
    setSelectedNoteId(id);
    setDragging({
      type: 'note-resize',
      id,
      handle,
      startX: point.x,
      startY: point.y,
      originX: item.x,
      originY: item.y,
      startWidth: item.width || 240,
      startHeight: item.height || 76
    });
  };

  const nudgeElement = (event, type, id) => {
    const directions = {
      ArrowLeft: [-1, 0],
      ArrowRight: [1, 0],
      ArrowUp: [0, -1],
      ArrowDown: [0, 1]
    };
    const direction = directions[event.key];
    if (!direction || isExportPreview) return;
    event.preventDefault();
    const amount = event.shiftKey ? 10 : 1;
    const [dx, dy] = direction;
    const items = type === 'plot' ? placedPlots : notes;
    const item = items.find((entry) => entry.id === id);
    if (!item) return;
    const width = type === 'plot' ? item.width : (item.width || 240);
    const height = type === 'plot' ? item.height : (item.height || 76);
    const nextX = keepPartVisible(item.x + dx * amount, width, canvasWidth);
    const nextY = keepPartVisible(item.y + dy * amount, height, canvasHeight);
    const update = (entries) => entries.map((entry) => entry.id === id
      ? { ...entry, x: nextX, y: nextY }
      : entry);
    if (type === 'plot') setPlacedPlots(update);
    else setNotes(update);
  };

  const moveDrag = (event) => {
    if (!dragging) return;
    if (
      dragging.type === 'legend'
      && !dragging.moved
      && (Math.abs(event.clientX - (dragging.startClientX ?? event.clientX)) > 3
        || Math.abs(event.clientY - (dragging.startClientY ?? event.clientY)) > 3)
    ) {
      dragging.moved = true;
    }
    const point = getCanvasPoint(event);

    // Canva-style 4-corner proportional / free resize for plots & images
    if (dragging.type === 'plot-resize') {
      const dx = point.x - dragging.startX;
      const dy = point.y - dragging.startY;
      const corner = dragging.corner;
      const keepRatio = lockAspectRatio && !event.shiftKey;

      let nextW = dragging.startWidth + (corner.includes('e') ? dx : -dx);
      let nextH = dragging.startHeight + (corner.includes('s') ? dy : -dy);

      const minW = 90;
      const minH = 63;

      if (keepRatio) {
        const scaleW = Math.max(minW, nextW) / dragging.startWidth;
        const scaleH = Math.max(minH, nextH) / dragging.startHeight;
        const scale = Math.max(0.15, Math.abs(dx) >= Math.abs(dy) ? scaleW : scaleH);
        nextW = Math.max(minW, Math.round(dragging.startWidth * scale));
        nextH = Math.max(minH, Math.round(nextW / dragging.aspect));
      } else {
        nextW = Math.max(minW, Math.round(nextW));
        nextH = Math.max(minH, Math.round(nextH));
      }

      const nextX = corner.includes('w') ? dragging.originX + (dragging.startWidth - nextW) : dragging.originX;
      const nextY = corner.includes('n') ? dragging.originY + (dragging.startHeight - nextH) : dragging.originY;

      setPlacedPlots((items) => items.map((plot) => plot.id === dragging.id
        ? { ...plot, x: nextX, y: nextY, width: nextW, height: nextH }
        : plot));
      setAlignmentGuides({ vertical: [], horizontal: [] });
      return;
    }

    // Canva-style corner + side resize for text boxes
    if (dragging.type === 'note-resize') {
      const dx = point.x - dragging.startX;
      const dy = point.y - dragging.startY;
      const h = dragging.handle || 'se';
      let nextW = dragging.startWidth;
      let nextH = dragging.startHeight;
      let nextX = dragging.originX;
      let nextY = dragging.originY;

      if (h.includes('e')) nextW = Math.max(100, Math.min(canvasWidth - 20, Math.round(dragging.startWidth + dx)));
      if (h.includes('w')) {
        nextW = Math.max(100, Math.min(canvasWidth - 20, Math.round(dragging.startWidth - dx)));
        nextX = dragging.originX + (dragging.startWidth - nextW);
      }
      if (h.includes('s')) nextH = Math.max(40, Math.min(canvasHeight - 20, Math.round(dragging.startHeight + dy)));
      if (h.includes('n')) {
        nextH = Math.max(40, Math.min(canvasHeight - 20, Math.round(dragging.startHeight - dy)));
        nextY = dragging.originY + (dragging.startHeight - nextH);
      }

      setNotes((items) => items.map((item) => item.id === dragging.id
        ? { ...item, x: nextX, y: nextY, width: nextW, height: nextH }
        : item));
      setAlignmentGuides({ vertical: [], horizontal: [] });
      return;
    }

    const items = dragging.type === 'plot' ? placedPlots : (dragging.type === 'note' ? notes : legends);
    const item = items.find((entry) => entry.id === dragging.id);
    if (!item) return;
    const itemWidth = dragging.type === 'plot' ? item.width : (dragging.type === 'note' ? (item.width || 240) : (item.width || 150));
    const itemHeight = dragging.type === 'plot' ? item.height : (dragging.type === 'note' ? (item.height || 76) : (item.height || 30));

    const otherBounds = [
      ...placedPlots.filter((entry) => dragging.type !== 'plot' || entry.id !== dragging.id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: entry.width, height: entry.height })),
      ...notes.filter((entry) => dragging.type !== 'note' || entry.id !== dragging.id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: entry.width || 240, height: entry.height || 76 })),
      ...legends.filter((entry) => dragging.type !== 'legend' || entry.id !== dragging.id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: entry.width || 150, height: entry.height || 30 }))
    ];
    const verticalTargets = [0, canvasWidth / 2, canvasWidth];
    const horizontalTargets = [0, canvasHeight / 2, canvasHeight];
    otherBounds.forEach((bounds) => {
      verticalTargets.push(bounds.x, bounds.x + bounds.width / 2, bounds.x + bounds.width);
      horizontalTargets.push(bounds.y, bounds.y + bounds.height / 2, bounds.y + bounds.height);
    });

    const tolerance = 8 * handleScale;
    const snapAxis = (position, size, targets) => {
      const anchors = [position, position + size / 2, position + size];
      let closest = null;
      anchors.forEach((anchor) => targets.forEach((target) => {
        const delta = target - anchor;
        if (Math.abs(delta) <= tolerance && (!closest || Math.abs(delta) < Math.abs(closest.delta))) {
          closest = { delta, target };
        }
      }));
      return closest;
    };

    const desiredX = keepPartVisible(point.x - dragging.offsetX, itemWidth, canvasWidth);
    const desiredY = keepPartVisible(point.y - dragging.offsetY, itemHeight, canvasHeight);
    const snapX = snapAxis(desiredX, itemWidth, verticalTargets);
    const snapY = snapAxis(desiredY, itemHeight, horizontalTargets);
    const snappedX = desiredX + (snapX?.delta || 0);
    const snappedY = desiredY + (snapY?.delta || 0);
    const nextX = keepPartVisible(snappedX, itemWidth, canvasWidth);
    const nextY = keepPartVisible(snappedY, itemHeight, canvasHeight);

    setAlignmentGuides({
      vertical: snapX && Math.abs(nextX - snappedX) < 0.01 ? [snapX.target] : [],
      horizontal: snapY && Math.abs(nextY - snappedY) < 0.01 ? [snapY.target] : []
    });

    const update = (entries) => entries.map((entry) => entry.id === dragging.id
      ? { ...entry, x: nextX, y: nextY }
      : entry);
    if (dragging.type === 'plot') setPlacedPlots(update);
    else if (dragging.type === 'note') setNotes(update);
    else setLegends(update);
  };

  const stopDrag = (event) => {
    if (dragging?.type === 'legend' && !dragging.moved && event) {
      const movedDist = Math.hypot(
        event.clientX - (dragging.startClientX ?? event.clientX),
        event.clientY - (dragging.startClientY ?? event.clientY)
      );
      if (movedDist <= 4) {
        setLegendColorPalette({
          id: dragging.id,
          x: Math.max(8, Math.min(window.innerWidth - 208, event.clientX)),
          y: Math.max(8, Math.min(window.innerHeight - 110, event.clientY + 12))
        });
      }
    }
    setDragging(null);
    setAlignmentGuides({ vertical: [], horizontal: [] });
  };

  const updateNote = (id, text) => setNotes((items) => items.map((item) => item.id === id ? { ...item, text } : item));
  const updateNoteStyle = (id, patch) => setNotes((items) => items.map((item) => item.id === id ? { ...item, ...patch } : item));
  const selectedNote = notes.find((item) => item.id === selectedNoteId) || null;
  const selectedLegend = legends.find((item) => item.id === selectedLegendId) || null;
  const selectedPlot = placedPlots.find((item) => `placed:${item.id}` === selectedPlotId) || null;
  const selectedPlotZoom = selectedPlot ? selectedPlot.width / 420 : 1;

  const changeSelectedPlotZoom = (amount) => {
    if (!selectedPlot) return;
    setPlacedPlots((items) => items.map((plot) => {
      if (plot.id !== selectedPlot.id) return plot;
      const zoom = Math.max(0.25, Math.min(3, plot.width / 420 + amount));
      const width = Math.round(420 * zoom);
      const height = Math.round(294 * zoom);
      const centerX = plot.x + plot.width / 2;
      const centerY = plot.y + plot.height / 2;
      return {
        ...plot,
        width,
        height,
        x: keepPartVisible(centerX - width / 2, width, canvasWidth),
        y: keepPartVisible(centerY - height / 2, height, canvasHeight)
      };
    }));
  };

  const deleteSelected = () => {
    if (selectedPlotId.startsWith('placed:')) {
      const id = selectedPlotId.replace(/^placed:/, '');
      setPlacedPlots((items) => items.filter((item) => item.id !== id));
      setSelectedPlotId('');
    } else if (selectedNoteId) {
      setNotes((items) => items.filter((item) => item.id !== selectedNoteId));
      setSelectedNoteId('');
    } else if (selectedLegendId) {
      setLegends((items) => items.filter((item) => item.id !== selectedLegendId));
      setSelectedLegendId('');
    }
  };

  const downloadSvg = () => {
    if (placedPlots.length < 2) {
      setStatus('Add at least two plots to combine them.');
      return;
    }
    try {
      const plotMarkup = placedPlots.map((plot) => {
        const liveSvgNode = svgNodesRef.current.get(plot.id);
        const source = liveSvgNode && isEditableSvgSource(plot.source)
          ? escapeXml(encodeSvgToDataUrl(serializeCleanSvg(liveSvgNode)))
          : escapeXml(plot.source);
        return `<image href="${source}" xlink:href="${source}" x="${plot.x}" y="${plot.y}" width="${plot.width}" height="${plot.height}" preserveAspectRatio="xMidYMid meet"/>`;
      }).join('');
      const noteMarkup = notes.map((note) => {
        const boxWidth = note.width || 240;
        const boxHeight = note.height || 76;
        const fontSize = Number(note.fontSize) || 20;
        const lineHeight = Math.round(fontSize * 1.25);
        const align = note.textAlign || 'left';
        const textAnchor = align === 'center' ? 'middle' : (align === 'right' ? 'end' : 'start');
        const textX = align === 'center'
          ? note.x + boxWidth / 2
          : (align === 'right' ? note.x + boxWidth - 8 : note.x + 8);
        const textY = note.y + fontSize + 6;
        const lines = wrapNoteLines(note.text, boxWidth, fontSize);
        const spans = lines.map((line, index) => `<tspan x="${textX}" dy="${index === 0 ? 0 : lineHeight}">${escapeXml(line)}</tspan>`).join('');
        const bgMarkup = note.backgroundColor && note.backgroundColor !== 'transparent'
          ? `<rect x="${note.x}" y="${note.y}" width="${boxWidth}" height="${boxHeight}" rx="6" fill="${escapeXml(note.backgroundColor)}"/>`
          : '';
        return `${bgMarkup}<text y="${textY}" font-family="${escapeXml(note.fontFamily || 'Arial, sans-serif')}" font-size="${fontSize}" font-weight="${escapeXml(note.fontWeight || 'normal')}" font-style="${escapeXml(note.fontStyle || 'normal')}" text-decoration="${escapeXml(note.textDecoration || 'none')}" text-anchor="${textAnchor}" fill="${escapeXml(note.color || '#111827')}">${spans}</text>`;
      }).join('');
      const legendMarkup = legends.map((item) => {
        const h = item.height || 30;
        const cy = item.y + h / 2;
        const cx = item.x + 14;
        const fontSize = Number(item.fontSize) || 15;
        return `${getLegendSymbolXml(item.symbol || 'dot', item.color || '#2563eb', cx, cy, 13)}<text x="${item.x + 30}" y="${cy + fontSize * 0.35}" font-family="Arial, sans-serif" font-size="${fontSize}" fill="${escapeXml(item.textColor || '#111827')}">${escapeXml(item.label || '')}</text>`;
      }).join('');
      const svg = `<?xml version="1.0" encoding="UTF-8"?><svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${canvasWidth}px" height="${canvasHeight}px" viewBox="0 0 ${canvasWidth} ${canvasHeight}"><rect width="100%" height="100%" fill="#ffffff"/>${plotMarkup}${noteMarkup}${legendMarkup}</svg>`;
      const url = URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml;charset=utf-8' }));
      const anchor = document.createElement('a');
      anchor.href = url;
      anchor.download = 'combined-plots.svg';
      document.body.appendChild(anchor);
      anchor.click();
      anchor.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      setStatus('Combined figure downloaded as SVG.');
    } catch (error) {
      console.error('Could not export combined SVG:', error);
      setStatus('Could not export the SVG.');
    }
  };

  const clippedPlots = placedPlots.filter((plot) => (
    plot.x < 0 || plot.y < 0 || plot.x + plot.width > canvasWidth || plot.y + plot.height > canvasHeight
  ));
  const plotOverlaps = placedPlots.flatMap((plot, index) => placedPlots.slice(index + 1).flatMap((otherPlot) => {
    const x = Math.max(plot.x, otherPlot.x);
    const y = Math.max(plot.y, otherPlot.y);
    const right = Math.min(plot.x + plot.width, otherPlot.x + otherPlot.width);
    const bottom = Math.min(plot.y + plot.height, otherPlot.y + otherPlot.height);
    return right > x && bottom > y ? [{ x, y, width: right - x, height: bottom - y, id: `${plot.id}-${otherPlot.id}` }] : [];
  }));

  const iconBtnClass = 'inline-flex h-[28px] w-[28px] items-center justify-center rounded-[5px] text-[#a1a1aa] transition-colors hover:bg-[#242429] hover:text-[#f4f4f5] disabled:cursor-not-allowed disabled:opacity-35';
  const activeBtnClass = 'bg-[#2a2a30] text-[#f4f4f5]';
  const textBtnClass = 'inline-flex h-[28px] items-center gap-1.5 rounded-[5px] px-2.5 text-[11.5px] font-medium text-[#d4d4d8] transition-colors hover:bg-[#242429] hover:text-white disabled:cursor-not-allowed disabled:opacity-35';

  return (
    <div
      className={`${embedded ? 'relative h-full w-full min-h-0 min-w-0 rounded-md overflow-hidden border border-[#242424]' : 'fixed inset-0 z-[300]'} flex flex-col bg-[#0c0c0e] text-[#e4e4e7]`}
      onPointerMove={moveDrag}
      onPointerUp={stopDrag}
      onPointerCancel={stopDrag}
      onPaste={handlePaste}
      onDragOver={(event) => {
        if (Array.from(event.dataTransfer?.types || []).includes('Files')) event.preventDefault();
      }}
      onDrop={(event) => {
        const file = Array.from(event.dataTransfer?.files || []).find(isImageFile);
        if (!file) return;
        event.preventDefault();
        addImageFile(file, getCanvasPoint(event));
      }}
    >
      <input ref={uploadInputRef} type="file" accept="image/*,.svg" className="hidden" onChange={(event) => {
        addImageFile(event.target.files?.[0]);
        event.target.value = '';
      }} />

      {/* ═══ TOP HEADERS + CORNER APPLY SLOT ═══ */}
      <div className="flex shrink-0 items-stretch border-b border-[#242428] bg-[#181818]">
      <div className="flex min-w-0 flex-1 flex-col">
      {/* ═══ TOP BAR (terminal dark, Export SVG aligned with toolbar right edge) ═══ */}
      <header className={`flex h-[42px] shrink-0 items-center justify-end gap-2 bg-[#181818] px-3 ${!isExportPreview ? 'border-b border-[#242428]' : ''}`}>
        <div className="flex items-center gap-2">
          <label className="flex h-[28px] items-center gap-1 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2 text-[10px] font-medium text-[#8a8a92]">
            <span className="uppercase tracking-wider text-[#71717a]">Canvas</span>
            <input
              aria-label="SVG width in pixels"
              type="number"
              min="420"
              max="10000"
              step="100"
              value={canvasSizeDraft.width}
              onChange={(event) => handleCanvasSizeChange('width', event.target.value)}
              onBlur={() => normalizeCanvasSizeDraft('width')}
              className="h-5 w-12 rounded bg-transparent px-0.5 text-center text-[11px] font-semibold tabular-nums text-[#e4e4e7] outline-none focus:bg-[#26262b]"
            />
            <span className="text-[#52525b]">×</span>
            <input
              aria-label="SVG height in pixels"
              type="number"
              min="294"
              max="10000"
              step="100"
              value={canvasSizeDraft.height}
              onChange={(event) => handleCanvasSizeChange('height', event.target.value)}
              onBlur={() => normalizeCanvasSizeDraft('height')}
              className="h-5 w-12 rounded bg-transparent px-0.5 text-center text-[11px] font-semibold tabular-nums text-[#e4e4e7] outline-none focus:bg-[#26262b]"
            />
            <span className="text-[#71717a]">px</span>
          </label>

          <ToolDivider />

          <button
            type="button"
            onClick={() => {
              setFullEdit((enabled) => {
                if (enabled) clearSelectedSvgElement();
                return !enabled;
              });
            }}
            aria-pressed={fullEdit}
            className={`${textBtnClass} ${fullEdit ? activeBtnClass : ''}`}
            title={fullEdit ? 'Full Edit ON: move/edit any SVG element inside the plot' : 'Normal mode: only text & legend can be moved/edited. Click to unlock Full Edit.'}
          >
            {fullEdit ? <Unlock size={13} className="text-white" /> : <Lock size={13} className="text-[#71717a]" />}
            <span>Full Edit</span>
          </button>

          <button
            type="button"
            onClick={() => setIsExportPreview((preview) => !preview)}
            aria-pressed={isExportPreview}
            className={`${textBtnClass} ${isExportPreview ? activeBtnClass : ''}`}
            title={isExportPreview ? 'Return to editing' : 'Preview exported SVG'}
          >
            <Eye size={13} />
            <span>{isExportPreview ? 'Edit' : 'Preview'}</span>
          </button>

          <button
            type="button"
            onClick={downloadSvg}
            className="inline-flex h-[28px] shrink-0 items-center gap-1.5 rounded-[5px] border border-[#3f3f46] bg-[#e4e4e7] px-3 text-[11.5px] font-semibold text-[#111113] transition-colors hover:bg-white"
            title="Export combined figure as SVG"
          >
            <Download size={13} />
            <span>Export SVG</span>
          </button>
        </div>
      </header>

      {/* ═══ FIXED SINGLE-ROW OPERATIONS BAR (no wrapping/resize on selection) ═══ */}
      {!isExportPreview && (
        <div
          role="toolbar"
          aria-label="Canvas operations toolbar"
          className="plot-editor-toolbar-scroll flex h-[42px] shrink-0 flex-nowrap items-center gap-1.5 overflow-x-auto whitespace-nowrap bg-[#181818] px-3"
        >
          {/* Insert controls (always available) */}
          <CombineListSelect
            label="Choose plot to add"
            placeholder="Select plot…"
            value={selectedPlotId.startsWith('placed:') ? '' : selectedPlotId}
            options={availablePlots.map((plot, index) => {
              const id = String(plot.id || getPlotSource(plot));
              return { value: id, label: plot.title || `Plot ${index + 1}` };
            })}
            onChange={setSelectedPlotId}
            className="w-56"
          />
          <button
            type="button"
            onClick={addPlot}
            disabled={!selectedPlotId || selectedPlotId.startsWith('placed:')}
            className="inline-flex h-[28px] shrink-0 items-center gap-1 rounded-[5px] border border-[#323238] bg-[#232328] px-2.5 text-[11.5px] font-medium text-[#f4f4f5] transition-colors hover:bg-[#2d2d34] disabled:cursor-not-allowed disabled:opacity-40"
            title="Add selected gallery plot"
          >
            <Plus size={12} />
            <span>Add</span>
          </button>
          <button
            type="button"
            onClick={() => uploadInputRef.current?.click()}
            className={`${textBtnClass} shrink-0`}
            title="Upload image or SVG"
          >
            <Upload size={13} />
            <span>Upload</span>
          </button>

          {/* Contextual Inline SVG Element Operations (same header toolbar, no extra modal) */}
          {selectedSvgElementInfo && (
            <>
              <ToolDivider />
              <span className="rounded-[4px] bg-[#26262c] px-1.5 py-0.5 text-[10px] font-semibold uppercase tracking-wider text-[#d4d4d8]">
                {selectedSvgElementInfo.tag}
              </span>
              {selectedSvgElementInfo.isText && (
                <>
                  <input
                    type="text"
                    value={selectedSvgElementInfo.text}
                    onChange={(event) => {
                      const nextText = event.target.value;
                      mutateSelectedSvgElement((el) => {
                        const tspans = el.querySelectorAll('tspan');
                        if (tspans.length === 1) tspans[0].textContent = nextText;
                        else el.textContent = nextText;
                      });
                    }}
                    className="h-[28px] w-48 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2 text-[11.5px] text-[#f4f4f5] outline-none focus:border-[#52525b]"
                    placeholder="Edit SVG text…"
                    aria-label="Edit SVG text"
                  />
                  <div className="flex h-[28px] items-center rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-0.5">
                    <button
                      type="button"
                      onClick={() => mutateSelectedSvgElement((el) => el.setAttribute('font-size', String(Math.max(6, selectedSvgElementInfo.fontSize - 1))))}
                      className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white"
                      title="Decrease font size"
                    >
                      <Minus size={11} />
                    </button>
                    <span className="min-w-7 text-center text-[11px] font-semibold tabular-nums text-[#e4e4e7]">
                      {selectedSvgElementInfo.fontSize}
                    </span>
                    <button
                      type="button"
                      onClick={() => mutateSelectedSvgElement((el) => el.setAttribute('font-size', String(Math.min(120, selectedSvgElementInfo.fontSize + 1))))}
                      className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white"
                      title="Increase font size"
                    >
                      <Plus size={11} />
                    </button>
                  </div>
                  <button
                    type="button"
                    aria-pressed={selectedSvgElementInfo.isBold}
                    onClick={() => mutateSelectedSvgElement((el) => el.setAttribute('font-weight', selectedSvgElementInfo.isBold ? 'normal' : 'bold'))}
                    className={`${iconBtnClass} ${selectedSvgElementInfo.isBold ? activeBtnClass : ''}`}
                    title="Toggle bold"
                  >
                    <Bold size={12} />
                  </button>
                </>
              )}
              <div className="flex h-[28px] items-center gap-1 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2">
                <span className="text-[10px] text-[#71717a]">{selectedSvgElementInfo.isText ? 'Color' : 'Fill'}</span>
                {LEGEND_COLOR_SWATCHES.map((swatch) => (
                  <button
                    key={`inline_svg_fill_${swatch}`}
                    type="button"
                    onClick={() => mutateSelectedSvgElement((el) => {
                      el.setAttribute('fill', swatch);
                      el.style.fill = swatch;
                    })}
                    className={`h-3.5 w-3.5 rounded-full border transition-transform hover:scale-110 ${selectedSvgElementInfo.fill.toLowerCase() === swatch.toLowerCase() ? 'border-white ring-1 ring-white/50' : 'border-white/20'}`}
                    style={{ backgroundColor: swatch }}
                  />
                ))}
                <input
                  type="color"
                  value={selectedSvgElementInfo.fill}
                  onChange={(event) => {
                    const next = event.target.value;
                    mutateSelectedSvgElement((el) => {
                      el.setAttribute('fill', next);
                      el.style.fill = next;
                    });
                  }}
                  className="h-4 w-4 cursor-pointer rounded border-0 bg-transparent p-0"
                  title="Custom fill/text color"
                />
              </div>
              {!selectedSvgElementInfo.isText && (
                <div className="flex h-[28px] items-center gap-1 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2">
                  <span className="text-[10px] text-[#71717a]">Stroke</span>
                  <input
                    type="color"
                    value={selectedSvgElementInfo.stroke}
                    onChange={(event) => {
                      const next = event.target.value;
                      mutateSelectedSvgElement((el) => {
                        el.setAttribute('stroke', next);
                        el.style.stroke = next;
                      });
                    }}
                    className="h-4 w-4 cursor-pointer rounded border-0 bg-transparent p-0"
                    title="Custom stroke color"
                  />
                </div>
              )}
              <div className="flex h-[28px] items-center rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-0.5" title="Resize selected SVG element">
                <button
                  type="button"
                  onClick={() => mutateSelectedSvgElement((el) => setSvgScale(el, Math.max(0.2, (selectedSvgElementInfo.scale || 1) - 0.1)))}
                  className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white"
                  title="Shrink element"
                >
                  <Minus size={11} />
                </button>
                <span className="min-w-9 text-center text-[11px] font-semibold tabular-nums text-[#e4e4e7]">
                  {Math.round((selectedSvgElementInfo.scale || 1) * 100)}%
                </span>
                <button
                  type="button"
                  onClick={() => mutateSelectedSvgElement((el) => setSvgScale(el, Math.min(5, (selectedSvgElementInfo.scale || 1) + 0.1)))}
                  className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white"
                  title="Enlarge element"
                >
                  <Plus size={11} />
                </button>
              </div>
              <div className="flex h-[28px] items-center gap-1.5 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2" title="Element opacity">
                <span className="text-[10px] text-[#71717a]">Opacity</span>
                <input
                  type="range"
                  min={0.05}
                  max={1}
                  step={0.05}
                  value={selectedSvgElementInfo.opacity ?? 1}
                  onChange={(event) => {
                    const next = event.target.value;
                    mutateSelectedSvgElement((el) => {
                      el.setAttribute('opacity', next);
                      el.style.opacity = next;
                    });
                  }}
                  className="h-1 w-14 cursor-pointer accent-[#e4e4e7]"
                  aria-label="SVG element opacity"
                />
              </div>
              {selectedSvgElementInfo.canSplit && (
                <button
                  type="button"
                  onClick={() => {
                    const el = selectedSvgElRef.current;
                    const root = selectedSvgRootRef.current;
                    const plotId = selectedSvgPlotIdRef.current;
                    if (!el || !root || !plotId) return;
                    const parts = splitCompoundPathElement(el);
                    if (parts.length > 0) {
                      clearSelectedSvgElement();
                      commitInlineSvgUpdate(plotId, root);
                    }
                  }}
                  className={`${iconBtnClass} gap-1 px-2 text-[10.5px] font-medium`}
                  title="Cut compound path into separate editable shapes"
                >
                  <Scissors size={12} />
                  <span>Split</span>
                </button>
              )}
              <button
                type="button"
                onClick={() => mutateSelectedSvgElement((el) => setSvgTranslate(el, 0, 0))}
                className={iconBtnClass}
                title="Reset element position"
              >
                <Move size={12} />
              </button>
              <button
                type="button"
                onClick={() => {
                  const el = selectedSvgElRef.current;
                  const root = selectedSvgRootRef.current;
                  const plotId = selectedSvgPlotIdRef.current;
                  if (!el || !root || !plotId) return;
                  el.remove();
                  clearSelectedSvgElement();
                  commitInlineSvgUpdate(plotId, root);
                }}
                className={iconBtnClass}
                title="Delete selected SVG element"
              >
                <Trash2 size={12} />
              </button>
              <button
                type="button"
                onClick={clearSelectedSvgElement}
                className={iconBtnClass}
                title="Done editing element"
              >
                <X size={13} />
              </button>
            </>
          )}

          {/* Text button beside Text Box Operations (always open in editor header) */}
          <ToolDivider />
          <div className="flex shrink-0 flex-nowrap items-center gap-1.5">
            <button
              type="button"
              onClick={addNote}
              className={`${textBtnClass} shrink-0`}
              title="Add a text box"
            >
              <Type size={13} />
              <span>Text</span>
            </button>
            <div className={`flex shrink-0 flex-nowrap items-center gap-1.5 transition-opacity ${selectedNote ? 'opacity-100' : 'opacity-65 hover:opacity-100'}`}>
            <CombineListSelect
              label="Text font family"
              value={selectedNote?.fontFamily || 'Arial, sans-serif'}
              options={TEXT_FONT_OPTIONS}
              onChange={(fontFamily) => {
                if (selectedNote) updateNoteStyle(selectedNote.id, { fontFamily });
              }}
              className="w-32"
            />
            <div className="flex h-[28px] items-center rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-0.5">
              <button
                type="button"
                aria-label="Decrease font size"
                disabled={!selectedNote}
                onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { fontSize: Math.max(10, (Number(selectedNote.fontSize) || 20) - 2) })}
                className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white disabled:cursor-not-allowed disabled:opacity-40"
              >
                <Minus size={11} />
              </button>
              <input
                aria-label="Text font size"
                type="number"
                min="10"
                max="96"
                disabled={!selectedNote}
                value={Number(selectedNote?.fontSize) || 20}
                onChange={(event) => selectedNote && updateNoteStyle(selectedNote.id, { fontSize: Math.max(10, Math.min(96, Number(event.target.value) || 20)) })}
                className="h-5 w-9 bg-transparent text-center text-[11px] font-semibold tabular-nums text-[#e4e4e7] outline-none disabled:cursor-not-allowed"
              />
              <button
                type="button"
                aria-label="Increase font size"
                disabled={!selectedNote}
                onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { fontSize: Math.min(96, (Number(selectedNote.fontSize) || 20) + 2) })}
                className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white disabled:cursor-not-allowed disabled:opacity-40"
              >
                <Plus size={11} />
              </button>
            </div>
            <div className="flex items-center gap-0.5 rounded-[5px] border border-[#2a2a2e] bg-[#121214] p-0.5">
              <button
                type="button"
                aria-label="Bold"
                disabled={!selectedNote}
                aria-pressed={selectedNote?.fontWeight === 'bold'}
                onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { fontWeight: selectedNote.fontWeight === 'bold' ? 'normal' : 'bold' })}
                className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors disabled:cursor-not-allowed disabled:opacity-40 ${selectedNote?.fontWeight === 'bold' ? activeBtnClass : 'text-[#a1a1aa] hover:bg-[#242429] hover:text-white'}`}
              >
                <Bold size={12} />
              </button>
              <button
                type="button"
                aria-label="Italic"
                disabled={!selectedNote}
                aria-pressed={selectedNote?.fontStyle === 'italic'}
                onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { fontStyle: selectedNote.fontStyle === 'italic' ? 'normal' : 'italic' })}
                className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors disabled:cursor-not-allowed disabled:opacity-40 ${selectedNote?.fontStyle === 'italic' ? activeBtnClass : 'text-[#a1a1aa] hover:bg-[#242429] hover:text-white'}`}
              >
                <Italic size={12} />
              </button>
              <button
                type="button"
                aria-label="Underline"
                disabled={!selectedNote}
                aria-pressed={selectedNote?.textDecoration === 'underline'}
                onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { textDecoration: selectedNote.textDecoration === 'underline' ? 'none' : 'underline' })}
                className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors disabled:cursor-not-allowed disabled:opacity-40 ${selectedNote?.textDecoration === 'underline' ? activeBtnClass : 'text-[#a1a1aa] hover:bg-[#242429] hover:text-white'}`}
              >
                <Underline size={12} />
              </button>
            </div>
            <div className="flex items-center gap-0.5 rounded-[5px] border border-[#2a2a2e] bg-[#121214] p-0.5">
              {[
                { value: 'left', icon: AlignLeft, label: 'Align left' },
                { value: 'center', icon: AlignCenter, label: 'Align center' },
                { value: 'right', icon: AlignRight, label: 'Align right' }
              ].map(({ value, icon: AlignIcon, label }) => (
                <button
                  key={value}
                  type="button"
                  aria-label={label}
                  disabled={!selectedNote}
                  aria-pressed={(selectedNote?.textAlign || 'left') === value}
                  onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { textAlign: value })}
                  className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors disabled:cursor-not-allowed disabled:opacity-40 ${(selectedNote?.textAlign || 'left') === value ? activeBtnClass : 'text-[#a1a1aa] hover:bg-[#242429] hover:text-white'}`}
                >
                  <AlignIcon size={12} />
                </button>
              ))}
            </div>
            <div className="flex h-[28px] items-center gap-1 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2">
              <span className="text-[10px] text-[#71717a]">A</span>
              {TEXT_COLOR_SWATCHES.map((swatch) => (
                <button
                  key={`text_color_${swatch}`}
                  type="button"
                  disabled={!selectedNote}
                  aria-label={`Text color ${swatch}`}
                  onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { color: swatch })}
                  className={`h-3.5 w-3.5 rounded-full border transition-transform hover:scale-110 disabled:cursor-not-allowed ${selectedNote?.color === swatch ? 'border-white ring-1 ring-white/50' : 'border-white/20'}`}
                  style={{ backgroundColor: swatch }}
                />
              ))}
              <input
                aria-label="Custom text color"
                type="color"
                disabled={!selectedNote}
                value={/^#[0-9a-f]{6}$/i.test(String(selectedNote?.color || '')) ? selectedNote.color : '#111827'}
                onChange={(event) => selectedNote && updateNoteStyle(selectedNote.id, { color: event.target.value })}
                className="h-4 w-4 cursor-pointer rounded border-0 bg-transparent p-0 disabled:cursor-not-allowed"
              />
            </div>
            <div className="flex h-[28px] items-center gap-1 rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-2">
              <span className="text-[10px] text-[#71717a]">Fill</span>
              {TEXT_BG_SWATCHES.map((swatch) => (
                <button
                  key={`text_bg_${swatch}`}
                  type="button"
                  disabled={!selectedNote}
                  aria-label={swatch === 'transparent' ? 'Transparent background' : `Fill color ${swatch}`}
                  onClick={() => selectedNote && updateNoteStyle(selectedNote.id, { backgroundColor: swatch })}
                  className={`h-3.5 w-3.5 rounded-[3px] border transition-transform hover:scale-110 disabled:cursor-not-allowed ${(selectedNote?.backgroundColor || 'transparent') === swatch ? 'border-white ring-1 ring-white/50' : 'border-white/20'}`}
                  style={swatch === 'transparent'
                    ? { backgroundImage: 'linear-gradient(135deg, #27272a 45%, #ef4444 45%, #ef4444 55%, #27272a 55%)' }
                    : { backgroundColor: swatch }}
                />
              ))}
              <input
                aria-label="Custom fill color"
                type="color"
                disabled={!selectedNote}
                value={/^#[0-9a-f]{6}$/i.test(String(selectedNote?.backgroundColor || '')) ? selectedNote.backgroundColor : '#ffffff'}
                onChange={(event) => selectedNote && updateNoteStyle(selectedNote.id, { backgroundColor: event.target.value })}
                className="h-4 w-4 cursor-pointer rounded border-0 bg-transparent p-0 disabled:cursor-not-allowed"
              />
            </div>
            <button type="button" disabled={!selectedNote} onClick={duplicateSelectedNote} className={`${iconBtnClass} disabled:cursor-not-allowed disabled:opacity-40`} title="Duplicate text box">
              <Copy size={13} />
            </button>
            <button type="button" disabled={!selectedNote} onClick={deleteSelected} className={`${iconBtnClass} disabled:cursor-not-allowed disabled:opacity-40`} title="Delete text box">
              <Trash2 size={13} />
            </button>
            </div>
          </div>

          {/* Legend & Elements beside Legend / Sign Operations (always open directly after Text) */}
          <ToolDivider />
          <div className="flex shrink-0 flex-nowrap items-center gap-1.5">
            <button
              type="button"
              onClick={() => addLegend()}
              className={`${textBtnClass} shrink-0`}
              title="Add a legend symbol & label"
            >
              <span className="inline-block h-2.5 w-2.5 rounded-full bg-[#a1a1aa]" aria-hidden="true" />
              <span>Legend</span>
            </button>
            <CombineListSelect
              label="Add data science element"
              placeholder="Elements…"
              value=""
              options={DATA_SCIENCE_ELEMENTS.map((item) => ({
                value: item.label,
                label: item.label,
                ...(item.symbol ? { symbol: item.symbol } : {}),
                ...(item.color ? { color: elementColors[item.label] || item.color } : {})
              }))}
              onOptionColorChange={(label, color) => setElementColors((prev) => ({ ...prev, [label]: color }))}
              onChange={addSciElement}
              className="w-40"
            />
            <div className={`flex flex-nowrap items-center gap-1.5 transition-opacity ${selectedLegend ? 'opacity-100' : 'opacity-80 hover:opacity-100'}`}>
            <div className="flex h-[28px] items-center rounded-[5px] border border-[#2a2a2e] bg-[#121214] px-0.5">
              <button
                type="button"
                aria-label="Decrease legend font size"
                disabled={!selectedLegend}
                onClick={() => selectedLegend && updateLegend(selectedLegend.id, { fontSize: Math.max(10, (Number(selectedLegend.fontSize) || 15) - 1) })}
                className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white disabled:cursor-not-allowed disabled:opacity-40"
              >
                <Minus size={11} />
              </button>
              <span className="min-w-7 text-center text-[11px] font-semibold tabular-nums text-[#e4e4e7]">
                {Number(selectedLegend?.fontSize) || 15}
              </span>
              <button
                type="button"
                aria-label="Increase legend font size"
                disabled={!selectedLegend}
                onClick={() => selectedLegend && updateLegend(selectedLegend.id, { fontSize: Math.min(48, (Number(selectedLegend.fontSize) || 15) + 1) })}
                className="inline-flex h-6 w-6 items-center justify-center rounded text-[#a1a1aa] hover:bg-[#242429] hover:text-white disabled:cursor-not-allowed disabled:opacity-40"
              >
                <Plus size={11} />
              </button>
            </div>
            <input
              aria-label="Legend label color"
              type="color"
              disabled={!selectedLegend}
              value={/^#[0-9a-f]{6}$/i.test(String(selectedLegend?.textColor || '')) ? selectedLegend.textColor : '#111827'}
              onChange={(event) => selectedLegend && updateLegend(selectedLegend.id, { textColor: event.target.value })}
              className="h-6 w-6 cursor-pointer rounded border border-[#2a2a2e] bg-[#121214] p-0.5 disabled:cursor-not-allowed"
              title="Label text color"
            />
            <button type="button" disabled={!selectedLegend} onClick={duplicateSelectedLegend} className={`${iconBtnClass} disabled:cursor-not-allowed disabled:opacity-40`} title="Duplicate legend item">
              <Copy size={13} />
            </button>
            <button type="button" disabled={!selectedLegend} onClick={deleteSelected} className={`${iconBtnClass} disabled:cursor-not-allowed disabled:opacity-40`} title="Delete legend item">
              <Trash2 size={13} />
            </button>
            </div>
          </div>
        </div>
      )}
      </div>
      {rightSidebar && (
        <div className="flex w-[80px] shrink-0 items-center justify-center border-l border-[#242428] bg-[#181818]">
          {typeof onApplyPreview === 'function' && (
            <button
              type="button"
              onClick={onApplyPreview}
              disabled={isApplyingPreview}
              aria-label="Apply plot editor changes"
              title={isApplyingPreview ? 'Applying changes' : 'Apply plot editor changes'}
              className={`flex h-full w-full flex-col items-center justify-center gap-1.5 px-1 text-center transition-colors disabled:cursor-not-allowed disabled:opacity-50 ${isApplyingPreview ? 'bg-white/[0.12] text-cyan-400' : 'bg-transparent text-[#d4d4d8] hover:bg-white/[0.06] hover:text-white'}`}
            >
              {isApplyingPreview ? <RefreshCw size={20} className="animate-spin" /> : <Play size={20} />}
              <span className="text-[10.5px] font-semibold leading-none">Apply</span>
            </button>
          )}
        </div>
      )}
      </div>

      {/* ═══ CENTERED CANVA-STYLE ARTBOARD WORKSPACE (+ OPTIONAL RIGHT TOOL SIDEBAR BELOW ALL HEADERS) ═══ */}
      <div className="flex min-h-0 flex-1 overflow-hidden">
      <main
        ref={canvasViewportRef}
        onPointerDown={(event) => {
          if (event.target === event.currentTarget || event.target === svgRef.current) {
            setSelectedPlotId('');
            setSelectedNoteId('');
            setSelectedLegendId('');
            clearSelectedSvgElement();
          }
        }}
        className="relative flex min-h-0 flex-1 items-center justify-center overflow-hidden bg-transparent p-5"
      >
        {/* Draggable floating plot tools list beside the selected plot */}
        {!isExportPreview && selectedPlot && !selectedSvgElementInfo && (() => {
          const vpW = viewportSize.width || 900;
          const vpH = viewportSize.height || 600;
          const panelW = 54;
          const panelH = 296;
          const artboardLeft = (vpW - artboardDisplaySize.width) / 2;
          const artboardTop = (vpH - artboardDisplaySize.height) / 2;
          const scale = artboardDisplaySize.scale || 1;
          const plotScreenRight = artboardLeft + (selectedPlot.x + selectedPlot.width) * scale;
          const plotScreenLeft = artboardLeft + selectedPlot.x * scale;
          const plotScreenTop = artboardTop + selectedPlot.y * scale;
          const defaultLeft = plotScreenRight + 10 + panelW <= vpW - 8
            ? plotScreenRight + 10
            : Math.max(8, plotScreenLeft - panelW - 10);
          const defaultTop = Math.max(8, Math.min(vpH - panelH - 8, plotScreenTop));
          const left = floatingToolsPos ? Math.max(8, Math.min(vpW - panelW - 8, floatingToolsPos.x)) : defaultLeft;
          const top = floatingToolsPos ? Math.max(8, Math.min(vpH - panelH - 8, floatingToolsPos.y)) : defaultTop;

          const startFloatingDrag = (event) => {
            if (event.button !== 0) return;
            event.preventDefault();
            event.stopPropagation();
            const startX = event.clientX;
            const startY = event.clientY;
            const originX = left;
            const originY = top;
            const onMove = (moveEvent) => {
              const nextX = Math.max(8, Math.min(vpW - panelW - 8, originX + (moveEvent.clientX - startX)));
              const nextY = Math.max(8, Math.min(vpH - panelH - 8, originY + (moveEvent.clientY - startY)));
              floatingToolsPosRef.current = { x: nextX, y: nextY };
              setFloatingToolsPos({ x: nextX, y: nextY });
            };
            const onUp = () => {
              floatingDragRef.current = null;
              window.removeEventListener('pointermove', onMove);
              window.removeEventListener('pointerup', onUp);
            };
            floatingDragRef.current = true;
            window.addEventListener('pointermove', onMove);
            window.addEventListener('pointerup', onUp);
          };

          return (
            <div
              onPointerDown={(event) => event.stopPropagation()}
              style={{ left: Math.round(left), top: Math.round(top), width: panelW }}
              className="absolute z-[40] flex flex-col items-center gap-1 rounded-[8px] border border-[#2a2a2e] bg-[#181818]/95 p-1.5 shadow-[0_12px_28px_rgba(0,0,0,0.55)] backdrop-blur-sm"
            >
              <button
                type="button"
                onPointerDown={startFloatingDrag}
                className="flex w-full cursor-grab items-center justify-center gap-0.5 rounded-[4px] py-0.5 text-[9px] font-semibold uppercase tracking-wider text-[#8a8a92] hover:bg-[#242429] hover:text-[#e4e4e7] active:cursor-grabbing"
                title="Drag plot tools"
              >
                <GripVertical size={11} />
                <span>Plot</span>
              </button>
              <button type="button" aria-label="Zoom in plot" onClick={() => changeSelectedPlotZoom(0.1)} className={iconBtnClass} title="Zoom in">
                <Plus size={12} />
              </button>
              <span className="text-[9.5px] font-semibold tabular-nums text-[#a1a1aa]">{Math.round(selectedPlotZoom * 100)}%</span>
              <button type="button" aria-label="Zoom out plot" onClick={() => changeSelectedPlotZoom(-0.1)} className={iconBtnClass} title="Zoom out">
                <Minus size={12} />
              </button>
              <span className="my-0.5 h-px w-6 bg-[#2a2a2e]" />
              <button
                type="button"
                aria-pressed={lockAspectRatio}
                onClick={() => setLockAspectRatio((prev) => !prev)}
                className={`${iconBtnClass} ${lockAspectRatio ? activeBtnClass : ''}`}
                title={lockAspectRatio ? 'Aspect ratio locked' : 'Free resize enabled'}
              >
                {lockAspectRatio ? <Lock size={12} /> : <Unlock size={12} />}
              </button>
              <button type="button" onClick={() => alignSelectedPlot('horizontal')} className={iconBtnClass} title="Center horizontally">
                <AlignCenterHorizontal size={12} />
              </button>
              <button type="button" onClick={() => alignSelectedPlot('vertical')} className={iconBtnClass} title="Center vertically">
                <AlignCenterVertical size={12} />
              </button>
              <button type="button" onClick={() => moveSelectedPlotLayer('forward')} className={iconBtnClass} title="Bring forward">
                <ArrowUp size={12} />
              </button>
              <button type="button" onClick={() => moveSelectedPlotLayer('backward')} className={iconBtnClass} title="Send backward">
                <ArrowDown size={12} />
              </button>
              <button type="button" onClick={duplicateSelectedPlot} className={iconBtnClass} title="Duplicate plot">
                <Copy size={12} />
              </button>
              <button type="button" onClick={deleteSelected} className={iconBtnClass} title="Delete plot">
                <Trash2 size={12} />
              </button>
            </div>
          );
        })()}
        <div
          className="relative shadow-[0_20px_60px_rgba(0,0,0,0.65)] ring-1 ring-white/[0.08]"
          style={{
            width: `${artboardDisplaySize.width}px`,
            height: `${artboardDisplaySize.height}px`
          }}
        >
          <svg
            ref={svgRef}
            width="100%"
            height="100%"
            preserveAspectRatio="xMidYMid meet"
            onPointerDown={(event) => {
              if (event.target === svgRef.current || event.target.getAttribute('data-canvas-bg') === 'true') {
                setSelectedPlotId('');
                setSelectedNoteId('');
                setSelectedLegendId('');
                clearSelectedSvgElement();
              }
            }}
            className={`block h-full w-full ${isExportPreview ? '' : 'touch-none'}`}
            viewBox={`0 0 ${canvasWidth} ${canvasHeight}`}
          >
            <rect data-canvas-bg="true" x="0" y="0" width={canvasWidth} height={canvasHeight} fill="#ffffff" />

            {/* Placed Plots with inline SVG editing & Canva-style move/resize handles */}
            {placedPlots.map((plot) => {
              const isSelected = selectedPlotId === `placed:${plot.id}`;
              const isSvg = isEditableSvgSource(plot.source);
              return (
                <g
                  key={plot.id}
                  onPointerDown={isSvg ? undefined : (event) => startDrag(event, 'plot', plot.id)}
                  onKeyDown={(event) => nudgeElement(event, 'plot', plot.id)}
                  tabIndex={isExportPreview ? undefined : 0}
                  aria-label={`Plot: ${plot.title || 'selected plot'}`}
                  className={isExportPreview ? '' : (isSvg ? 'outline-none' : 'cursor-move outline-none')}
                >
                  {isSvg ? (
                    <InlineSvgPlot
                      plot={plot}
                      isExportPreview={isExportPreview}
                      fullEdit={fullEdit}
                      registerSvgNode={(id, node) => {
                        if (node) svgNodesRef.current.set(id, node);
                        else svgNodesRef.current.delete(id);
                      }}
                      onPlotBackgroundPointerDown={(event, id) => {
                        clearSelectedSvgElement();
                        startDrag(event, 'plot', id);
                      }}
                      onElementSelect={(plotId, el, svgRoot, info) => {
                        if (selectedSvgElRef.current && selectedSvgElRef.current !== el) {
                          clearSvgElementOutline(selectedSvgElRef.current);
                        }
                        selectedSvgElRef.current = el;
                        selectedSvgRootRef.current = svgRoot;
                        selectedSvgPlotIdRef.current = plotId;
                        setSelectedNoteId('');
                        setSelectedLegendId('');
                        setSelectedPlotId(`placed:${plotId}`);
                        setSelectedSvgElementInfo(info);
                      }}
                      onCommitSource={(plotId, nextUrl) => {
                        setPlacedPlots((items) => items.map((item) => item.id === plotId ? { ...item, source: nextUrl } : item));
                      }}
                    />
                  ) : (
                    <image href={plot.source} x={plot.x} y={plot.y} width={plot.width} height={plot.height} preserveAspectRatio="xMidYMid meet" />
                  )}
                  {!isExportPreview && (
                    <>
                      <rect
                        x={plot.x}
                        y={plot.y}
                        width={plot.width}
                        height={plot.height}
                        fill="transparent"
                        stroke={isSelected ? '#3f3f46' : 'rgba(113,113,122,0.18)'}
                        strokeWidth={isSelected ? strokeUnit * 1.3 : strokeUnit * 0.7}
                        pointerEvents="none"
                      />
                      {/* Move pill directly above plot so multiple SVG plots are always easy to drag */}
                      <g
                        onPointerDown={(event) => {
                          clearSelectedSvgElement();
                          startDrag(event, 'plot', plot.id);
                        }}
                        tabIndex={0}
                        role="button"
                        aria-label={`Move plot ${plot.title || ''}`}
                        className="cursor-move outline-none"
                      >
                        <rect
                          x={plot.x + plot.width / 2 - 20 * handleScale}
                          y={plot.y - 22 * handleScale}
                          width={40 * handleScale}
                          height={16 * handleScale}
                          rx={8 * handleScale}
                          fill={isSelected ? '#27272a' : '#52525b'}
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 0.7}
                        />
                        <foreignObject x={plot.x + plot.width / 2 - 8 * handleScale} y={plot.y - 20 * handleScale} width={16 * handleScale} height={12 * handleScale} style={{ pointerEvents: 'none' }}>
                          <span xmlns="http://www.w3.org/1999/xhtml" className="flex h-full w-full items-center justify-center text-white">
                            <Move size={Math.max(9, Math.round(10 * handleScale))} />
                          </span>
                        </foreignObject>
                      </g>
                      {isSelected && [
                        { key: 'nw', cx: plot.x, cy: plot.y, cursor: 'cursor-nwse-resize' },
                        { key: 'ne', cx: plot.x + plot.width, cy: plot.y, cursor: 'cursor-nesw-resize' },
                        { key: 'sw', cx: plot.x, cy: plot.y + plot.height, cursor: 'cursor-nesw-resize' },
                        { key: 'se', cx: plot.x + plot.width, cy: plot.y + plot.height, cursor: 'cursor-nwse-resize' }
                      ].map((h) => (
                        <circle
                          key={`${plot.id}_handle_${h.key}`}
                          cx={h.cx}
                          cy={h.cy}
                          r={cornerRadius}
                          fill="#ffffff"
                          stroke="#27272a"
                          strokeWidth={strokeUnit * 1.1}
                          onPointerDown={(event) => startPlotResize(event, plot.id, h.key)}
                          className={h.cursor}
                        />
                      ))}
                      {/* Always-visible delete (×) button for plot */}
                      <g
                        role="button"
                        aria-label={`Remove plot ${plot.title || ''}`}
                        className="cursor-pointer"
                        onPointerDown={(event) => {
                          event.preventDefault();
                          event.stopPropagation();
                        }}
                        onClick={(event) => {
                          event.preventDefault();
                          event.stopPropagation();
                          setPlacedPlots((items) => items.filter((item) => item.id !== plot.id));
                          if (selectedPlotId === `placed:${plot.id}`) setSelectedPlotId('');
                        }}
                      >
                        <circle
                          cx={plot.x + plot.width - 10 * handleScale}
                          cy={plot.y - 14 * handleScale}
                          r={9 * handleScale}
                          fill="#27272a"
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 0.85}
                        />
                        <path
                          d={`M${plot.x + plot.width - 13.2 * handleScale} ${plot.y - 17.2 * handleScale} L${plot.x + plot.width - 6.8 * handleScale} ${plot.y - 10.8 * handleScale} M${plot.x + plot.width - 6.8 * handleScale} ${plot.y - 17.2 * handleScale} L${plot.x + plot.width - 13.2 * handleScale} ${plot.y - 10.8 * handleScale}`}
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 1.15}
                          strokeLinecap="round"
                        />
                      </g>
                    </>
                  )}
                  <title>{plot.title}</title>
                </g>
              );
            })}

            {/* Text Boxes with Canva-style corner & side resize handles */}
            {notes.map((note) => {
              const boxWidth = note.width || 240;
              const boxHeight = note.height || 76;
              const fontSize = Number(note.fontSize) || 20;
              const lineHeight = Math.round(fontSize * 1.25);
              const align = note.textAlign || 'left';
              const textAnchor = align === 'center' ? 'middle' : (align === 'right' ? 'end' : 'start');
              const textX = align === 'center'
                ? note.x + boxWidth / 2
                : (align === 'right' ? note.x + boxWidth - 8 : note.x + 8);
              const textY = note.y + fontSize + 6;
              const isSelected = selectedNoteId === note.id;

              return (
                <g key={note.id}>
                  {isExportPreview ? (
                    <>
                      {note.backgroundColor && note.backgroundColor !== 'transparent' && (
                        <rect x={note.x} y={note.y} width={boxWidth} height={boxHeight} rx="6" fill={note.backgroundColor} />
                      )}
                      <text
                        y={textY}
                        fontFamily={note.fontFamily || 'Arial, sans-serif'}
                        fontSize={fontSize}
                        fontWeight={note.fontWeight || 'normal'}
                        fontStyle={note.fontStyle || 'normal'}
                        textDecoration={note.textDecoration || 'none'}
                        textAnchor={textAnchor}
                        fill={note.color || '#111827'}
                      >
                        {wrapNoteLines(note.text, boxWidth, fontSize).map((line, index) => (
                          <tspan key={`${note.id}_line_${index}`} x={textX} dy={index === 0 ? 0 : lineHeight}>{line}</tspan>
                        ))}
                      </text>
                    </>
                  ) : (
                    <>
                      <rect
                        x={note.x}
                        y={note.y}
                        width={boxWidth}
                        height={boxHeight}
                        rx="4"
                        fill={note.backgroundColor && note.backgroundColor !== 'transparent' ? note.backgroundColor : 'transparent'}
                        stroke={isSelected ? '#3f3f46' : 'rgba(113, 113, 122, 0.35)'}
                        strokeWidth={isSelected ? strokeUnit * 1.25 : strokeUnit * 0.8}
                        strokeDasharray={isSelected ? undefined : `${4 * handleScale} ${3 * handleScale}`}
                      />
                      <foreignObject x={note.x + 8} y={note.y + 8} width={Math.max(40, boxWidth - 16)} height={Math.max(24, boxHeight - 16)}>
                        <textarea
                          xmlns="http://www.w3.org/1999/xhtml"
                          value={note.text}
                          onFocus={() => {
                            setSelectedPlotId('');
                            setSelectedNoteId(note.id);
                          }}
                          onChange={(event) => updateNote(note.id, event.target.value)}
                          onPointerDown={(event) => {
                            event.stopPropagation();
                            setSelectedPlotId('');
                            setSelectedNoteId(note.id);
                          }}
                          style={{
                            fontFamily: note.fontFamily || 'Arial, sans-serif',
                            fontSize: `${fontSize}px`,
                            lineHeight: 1.25,
                            fontWeight: note.fontWeight || 'normal',
                            fontStyle: note.fontStyle || 'normal',
                            textDecoration: note.textDecoration || 'none',
                            textAlign: align,
                            color: note.color || '#111827',
                            '--composition-note-color': note.color || '#111827',
                            backgroundColor: 'transparent'
                          }}
                          className="plot-composition-note-textarea h-full w-full resize-none border-0 bg-transparent p-0 outline-none"
                          aria-label="Canva text box"
                        />
                      </foreignObject>
                      {/* Clean Canva-style move pill above text box */}
                      <g onPointerDown={(event) => startDrag(event, 'note', note.id)} onKeyDown={(event) => nudgeElement(event, 'note', note.id)} tabIndex={0} role="button" aria-label="Move text box" className="cursor-move outline-none">
                        <rect
                          x={note.x + boxWidth / 2 - 18 * handleScale}
                          y={note.y - 22 * handleScale}
                          width={36 * handleScale}
                          height={16 * handleScale}
                          rx={8 * handleScale}
                          fill={isSelected ? '#27272a' : '#52525b'}
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 0.7}
                        />
                        <foreignObject x={note.x + boxWidth / 2 - 8 * handleScale} y={note.y - 20 * handleScale} width={16 * handleScale} height={12 * handleScale} style={{ pointerEvents: 'none' }}>
                          <span xmlns="http://www.w3.org/1999/xhtml" className="flex h-full w-full items-center justify-center text-white">
                            <Move size={Math.max(9, Math.round(10 * handleScale))} />
                          </span>
                        </foreignObject>
                      </g>
                      {/* Always-visible delete (×) button for text box */}
                      <g
                        role="button"
                        aria-label="Delete text box"
                        className="cursor-pointer"
                        onPointerDown={(event) => {
                          event.preventDefault();
                          event.stopPropagation();
                        }}
                        onClick={(event) => {
                          event.preventDefault();
                          event.stopPropagation();
                          setNotes((items) => items.filter((item) => item.id !== note.id));
                          if (selectedNoteId === note.id) setSelectedNoteId('');
                        }}
                      >
                        <circle
                          cx={note.x + boxWidth - 10 * handleScale}
                          cy={note.y - 14 * handleScale}
                          r={8.5 * handleScale}
                          fill="#27272a"
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 0.8}
                        />
                        <path
                          d={`M${note.x + boxWidth - 13 * handleScale} ${note.y - 17 * handleScale} L${note.x + boxWidth - 7 * handleScale} ${note.y - 11 * handleScale} M${note.x + boxWidth - 7 * handleScale} ${note.y - 17 * handleScale} L${note.x + boxWidth - 13 * handleScale} ${note.y - 11 * handleScale}`}
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 1.1}
                          strokeLinecap="round"
                        />
                      </g>
                      {isSelected && (
                        <>
                          {/* 4 corner resize circles */}
                          {[
                            { key: 'nw', cx: note.x, cy: note.y, cursor: 'cursor-nwse-resize' },
                            { key: 'ne', cx: note.x + boxWidth, cy: note.y, cursor: 'cursor-nesw-resize' },
                            { key: 'sw', cx: note.x, cy: note.y + boxHeight, cursor: 'cursor-nesw-resize' },
                            { key: 'se', cx: note.x + boxWidth, cy: note.y + boxHeight, cursor: 'cursor-nwse-resize' }
                          ].map((h) => (
                            <circle
                              key={`${note.id}_corner_${h.key}`}
                              cx={h.cx}
                              cy={h.cy}
                              r={cornerRadius * 0.9}
                              fill="#ffffff"
                              stroke="#27272a"
                              strokeWidth={strokeUnit}
                              onPointerDown={(event) => startNoteResize(event, note.id, h.key)}
                              className={h.cursor}
                            />
                          ))}
                          {/* Left & right side pill handles (Canva text width adjustment) */}
                          {[
                            { key: 'w', x: note.x - 2.5 * handleScale, y: note.y + boxHeight / 2 - 9 * handleScale },
                            { key: 'e', x: note.x + boxWidth - 2.5 * handleScale, y: note.y + boxHeight / 2 - 9 * handleScale }
                          ].map((h) => (
                            <rect
                              key={`${note.id}_side_${h.key}`}
                              x={h.x}
                              y={h.y}
                              width={5 * handleScale}
                              height={18 * handleScale}
                              rx={2.5 * handleScale}
                              fill="#ffffff"
                              stroke="#27272a"
                              strokeWidth={strokeUnit * 0.85}
                              onPointerDown={(event) => startNoteResize(event, note.id, h.key)}
                              className="cursor-ew-resize"
                            />
                          ))}
                        </>
                      )}
                    </>
                  )}
                </g>
              );
            })}

            {/* Custom Legend / Sign Elements */}
            {legends.map((item) => {
              const boxWidth = item.width || 150;
              const boxHeight = item.height || 30;
              const fontSize = Number(item.fontSize) || 15;
              const cy = item.y + boxHeight / 2;
              const cx = item.x + 14;
              const isSelected = selectedLegendId === item.id;

              return (
                <g key={item.id}>
                  {isExportPreview ? (
                    <>
                      {renderLegendSymbolSvg(item.symbol || 'dot', item.color || '#2563eb', cx, cy, 13)}
                      <text
                        x={item.x + 30}
                        y={cy + fontSize * 0.35}
                        fontFamily="Arial, sans-serif"
                        fontSize={fontSize}
                        fill={item.textColor || '#111827'}
                      >
                        {item.label || ''}
                      </text>
                    </>
                  ) : (
                    <>
                      <rect
                        x={item.x}
                        y={item.y}
                        width={boxWidth}
                        height={boxHeight}
                        rx="4"
                        fill="transparent"
                        stroke={isSelected ? '#3f3f46' : 'rgba(113, 113, 122, 0.25)'}
                        strokeWidth={isSelected ? strokeUnit * 1.15 : strokeUnit * 0.7}
                        strokeDasharray={isSelected ? undefined : `${3 * handleScale} ${3 * handleScale}`}
                        onPointerDown={(event) => startDrag(event, 'legend', item.id)}
                        className="cursor-move"
                      />
                      <g
                        onPointerDown={(event) => startDrag(event, 'legend', item.id)}
                        onClick={(event) => {
                          event.stopPropagation();
                          setSelectedLegendId(item.id);
                          setLegendColorPalette({
                            id: item.id,
                            x: Math.max(8, Math.min(window.innerWidth - 208, event.clientX)),
                            y: Math.max(8, Math.min(window.innerHeight - 110, event.clientY + 10))
                          });
                        }}
                        className="cursor-move"
                      >
                        {renderLegendSymbolSvg(item.symbol || 'dot', item.color || '#2563eb', cx, cy, 13)}
                      </g>
                      <foreignObject x={item.x + 28} y={item.y + 3} width={Math.max(40, boxWidth - 34)} height={Math.max(20, boxHeight - 6)}>
                        <input
                          xmlns="http://www.w3.org/1999/xhtml"
                          type="text"
                          value={item.label}
                          onFocus={() => {
                            setSelectedPlotId('');
                            setSelectedNoteId('');
                            setSelectedLegendId(item.id);
                          }}
                          onChange={(event) => updateLegend(item.id, { label: event.target.value })}
                          onPointerDown={(event) => {
                            event.stopPropagation();
                            setSelectedPlotId('');
                            setSelectedNoteId('');
                            setSelectedLegendId(item.id);
                          }}
                          style={{
                            fontFamily: 'Arial, sans-serif',
                            fontSize: `${fontSize}px`,
                            color: item.textColor || '#111827',
                            backgroundColor: 'transparent'
                          }}
                          className="h-full w-full border-0 bg-transparent p-0 outline-none"
                          aria-label="Legend label"
                        />
                      </foreignObject>
                      {/* Always-visible delete (×) button for legend item */}
                      <g
                        role="button"
                        aria-label="Delete legend item"
                        className="cursor-pointer"
                        onPointerDown={(event) => {
                          event.preventDefault();
                          event.stopPropagation();
                        }}
                        onClick={(event) => {
                          event.preventDefault();
                          event.stopPropagation();
                          setLegends((items) => items.filter((entry) => entry.id !== item.id));
                          if (selectedLegendId === item.id) setSelectedLegendId('');
                        }}
                      >
                        <circle
                          cx={item.x + boxWidth - 8 * handleScale}
                          cy={item.y - 11 * handleScale}
                          r={7.5 * handleScale}
                          fill="#27272a"
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 0.75}
                        />
                        <path
                          d={`M${item.x + boxWidth - 10.6 * handleScale} ${item.y - 13.6 * handleScale} L${item.x + boxWidth - 5.4 * handleScale} ${item.y - 8.4 * handleScale} M${item.x + boxWidth - 5.4 * handleScale} ${item.y - 13.6 * handleScale} L${item.x + boxWidth - 10.6 * handleScale} ${item.y - 8.4 * handleScale}`}
                          stroke="#ffffff"
                          strokeWidth={strokeUnit * 1.05}
                          strokeLinecap="round"
                        />
                      </g>
                    </>
                  )}
                </g>
              );
            })}

            {placedPlots.length === 0 && notes.length === 0 && legends.length === 0 && (
              <text x={canvasWidth / 2} y={canvasHeight / 2} textAnchor="middle" fill="#a1a1aa" fontFamily="Arial,sans-serif" fontSize="20" pointerEvents="none">
                Select a plot or upload an image to start your figure
              </text>
            )}

            {/* Snapping alignment guides */}
            {!isExportPreview && alignmentGuides.vertical.map((x, index) => (
              <line key={`vertical-guide-${index}`} x1={x} y1="0" x2={x} y2={canvasHeight} stroke="#71717a" strokeWidth="1" strokeDasharray="4 4" vectorEffect="non-scaling-stroke" pointerEvents="none" />
            ))}
            {!isExportPreview && alignmentGuides.horizontal.map((y, index) => (
              <line key={`horizontal-guide-${index}`} x1="0" y1={y} x2={canvasWidth} y2={y} stroke="#71717a" strokeWidth="1" strokeDasharray="4 4" vectorEffect="non-scaling-stroke" pointerEvents="none" />
            ))}

            {/* Clipping & overlap warnings */}
            {!isExportPreview && clippedPlots.flatMap((plot) => {
              const left = Math.max(0, plot.x);
              const right = Math.min(canvasWidth, plot.x + plot.width);
              const top = Math.max(0, plot.y);
              const bottom = Math.min(canvasHeight, plot.y + plot.height);
              const markers = [];
              if (plot.x < 0 && bottom > top) markers.push(<line key={`${plot.id}-clip-left`} x1="1.5" y1={top} x2="1.5" y2={bottom} stroke="#ef4444" strokeWidth="3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              if (plot.x + plot.width > canvasWidth && bottom > top) markers.push(<line key={`${plot.id}-clip-right`} x1={canvasWidth - 1.5} y1={top} x2={canvasWidth - 1.5} y2={bottom} stroke="#ef4444" strokeWidth="3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              if (plot.y < 0 && right > left) markers.push(<line key={`${plot.id}-clip-top`} x1={left} y1="1.5" x2={right} y2="1.5" stroke="#ef4444" strokeWidth="3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              if (plot.y + plot.height > canvasHeight && right > left) markers.push(<line key={`${plot.id}-clip-bottom`} x1={left} y1={canvasHeight - 1.5} x2={right} y2={canvasHeight - 1.5} stroke="#ef4444" strokeWidth="3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              return markers;
            })}
            {!isExportPreview && plotOverlaps.map((overlap) => (
              <rect
                key={`plot-overlap-${overlap.id}`}
                x={overlap.x}
                y={overlap.y}
                width={overlap.width}
                height={overlap.height}
                fill="rgba(239,68,68,0.12)"
                stroke="#ef4444"
                strokeWidth="2"
                strokeDasharray="5 3"
                vectorEffect="non-scaling-stroke"
                pointerEvents="none"
              />
            ))}
          </svg>
        </div>
      </main>
      {rightSidebar}
      </div>

      <footer className="flex min-h-[30px] shrink-0 items-center justify-between gap-3 border-t border-[#222226] bg-[#141416] px-3 text-[10.5px] text-[#8a8a92]">
        <span>{status || `${placedPlots.length} plot${placedPlots.length === 1 ? '' : 's'} · ${notes.length} text · ${legends.length} legend · ${canvasWidth} × ${canvasHeight} px`}</span>
        {!isExportPreview && (clippedPlots.length > 0 || plotOverlaps.length > 0) && (
          <span className="text-red-400">
            {clippedPlots.length > 0 && `${clippedPlots.length} plot${clippedPlots.length === 1 ? '' : 's'} clipped`}
            {clippedPlots.length > 0 && plotOverlaps.length > 0 && ' · '}
            {plotOverlaps.length > 0 && `${plotOverlaps.length} overlap${plotOverlaps.length === 1 ? '' : 's'}`}
          </span>
        )}
      </footer>
      {legendColorPalette && (() => {
        const activeLegend = legends.find((l) => l.id === legendColorPalette.id);
        if (!activeLegend) return null;
        return createPortal(
          <div
            ref={legendPaletteRef}
            style={{ position: 'fixed', left: legendColorPalette.x, top: legendColorPalette.y, zIndex: 9999 }}
            onPointerDown={(event) => event.stopPropagation()}
            className="flex w-[196px] flex-wrap items-center gap-1.5 rounded-[8px] border border-[#2a2a2e] bg-[#181818] p-2 shadow-[0_14px_32px_rgba(0,0,0,0.65)]"
          >
            {LEGEND_PALETTE_SWATCHES.map((swatch) => (
              <button
                key={`lp_${swatch}`}
                type="button"
                aria-label={`Set legend color ${swatch}`}
                onClick={() => {
                  updateLegend(activeLegend.id, { color: swatch });
                  setLegendColorPalette(null);
                }}
                className={`h-4 w-4 rounded-full border transition-transform hover:scale-110 ${activeLegend.color === swatch ? 'border-white ring-1 ring-white/50' : 'border-white/20'}`}
                style={{ backgroundColor: swatch }}
              />
            ))}
            <input
              type="color"
              aria-label="Custom legend element color"
              value={/^#[0-9a-f]{6}$/i.test(String(activeLegend.color || '')) ? activeLegend.color : '#2563eb'}
              onChange={(event) => updateLegend(activeLegend.id, { color: event.target.value })}
              className="circle-color-picker h-4 w-4"
              title="Custom color"
            />
          </div>,
          document.body
        );
      })()}
    </div>
  );
}
