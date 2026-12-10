import React, { useMemo, useRef, useState } from 'react';
import { Download, Minus, Plus, StickyNote, Trash2, X } from 'lucide-react';

const CANVAS_WIDTH = 1000;
const CANVAS_HEIGHT = 700;

const escapeXml = (value) => String(value ?? '').replace(/[&<>"']/g, (character) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;'
}[character]));

const getPlotSource = (plot) => String(plot?.url || plot?.base64 || plot?.src || '').trim();

export default function PlotCompositionCanvas({ plots = [], currentPlot, onClose }) {
  const svgRef = useRef(null);
  const [zoom, setZoom] = useState(1);
  const [viewOrigin, setViewOrigin] = useState({ x: 0, y: 0 });
  const [selectedPlotId, setSelectedPlotId] = useState('');
  const [placedPlots, setPlacedPlots] = useState([]);
  const [notes, setNotes] = useState([]);
  const [dragging, setDragging] = useState(null);
  const [status, setStatus] = useState('');

  const availablePlots = useMemo(() => {
    const allPlots = [...plots, ...(currentPlot ? [currentPlot] : [])];
    const seen = new Set();
    return allPlots.filter((plot) => {
      const src = getPlotSource(plot);
      if (!src || seen.has(src) || !/^data:image\//i.test(src) && !/^blob:/i.test(src) && !/^https?:/i.test(src)) return false;
      seen.add(src);
      return true;
    });
  }, [plots, currentPlot]);

  const getCanvasPoint = (event) => {
    const rect = svgRef.current?.getBoundingClientRect();
    if (!rect) return { x: 0, y: 0 };
    return {
      x: viewOrigin.x + ((event.clientX - rect.left) / rect.width) * (CANVAS_WIDTH / zoom),
      y: viewOrigin.y + ((event.clientY - rect.top) / rect.height) * (CANVAS_HEIGHT / zoom)
    };
  };

  const addPlot = () => {
    const plot = availablePlots.find((item) => String(item.id || getPlotSource(item)) === selectedPlotId);
    if (!plot) return;
    const id = `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
    const offset = (placedPlots.length % 5) * 28;
    setPlacedPlots((items) => [...items, {
      id,
      source: getPlotSource(plot),
      title: String(plot.title || `Plot ${items.length + 1}`),
      x: 80 + offset,
      y: 70 + offset,
      width: 420,
      height: 294
    }]);
    setStatus('');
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
    if (event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    event.currentTarget.setPointerCapture?.(event.pointerId);
    const point = getCanvasPoint(event);
    const item = (type === 'plot' ? placedPlots : notes).find((entry) => entry.id === id);
    if (!item) return;
    setDragging({ type, id, offsetX: point.x - item.x, offsetY: point.y - item.y });
    if (type === 'plot') setSelectedPlotId(`placed:${id}`);
  };

  const moveDrag = (event) => {
    if (!dragging) return;
    if (dragging.type === 'pan') {
      const rect = svgRef.current?.getBoundingClientRect();
      if (!rect) return;
      const dx = (event.clientX - dragging.lastX) * (CANVAS_WIDTH / zoom) / rect.width;
      const dy = (event.clientY - dragging.lastY) * (CANVAS_HEIGHT / zoom) / rect.height;
      setViewOrigin((origin) => ({
        x: Math.max(0, Math.min(CANVAS_WIDTH - CANVAS_WIDTH / zoom, origin.x - dx)),
        y: Math.max(0, Math.min(CANVAS_HEIGHT - CANVAS_HEIGHT / zoom, origin.y - dy))
      }));
      setDragging((current) => ({ ...current, lastX: event.clientX, lastY: event.clientY }));
      return;
    }
    const point = getCanvasPoint(event);
    const update = (items) => items.map((item) => item.id === dragging.id
      ? { ...item, x: Math.max(0, Math.min(CANVAS_WIDTH - 80, point.x - dragging.offsetX)), y: Math.max(0, Math.min(CANVAS_HEIGHT - 32, point.y - dragging.offsetY)) }
      : item);
    if (dragging.type === 'plot') setPlacedPlots(update);
    else setNotes(update);
  };

  const updateNote = (id, text) => setNotes((items) => items.map((item) => item.id === id ? { ...item, text } : item));
  const startPan = (event) => {
    event.preventDefault();
    event.currentTarget.setPointerCapture?.(event.pointerId);
    setDragging({ type: 'pan', lastX: event.clientX, lastY: event.clientY });
  };

  const downloadSvg = () => {
    if (placedPlots.length < 2) {
      setStatus('Add at least two plots to combine them.');
      return;
    }
    const plotMarkup = placedPlots.map((plot) => (
      `<g><image href="${escapeXml(plot.source)}" x="${plot.x}" y="${plot.y}" width="${plot.width}" height="${plot.height}" preserveAspectRatio="xMidYMid meet"/><text x="${plot.x + 8}" y="${plot.y + 20}" font-family="Arial,sans-serif" font-size="16" fill="#1f2937">${escapeXml(plot.title)}</text></g>`
    )).join('');
    const noteMarkup = notes.map((note) => {
      const lines = String(note.text || '').split('\n').flatMap((line) => {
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
      const spans = lines.map((line, index) => `<tspan x="${note.x}" dy="${index === 0 ? 0 : 24}">${escapeXml(line)}</tspan>`).join('');
      return `<text y="${note.y}" font-family="Arial,sans-serif" font-size="20" fill="#111827">${spans}</text>`;
    }).join('');
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${CANVAS_WIDTH}" height="${CANVAS_HEIGHT}" viewBox="0 0 ${CANVAS_WIDTH} ${CANVAS_HEIGHT}"><rect width="100%" height="100%" fill="#ffffff"/>${plotMarkup}${noteMarkup}</svg>`;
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
  const viewWidth = CANVAS_WIDTH / zoom;
  const viewHeight = CANVAS_HEIGHT / zoom;

  return (
    <div className="fixed inset-0 z-[300] flex flex-col bg-[#101010] text-zinc-100" onPointerMove={moveDrag} onPointerUp={() => setDragging(null)} onPointerCancel={() => setDragging(null)}>
      <header className="flex min-h-14 flex-wrap items-center justify-between gap-2 border-b border-zinc-800 px-4 py-2">
        <div>
          <h2 className="text-sm font-semibold">Combine plots</h2>
          <p className="text-[11px] text-zinc-400">Drag plots and notes to arrange the figure.</p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <select aria-label="Choose plot to add" className="h-8 max-w-56 rounded border border-zinc-700 bg-zinc-900 px-2 text-xs" value={selectedPlotId.startsWith('placed:') ? '' : selectedPlotId} onChange={(event) => setSelectedPlotId(event.target.value)}>
            <option value="">Select a plot…</option>
            {availablePlots.map((plot, index) => {
              const id = String(plot.id || getPlotSource(plot));
              return <option key={`${id}_${index}`} value={id}>{plot.title || `Plot ${index + 1}`}</option>;
            })}
          </select>
          <button type="button" onClick={addPlot} disabled={!selectedPlotId || selectedPlotId.startsWith('placed:')} className="h-8 rounded bg-zinc-700 px-3 text-xs hover:bg-zinc-600 disabled:opacity-40">Add plot</button>
          <button type="button" onClick={() => {
            const id = selectedPlotId.replace(/^placed:/, '');
            setPlacedPlots((items) => items.filter((item) => item.id !== id));
            setSelectedPlotId('');
          }} disabled={!selectedPlotId.startsWith('placed:')} className="flex h-8 items-center gap-1 rounded border border-zinc-700 px-2 text-xs text-zinc-300 hover:bg-zinc-800 disabled:opacity-40" title="Remove selected plot"><Trash2 size={12} /> Remove</button>
          <button type="button" onClick={addNote} className="flex h-8 items-center gap-1.5 rounded border border-zinc-700 px-3 text-xs hover:bg-zinc-800"><StickyNote size={13} /> Add note</button>
          <div className="flex h-8 items-center rounded border border-zinc-700">
            <button type="button" aria-label="Zoom out" onClick={() => setZoom((value) => Math.max(0.5, Number((value - 0.1).toFixed(2))))} className="px-2 text-zinc-300 hover:text-white"><Minus size={13} /></button>
            <span className="min-w-10 text-center text-[11px] text-zinc-400">{Math.round(zoom * 100)}%</span>
            <button type="button" aria-label="Zoom in" onClick={() => setZoom((value) => Math.min(2, Number((value + 0.1).toFixed(2))))} className="px-2 text-zinc-300 hover:text-white"><Plus size={13} /></button>
          </div>
          <button type="button" onClick={downloadSvg} className="flex h-8 items-center gap-1.5 rounded bg-slate-600 px-3 text-xs hover:bg-slate-500"><Download size={13} /> Export SVG</button>
          <button type="button" onClick={onClose} aria-label="Close composition canvas" className="flex h-8 w-8 items-center justify-center rounded text-zinc-400 hover:bg-zinc-800 hover:text-white"><X size={15} /></button>
        </div>
      </header>
      <main className="flex min-h-0 flex-1 items-center justify-center overflow-auto bg-[#191919] p-5">
        <div className="relative aspect-[10/7] w-full max-w-[1100px] overflow-hidden rounded border border-zinc-700 bg-white shadow-2xl">
          <svg ref={svgRef} className="h-full w-full touch-none" viewBox={`${viewOrigin.x} ${viewOrigin.y} ${viewWidth} ${viewHeight}`}>
            <rect x={viewOrigin.x} y={viewOrigin.y} width={viewWidth} height={viewHeight} fill="#fff" onPointerDown={startPan} className="cursor-grab" />
            {visiblePlots.map((plot) => (
              <g key={plot.id} onPointerDown={(event) => startDrag(event, 'plot', plot.id)} className="cursor-move">
                <image href={plot.source} x={plot.x} y={plot.y} width={plot.width} height={plot.height} preserveAspectRatio="xMidYMid meet" />
                <rect x={plot.x} y={plot.y} width={plot.width} height={plot.height} fill="transparent" stroke={selectedPlotId === `placed:${plot.id}` ? '#64748b' : 'transparent'} strokeWidth="2" />
                <title>{plot.title}</title>
              </g>
            ))}
            {notes.map((note) => (
              <g key={note.id} onPointerDown={(event) => startDrag(event, 'note', note.id)} className="cursor-move">
                <rect x={note.x} y={note.y - 30} width="210" height="20" rx="4" fill="#fcd34d" onPointerDown={(event) => startDrag(event, 'note', note.id)} />
                <text x={note.x + 8} y={note.y - 16} fontFamily="Arial,sans-serif" fontSize="11" fill="#713f12" pointerEvents="none">Drag note</text>
                <foreignObject x={note.x} y={note.y - 6} width="240" height="90">
                  <textarea xmlns="http://www.w3.org/1999/xhtml" value={note.text} onChange={(event) => updateNote(note.id, event.target.value)} onPointerDown={(event) => event.stopPropagation()} className="h-16 w-56 resize rounded border border-amber-300 bg-amber-100/95 p-2 text-sm text-zinc-900 shadow-md outline-none focus:border-amber-500" aria-label="Plot note" />
                </foreignObject>
                <g onPointerDown={(event) => { event.stopPropagation(); setNotes((items) => items.filter((item) => item.id !== note.id)); }} className="cursor-pointer">
                  <circle cx={note.x + 224} cy={note.y + 10} r="11" fill="#7f1d1d" />
                  <foreignObject x={note.x + 217} y={note.y + 3} width="14" height="14"><span xmlns="http://www.w3.org/1999/xhtml" className="flex h-3.5 w-3.5 items-center justify-center text-white"><Trash2 size={10} /></span></foreignObject>
                </g>
              </g>
            ))}
            {placedPlots.length === 0 && <text x="500" y="340" textAnchor="middle" fill="#71717a" fontFamily="Arial,sans-serif" fontSize="22" pointerEvents="none">Choose a plot above to start your figure</text>}
          </svg>
        </div>
      </main>
      <footer className="flex min-h-9 items-center border-t border-zinc-800 px-4 text-[11px] text-zinc-400">{status || `${placedPlots.length} plot${placedPlots.length === 1 ? '' : 's'} · ${notes.length} note${notes.length === 1 ? '' : 's'} · Canvas 1000 × 700`}</footer>
    </div>
  );
}
