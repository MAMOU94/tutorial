import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Download, Eye, Minus, Plus, StickyNote, Trash2, Upload, X } from 'lucide-react';

const DEFAULT_CANVAS_WIDTH = 1000;
const DEFAULT_CANVAS_HEIGHT = 700;

const escapeXml = (value) => String(value ?? '').replace(/[&<>"']/g, (character) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;'
}[character]));

const getPlotSource = (plot) => String(plot?.vectorUrl || plot?.url || plot?.base64 || plot?.src || '').trim();
const isImageFile = (file) => Boolean(file) && (
  String(file.type || '').toLowerCase().startsWith('image/')
  || /\.(avif|bmp|gif|jpe?g|png|svg|tiff?|webp)$/i.test(String(file.name || ''))
);
const wrapNoteLines = (value) => String(value || '').split('\n').flatMap((line) => {
  const words = line.split(/\s+/).filter(Boolean);
  if (!words.length) return [''];
  const wrapped = [];
  let current = '';
  words.forEach((word) => {
    const next = current ? `${current} ${word}` : word;
    if (current && next.length > 38) {
      wrapped.push(current);
      current = word;
    } else current = next;
  });
  if (current) wrapped.push(current);
  return wrapped;
});

export default function PlotCompositionCanvas({ plots = [], currentPlot, onClose, embedded = false }) {
  const svgRef = useRef(null);
  const canvasViewportRef = useRef(null);
  const uploadInputRef = useRef(null);
  const [viewportSize, setViewportSize] = useState({ width: 0, height: 0 });
  const [canvasSizeDraft, setCanvasSizeDraft] = useState({ width: '1000', height: '700' });
  const [selectedPlotId, setSelectedPlotId] = useState('');
  const [placedPlots, setPlacedPlots] = useState([]);
  const [notes, setNotes] = useState([]);
  const [isExportPreview, setIsExportPreview] = useState(false);
  const [dragging, setDragging] = useState(null);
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
    setNotes((items) => [...items, {
      id: `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
      x: 120 + items.length * 22,
      y: 100 + items.length * 22,
      text: 'Add note'
    }]);
  };

  const startDrag = (event, type, id) => {
    if (isExportPreview) return;
    if (event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    svgRef.current?.setPointerCapture?.(event.pointerId);
    const point = getCanvasPoint(event);
    const item = (type === 'plot' ? placedPlots : notes).find((entry) => entry.id === id);
    if (!item) return;
    setDragging({ type, id, offsetX: point.x - item.x, offsetY: point.y - item.y });
    if (type === 'plot') setSelectedPlotId(`placed:${id}`);
  };

  const moveDrag = (event) => {
    if (!dragging) return;
    const point = getCanvasPoint(event);
    const update = (items) => items.map((item) => item.id === dragging.id
      ? {
        ...item,
        x: keepPartVisible(point.x - dragging.offsetX, (dragging.type === 'plot' ? item.width : 240) * horizontalCompensation, canvasWidth),
        y: keepPartVisible(point.y - dragging.offsetY, dragging.type === 'plot' ? item.height : 90, canvasHeight)
      }
      : item);
    if (dragging.type === 'plot') setPlacedPlots(update);
    else setNotes(update);
  };

  const updateNote = (id, text) => setNotes((items) => items.map((item) => item.id === id ? { ...item, text } : item));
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
    const plotMarkup = placedPlots.map((plot) => (
      `<image href="${escapeXml(plot.source)}" x="${plot.x}" y="${plot.y}" width="${plot.width}" height="${plot.height}" preserveAspectRatio="xMidYMid meet"/>`
    )).join('');
    const noteMarkup = notes.map((note) => {
      const lines = wrapNoteLines(note.text);
      const spans = lines.map((line, index) => `<tspan x="${note.x}" dy="${index === 0 ? 0 : 24}">${escapeXml(line)}</tspan>`).join('');
      return `<text y="${note.y}" font-family="Arial,sans-serif" font-size="20" fill="#111827">${spans}</text>`;
    }).join('');
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${canvasWidth}" height="${canvasHeight}" viewBox="0 0 ${canvasWidth} ${canvasHeight}"><rect width="100%" height="100%" fill="#ffffff"/>${plotMarkup}${noteMarkup}</svg>`;
    const url = URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml;charset=utf-8' }));
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = 'combined-plots.svg';
    document.body.appendChild(anchor);
    anchor.click();
    anchor.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    setStatus('Combined figure downloaded as SVG.');
  };

  const visiblePlots = placedPlots;

  return (
    <div
      className={`${embedded ? 'absolute inset-0 z-[80]' : 'fixed inset-0 z-[300]'} flex flex-col bg-[#0a0a0a] text-slate-100`}
      onPointerMove={moveDrag}
      onPointerUp={() => setDragging(null)}
      onPointerCancel={() => setDragging(null)}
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
      <header className="plot-editor-panel-header flex min-h-11 flex-wrap items-center justify-between gap-2 px-3 py-1.5">
        <div>
          <h2 className="text-xs font-semibold text-slate-100">Combine plots</h2>
          <p className="text-[10px] text-slate-400">Add a plot, then drag it freely to arrange or overlap. Add from gallery, files, or clipboard.</p>
        </div>
        <div className="flex flex-wrap items-center justify-end gap-x-3 gap-y-1">
          <div className="flex flex-wrap items-center gap-1">
            <select aria-label="Choose plot to add" className="h-8 w-40 max-w-48 rounded-md border-none bg-[#141414] px-2 text-xs text-slate-200 outline-none focus:ring-1 focus:ring-white/20" value={selectedPlotId.startsWith('placed:') ? '' : selectedPlotId} onChange={(event) => setSelectedPlotId(event.target.value)}>
              <option value="" className="bg-[#111111]">Select a plot…</option>
              {availablePlots.map((plot, index) => {
                const id = String(plot.id || getPlotSource(plot));
                return <option key={`${id}_${index}`} value={id} className="bg-[#111111]">{plot.title || `Plot ${index + 1}`}</option>;
              })}
            </select>
            <button type="button" onClick={addPlot} disabled={!selectedPlotId || selectedPlotId.startsWith('placed:')} className="plot-editor-apply-btn disabled:cursor-not-allowed disabled:opacity-40"><Plus size={13} /> Add plot</button>
            <button type="button" onClick={() => uploadInputRef.current?.click()} className="plot-editor-apply-btn" title="Upload a plot image from your device"><Upload size={13} /> Upload file</button>
            <button type="button" onClick={() => {
              const id = selectedPlotId.replace(/^placed:/, '');
              setPlacedPlots((items) => items.filter((item) => item.id !== id));
              setSelectedPlotId('');
            }} disabled={!selectedPlotId.startsWith('placed:')} className="plot-editor-apply-btn disabled:cursor-not-allowed disabled:opacity-40" title="Delete selected plot"><Trash2 size={13} /> Delete</button>
            <button type="button" onClick={addNote} className="plot-editor-apply-btn" title="Add a note to the composition"><StickyNote size={13} /> Add note</button>
          </div>
          <div className="flex flex-wrap items-center gap-1 border-l border-white/[0.12] pl-2">
            <label className="flex h-8 items-center gap-1 text-[10px] text-slate-400">
              <span>SVG px</span>
              <input aria-label="SVG width in pixels" type="number" min="420" max="10000" step="100" value={canvasSizeDraft.width} onChange={(event) => handleCanvasSizeChange('width', event.target.value)} onBlur={() => normalizeCanvasSizeDraft('width')} className="h-8 w-16 rounded-md border border-white/10 bg-[#141414] px-1.5 text-center text-xs text-slate-200" />
              <span>×</span>
              <input aria-label="SVG height in pixels" type="number" min="294" max="10000" step="100" value={canvasSizeDraft.height} onChange={(event) => handleCanvasSizeChange('height', event.target.value)} onBlur={() => normalizeCanvasSizeDraft('height')} className="h-8 w-16 rounded-md border border-white/10 bg-[#141414] px-1.5 text-center text-xs text-slate-200" />
            </label>
            <button type="button" onClick={() => setIsExportPreview((preview) => !preview)} aria-pressed={isExportPreview} className="plot-editor-apply-btn" title={isExportPreview ? 'Return to composition editing' : 'Preview the exported SVG'}>
              <Eye size={13} /> {isExportPreview ? 'Edit layout' : 'Preview SVG'}
            </button>
            <div className="flex h-7 items-center" title={selectedPlot ? 'Zoom selected plot' : 'Select a plot to zoom'}>
              <button type="button" aria-label="Zoom out selected plot" disabled={!selectedPlot} onClick={() => changeSelectedPlotZoom(-0.1)} className="plot-editor-reset-btn disabled:cursor-not-allowed disabled:opacity-40"><Minus size={13} /></button>
              <span className="min-w-10 text-center text-[10px] text-slate-400">{selectedPlot ? `${Math.round(selectedPlotZoom * 100)}%` : 'Select'}</span>
              <button type="button" aria-label="Zoom in selected plot" disabled={!selectedPlot} onClick={() => changeSelectedPlotZoom(0.1)} className="plot-editor-reset-btn disabled:cursor-not-allowed disabled:opacity-40"><Plus size={13} /></button>
            </div>
            <button type="button" onClick={downloadSvg} className="plot-editor-apply-btn" title="Export combined figure as SVG"><Download size={13} /> Export SVG</button>
          </div>
          <button type="button" onClick={onClose} aria-label="Close composition canvas" className="plot-editor-close-btn" title="Close combine plots"><X size={14} /></button>
        </div>
      </header>
      <main ref={canvasViewportRef} className="flex min-h-0 flex-1 items-center justify-center overflow-hidden bg-[#0c0c0c] p-0">
        <svg ref={svgRef} width="100%" height="100%" preserveAspectRatio={isExportPreview ? 'xMidYMid meet' : 'none'} className={`block h-full w-full ${isExportPreview ? '' : 'touch-none'}`} viewBox={`0 0 ${canvasWidth} ${canvasHeight}`}>
            <rect x="0" y="0" width={canvasWidth} height={canvasHeight} fill="#fff" />
            {visiblePlots.map((plot) => (
              <g key={plot.id} transform={isExportPreview ? undefined : `translate(${plot.x} 0) scale(${horizontalCompensation} 1) translate(${-plot.x} 0)`} onPointerDown={(event) => startDrag(event, 'plot', plot.id)} className={isExportPreview ? '' : 'cursor-move'}>
                <image href={plot.source} x={plot.x} y={plot.y} width={plot.width} height={plot.height} preserveAspectRatio="xMidYMid meet" />
                {!isExportPreview && <rect x={plot.x} y={plot.y} width={plot.width} height={plot.height} fill="transparent" stroke={selectedPlotId === `placed:${plot.id}` ? '#64748b' : 'transparent'} strokeWidth="2" />}
                <title>{plot.title}</title>
              </g>
            ))}
            {notes.map((note) => (
              <g key={note.id} transform={isExportPreview ? undefined : `translate(${note.x} 0) scale(${horizontalCompensation} 1) translate(${-note.x} 0)`} onPointerDown={(event) => startDrag(event, 'note', note.id)} className={isExportPreview ? '' : 'cursor-move'}>
                {isExportPreview ? (
                  <text x={note.x} y={note.y} fontFamily="Arial,sans-serif" fontSize="20" fill="#111827">
                    {wrapNoteLines(note.text).map((line, index) => <tspan key={`${note.id}_line_${index}`} x={note.x} dy={index === 0 ? 0 : 24}>{line}</tspan>)}
                  </text>
                ) : (
                  <>
                    <rect x={note.x} y={note.y - 30} width="210" height="20" rx="4" fill="#fcd34d" onPointerDown={(event) => startDrag(event, 'note', note.id)} />
                    <text x={note.x + 8} y={note.y - 16} fontFamily="Arial,sans-serif" fontSize="11" fill="#713f12" pointerEvents="none">Drag note</text>
                    <foreignObject x={note.x} y={note.y - 6} width="240" height="90">
                      <textarea xmlns="http://www.w3.org/1999/xhtml" value={note.text} onChange={(event) => updateNote(note.id, event.target.value)} onPointerDown={(event) => event.stopPropagation()} className="h-16 w-56 resize rounded border border-amber-300 bg-amber-100/95 p-2 text-sm text-zinc-900 shadow-md outline-none focus:border-amber-500" aria-label="Plot note" />
                    </foreignObject>
                    <g onPointerDown={(event) => { event.stopPropagation(); setNotes((items) => items.filter((item) => item.id !== note.id)); }} className="cursor-pointer">
                      <circle cx={note.x + 224} cy={note.y + 10} r="11" fill="#7f1d1d" />
                      <foreignObject x={note.x + 217} y={note.y + 3} width="14" height="14"><span xmlns="http://www.w3.org/1999/xhtml" className="flex h-3.5 w-3.5 items-center justify-center text-white"><Trash2 size={10} /></span></foreignObject>
                    </g>
                  </>
                )}
              </g>
            ))}
            {placedPlots.length === 0 && <text x={canvasWidth / 2} y={canvasHeight / 2} textAnchor="middle" fill="#71717a" fontFamily="Arial,sans-serif" fontSize="22" pointerEvents="none">Choose a plot above to start your figure</text>}
        </svg>
      </main>
      <footer className="flex min-h-8 items-center border-t border-white/[0.08] bg-[#111111] px-3 text-[10px] text-slate-400">{status || `${placedPlots.length} plot${placedPlots.length === 1 ? '' : 's'} · ${notes.length} note${notes.length === 1 ? '' : 's'} · SVG ${canvasWidth} × ${canvasHeight} px`}</footer>
    </div>
  );
}
