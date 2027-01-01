import React from 'react';

const CHECKBOX_COL_WIDTH = 40;
const HEADER_HEIGHT = 54;
const HEADER_PAD_X = 16;
const RESIZE_EDGE_PX = 5;

const TYPE_CYCLE_NEXT = {
  continuous: 'discrete',
  discrete: 'nominal',
  nominal: 'ordinal',
  ordinal: 'binary',
  binary: null
};

const getTypeMeta = (effectiveType, isDark) => {
  const map = {
    continuous: { label: 'Q CONT', icon: '#', bg: isDark ? 'rgba(14,165,233,0.20)' : '#e0f2fe', text: isDark ? '#7dd3fc' : '#0369a1', border: isDark ? 'rgba(14,165,233,0.35)' : '#7dd3fc' },
    discrete: { label: 'Q DISC', icon: '#', bg: isDark ? 'rgba(6,182,212,0.20)' : '#cffafe', text: isDark ? '#67e8f9' : '#0e7490', border: isDark ? 'rgba(6,182,212,0.35)' : '#67e8f9' },
    nominal: { label: 'Q NOM', icon: 'A', bg: isDark ? 'rgba(139,92,246,0.20)' : '#ede9fe', text: isDark ? '#c4b5fd' : '#6d28d9', border: isDark ? 'rgba(139,92,246,0.35)' : '#c4b5fd' },
    ordinal: { label: 'Q ORD', icon: '≤', bg: isDark ? 'rgba(245,158,11,0.20)' : '#fef3c7', text: isDark ? '#fcd34d' : '#b45309', border: isDark ? 'rgba(245,158,11,0.35)' : '#fcd34d' },
    binary: { label: 'Q BIN', icon: 'A', bg: isDark ? 'rgba(217,70,239,0.20)' : '#fae8ff', text: isDark ? '#f0abfc' : '#a21caf', border: isDark ? 'rgba(217,70,239,0.35)' : '#f0abfc' },
    identifier: { label: 'ID', icon: 'ID', bg: isDark ? 'rgba(100,116,139,0.22)' : '#e2e8f0', text: isDark ? '#cbd5e1' : '#334155', border: isDark ? 'rgba(100,116,139,0.35)' : '#cbd5e1' }
  };
  return map[effectiveType] || {
    label: 'UNKNOWN',
    icon: '?',
    bg: isDark ? 'rgba(100,116,139,0.20)' : '#e2e8f0',
    text: isDark ? '#cbd5e1' : '#475569',
    border: isDark ? 'rgba(100,116,139,0.35)' : '#cbd5e1'
  };
};

const drawSelectAllCheckbox = (ctx, x, y, checked, isRTheme) => {
  const box = 14;
  const left = Math.round(x - box / 2) + 0.5;
  const top = Math.round(y - box / 2) + 0.5;
  ctx.save();
  ctx.beginPath();
  ctx.roundRect(left, top, box, box, 3);
  if (checked) {
    ctx.fillStyle = '#a1a1aa';
    ctx.fill();
    ctx.strokeStyle = '#71717a';
    ctx.lineWidth = 1;
    ctx.stroke();

    ctx.beginPath();
    ctx.strokeStyle = '#ffffff';
    ctx.lineWidth = 1.8;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.moveTo(left + 3.2, top + 7.2);
    ctx.lineTo(left + 5.8, top + 10.0);
    ctx.lineTo(left + 10.8, top + 4.2);
    ctx.stroke();
  } else {
    ctx.fillStyle = isRTheme ? '#0f172a' : '#ffffff';
    ctx.fill();
    ctx.strokeStyle = isRTheme ? '#0e7490' : '#cbd5e1';
    ctx.lineWidth = 1;
    ctx.stroke();
  }
  ctx.restore();
};

