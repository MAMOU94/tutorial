import React, { useEffect, useMemo, useRef } from 'react';
import { normalizeSvg, splitCompoundPathData } from '../utils/svgNormalizer.js';

const EDITABLE_SVG_TAGS = new Set(['text', 'rect', 'circle', 'ellipse', 'polygon', 'polyline', 'path', 'line']);

export const isEditableSvgSource = (source) => String(source || '').trim().toLowerCase().startsWith('data:image/svg+xml');

export const decodeSvgDataUrl = (source) => {
  const safe = String(source || '').trim();
  if (!safe.startsWith('data:image/svg+xml')) return null;
  const commaIdx = safe.indexOf(',');
  if (commaIdx === -1) return null;
  const header = safe.slice(0, commaIdx).toLowerCase();
  const body = safe.slice(commaIdx + 1);
  try {
    if (header.includes(';base64')) {
      const bin = atob(body);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i += 1) bytes[i] = bin.charCodeAt(i);
      return new TextDecoder('utf-8').decode(bytes);
    }
    return decodeURIComponent(body);
  } catch {
    return null;
  }
};

export const encodeSvgToDataUrl = (svgMarkup) => {
  const bytes = new TextEncoder().encode(svgMarkup);
  let bin = '';
  for (let i = 0; i < bytes.length; i += 1) bin += String.fromCharCode(bytes[i]);
  return `data:image/svg+xml;base64,${btoa(bin)}`;
};

export const parseSvgTranslate = (transformStr) => {
  const match = String(transformStr || '').match(/translate\(\s*([+-]?\d*\.?\d+)(?:[\s,]+([+-]?\d*\.?\d+))?\s*\)/i);
  if (!match) return { x: 0, y: 0 };
  return { x: Number(match[1]) || 0, y: Number(match[2]) || 0 };
};

export const parseSvgScale = (transformStr) => {
  const match = String(transformStr || '').match(/scale\(\s*([+-]?\d*\.?\d+)/i);
  const val = match ? Number(match[1]) : 1;
  return Number.isFinite(val) && val > 0 ? val : 1;
};

export const setSvgTranslate = (el, tx, ty) => {
  const current = String(el.getAttribute('transform') || '');
  const cleaned = current.replace(/translate\(\s*[+-]?\d*\.?\d+(?:[\s,]+[+-]?\d*\.?\d+)?\s*\)/gi, '').trim();
  const nextTranslate = `translate(${Math.round(tx * 10) / 10}, ${Math.round(ty * 10) / 10})`;
  el.setAttribute('transform', cleaned ? `${nextTranslate} ${cleaned}` : nextTranslate);
};

export const setSvgScale = (el, scaleValue) => {
  const nextScale = Math.max(0.1, Math.min(8, Math.round(Number(scaleValue) * 100) / 100));
  const current = String(el.getAttribute('transform') || '');
  const cleaned = current.replace(/scale\(\s*[+-]?\d*\.?\d+(?:[\s,]+[+-]?\d*\.?\d+)?\s*\)/gi, '').trim();
  const scalePart = `scale(${nextScale})`;
  // Anchor scaling around the element's bounding-box center so it resizes in place.
  try {
    const bb = el.getBBox?.();
    if (bb && (bb.width > 0 || bb.height > 0)) {
      const cx = bb.x + bb.width / 2;
      const cy = bb.y + bb.height / 2;
      const prev = current.replace(/translate\([^)]*\)\s*scale\([^)]*\)\s*translate\([^)]*\)/gi, '').replace(/scale\([^)]*\)/gi, '').trim();
      const originTranslate = parseSvgTranslate(prev);
      const rest = prev.replace(/translate\(\s*[+-]?\d*\.?\d+(?:[\s,]+[+-]?\d*\.?\d+)?\s*\)/gi, '').trim();
      const parts = [
        `translate(${Math.round(originTranslate.x * 10) / 10}, ${Math.round(originTranslate.y * 10) / 10})`,
        `translate(${Math.round(cx * 10) / 10}, ${Math.round(cy * 10) / 10})`,
        scalePart,
        `translate(${Math.round(-cx * 10) / 10}, ${Math.round(-cy * 10) / 10})`,
        rest
      ].filter(Boolean);
      el.setAttribute('transform', parts.join(' '));
      return;
    }
  } catch { }
  el.setAttribute('transform', cleaned ? `${cleaned} ${scalePart}` : scalePart);
};

