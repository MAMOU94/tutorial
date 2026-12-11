import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  AlignCenter,
  AlignLeft,
  AlignRight,
  Bold,
  ChevronDown,
  Copy,
  Download,
  Eye,
  Italic,
  Layers,
  Minus,
  Move,
  Plus,
  Trash2,
  Type,
  Underline,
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

const escapeXml = (value) => String(value ?? '').replace(/[&<>"']/g, (character) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;'
}[character]));

const getPlotSource = (plot) => String(plot?.vectorUrl || plot?.url || plot?.base64 || plot?.src || '').trim();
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

const CombineListSelect = ({ value, options, onChange, placeholder, label, className = '' }) => {
  const [isOpen, setIsOpen] = useState(false);
  const rootRef = useRef(null);
  const triggerRef = useRef(null);
  const optionRefs = useRef([]);
  const selected = options.find((option) => option.value === value);

  useEffect(() => {
    const closeOnOutsideClick = (event) => {
      if (!rootRef.current?.contains(event.target)) setIsOpen(false);
    };
    const closeOnEscape = (event) => {
      if (event.key !== 'Escape') return;
      setIsOpen(false);
      triggerRef.current?.focus();
    };
    document.addEventListener('mousedown', closeOnOutsideClick);
    document.addEventListener('keydown', closeOnEscape);
    return () => {
      document.removeEventListener('mousedown', closeOnOutsideClick);
      document.removeEventListener('keydown', closeOnEscape);
    };
  }, []);

  const focusOption = (index) => {
    const targetIndex = (index + options.length) % options.length;
    optionRefs.current[targetIndex]?.focus();
  };

  return (
    <div ref={rootRef} className={`relative min-w-0 ${className}`}>
      <button
        ref={triggerRef}
        type="button"
        className="flex h-[30px] w-full items-center justify-between gap-2 rounded-md bg-[#111111] px-2.5 text-left text-xs text-zinc-300 outline-none transition-colors hover:bg-[#181818] focus-visible:ring-1 focus-visible:ring-white/20"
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
        <ChevronDown size={13} className={`shrink-0 text-slate-400 transition-transform ${isOpen ? 'rotate-180' : ''}`} />
      </button>
      {isOpen && (
        <div role="listbox" aria-label={label} className="absolute left-0 right-0 top-full z-[500] max-h-60 overflow-y-auto rounded-b-md bg-[#111111] py-1 shadow-[0_12px_30px_rgba(0,0,0,0.55)] custom-scrollbar">
          {options.map((option, index) => {
            const isSelected = option.value === value;
            return (
              <button
                key={option.value}
                ref={(node) => { optionRefs.current[index] = node; }}
                type="button"
                role="option"
                aria-selected={isSelected}
                className={`flex h-[34px] w-full items-center px-3 text-left text-[13px] font-normal transition-colors focus:outline-none ${isSelected ? 'bg-white/[0.07] text-zinc-100' : 'text-zinc-300 hover:bg-white/[0.07] hover:text-white'}`}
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
                <span className="truncate">{option.label}</span>
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
};

export default function PlotCompositionCanvas({ plots = [], currentPlot, onClose, embedded = false }) {
  const svgRef = useRef(null);
  const canvasViewportRef = useRef(null);
  const uploadInputRef = useRef(null);
  const [viewportSize, setViewportSize] = useState({ width: 0, height: 0 });
  const [canvasSizeDraft, setCanvasSizeDraft] = useState({ width: '1000', height: '700' });
  const [selectedPlotId, setSelectedPlotId] = useState('');
  const [selectedNoteId, setSelectedNoteId] = useState('');
  const [placedPlots, setPlacedPlots] = useState([]);
  const [notes, setNotes] = useState([]);
  const [isExportPreview, setIsExportPreview] = useState(false);
  const [dragging, setDragging] = useState(null);
  const [alignmentGuides, setAlignmentGuides] = useState({ vertical: [], horizontal: [] });
  const [status, setStatus] = useState('');
  const canvasWidth = Math.max(420, Math.min(10000, Math.round(Number(canvasSizeDraft.width) || DEFAULT_CANVAS_WIDTH)));
  const canvasHeight = Math.max(294, Math.min(10000, Math.round(Number(canvasSizeDraft.height) || DEFAULT_CANVAS_HEIGHT)));
  const horizontalCompensation = viewportSize.width && viewportSize.height
    ? (viewportSize.height / canvasHeight) / (viewportSize.width / canvasWidth)
    : 1;
  const keepPartVisible = (position, itemSize, canvasSize) => Math.max(64 - itemSize, Math.min(canvasSize - 64, position));

  useEffect(() => {
    const viewport = canvasViewportRef.current;
    if (!viewport || typeof ResizeObserver === 'undefined') return undefined;
    const observer = new ResizeObserver(([entry]) => {
      setViewportSize({ width: entry.contentRect.width, height: entry.contentRect.height });
    });
    observer.observe(viewport);
    return () => observer.disconnect();
  }, []);

  const handleCanvasSizeChange = (axis, value) => setCanvasSizeDraft((current) => ({ ...current, [axis]: value }));
  const normalizeCanvasSizeDraft = (axis) => {
    setCanvasSizeDraft((current) => ({
      ...current,
      [axis]: String(axis === 'width' ? canvasWidth : canvasHeight)
    }));
    setPlacedPlots((items) => items.map((plot) => ({
      ...plot,
      x: keepPartVisible(plot.x, plot.width * horizontalCompensation, canvasWidth),
      y: keepPartVisible(plot.y, plot.height, canvasHeight)
    })));
    setNotes((items) => items.map((note) => ({
      ...note,
      x: keepPartVisible(note.x, 240 * horizontalCompensation, canvasWidth),
      y: Math.max(30, Math.min(canvasHeight - 90, note.y))
    })));
  };

  const availablePlots = useMemo(() => {
    const allPlots = [...plots, ...(currentPlot ? [currentPlot] : [])];
    const seen = new Set();
    return allPlots.filter((plot) => {
      const src = getPlotSource(plot);
      const identity = String(plot?.url || plot?.base64 || plot?.src || src).trim();
      if (!src || seen.has(identity) || !/^data:image\//i.test(src) && !/^blob:/i.test(src) && !/^https?:/i.test(src)) return false;
      seen.add(identity);
      return true;
    });
  }, [plots, currentPlot]);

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

  const addPlot = () => {
    const plot = availablePlots.find((item) => String(item.id || getPlotSource(item)) === selectedPlotId);
    if (!plot) return;
    placePlot(getPlotSource(plot), plot.title || `Plot ${placedPlots.length + 1}`, {
      x: canvasWidth / 2,
      y: canvasHeight / 2
    });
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
    setSelectedPlotId(`placed:${id}`);
    setStatus('');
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
      x: Math.min(canvasWidth - 260, 120 + (items.length % 5) * 24),
      y: Math.min(canvasHeight - 100, 100 + (items.length % 5) * 24),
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
      x: keepPartVisible(source.x + 24, (source.width || 240) * horizontalCompensation, canvasWidth),
      y: keepPartVisible(source.y + 24, source.height || 76, canvasHeight)
    }]);
    setSelectedNoteId(id);
  };

  const startDrag = (event, type, id) => {
    if (isExportPreview) return;
    if (event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    event.currentTarget.focus?.();
    svgRef.current?.setPointerCapture?.(event.pointerId);
    const point = getCanvasPoint(event);
    const item = (type === 'plot' ? placedPlots : notes).find((entry) => entry.id === id);
    if (!item) return;
    setDragging({ type, id, offsetX: point.x - item.x, offsetY: point.y - item.y });
    if (type === 'plot') {
      setSelectedNoteId('');
      setSelectedPlotId(`placed:${id}`);
    } else {
      setSelectedPlotId('');
      setSelectedNoteId(id);
    }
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
    const width = (type === 'plot' ? item.width : (item.width || 240)) * horizontalCompensation;
    const height = type === 'plot' ? item.height : (item.height || 76);
    const otherBounds = [
      ...placedPlots.filter((entry) => type !== 'plot' || entry.id !== id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: entry.width * horizontalCompensation, height: entry.height })),
      ...notes.filter((entry) => type !== 'note' || entry.id !== id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: (entry.width || 240) * horizontalCompensation, height: entry.height || 76 }))
    ];
    const verticalTargets = [0, canvasWidth / 2, canvasWidth];
    const horizontalTargets = [0, canvasHeight / 2, canvasHeight];
    otherBounds.forEach((bounds) => {
      verticalTargets.push(bounds.x, bounds.x + bounds.width / 2, bounds.x + bounds.width);
      horizontalTargets.push(bounds.y, bounds.y + bounds.height / 2, bounds.y + bounds.height);
    });
    const findSnap = (position, size, targets, tolerance) => {
      let closest = null;
      [position, position + size / 2, position + size].forEach((anchor) => targets.forEach((target) => {
        const delta = target - anchor;
        if (Math.abs(delta) <= tolerance && (!closest || Math.abs(delta) < Math.abs(closest.delta))) {
          closest = { delta, target };
        }
      }));
      return closest;
    };
    const desiredX = keepPartVisible(item.x + dx * amount, width, canvasWidth);
    const desiredY = keepPartVisible(item.y + dy * amount, height, canvasHeight);
    const snapX = findSnap(desiredX, width, verticalTargets, viewportSize.width ? (8 * canvasWidth) / viewportSize.width : 8);
    const snapY = findSnap(desiredY, height, horizontalTargets, viewportSize.height ? (8 * canvasHeight) / viewportSize.height : 8);
    const snappedX = desiredX + (snapX?.delta || 0);
    const snappedY = desiredY + (snapY?.delta || 0);
    const nextX = keepPartVisible(snappedX, width, canvasWidth);
    const nextY = keepPartVisible(snappedY, height, canvasHeight);
    setAlignmentGuides({
      vertical: snapX && Math.abs(nextX - snappedX) < 0.01 ? [snapX.target] : [],
      horizontal: snapY && Math.abs(nextY - snappedY) < 0.01 ? [snapY.target] : []
    });
    const update = (entries) => entries.map((entry) => entry.id === id
      ? { ...entry, x: nextX, y: nextY }
      : entry);
    if (type === 'plot') setPlacedPlots(update);
    else setNotes(update);
  };

  const startNoteResize = (event, id) => {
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
      startX: point.x,
      startY: point.y,
      startWidth: item.width || 240,
      startHeight: item.height || 76
    });
  };

  const moveDrag = (event) => {
    if (!dragging) return;
    const point = getCanvasPoint(event);
    if (dragging.type === 'note-resize') {
      const nextWidth = Math.max(120, Math.min(canvasWidth - 20, Math.round(dragging.startWidth + (point.x - dragging.startX))));
      const nextHeight = Math.max(44, Math.min(canvasHeight - 20, Math.round(dragging.startHeight + (point.y - dragging.startY))));
      setNotes((items) => items.map((item) => item.id === dragging.id
        ? { ...item, width: nextWidth, height: nextHeight }
        : item));
      setAlignmentGuides({ vertical: [], horizontal: [] });
      return;
    }
    const items = dragging.type === 'plot' ? placedPlots : notes;
    const item = items.find((entry) => entry.id === dragging.id);
    if (!item) return;
    const itemWidth = (dragging.type === 'plot' ? item.width : (item.width || 240)) * horizontalCompensation;
    const itemHeight = dragging.type === 'plot' ? item.height : (item.height || 76);
    const otherBounds = [
      ...placedPlots.filter((entry) => dragging.type !== 'plot' || entry.id !== dragging.id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: entry.width * horizontalCompensation, height: entry.height })),
      ...notes.filter((entry) => dragging.type !== 'note' || entry.id !== dragging.id)
        .map((entry) => ({ x: entry.x, y: entry.y, width: (entry.width || 240) * horizontalCompensation, height: entry.height || 76 }))
    ];
    const verticalTargets = [0, canvasWidth / 2, canvasWidth];
    const horizontalTargets = [0, canvasHeight / 2, canvasHeight];
    otherBounds.forEach((bounds) => {
      verticalTargets.push(bounds.x, bounds.x + bounds.width / 2, bounds.x + bounds.width);
      horizontalTargets.push(bounds.y, bounds.y + bounds.height / 2, bounds.y + bounds.height);
    });
    const toleranceX = viewportSize.width ? (8 * canvasWidth) / viewportSize.width : 8;
    const toleranceY = viewportSize.height ? (8 * canvasHeight) / viewportSize.height : 8;
    const snapAxis = (position, size, targets, tolerance) => {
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
    const snapX = snapAxis(desiredX, itemWidth, verticalTargets, toleranceX);
    const snapY = snapAxis(desiredY, itemHeight, horizontalTargets, toleranceY);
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
    else setNotes(update);
  };

  const stopDrag = () => {
    setDragging(null);
    setAlignmentGuides({ vertical: [], horizontal: [] });
  };

  const updateNote = (id, text) => setNotes((items) => items.map((item) => item.id === id ? { ...item, text } : item));
  const updateNoteStyle = (id, patch) => setNotes((items) => items.map((item) => item.id === id ? { ...item, ...patch } : item));
  const selectedNote = notes.find((item) => item.id === selectedNoteId) || null;
  const selectedPlot = placedPlots.find((item) => `placed:${item.id}` === selectedPlotId) || null;
  const selectedPlotZoom = selectedPlot ? selectedPlot.width / 420 : 1;
  const changeSelectedPlotZoom = (amount) => {
    if (!selectedPlot) return;
    setPlacedPlots((items) => items.map((plot) => {
      if (plot.id !== selectedPlot.id) return plot;
      const zoom = Math.max(0.35, Math.min(3, plot.width / 420 + amount));
      const width = 420 * zoom;
      const height = 294 * zoom;
      const centerX = plot.x + plot.width / 2;
      const centerY = plot.y + plot.height / 2;
      return {
        ...plot,
        width,
        height,
        x: keepPartVisible(centerX - width / 2, width * horizontalCompensation, canvasWidth),
        y: keepPartVisible(centerY - height / 2, height, canvasHeight)
      };
    }));
  };

  const downloadSvg = () => {
    if (placedPlots.length < 2) {
      setStatus('Add at least two plots to combine them.');
      return;
    }
    try {
      const plotMarkup = placedPlots.map((plot) => {
        const source = escapeXml(plot.source);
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
      const svg = `<?xml version="1.0" encoding="UTF-8"?><svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${canvasWidth}px" height="${canvasHeight}px" viewBox="0 0 ${canvasWidth} ${canvasHeight}"><rect width="100%" height="100%" fill="#ffffff"/>${plotMarkup}${noteMarkup}</svg>`;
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

  const visiblePlots = placedPlots;
  const boundaryPlots = placedPlots.filter((plot) => (
    plot.x <= 0 || plot.y <= 0 || plot.x + plot.width >= canvasWidth || plot.y + plot.height >= canvasHeight
  ));
  const plotOverlaps = placedPlots.flatMap((plot, index) => placedPlots.slice(index + 1).flatMap((otherPlot) => {
    const x = Math.max(plot.x, otherPlot.x);
    const y = Math.max(plot.y, otherPlot.y);
    const right = Math.min(plot.x + plot.width, otherPlot.x + otherPlot.width);
    const bottom = Math.min(plot.y + plot.height, otherPlot.y + otherPlot.height);
    return right > x && bottom > y ? [{ x, y, width: right - x, height: bottom - y, id: `${plot.id}-${otherPlot.id}` }] : [];
  }));

  return (
    <div
      className={`${embedded ? 'absolute inset-0 z-[80]' : 'fixed inset-0 z-[300]'} flex flex-col bg-[#0a0a0a] text-slate-100`}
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
      <header className="plot-editor-panel-header flex flex-wrap items-center justify-between gap-2.5 px-3 py-2">
        <div className="flex min-w-0 items-center gap-2.5">
          <span className="inline-flex h-7 w-7 shrink-0 items-center justify-center rounded-lg border border-white/[0.08] bg-[#18181b] text-zinc-300">
            <Layers size={14} />
          </span>
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <h2 className="text-xs font-bold tracking-wide text-slate-100">Combine Plots</h2>
              <span className="rounded-full border border-white/[0.08] bg-[#18181b] px-2 py-0.5 text-[10px] font-medium tabular-nums text-slate-400">
                {placedPlots.length} {placedPlots.length === 1 ? 'plot' : 'plots'}
              </span>
            </div>
            <p className="truncate text-[10px] text-slate-500">Arrange from gallery, files, or clipboard, then export SVG.</p>
          </div>
        </div>

        <div className="flex flex-1 flex-wrap items-center justify-end gap-2">
          <div className="flex flex-wrap items-center gap-1 rounded-lg border border-white/[0.08] bg-[#161618] p-1">
            <CombineListSelect
              label="Choose plot to add"
              placeholder="Select a plot…"
              value={selectedPlotId.startsWith('placed:') ? '' : selectedPlotId}
              options={availablePlots.map((plot, index) => {
                const id = String(plot.id || getPlotSource(plot));
                return { value: id, label: plot.title || `Plot ${index + 1}` };
              })}
              onChange={setSelectedPlotId}
              className="w-40 max-w-48"
            />
            <button
              type="button"
              onClick={addPlot}
              disabled={!selectedPlotId || selectedPlotId.startsWith('placed:')}
              className="inline-flex h-7 items-center gap-1 rounded-md border border-white/[0.08] bg-[#1f1f24] px-2.5 text-[11px] font-semibold text-slate-100 transition-colors hover:border-white/[0.16] hover:bg-[#2a2a30] disabled:cursor-not-allowed disabled:opacity-40"
              title="Add selected gallery plot to canvas"
            >
              <Plus size={12} />
              <span>Add</span>
            </button>
            <div className="mx-0.5 h-4 w-px bg-white/[0.08]" aria-hidden="true" />
            <button
              type="button"
              onClick={() => uploadInputRef.current?.click()}
              className="inline-flex h-7 items-center gap-1 rounded-md px-2 text-[11px] font-medium text-slate-300 transition-colors hover:bg-white/[0.07] hover:text-white"
              title="Upload a plot image or SVG from your device"
            >
              <Upload size={12} />
              <span>Upload</span>
            </button>
            <button
              type="button"
              onClick={addNote}
              className="inline-flex h-7 items-center gap-1 rounded-md px-2 text-[11px] font-medium text-slate-300 transition-colors hover:bg-white/[0.07] hover:text-white"
              title="Add a Canva-style text box to the figure"
            >
              <Type size={12} />
              <span>Text box</span>
            </button>
            <button
              type="button"
              onClick={() => {
                if (selectedPlotId.startsWith('placed:')) {
                  const id = selectedPlotId.replace(/^placed:/, '');
                  setPlacedPlots((items) => items.filter((item) => item.id !== id));
                  setSelectedPlotId('');
                } else if (selectedNoteId) {
                  setNotes((items) => items.filter((item) => item.id !== selectedNoteId));
                  setSelectedNoteId('');
                }
              }}
              disabled={!selectedPlotId.startsWith('placed:') && !selectedNoteId}
              className="inline-flex h-7 items-center gap-1 rounded-md px-2 text-[11px] font-medium text-zinc-300 transition-colors hover:bg-white/[0.07] hover:text-white disabled:cursor-not-allowed disabled:text-slate-500 disabled:opacity-40 disabled:hover:bg-transparent"
              title="Remove selected plot or text box from canvas"
            >
              <Trash2 size={12} />
              <span>Delete</span>
            </button>
          </div>

          <div className="flex flex-wrap items-center gap-1.5 rounded-lg border border-white/[0.08] bg-[#161618] p-1">
            <div className="flex h-7 items-center rounded-md border border-white/[0.08] bg-[#101012] px-0.5" title={selectedPlot ? 'Zoom selected plot' : 'Select a plot to zoom'}>
              <button
                type="button"
                aria-label="Zoom out selected plot"
                disabled={!selectedPlot}
                onClick={() => changeSelectedPlotZoom(-0.1)}
                className="inline-flex h-6 w-6 items-center justify-center rounded text-slate-300 transition-colors hover:bg-white/[0.08] hover:text-white disabled:cursor-not-allowed disabled:opacity-35"
              >
                <Minus size={12} />
              </button>
              <span className="min-w-11 text-center text-[11px] font-medium tabular-nums text-slate-300">
                {selectedPlot ? `${Math.round(selectedPlotZoom * 100)}%` : 'Zoom'}
              </span>
              <button
                type="button"
                aria-label="Zoom in selected plot"
                disabled={!selectedPlot}
                onClick={() => changeSelectedPlotZoom(0.1)}
                className="inline-flex h-6 w-6 items-center justify-center rounded text-slate-300 transition-colors hover:bg-white/[0.08] hover:text-white disabled:cursor-not-allowed disabled:opacity-35"
              >
                <Plus size={12} />
              </button>
            </div>
            <label className="flex h-7 items-center gap-1 rounded-md border border-white/[0.08] bg-[#101012] px-2 text-[10px] font-medium text-slate-400">
              <span className="uppercase tracking-wider text-slate-500">SVG</span>
              <input
                aria-label="SVG width in pixels"
                type="number"
                min="420"
                max="10000"
                step="100"
                value={canvasSizeDraft.width}
                onChange={(event) => handleCanvasSizeChange('width', event.target.value)}
                onBlur={() => normalizeCanvasSizeDraft('width')}
                className="h-5 w-14 rounded bg-transparent px-1 text-center text-[11px] font-semibold tabular-nums text-slate-200 outline-none focus:bg-white/[0.06]"
              />
              <span className="text-slate-600">×</span>
              <input
                aria-label="SVG height in pixels"
                type="number"
                min="294"
                max="10000"
                step="100"
                value={canvasSizeDraft.height}
                onChange={(event) => handleCanvasSizeChange('height', event.target.value)}
                onBlur={() => normalizeCanvasSizeDraft('height')}
                className="h-5 w-14 rounded bg-transparent px-1 text-center text-[11px] font-semibold tabular-nums text-slate-200 outline-none focus:bg-white/[0.06]"
              />
              <span className="text-slate-500">px</span>
            </label>
          </div>

          <div className="flex items-center gap-1 rounded-lg border border-white/[0.08] bg-[#161618] p-1">
            <button
              type="button"
              onClick={() => setIsExportPreview((preview) => !preview)}
              aria-pressed={isExportPreview}
              className={`inline-flex h-7 items-center gap-1.5 rounded-md px-2.5 text-[11px] font-semibold transition-colors ${isExportPreview
                ? 'border border-white/20 bg-white/[0.12] text-white hover:bg-white/[0.16]'
                : 'text-slate-300 hover:bg-white/[0.07] hover:text-white'
              }`}
              title={isExportPreview ? 'Return to composition editing' : 'Preview the exported SVG'}
            >
              <Eye size={12} />
              <span>{isExportPreview ? 'Edit layout' : 'Preview SVG'}</span>
            </button>
            <button
              type="button"
              onClick={downloadSvg}
              className="inline-flex h-7 items-center gap-1.5 rounded-md border border-white/15 bg-white/[0.08] px-2.5 text-[11px] font-semibold text-zinc-100 transition-colors hover:border-white/25 hover:bg-white/[0.14] hover:text-white"
              title="Export combined figure as SVG"
            >
              <Download size={12} />
              <span>Export SVG</span>
            </button>
          </div>

          <button
            type="button"
            onClick={onClose}
            aria-label="Close composition canvas"
            className="plot-editor-close-btn"
            title="Close combine plots"
          >
            <X size={14} />
          </button>
        </div>
      </header>
      {selectedNote && !isExportPreview && (
        <div
          role="toolbar"
          aria-label="Text box formatting tools"
          className="flex flex-wrap items-center gap-2 border-b border-white/[0.08] bg-[#141416] px-3 py-1.5"
        >
          <span className="inline-flex items-center gap-1 text-[10px] font-semibold uppercase tracking-wider text-zinc-400">
            <Type size={12} />
            <span>Text</span>
          </span>
          <CombineListSelect
            label="Text font family"
            value={selectedNote.fontFamily || 'Arial, sans-serif'}
            options={TEXT_FONT_OPTIONS}
            onChange={(fontFamily) => updateNoteStyle(selectedNote.id, { fontFamily })}
            className="w-36"
          />
          <div className="flex h-7 items-center rounded-md border border-white/[0.08] bg-[#101012] px-0.5">
            <button
              type="button"
              aria-label="Decrease font size"
              onClick={() => updateNoteStyle(selectedNote.id, { fontSize: Math.max(10, (Number(selectedNote.fontSize) || 20) - 2) })}
              className="inline-flex h-6 w-6 items-center justify-center rounded text-slate-300 hover:bg-white/[0.08] hover:text-white"
            >
              <Minus size={11} />
            </button>
            <input
              aria-label="Text font size"
              type="number"
              min="10"
              max="96"
              value={Number(selectedNote.fontSize) || 20}
              onChange={(event) => updateNoteStyle(selectedNote.id, { fontSize: Math.max(10, Math.min(96, Number(event.target.value) || 20)) })}
              className="h-5 w-10 bg-transparent text-center text-[11px] font-semibold tabular-nums text-slate-200 outline-none"
            />
            <button
              type="button"
              aria-label="Increase font size"
              onClick={() => updateNoteStyle(selectedNote.id, { fontSize: Math.min(96, (Number(selectedNote.fontSize) || 20) + 2) })}
              className="inline-flex h-6 w-6 items-center justify-center rounded text-slate-300 hover:bg-white/[0.08] hover:text-white"
            >
              <Plus size={11} />
            </button>
          </div>

          <div className="flex items-center gap-0.5 rounded-md border border-white/[0.08] bg-[#101012] p-0.5">
            <button
              type="button"
              aria-label="Bold"
              aria-pressed={selectedNote.fontWeight === 'bold'}
              onClick={() => updateNoteStyle(selectedNote.id, { fontWeight: selectedNote.fontWeight === 'bold' ? 'normal' : 'bold' })}
              className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors ${selectedNote.fontWeight === 'bold' ? 'bg-white/[0.14] text-white' : 'text-slate-300 hover:bg-white/[0.08] hover:text-white'}`}
              title="Bold"
            >
              <Bold size={12} />
            </button>
            <button
              type="button"
              aria-label="Italic"
              aria-pressed={selectedNote.fontStyle === 'italic'}
              onClick={() => updateNoteStyle(selectedNote.id, { fontStyle: selectedNote.fontStyle === 'italic' ? 'normal' : 'italic' })}
              className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors ${selectedNote.fontStyle === 'italic' ? 'bg-white/[0.14] text-white' : 'text-slate-300 hover:bg-white/[0.08] hover:text-white'}`}
              title="Italic"
            >
              <Italic size={12} />
            </button>
            <button
              type="button"
              aria-label="Underline"
              aria-pressed={selectedNote.textDecoration === 'underline'}
              onClick={() => updateNoteStyle(selectedNote.id, { textDecoration: selectedNote.textDecoration === 'underline' ? 'none' : 'underline' })}
              className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors ${selectedNote.textDecoration === 'underline' ? 'bg-white/[0.14] text-white' : 'text-slate-300 hover:bg-white/[0.08] hover:text-white'}`}
              title="Underline"
            >
              <Underline size={12} />
            </button>
          </div>

          <div className="flex items-center gap-0.5 rounded-md border border-white/[0.08] bg-[#101012] p-0.5">
            {[
              { value: 'left', icon: AlignLeft, label: 'Align left' },
              { value: 'center', icon: AlignCenter, label: 'Align center' },
              { value: 'right', icon: AlignRight, label: 'Align right' }
            ].map(({ value, icon: AlignIcon, label }) => (
              <button
                key={value}
                type="button"
                aria-label={label}
                aria-pressed={(selectedNote.textAlign || 'left') === value}
                onClick={() => updateNoteStyle(selectedNote.id, { textAlign: value })}
                className={`inline-flex h-6 w-6 items-center justify-center rounded transition-colors ${(selectedNote.textAlign || 'left') === value ? 'bg-white/[0.14] text-white' : 'text-slate-300 hover:bg-white/[0.08] hover:text-white'}`}
                title={label}
              >
                <AlignIcon size={12} />
              </button>
            ))}
          </div>

          <div className="flex items-center gap-1 rounded-md border border-white/[0.08] bg-[#101012] px-1.5 py-1">
            <span className="text-[10px] font-medium text-slate-400">Text</span>
            {TEXT_COLOR_SWATCHES.map((swatch) => (
              <button
                key={`text_color_${swatch}`}
                type="button"
                aria-label={`Text color ${swatch}`}
                onClick={() => updateNoteStyle(selectedNote.id, { color: swatch })}
                className={`h-4 w-4 rounded-full border transition-transform hover:scale-110 ${selectedNote.color === swatch ? 'border-white ring-1 ring-white/60' : 'border-white/25'}`}
                style={{ backgroundColor: swatch }}
              />
            ))}
            <input
              aria-label="Custom text color"
              type="color"
              value={/^#[0-9a-f]{6}$/i.test(String(selectedNote.color || '')) ? selectedNote.color : '#111827'}
              onChange={(event) => updateNoteStyle(selectedNote.id, { color: event.target.value })}
              className="h-4 w-5 cursor-pointer rounded border-0 bg-transparent p-0"
              title="Pick custom text color"
            />
          </div>

          <div className="flex items-center gap-1 rounded-md border border-white/[0.08] bg-[#101012] px-1.5 py-1">
            <span className="text-[10px] font-medium text-slate-400">Fill</span>
            {TEXT_BG_SWATCHES.map((swatch) => (
              <button
                key={`text_bg_${swatch}`}
                type="button"
                aria-label={swatch === 'transparent' ? 'Transparent background' : `Fill color ${swatch}`}
                onClick={() => updateNoteStyle(selectedNote.id, { backgroundColor: swatch })}
                className={`h-4 w-4 rounded border transition-transform hover:scale-110 ${(selectedNote.backgroundColor || 'transparent') === swatch ? 'border-white ring-1 ring-white/60' : 'border-white/25'}`}
                style={swatch === 'transparent'
                  ? { backgroundImage: 'linear-gradient(135deg, #27272a 45%, #ef4444 45%, #ef4444 55%, #27272a 55%)' }
                  : { backgroundColor: swatch }}
                title={swatch === 'transparent' ? 'Transparent' : swatch}
              />
            ))}
            <input
              aria-label="Custom fill color"
              type="color"
              value={/^#[0-9a-f]{6}$/i.test(String(selectedNote.backgroundColor || '')) ? selectedNote.backgroundColor : '#ffffff'}
              onChange={(event) => updateNoteStyle(selectedNote.id, { backgroundColor: event.target.value })}
              className="h-4 w-5 cursor-pointer rounded border-0 bg-transparent p-0"
              title="Pick custom fill color"
            />
          </div>

          <div className="ml-auto flex items-center gap-1">
            <button
              type="button"
              onClick={duplicateSelectedNote}
              className="inline-flex h-7 items-center gap-1 rounded-md border border-white/[0.08] bg-[#101012] px-2 text-[11px] font-medium text-slate-300 hover:bg-white/[0.08] hover:text-white"
              title="Duplicate text box"
            >
              <Copy size={11} />
              <span>Duplicate</span>
            </button>
            <button
              type="button"
              onClick={() => {
                setNotes((items) => items.filter((item) => item.id !== selectedNote.id));
                setSelectedNoteId('');
              }}
              className="inline-flex h-7 items-center gap-1 rounded-md border border-white/[0.08] bg-[#101012] px-2 text-[11px] font-medium text-zinc-300 hover:bg-white/[0.08] hover:text-white"
              title="Delete text box"
            >
              <Trash2 size={11} />
              <span>Delete</span>
            </button>
          </div>
        </div>
      )}
      <main
        ref={canvasViewportRef}
        onPointerDown={(event) => {
          if (event.target === event.currentTarget || event.target === svgRef.current) {
            setSelectedPlotId('');
            setSelectedNoteId('');
          }
        }}
        className="flex min-h-0 flex-1 items-center justify-center overflow-hidden bg-[#0c0c0c] p-0"
      >
        <svg
          ref={svgRef}
          width="100%"
          height="100%"
          preserveAspectRatio={isExportPreview ? 'xMidYMid meet' : 'none'}
          onPointerDown={(event) => {
            if (event.target === svgRef.current || event.target.getAttribute('data-canvas-bg') === 'true') {
              setSelectedPlotId('');
              setSelectedNoteId('');
            }
          }}
          className={`block h-full w-full ${isExportPreview ? '' : 'touch-none'}`}
          viewBox={`0 0 ${canvasWidth} ${canvasHeight}`}
        >
            <rect data-canvas-bg="true" x="0" y="0" width={canvasWidth} height={canvasHeight} fill="#fff" />
            {visiblePlots.map((plot) => (
              <g key={plot.id} transform={isExportPreview ? undefined : `translate(${plot.x} 0) scale(${horizontalCompensation} 1) translate(${-plot.x} 0)`} onPointerDown={(event) => startDrag(event, 'plot', plot.id)} onKeyDown={(event) => nudgeElement(event, 'plot', plot.id)} tabIndex={isExportPreview ? undefined : 0} aria-label={`Plot: ${plot.title || 'selected plot'}`} className={isExportPreview ? '' : 'cursor-move'}>
                <image href={plot.source} x={plot.x} y={plot.y} width={plot.width} height={plot.height} preserveAspectRatio="xMidYMid meet" />
                {!isExportPreview && <rect x={plot.x} y={plot.y} width={plot.width} height={plot.height} fill="transparent" stroke={selectedPlotId === `placed:${plot.id}` ? '#38bdf8' : 'transparent'} strokeWidth="2" />}
                <title>{plot.title}</title>
              </g>
            ))}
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
              <g key={note.id} transform={isExportPreview ? undefined : `translate(${note.x} 0) scale(${horizontalCompensation} 1) translate(${-note.x} 0)`}>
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
                      rx="6"
                      fill={note.backgroundColor && note.backgroundColor !== 'transparent' ? note.backgroundColor : 'transparent'}
                      stroke={isSelected ? '#38bdf8' : 'rgba(148, 163, 184, 0.45)'}
                      strokeWidth={isSelected ? '1.75' : '1'}
                      strokeDasharray={isSelected ? undefined : '4 3'}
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
                    <g onPointerDown={(event) => startDrag(event, 'note', note.id)} onKeyDown={(event) => nudgeElement(event, 'note', note.id)} tabIndex={0} role="button" aria-label="Move text box. Use arrow keys to nudge." className="cursor-move">
                      <rect
                        x={note.x + boxWidth / 2 - 22}
                        y={note.y - 20}
                        width="44"
                        height="16"
                        rx="8"
                        fill={isSelected ? '#0284c7' : '#334155'}
                      />
                      <foreignObject x={note.x + boxWidth / 2 - 8} y={note.y - 18} width="16" height="12" style={{ pointerEvents: 'none' }}>
                        <span xmlns="http://www.w3.org/1999/xhtml" className="flex h-3 w-4 items-center justify-center text-white">
                          <Move size={10} />
                        </span>
                      </foreignObject>
                    </g>
                    {isSelected && (
                      <>
                        <circle cx={note.x} cy={note.y} r="4" fill="#fff" stroke="#0284c7" strokeWidth="1.5" pointerEvents="none" />
                        <circle cx={note.x + boxWidth} cy={note.y} r="4" fill="#fff" stroke="#0284c7" strokeWidth="1.5" pointerEvents="none" />
                        <circle cx={note.x} cy={note.y + boxHeight} r="4" fill="#fff" stroke="#0284c7" strokeWidth="1.5" pointerEvents="none" />
                        <rect
                          x={note.x + boxWidth - 5}
                          y={note.y + boxHeight - 5}
                          width="10"
                          height="10"
                          rx="2"
                          fill="#0284c7"
                          stroke="#fff"
                          strokeWidth="1.5"
                          onPointerDown={(event) => startNoteResize(event, note.id)}
                          className="cursor-nwse-resize"
                        />
                      </>
                    )}
                  </>
                )}
              </g>
              );
            })}
            {placedPlots.length === 0 && <text x={canvasWidth / 2} y={canvasHeight / 2} textAnchor="middle" fill="#71717a" fontFamily="Arial,sans-serif" fontSize="22" pointerEvents="none">Choose a plot above to start your figure</text>}
            {!isExportPreview && alignmentGuides.vertical.map((x, index) => (
              <line key={`vertical-guide-${index}`} x1={x} y1="0" x2={x} y2={canvasHeight} stroke="#9ca3af" strokeWidth="1" strokeDasharray="4 4" vectorEffect="non-scaling-stroke" pointerEvents="none" />
            ))}
            {!isExportPreview && alignmentGuides.horizontal.map((y, index) => (
              <line key={`horizontal-guide-${index}`} x1="0" y1={y} x2={canvasWidth} y2={y} stroke="#9ca3af" strokeWidth="1" strokeDasharray="4 4" vectorEffect="non-scaling-stroke" pointerEvents="none" />
            ))}
            {!isExportPreview && boundaryPlots.flatMap((plot) => {
              const left = Math.max(0, plot.x);
              const right = Math.min(canvasWidth, plot.x + plot.width);
              const top = Math.max(0, plot.y);
              const bottom = Math.min(canvasHeight, plot.y + plot.height);
              const markers = [];
              if (plot.x <= 0 && bottom > top) markers.push(<line key={`${plot.id}-clip-left`} x1="1.5" y1={top} x2="1.5" y2={bottom} stroke="#ef4444" strokeWidth="2.5" strokeDasharray="5 3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              if (plot.x + plot.width >= canvasWidth && bottom > top) markers.push(<line key={`${plot.id}-clip-right`} x1={canvasWidth - 1.5} y1={top} x2={canvasWidth - 1.5} y2={bottom} stroke="#ef4444" strokeWidth="2.5" strokeDasharray="5 3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              if (plot.y <= 0 && right > left) markers.push(<line key={`${plot.id}-clip-top`} x1={left} y1="1.5" x2={right} y2="1.5" stroke="#ef4444" strokeWidth="2.5" strokeDasharray="5 3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
              if (plot.y + plot.height >= canvasHeight && right > left) markers.push(<line key={`${plot.id}-clip-bottom`} x1={left} y1={canvasHeight - 1.5} x2={right} y2={canvasHeight - 1.5} stroke="#ef4444" strokeWidth="2.5" strokeDasharray="5 3" vectorEffect="non-scaling-stroke" pointerEvents="none" />);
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
      </main>
      <footer className="flex min-h-8 items-center justify-between gap-3 border-t border-white/[0.08] bg-[#111111] px-3 text-[10px] text-slate-400">
        <span>{status || `${placedPlots.length} plot${placedPlots.length === 1 ? '' : 's'} · ${notes.length} note${notes.length === 1 ? '' : 's'} · SVG ${canvasWidth} × ${canvasHeight} px`}</span>
        {!isExportPreview && (boundaryPlots.length > 0 || plotOverlaps.length > 0) && (
          <span className="text-red-400">
            {boundaryPlots.length > 0 && `${boundaryPlots.length} plot${boundaryPlots.length === 1 ? '' : 's'} touching or crossing SVG edges`}
            {boundaryPlots.length > 0 && plotOverlaps.length > 0 && ' · '}
            {plotOverlaps.length > 0 && `${plotOverlaps.length} plot overlap${plotOverlaps.length === 1 ? '' : 's'}`}
            {boundaryPlots.length > 0 && ' — move them or increase the canvas size.'}
          </span>
        )}
      </footer>
    </div>
  );
}