const DataGridCanvasHeader = React.forwardRef(({
  selectedColumns,
  columnWidthOffsets,
  rowIndexWidth,
  totalVisibleRows,
  viewportWidth,
  verticalScrollbarWidth = 0,
  scrollLeft = 0,
  isRTheme,
  isAyuTheme,
  allVisibleRowsSelected,
  toggleVisibleRowsSelection,
  columnColorStyles,
  cellColorStyles,
  cellFontStyles,
  cellTextStyles,
  rangeSelectionBounds,
  editingHeader,
  editingHeaderValue,
  setEditingHeaderValue,
  beginHeaderEdit,
  commitHeaderEdit,
  cancelHeaderEdit,
  onColumnHeaderSelect,
  onColumnHeaderPointerDown,
  onColumnHeaderPointerEnter,
  onColumnHeaderPointerUp,
  onColumnHeaderContextMenu,
  onColumnResizeStart,
  onInsertColumn,
  columnTypeOverrides = {},
  onColumnTypeOverride,
  numericColumns = [],
  ordinalColumns = [],
  columnDataTypes = {}
}, ref) => {
  const canvasRef = React.useRef(null);
  const scrollLeftRef = React.useRef(scrollLeft);
  const liveColResizeRef = React.useRef(null);
  const badgeRectsRef = React.useRef([]);
  const hoverInsertColRef = React.useRef(null);
  const pointerDraggedRef = React.useRef(false);
  const propsRef = React.useRef({});

  propsRef.current = {
    selectedColumns,
    columnWidthOffsets,
    rowIndexWidth,
    totalVisibleRows,
    viewportWidth,
    isRTheme,
    isAyuTheme,
    allVisibleRowsSelected,
    columnColorStyles,
    cellColorStyles,
    cellFontStyles,
    cellTextStyles,
    rangeSelectionBounds,
    editingHeader,
    columnTypeOverrides,
    onColumnTypeOverride,
    onInsertColumn,
    numericColumns,
    ordinalColumns,
    columnDataTypes
  };

  scrollLeftRef.current = scrollLeft;

  const drawFrame = React.useCallback((nextLeft) => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const p = propsRef.current;
    const width = Math.max(1, Math.floor(p.viewportWidth || 1));
    const height = HEADER_HEIGHT;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);

    if (canvas.width !== Math.round(width * dpr) || canvas.height !== Math.round(height * dpr)) {
      canvas.width = Math.round(width * dpr);
      canvas.height = Math.round(height * dpr);
      canvas.style.width = `${width}px`;
      canvas.style.height = `${height}px`;
    }

    const ctx = canvas.getContext('2d', { alpha: false });
    if (!ctx) return;

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    const isDarkHeader = Boolean(p.isRTheme) && !p.isAyuTheme;
    const headerBg = p.isAyuTheme ? '#e5e7eb' : (p.isRTheme ? '#0b1220' : '#f1f5f9');
    const borderColor = p.isRTheme ? 'rgba(22,78,99,0.45)' : '#cbd5e1';
    const textColor = p.isRTheme ? '#e2e8f0' : '#1e293b';
    const selectedColBg = '#e4e4e7';
    const gutterWidth = CHECKBOX_COL_WIDTH + p.rowIndexWidth;
    const safeLeft = Math.max(0, Number(nextLeft) || 0);
    const baseOffsets = p.columnWidthOffsets;
    const liveCol = liveColResizeRef.current;
    let offsets = baseOffsets;
    if (liveCol && liveCol.colIdx >= 0 && liveCol.colIdx < p.selectedColumns.length) {
      const oldW = baseOffsets[liveCol.colIdx + 1] - baseOffsets[liveCol.colIdx];
      const delta = liveCol.width - oldW;
      if (delta !== 0) {
        offsets = baseOffsets.slice();
        for (let i = liveCol.colIdx + 1; i < offsets.length; i += 1) {
          offsets[i] += delta;
        }
      }
    }
    const colCount = p.selectedColumns.length;

    ctx.fillStyle = headerBg;
    ctx.fillRect(0, 0, width, height);

    const badgeRects = [];

    // 1. Draw visible column headers clipped right of gutter
    if (colCount > 0) {
      let low = 0;
      let high = colCount;
      while (low < high) {
        const mid = (low + high) >> 1;
        if (offsets[mid + 1] <= safeLeft) low = mid + 1;
        else high = mid;
      }
      const startCol = Math.max(0, low);
      const visibleRight = safeLeft + Math.max(0, width - gutterWidth);
      let endCol = startCol;
      while (endCol < colCount && offsets[endCol] < visibleRight) endCol += 1;
      endCol = Math.min(colCount, endCol);

      ctx.save();
      ctx.beginPath();
      ctx.rect(gutterWidth, 0, Math.max(0, width - gutterWidth), height);
      ctx.clip();

      const rb = p.rangeSelectionBounds;
      const lastRowIdx = Math.max(0, p.totalVisibleRows - 1);

      for (let colIdx = startCol; colIdx < endCol; colIdx += 1) {
        const colName = p.selectedColumns[colIdx];
        const cellX = gutterWidth + offsets[colIdx] - safeLeft;
        const cellW = offsets[colIdx + 1] - offsets[colIdx];
        if (cellW <= 0) continue;

        const colorMeta = p.columnColorStyles?.[colName];
        const headerKey = `header::${colName}`;
        const cellColor = p.cellColorStyles?.[headerKey];
        const cellText = p.cellTextStyles?.[headerKey];
        const cellFont = p.cellFontStyles?.[headerKey];
        const isColumnSelected = Boolean(
          rb
          && rb.rowStart === 0
          && rb.rowEnd === lastRowIdx
          && colIdx >= rb.colStart
          && colIdx <= rb.colEnd
        );

        const bg = cellColor?.backgroundColor
          || colorMeta?.headerTint
          || (isColumnSelected ? selectedColBg : headerBg);
        ctx.fillStyle = bg;
        ctx.fillRect(cellX, 0, cellW, height);

        if (p.editingHeader !== colName) {
          // Column title
          const fontSize = cellFont?.fontSize || '13px';
          const fontFamily = cellFont?.fontFamily || 'ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
          const fontWeight = cellText?.fontWeight || '700';
          ctx.font = `${fontWeight} ${fontSize} ${fontFamily}`;
          ctx.fillStyle = cellText?.color || cellColor?.color || colorMeta?.headerText || (p.isAyuTheme ? '#0f172a' : textColor);
          ctx.textBaseline = 'middle';
          ctx.textAlign = cellText?.textAlign === 'center' ? 'center' : (cellText?.textAlign === 'right' ? 'right' : 'left');
          const titleX = ctx.textAlign === 'center'
            ? cellX + cellW / 2
            : (ctx.textAlign === 'right' ? cellX + cellW - HEADER_PAD_X : cellX + HEADER_PAD_X);

          ctx.save();
          ctx.beginPath();
          ctx.rect(cellX + 2, 2, Math.max(0, cellW - 4), 26);
          ctx.clip();
          ctx.fillText(colName, titleX, p.onColumnTypeOverride ? 18 : height / 2);
          ctx.restore();

          // Type badge
          if (p.onColumnTypeOverride && cellW > 36) {
            const override = p.columnTypeOverrides?.[colName];
            const isOrdinalAuto = !override && p.ordinalColumns?.includes(colName);
            const isNumericAuto = !override && p.numericColumns?.includes(colName);
            const effectiveType = override || p.columnDataTypes?.[colName] || (isOrdinalAuto ? 'ordinal' : (isNumericAuto ? 'continuous' : 'nominal'));
            const meta = getTypeMeta(effectiveType, isDarkHeader);
            const badgeText = `${meta.icon} ${meta.label}`;
            ctx.font = '700 9px ui-sans-serif, system-ui, -apple-system, sans-serif';
            const textW = ctx.measureText(badgeText).width;
            const bw = Math.min(cellW - 16, Math.ceil(textW + 10));
            const bh = 16;
            const bx = cellX + HEADER_PAD_X;
            const by = 30;

            ctx.save();
            ctx.beginPath();
            ctx.roundRect(bx, by, bw, bh, 3);
            ctx.fillStyle = meta.bg;
            ctx.fill();
            ctx.strokeStyle = meta.border;
            ctx.lineWidth = override ? 1.4 : 0.8;
            ctx.stroke();

            ctx.fillStyle = meta.text;
            ctx.textAlign = 'left';
            ctx.textBaseline = 'middle';
            ctx.beginPath();
            ctx.rect(bx + 2, by, Math.max(0, bw - 4), bh);
            ctx.clip();
            ctx.fillText(badgeText, bx + 5, by + bh / 2 + 0.5);
            ctx.restore();

            badgeRects.push({ colIdx, colName, x: bx, y: by, w: bw, h: bh });
          }
        }

        // Right column border
        ctx.fillStyle = borderColor;
        ctx.fillRect(Math.floor(cellX + cellW - 1), 0, 1, height);

        // Selected top/bottom accent border
        if (isColumnSelected) {
          ctx.fillStyle = '#71717a';
          ctx.fillRect(cellX, height - 2, cellW, 2);
        }
      }

      ctx.restore();
    }

    badgeRectsRef.current = badgeRects;

    // Bottom border across header
    ctx.fillStyle = borderColor;
    ctx.fillRect(0, height - 1, width, 1);

    // 2. Sticky left gutter (select-all checkbox + #)
    ctx.fillStyle = headerBg;
    ctx.fillRect(0, 0, gutterWidth, height - 1);
    drawSelectAllCheckbox(ctx, CHECKBOX_COL_WIDTH / 2, height / 2, Boolean(p.allVisibleRowsSelected), p.isRTheme);

    ctx.font = '600 13px ui-sans-serif, system-ui, -apple-system, sans-serif';
    ctx.fillStyle = p.isAyuTheme ? '#0f172a' : textColor;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('#', CHECKBOX_COL_WIDTH + p.rowIndexWidth / 2, height / 2 + 0.5);

    ctx.fillStyle = borderColor;
    ctx.fillRect(CHECKBOX_COL_WIDTH - 1, 0, 1, height);
    ctx.fillRect(gutterWidth - 1, 0, 1, height);

    // 3. Draw circular "+" insert-column button on hover near any column boundary
    const hoverInsert = hoverInsertColRef.current;
    if (p.onInsertColumn && hoverInsert) {
      const { x: bx, y: by } = hoverInsert;
      const r = 8;
      ctx.save();
      ctx.beginPath();
      ctx.arc(bx, by, r, 0, Math.PI * 2);
      ctx.fillStyle = '#52525b';
      ctx.fill();
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = 1.25;
      ctx.stroke();

      ctx.beginPath();
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = 1.6;
      ctx.lineCap = 'round';
      ctx.moveTo(bx - 3.5, by);
      ctx.lineTo(bx + 3.5, by);
      ctx.moveTo(bx, by - 3.5);
      ctx.lineTo(bx, by + 3.5);
      ctx.stroke();
      ctx.restore();
    }
  }, []);

  React.useImperativeHandle(ref, () => ({
    renderFrame: (nextLeft) => {
      scrollLeftRef.current = nextLeft;
      drawFrame(nextLeft);
    },
    setLiveColumnResize: (colIdx, width) => {
      liveColResizeRef.current = { colIdx, width };
      drawFrame(scrollLeftRef.current);
    },
    clearLiveColumnResize: () => {
      liveColResizeRef.current = null;
    }
  }), [drawFrame]);

  React.useEffect(() => {
    drawFrame(scrollLeftRef.current);
  }, [
    drawFrame,
    selectedColumns,
    columnWidthOffsets,
    rowIndexWidth,
    totalVisibleRows,
    viewportWidth,
    scrollLeft,
    isRTheme,
    isAyuTheme,
    allVisibleRowsSelected,
    columnColorStyles,
    cellColorStyles,
    cellFontStyles,
    cellTextStyles,
    rangeSelectionBounds,
    editingHeader,
    columnTypeOverrides,
    numericColumns,
    ordinalColumns,
    columnDataTypes
  ]);

  const hitTest = React.useCallback((clientX, clientY) => {
    const canvas = canvasRef.current;
    if (!canvas) return null;
    const rect = canvas.getBoundingClientRect();
    const x = clientX - rect.left;
    const y = clientY - rect.top;
    const p = propsRef.current;
    const gutterWidth = CHECKBOX_COL_WIDTH + p.rowIndexWidth;
    const safeLeft = Math.max(0, scrollLeftRef.current || 0);
    const centerY = HEADER_HEIGHT / 2;

    // Keep clicking/hovering inside the currently drawn "+" circle locked to its target.
    const activeInsert = hoverInsertColRef.current;
    if (p.onInsertColumn && activeInsert) {
      const dx = x - activeInsert.x;
      const dy = y - activeInsert.y;
      if (dx * dx + dy * dy <= 11 * 11) {
        return { zone: 'insert-col', target: activeInsert.target, x: activeInsert.x, y: activeInsert.y };
      }
    }

    // Check "+" insert-column buttons centered vertically along column boundaries.
    if (p.onInsertColumn && Math.abs(y - centerY) <= 18) {
      if (Math.abs(x - gutterWidth) <= 12) {
        return { zone: 'insert-col', target: null, x: gutterWidth, y: centerY };
      }
      const contentXForInsert = x - gutterWidth + safeLeft;
      const offsetsForInsert = p.columnWidthOffsets;
      for (let i = 0; i < p.selectedColumns.length; i += 1) {
        const edgeX = offsetsForInsert[i + 1];
        if (Math.abs(edgeX - contentXForInsert) <= 12) {
          const screenX = Math.min(rect.width - 9, gutterWidth + edgeX - safeLeft);
          return { zone: 'insert-col', target: p.selectedColumns[i], x: screenX, y: centerY };
        }
      }
    }

    if (x < CHECKBOX_COL_WIDTH) return { zone: 'checkbox' };
    if (x < gutterWidth) return { zone: 'row-index-header' };

    for (const b of badgeRectsRef.current) {
      if (x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h) {
        return { zone: 'badge', colIdx: b.colIdx, colName: b.colName };
      }
    }

    const contentX = x - gutterWidth + Math.max(0, scrollLeftRef.current || 0);
    const offsets = p.columnWidthOffsets;
    let low = 0;
    let high = p.selectedColumns.length;
    while (low < high) {
      const mid = (low + high) >> 1;
      if (offsets[mid + 1] <= contentX) low = mid + 1;
      else high = mid;
    }
    if (low >= p.selectedColumns.length) return null;
    const colIdx = low;
    const colName = p.selectedColumns[colIdx];
    const nearColRight = Math.abs(offsets[colIdx + 1] - contentX) <= RESIZE_EDGE_PX;
    return { zone: 'header', colIdx, colName, nearColRight };
  }, []);

  const handleMouseMove = React.useCallback((event) => {
    const hit = hitTest(event.clientX, event.clientY);
    const canvas = canvasRef.current;
    if (canvas) {
      if (hit?.zone === 'insert-col') canvas.style.cursor = 'pointer';
      else if (hit?.zone === 'header' && hit.nearColRight) canvas.style.cursor = 'col-resize';
      else if (hit?.zone === 'checkbox' || hit?.zone === 'badge' || hit?.zone === 'header') canvas.style.cursor = 'pointer';
      else canvas.style.cursor = 'default';
    }
    const prevInsert = hoverInsertColRef.current;
    const nextInsert = hit?.zone === 'insert-col' ? { target: hit.target, x: hit.x, y: hit.y } : null;
    if ((prevInsert?.target !== nextInsert?.target) || (Boolean(prevInsert) !== Boolean(nextInsert))) {
      hoverInsertColRef.current = nextInsert;
      drawFrame(scrollLeftRef.current);
    }
    if (event.buttons === 1 && hit?.zone === 'header' && !hit.nearColRight) {
      pointerDraggedRef.current = true;
      onColumnHeaderPointerEnter?.(hit.colName);
    }
  }, [drawFrame, hitTest, onColumnHeaderPointerEnter]);

  const handleMouseLeave = React.useCallback(() => {
    if (hoverInsertColRef.current) {
      hoverInsertColRef.current = null;
      drawFrame(scrollLeftRef.current);
    }
  }, [drawFrame]);

  const handleMouseDown = React.useCallback((event) => {
    pointerDraggedRef.current = false;
    const hit = hitTest(event.clientX, event.clientY);
    if (!hit) return;
    if (hit.zone === 'insert-col') {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    if (hit.zone === 'header' && hit.nearColRight) {
      event.preventDefault();
      event.stopPropagation();
      onColumnResizeStart?.(hit.colName, event);
      return;
    }
    if (hit.zone === 'header') {
      onColumnHeaderPointerDown?.(hit.colName, event);
    }
  }, [hitTest, onColumnHeaderPointerDown, onColumnResizeStart]);

  const handleMouseUp = React.useCallback(() => {
    onColumnHeaderPointerUp?.();
  }, [onColumnHeaderPointerUp]);

  const handleClick = React.useCallback((event) => {
    if (pointerDraggedRef.current) {
      pointerDraggedRef.current = false;
      return;
    }
    const hit = hitTest(event.clientX, event.clientY);
    if (!hit) return;
    if (hit.zone === 'insert-col') {
      event.preventDefault();
      event.stopPropagation();
      propsRef.current.onInsertColumn?.(hit.target);
      return;
    }
    if (hit.zone === 'checkbox') {
      toggleVisibleRowsSelection?.(!allVisibleRowsSelected);
    } else if (hit.zone === 'badge' && onColumnTypeOverride) {
      event.preventDefault();
      event.stopPropagation();
      const override = columnTypeOverrides?.[hit.colName];
      const nextType = override ? TYPE_CYCLE_NEXT[override] : 'continuous';
      onColumnTypeOverride(hit.colName, nextType);
    } else if (hit.zone === 'header' && !hit.nearColRight) {
      onColumnHeaderSelect?.(hit.colName, event);
    }
  }, [allVisibleRowsSelected, columnTypeOverrides, hitTest, onColumnHeaderSelect, onColumnTypeOverride, toggleVisibleRowsSelection]);

  const handleDoubleClick = React.useCallback((event) => {
    const hit = hitTest(event.clientX, event.clientY);
    if (hit?.zone === 'header' && !hit.nearColRight) {
      beginHeaderEdit?.(hit.colName);
    }
  }, [beginHeaderEdit, hitTest]);

  const handleContextMenu = React.useCallback((event) => {
    const hit = hitTest(event.clientX, event.clientY);
    if (hit?.zone === 'header') {
      onColumnHeaderContextMenu?.(hit.colName, event);
    }
  }, [hitTest, onColumnHeaderContextMenu]);

  // Real <input> overlay only when actively renaming a header.
  let editorOverlay = null;
  if (editingHeader !== null && editingHeader !== undefined && editingHeader !== false) {
    const colIdx = selectedColumns.indexOf(editingHeader);
    if (colIdx >= 0) {
      const gutterWidth = CHECKBOX_COL_WIDTH + rowIndexWidth;
      const cellX = gutterWidth + columnWidthOffsets[colIdx] - Math.max(0, scrollLeft || 0);
      const cellW = columnWidthOffsets[colIdx + 1] - columnWidthOffsets[colIdx];
      editorOverlay = (
        <div
          style={{
            position: 'absolute',
            left: `${cellX}px`,
            top: 0,
            width: `${cellW}px`,
            height: `${HEADER_HEIGHT}px`,
            padding: '8px 6px',
            display: 'flex',
            alignItems: 'center',
            zIndex: 25,
            boxSizing: 'border-box',
            background: isRTheme ? '#0b1220' : '#f1f5f9'
          }}
        >
          <input
            autoFocus
            value={editingHeaderValue}
            onChange={(e) => setEditingHeaderValue(e.target.value)}
            onBlur={() => commitHeaderEdit()}
            placeholder="Column name"
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                e.preventDefault();
                commitHeaderEdit();
              } else if (e.key === 'Escape') {
                e.preventDefault();
                cancelHeaderEdit();
              }
            }}
            className={`data-grid-column-header-input w-full text-sm px-2 py-1 font-medium rounded border ${isRTheme
              ? 'bg-white border-slate-400 text-black'
              : 'bg-white border-slate-300 text-slate-700'
              }`}
          />
        </div>
      );
    }
  }

  return (
    <div
      className="data-grid-header-viewport relative flex-none overflow-hidden z-20"
      style={{
        height: `${HEADER_HEIGHT}px`,
        marginRight: verticalScrollbarWidth
      }}
    >
      <canvas
        ref={canvasRef}
        className="block select-none"
        onMouseMove={handleMouseMove}
        onMouseLeave={handleMouseLeave}
        onMouseDown={handleMouseDown}
        onMouseUp={handleMouseUp}
        onClick={handleClick}
        onDoubleClick={handleDoubleClick}
        onContextMenu={handleContextMenu}
      />
      {editorOverlay}
    </div>
  );
});

export default DataGridCanvasHeader;