export const toSvgHexColor = (val, fallback = '#111827') => {
  const s = String(val || '').trim();
  if (/^#[0-9a-f]{6}$/i.test(s)) return s;
  if (/^#[0-9a-f]{3}$/i.test(s)) {
    return `#${s[1]}${s[1]}${s[2]}${s[2]}${s[3]}${s[3]}`;
  }
  const rgbPct = s.match(/^rgba?\(\s*([+-]?\d*\.?\d+)%\s*,\s*([+-]?\d*\.?\d+)%\s*,\s*([+-]?\d*\.?\d+)%/i);
  if (rgbPct) {
    return `#${[rgbPct[1], rgbPct[2], rgbPct[3]].map((n) => Math.max(0, Math.min(255, Math.round((Number(n) / 100) * 255))).toString(16).padStart(2, '0')).join('')}`;
  }
  const rgb = s.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)/i);
  if (rgb) {
    return `#${[rgb[1], rgb[2], rgb[3]].map((n) => Math.max(0, Math.min(255, Number(n))).toString(16).padStart(2, '0')).join('')}`;
  }
  return fallback;
};

export const readSvgElementInfo = (el) => {
  if (!el) return null;
  const tag = el.tagName.toLowerCase();
  const cs = window.getComputedStyle(el);
  const fillAttr = el.getAttribute('fill') || cs.fill || '';
  const strokeAttr = el.getAttribute('stroke') || cs.stroke || '';
  const fontSizeRaw = el.getAttribute('font-size') || cs.fontSize || '14';
  const fontWeightRaw = el.getAttribute('font-weight') || cs.fontWeight || 'normal';
  const opacityRaw = el.getAttribute('opacity') ?? cs.opacity ?? '1';
  const strokeWidthRaw = el.getAttribute('stroke-width') || cs.strokeWidth || '1';
  const isCompoundPath = tag === 'path' && splitCompoundPathData(el.getAttribute('d') || '').length > 1;
  return {
    tag,
    isText: tag === 'text',
    text: tag === 'text' ? (el.textContent || '') : '',
    fontSize: Math.max(6, Math.round(parseFloat(fontSizeRaw) || 14)),
    isBold: fontWeightRaw === 'bold' || Number(fontWeightRaw) >= 600,
    fill: toSvgHexColor(fillAttr, '#111827'),
    stroke: toSvgHexColor(strokeAttr, '#111827'),
    opacity: Math.max(0.05, Math.min(1, Number.isFinite(parseFloat(opacityRaw)) ? parseFloat(opacityRaw) : 1)),
    strokeWidth: Math.max(0, Math.round((parseFloat(strokeWidthRaw) || 1) * 10) / 10),
    scale: parseSvgScale(el.getAttribute('transform')),
    isGroup: el.getAttribute('data-ngr-group') === 'true',
    canSplit: isCompoundPath
  };
};

export const clearSvgElementOutline = (el) => {
  if (!el) return;
  el.style.outline = '';
  el.style.outlineOffset = '';
  el.style.cursor = '';
};

export const applySvgElementOutline = (el, isSelected) => {
  if (!el) return;
  el.style.outline = isSelected ? '2px solid #27272a' : '1.5px dashed #71717a';
  el.style.outlineOffset = '2px';
  el.style.cursor = 'move';
};

export const serializeCleanSvg = (svgNode) => {
  const clone = svgNode.cloneNode(true);
  clone.querySelectorAll('[style]').forEach((node) => {
    node.style.outline = '';
    node.style.outlineOffset = '';
    node.style.cursor = '';
    if (!node.getAttribute('style')?.trim()) node.removeAttribute('style');
  });
  clone.removeAttribute('x');
  clone.removeAttribute('y');
  clone.removeAttribute('width');
  clone.removeAttribute('height');
  clone.removeAttribute('preserveAspectRatio');
  if (!clone.getAttribute('xmlns')) clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
  return new XMLSerializer().serializeToString(clone);
};

export default function InlineSvgPlot({
  plot,
  isExportPreview,
  fullEdit = false,
  onElementSelect,
  onPlotBackgroundPointerDown,
  onCommitSource,
  registerSvgNode
}) {
  const hostRef = useRef(null);
  const mountedSvgRef = useRef(null);
  const selectedInnerRef = useRef(null);
  const hoveredInnerRef = useRef(null);
  const innerDragRef = useRef(null);
  const lastCommittedSourceRef = useRef('');
  const callbacksRef = useRef({ onElementSelect, onPlotBackgroundPointerDown, onCommitSource, registerSvgNode, fullEdit });
  callbacksRef.current = { onElementSelect, onPlotBackgroundPointerDown, onCommitSource, registerSvgNode, fullEdit };
  const rawMarkup = useMemo(() => decodeSvgDataUrl(plot.source), [plot.source]);

  // Effect 1: Parse & mount the SVG DOM only when plot.id or an EXTERNAL source arrives.
  // NEVER re-parse when our own drag/edit updated `plot.source`.
  useEffect(() => {
    const host = hostRef.current;
    if (!host || !rawMarkup) return;
    const existingSvg = host.querySelector('svg');
    if (
      existingSvg
      && (
        (lastCommittedSourceRef.current && plot.source === lastCommittedSourceRef.current)
        || (existingSvg.__ngrCommittedSource && plot.source === existingSvg.__ngrCommittedSource)
      )
    ) {
      mountedSvgRef.current = existingSvg;
      return;
    }
    lastCommittedSourceRef.current = '';

    const parser = new DOMParser();
    const doc = parser.parseFromString(rawMarkup, 'image/svg+xml');
    const parsedSvg = doc.querySelector('svg');
    if (!parsedSvg || doc.querySelector('parsererror')) return;

    const imported = document.importNode(parsedSvg, true);
    if (!imported.getAttribute('viewBox')) {
      const w = parseFloat(imported.getAttribute('width') || '') || plot.width || 420;
      const h = parseFloat(imported.getAttribute('height') || '') || plot.height || 294;
      imported.setAttribute('viewBox', `0 0 ${w} ${h}`);
    }
    // Run the unified SVG cutting & normalization algorithm on ALL SVGs (internal & external).
    normalizeSvg(imported);
    imported.setAttribute('x', String(plot.x));
    imported.setAttribute('y', String(plot.y));
    imported.setAttribute('width', String(plot.width));
    imported.setAttribute('height', String(plot.height));
    imported.setAttribute('preserveAspectRatio', 'xMidYMid meet');
    imported.style.pointerEvents = 'all';

    // Make small shapes & text easy to grab without letting giant transparent frames swallow clicks.
    const vb = imported.viewBox?.baseVal;
    const vbW = vb?.width || 0;
    const vbH = vb?.height || 0;
    imported.querySelectorAll('text, rect, circle, ellipse, polygon, polyline, path, line').forEach((node) => {
      if (node.closest?.('defs, clipPath, mask, pattern, marker')) return;
      const tag = String(node.tagName || '').toLowerCase();
      if (tag === 'rect' && vbW > 0 && vbH > 0) {
        const w = parseFloat(node.getAttribute('width') || '0');
        const h = parseFloat(node.getAttribute('height') || '0');
        const fill = String(node.getAttribute('fill') || '').toLowerCase();
        if (w >= vbW * 0.94 && h >= vbH * 0.94) {
          node.style.pointerEvents = 'none';
          return;
        }
        if ((fill === 'none' || fill === 'transparent') && w >= vbW * 0.45 && h >= vbH * 0.45) {
          node.style.pointerEvents = 'visibleStroke';
          return;
        }
      }
      if (tag === 'path' || tag === 'polygon' || tag === 'polyline') {
        const fill = String(node.getAttribute('fill') || '').toLowerCase();
        if (fill === 'none') {
          node.style.pointerEvents = 'visibleStroke';
          return;
        }
      }
      node.style.pointerEvents = 'all';
    });

    host.innerHTML = '';
    host.appendChild(imported);
    mountedSvgRef.current = imported;
    callbacksRef.current.registerSvgNode?.(plot.id, imported);
  }, [rawMarkup, plot.id]);

  // Effect 2: Attach pointer handlers ONCE per host (delegated to `hostRef.current`),
  // so dragging or editing NEVER detaches or kills pointer listeners after the first move!
  useEffect(() => {
    const host = hostRef.current;
    if (!host || isExportPreview) return undefined;

    const getSvg = () => host.querySelector('svg');

    const resolveEditableTarget = (rawTarget, imported) => {
      const isFullEdit = Boolean(callbacksRef.current.fullEdit);
      // Always allow selecting Cairo-style word/label groups and legend groups.
      const wordGroup = rawTarget?.closest?.('[data-ngr-group="true"]');
      if (wordGroup && imported.contains(wordGroup)) {
        return wordGroup;
      }
      // In normal mode (Full Edit OFF), only allow editing/moving text & legend elements;
      // lock graph geometry (bars, points, lines, paths, axes) so data cannot be altered by accident.
      if (!isFullEdit) {
        let node = rawTarget;
        while (node && node !== imported) {
          if (node.closest?.('defs, clipPath, mask, pattern, marker')) return null;
          const tag = String(node.tagName || '').toLowerCase();
          if (tag === 'text') return node;
          if (tag === 'tspan' && node.parentElement && String(node.parentElement.tagName || '').toLowerCase() === 'text') {
            return node.parentElement;
          }
          const idOrClass = `${node.getAttribute?.('id') || ''} ${node.getAttribute?.('class') || ''}`;
          if (tag === 'g' && /legend/i.test(idOrClass)) return node;
          node = node.parentElement;
        }
        return null;
      }
      const vb = imported.viewBox?.baseVal;
      const vbW = vb?.width || 0;
      const vbH = vb?.height || 0;
      let node = rawTarget;
      while (node && node !== imported) {
        if (node.closest?.('defs, clipPath, mask, pattern, marker')) return null;
        const tag = String(node.tagName || '').toLowerCase();
        if (tag === 'tspan') {
          node = node.parentElement;
          continue;
        }
        if (EDITABLE_SVG_TAGS.has(tag)) {
          if (tag === 'rect' && vbW > 0 && vbH > 0) {
            const w = parseFloat(node.getAttribute('width') || '0');
            const h = parseFloat(node.getAttribute('height') || '0');
            if (w >= vbW * 0.94 && h >= vbH * 0.94) return null;
          }
          return node;
        }
        node = node.parentElement;
      }
      return null;
    };

    const handleOver = (event) => {
      if (innerDragRef.current) return;
      const imported = getSvg();
      if (!imported) return;
      const target = resolveEditableTarget(event.target, imported);
      if (hoveredInnerRef.current && hoveredInnerRef.current !== selectedInnerRef.current) {
        clearSvgElementOutline(hoveredInnerRef.current);
      }
      hoveredInnerRef.current = target;
      if (target && target !== selectedInnerRef.current) {
        applySvgElementOutline(target, false);
      }
    };

    const handleOut = () => {
      if (innerDragRef.current) return;
      if (hoveredInnerRef.current && hoveredInnerRef.current !== selectedInnerRef.current) {
        clearSvgElementOutline(hoveredInnerRef.current);
      }
      hoveredInnerRef.current = null;
    };

    const handleMove = (event) => {
      const drag = innerDragRef.current;
      if (!drag) return;
      let dx = 0;
      let dy = 0;
      if (drag.invCtm) {
        dx = (event.clientX - drag.startX) * drag.invCtm.a + (event.clientY - drag.startY) * drag.invCtm.c;
        dy = (event.clientX - drag.startX) * drag.invCtm.b + (event.clientY - drag.startY) * drag.invCtm.d;
      } else {
        dx = (event.clientX - drag.startX) / drag.scaleX;
        dy = (event.clientY - drag.startY) / drag.scaleY;
      }
      if (!drag.moved && (Math.abs(dx) > 1 || Math.abs(dy) > 1)) {
        drag.moved = true;
      }
      if (drag.moved) {
        setSvgTranslate(drag.el, drag.originX + dx, drag.originY + dy);
      }
    };

    const handleUp = () => {
      const drag = innerDragRef.current;
      innerDragRef.current = null;
      window.removeEventListener('pointermove', handleMove);
      window.removeEventListener('pointerup', handleUp);
      window.removeEventListener('pointercancel', handleUp);
      if (drag?.moved && drag.imported) {
        const nextUrl = encodeSvgToDataUrl(serializeCleanSvg(drag.imported));
        lastCommittedSourceRef.current = nextUrl;
        drag.imported.__ngrCommittedSource = nextUrl;
        callbacksRef.current.onCommitSource?.(plot.id, nextUrl);
      }
    };

    const handleDown = (event) => {
      if (event.button !== 0) return;
      const imported = getSvg();
      if (!imported) return;
      const target = resolveEditableTarget(event.target, imported);
      if (!target) {
        callbacksRef.current.onPlotBackgroundPointerDown?.(event, plot.id);
        return;
      }
      event.preventDefault();
      event.stopPropagation();

      if (selectedInnerRef.current && selectedInnerRef.current !== target) {
        clearSvgElementOutline(selectedInnerRef.current);
      }
      selectedInnerRef.current = target;
      applySvgElementOutline(target, true);

      callbacksRef.current.onElementSelect?.(plot.id, target, imported, readSvgElementInfo(target));

      const refGroup = target.parentNode && typeof target.parentNode.getScreenCTM === 'function'
        ? target.parentNode
        : imported;
      const ctm = refGroup.getScreenCTM?.() || imported.getScreenCTM?.();
      let invCtm = null;
      try {
        invCtm = ctm ? ctm.inverse() : null;
      } catch {
        invCtm = null;
      }
      const origin = parseSvgTranslate(target.getAttribute('transform'));
      innerDragRef.current = {
        el: target,
        imported,
        startX: event.clientX,
        startY: event.clientY,
        originX: origin.x,
        originY: origin.y,
        invCtm,
        scaleX: ctm?.a || 1,
        scaleY: ctm?.d || 1,
        moved: false
      };
      window.addEventListener('pointermove', handleMove);
      window.addEventListener('pointerup', handleUp);
      window.addEventListener('pointercancel', handleUp);
    };

    host.addEventListener('pointerover', handleOver);
    host.addEventListener('pointerout', handleOut);
    host.addEventListener('pointerdown', handleDown);

    return () => {
      host.removeEventListener('pointerover', handleOver);
      host.removeEventListener('pointerout', handleOut);
      host.removeEventListener('pointerdown', handleDown);
      window.removeEventListener('pointermove', handleMove);
      window.removeEventListener('pointerup', handleUp);
      window.removeEventListener('pointercancel', handleUp);
    };
  }, [isExportPreview, plot.id]);

  // Keep nested SVG bounds synchronized smoothly when moving/resizing the plot
  useEffect(() => {
    const svg = hostRef.current?.querySelector('svg');
    if (!svg) return;
    svg.setAttribute('x', String(plot.x));
    svg.setAttribute('y', String(plot.y));
    svg.setAttribute('width', String(plot.width));
    svg.setAttribute('height', String(plot.height));
  }, [plot.x, plot.y, plot.width, plot.height]);

  if (!rawMarkup) {
    return (
      <image
        href={plot.source}
        x={plot.x}
        y={plot.y}
        width={plot.width}
        height={plot.height}
        preserveAspectRatio="xMidYMid meet"
      />
    );
  }

  return <g ref={hostRef} />;
}
