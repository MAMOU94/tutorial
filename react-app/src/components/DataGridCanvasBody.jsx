import React from 'react';

const CHECKBOX_COL_WIDTH = 40;
const CELL_PAD_X = 16;
const RESIZE_EDGE_PX = 5;

const resolveFontString = (fontMeta, textMeta, defaults) => {
  const style = textMeta?.fontStyle || defaults?.fontStyle || 'normal';
  const weight = textMeta?.fontWeight || defaults?.fontWeight || '400';
  const rawSize = fontMeta?.fontSize || defaults?.fontSize || '13px';
  const size = typeof rawSize === 'number' ? `${rawSize}px` : rawSize;
  const family = fontMeta?.fontFamily || defaults?.fontFamily || 'ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
  return `${style} ${weight} ${size} ${family}`;
};

const drawCheckbox = (ctx, x, y, checked, hovered, isRTheme) => {
  const box = 14;
  const left = Math.round(x - box / 2) + 0.5;
  const top = Math.round(y - box / 2) + 0.5;
  const radius = 3;

  if (!checked && !hovered) return;

  ctx.save();
  ctx.beginPath();
  ctx.roundRect(left, top, box, box, radius);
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
    ctx.fillStyle = '#ffffff';
    ctx.fill();
    ctx.strokeStyle = isRTheme ? '#0e7490' : '#cbd5e1';
    ctx.lineWidth = 1;
    ctx.stroke();
  }
  ctx.restore();
};

const isMissingValue = (value) => (
  value === null
  || value === undefined
  || (typeof value === 'number' && Number.isNaN(value))
  || String(value).trim() === ''
  || String(value).trim().toLowerCase() === 'na'
  || String(value).trim().toLowerCase() === 'nan'
);

const DataGridCanvasBody = React.forwardRef(({
  fullData,
  selectedColumns,
  columnWidthOffsets,
  getColumnWidth,
  rowIndexWidth,
  totalVisibleRows,
  resolveVisibleRowIndex,
  getVisibleRowOffset,
  rowHeightLayout,
  maxScrollTop,
  logicalMaxScrollTop,
  viewportWidth,
  viewportHeight,
  scrollLeft,
  scrollTop,
  isRTheme,
  isAyuTheme,
  isRowChecked,
  toggleRow,
  editingCell,
  jumpToCellTarget,
  rangeSelectionBounds,
  columnColorStyles,
  cellColorStyles,
  cellFontStyles,
  cellTextStyles,
  formattingDefaults,
  columnCellColorStyles,
  columnFontStyles,
  columnTextStyles,
  cellColorRanges,
  cellFontRanges,
  cellTextRanges,
  findGridRangeStyle,
  beginCellEdit,
  onCellPointerDown,
  onCellPointerEnter,
  onCellPointerUp,
  onCellContextMenu,
  onRowHeaderContextMenu,
  onRowHeaderSelect,
  onRowResizeStart,
  onColumnResizeStart,
  onInsertRow,
  commitCellEdit,
  navigateCellEdit,
  cancelCellEdit,
  editingValueRef
}, ref) => {
  const canvasRef = React.useRef(null);
  const hoverStateRef = React.useRef({ rowPos: -1, colIndex: -1 });
  const hoverInsertRowRef = React.useRef(null);
  const scrollStateRef = React.useRef({ left: scrollLeft, top: scrollTop });
  const liveColResizeRef = React.useRef(null);
  const liveRowResizeRef = React.useRef(null);
  const rafDrawRef = React.useRef(null);
  const pointerDraggedRef = React.useRef(false);
  const propsRef = React.useRef({});

  propsRef.current = {
    fullData,
    selectedColumns,
    columnWidthOffsets,
    getColumnWidth,
    rowIndexWidth,
    totalVisibleRows,
    resolveVisibleRowIndex,
    getVisibleRowOffset,
    rowHeightLayout,
    maxScrollTop,
    logicalMaxScrollTop,
    viewportWidth,
    viewportHeight,
    isRTheme,
    isAyuTheme,
    isRowChecked,
    toggleRow,
    editingCell,
    jumpToCellTarget,
    rangeSelectionBounds,
    columnColorStyles,
    cellColorStyles,
    cellFontStyles,
    cellTextStyles,
    formattingDefaults,
    columnCellColorStyles,
    columnFontStyles,
    columnTextStyles,
    cellColorRanges,
    cellFontRanges,
    cellTextRanges,
    onInsertRow,
    findGridRangeStyle
  };

  scrollStateRef.current.left = scrollLeft;
  scrollStateRef.current.top = scrollTop;

  const drawFrame = React.useCallback((nextLeft, nextTop) => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const p = propsRef.current;
    const width = Math.max(1, Math.floor(p.viewportWidth || 1));
    const height = Math.max(1, Math.floor(p.viewportHeight || 1));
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

    const safeLeft = Math.max(0, Number(nextLeft) || 0);
    const safePhysicalTop = Math.max(0, Math.min(Number(nextTop) || 0, p.maxScrollTop || 0));
    const logicalTop = p.maxScrollTop > 0 && p.logicalMaxScrollTop > 0
      ? (safePhysicalTop / p.maxScrollTop) * p.logicalMaxScrollTop
      : 0;

    // Background fill
    ctx.fillStyle = p.isAyuTheme || p.isRTheme ? '#ffffff' : '#ffffff';
    ctx.fillRect(0, 0, width, height);

    const colCount = p.selectedColumns.length;
    const rowCount = p.totalVisibleRows;
    if (colCount === 0 || rowCount === 0) return;

    const gutterWidth = CHECKBOX_COL_WIDTH + p.rowIndexWidth;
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
    const liveRow = liveRowResizeRef.current;
    const defaultRowHeight = (liveRow && liveRow.mode === 'all')
      ? liveRow.height
      : (p.rowHeightLayout?.defaultHeight || 42);
    const baseOverrides = p.rowHeightLayout?.overrides || {};
    const getLiveRowHeight = (origIdx) => {
      if (liveRow && liveRow.mode === 'all') return liveRow.height;
      if (liveRow && liveRow.mode === 'single' && liveRow.rowIndex === origIdx) return liveRow.height;
      return baseOverrides[origIdx] || defaultRowHeight;
    };
    const getLiveRowOffset = (pos) => {
      if (liveRow && liveRow.mode === 'all') return pos * liveRow.height;
      let offset = p.getVisibleRowOffset(pos);
      if (liveRow && liveRow.mode === 'single') {
        const targetOrig = liveRow.rowIndex;
        const oldH = baseOverrides[targetOrig] || defaultRowHeight;
        const delta = liveRow.height - oldH;
        if (delta !== 0) {
          const prevPos = p.resolveVisibleRowIndex(pos - 1);
          if (pos > 0 && p.getVisibleRowOffset(pos) > 0) {
            // Adjust offsets below the resized row linearly when inside viewport.
            if (liveRow.visiblePos >= 0 && pos > liveRow.visiblePos) offset += delta;
          }
          void prevPos;
        }
      }
      return offset;
    };

    // Binary search first visible row
    let low = 0;
    let high = rowCount;
    while (low < high) {
      const mid = (low + high) >> 1;
      if (getLiveRowOffset(mid + 1) <= logicalTop) low = mid + 1;
      else high = mid;
    }
    const startRowPos = Math.max(0, low);

    // Binary search first visible column
    low = 0;
    high = colCount;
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

    const rangeBounds = p.rangeSelectionBounds;
    const hasCustomRanges = (p.cellColorRanges?.length || 0) > 0
      || (p.cellFontRanges?.length || 0) > 0
      || (p.cellTextRanges?.length || 0) > 0;
    const hoverRowPos = hoverStateRef.current.rowPos;

    // Subtle Excel/DEM grid border color & neutral light-gray selection
    const borderColor = '#d4d4d8';
    const rowBorderColor = p.isRTheme ? 'rgba(0,0,0,0.12)' : '#e4e4e7';
    const selectedRowBg = '#f4f4f5';
    const hoverRowBg = '#f4f4f5';
    const gutterSelectedBg = '#e4e4e7';
    const rangeBg = 'rgba(113, 113, 122, 0.14)';
    const rangeBorderColor = '#71717a';
    const highlightBorderColor = '#52525b';
    const defaultTextColor = p.isRTheme ? '#000000' : '#334155';
    const missingTextColor = '#94a3b8';
    const rowIndexTextColor = p.isRTheme ? 'rgba(0,0,0,0.75)' : '#64748b';
    const defaultFont = resolveFontString(null, null, p.formattingDefaults);

    // 1. Draw data cells clipped right of the sticky gutter
    ctx.save();
    ctx.beginPath();
    ctx.rect(gutterWidth, 0, Math.max(0, width - gutterWidth), height);
    ctx.clip();

    let rowPos = startRowPos;
    let y = getLiveRowOffset(rowPos) - logicalTop;

    ctx.textBaseline = 'middle';

    while (rowPos < rowCount && y < height) {
      const originalIndex = p.resolveVisibleRowIndex(rowPos);
      const rowHeight = getLiveRowHeight(originalIndex);
      const row = p.fullData?.[originalIndex] || {};
      const isSelected = Boolean(p.isRowChecked?.(originalIndex));
      const isHovered = rowPos === hoverRowPos;

      const baseBg = isSelected ? selectedRowBg : (isHovered ? hoverRowBg : '#ffffff');
      ctx.fillStyle = baseBg;
      ctx.fillRect(gutterWidth, y, width - gutterWidth, rowHeight);

      for (let colIdx = startCol; colIdx < endCol; colIdx += 1) {
        const colName = p.selectedColumns[colIdx];
        const cellX = gutterWidth + offsets[colIdx] - safeLeft;
        const cellW = offsets[colIdx + 1] - offsets[colIdx];
        if (cellW <= 0) continue;

        const cellKey = `${originalIndex}::${colName}`;
        const colColor = p.columnColorStyles?.[colName];
        const colCellColor = p.columnCellColorStyles?.[colName];
        const cellColor = p.cellColorStyles?.[cellKey];
        const colFont = p.columnFontStyles?.[colName];
        const cellFont = p.cellFontStyles?.[cellKey];
        const colText = p.columnTextStyles?.[colName];
        const cellText = p.cellTextStyles?.[cellKey];

        const rangeColor = hasCustomRanges ? p.findGridRangeStyle?.(p.cellColorRanges, rowPos, colIdx) : null;
        const rangeFont = hasCustomRanges ? p.findGridRangeStyle?.(p.cellFontRanges, rowPos, colIdx) : null;
        const rangeText = hasCustomRanges ? p.findGridRangeStyle?.(p.cellTextRanges, rowPos, colIdx) : null;

        const bg = cellColor?.backgroundColor
          || rangeColor?.backgroundColor
          || colCellColor?.backgroundColor
          || colColor?.cellTint
          || null;

        if (bg) {
          ctx.fillStyle = bg;
          ctx.fillRect(cellX, y, cellW, rowHeight);
        }

        const isRangeSelected = Boolean(
          rangeBounds
          && rowPos >= rangeBounds.rowStart
          && rowPos <= rangeBounds.rowEnd
          && colIdx >= rangeBounds.colStart
          && colIdx <= rangeBounds.colEnd
        );
        if (isRangeSelected) {
          ctx.fillStyle = rangeBg;
          ctx.fillRect(cellX, y, cellW, rowHeight);
        }

        // Cell value text
        const isEditing = p.editingCell?.rowIndex === originalIndex && p.editingCell?.columnName === colName;
        if (!isEditing) {
          const rawVal = row?.[colName];
          const isEmpty = isMissingValue(rawVal);
          const text = isEmpty ? 'NA' : String(rawVal);
          const resolvedFont = (cellFont || rangeFont || colFont || cellText || rangeText || colText)
            ? resolveFontString(
              cellFont || rangeFont || colFont,
              cellText || rangeText || colText,
              p.formattingDefaults
            )
            : defaultFont;
          const fontToUse = isEmpty ? `italic ${resolvedFont.replace(/^italic\s+/i, '')}` : resolvedFont;
          ctx.font = fontToUse;
          ctx.fillStyle = isEmpty
            ? missingTextColor
            : (cellText?.color || rangeText?.color || colText?.color || cellColor?.color || p.formattingDefaults?.color || defaultTextColor);

          const textAlign = cellText?.textAlign || rangeText?.textAlign || colText?.textAlign || 'left';
          ctx.textAlign = textAlign === 'center' ? 'center' : (textAlign === 'right' ? 'right' : 'left');
          const textX = textAlign === 'center'
            ? cellX + cellW / 2
            : (textAlign === 'right' ? cellX + cellW - CELL_PAD_X : cellX + CELL_PAD_X);

          ctx.save();
          ctx.beginPath();
          ctx.rect(cellX + 2, y + 1, Math.max(0, cellW - 4), Math.max(0, rowHeight - 2));
          ctx.clip();
          ctx.fillText(text, textX, y + rowHeight / 2 + 0.5);
          ctx.restore();
        }

        // Right column border
        ctx.fillStyle = borderColor;
        ctx.fillRect(Math.floor(cellX + cellW - 1), y, 1, rowHeight);

        // Range selection border edges
        if (isRangeSelected) {
          ctx.fillStyle = rangeBorderColor;
          if (rowPos === rangeBounds.rowStart) ctx.fillRect(cellX, y, cellW, 2);
          if (rowPos === rangeBounds.rowEnd) ctx.fillRect(cellX, y + rowHeight - 2, cellW, 2);
          if (colIdx === rangeBounds.colStart) ctx.fillRect(cellX, y, 2, rowHeight);
          if (colIdx === rangeBounds.colEnd) ctx.fillRect(cellX + cellW - 2, y, 2, rowHeight);
        }

        // Highlighted jump-to cell
        if (p.jumpToCellTarget?.rowIndex === originalIndex && p.jumpToCellTarget?.columnName === colName) {
          ctx.strokeStyle = highlightBorderColor;
          ctx.lineWidth = 2;
          ctx.strokeRect(cellX + 1, y + 1, Math.max(0, cellW - 2), Math.max(0, rowHeight - 2));
        }
      }

      // Row bottom border
      ctx.fillStyle = rowBorderColor;
      ctx.fillRect(gutterWidth, Math.floor(y + rowHeight - 1), width - gutterWidth, 1);

      y += rowHeight;
      rowPos += 1;
    }

    ctx.restore();

    // 2. Draw sticky left gutter (checkbox + row index)
    ctx.save();
    rowPos = startRowPos;
    y = getLiveRowOffset(rowPos) - logicalTop;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';

    while (rowPos < rowCount && y < height) {
      const originalIndex = p.resolveVisibleRowIndex(rowPos);
      const rowHeight = getLiveRowHeight(originalIndex);
      const isSelected = Boolean(p.isRowChecked?.(originalIndex));
      const isHovered = rowPos === hoverRowPos;
      const rowHeaderKey = `row-header::${originalIndex}`;
      const rhColor = p.cellColorStyles?.[rowHeaderKey];
      const rhText = p.cellTextStyles?.[rowHeaderKey];

      // Checkbox column background
      ctx.fillStyle = isSelected ? gutterSelectedBg : (isHovered ? hoverRowBg : '#f8fafc');
      ctx.fillRect(0, y, CHECKBOX_COL_WIDTH, rowHeight);
      drawCheckbox(ctx, CHECKBOX_COL_WIDTH / 2, y + rowHeight / 2, isSelected, isHovered, p.isRTheme);

      // Row index column background
      ctx.fillStyle = rhColor?.backgroundColor || (isSelected ? gutterSelectedBg : (isHovered ? '#e2e8f0' : '#f1f5f9'));
      ctx.fillRect(CHECKBOX_COL_WIDTH, y, p.rowIndexWidth, rowHeight);

      ctx.font = '12.5px ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace';
      ctx.fillStyle = rhText?.color || rhColor?.color || rowIndexTextColor;
      ctx.fillText(String(originalIndex + 1), CHECKBOX_COL_WIDTH + p.rowIndexWidth / 2, y + rowHeight / 2 + 0.5);

      // Borders
      ctx.fillStyle = rowBorderColor;
      ctx.fillRect(0, Math.floor(y + rowHeight - 1), gutterWidth, 1);
      ctx.fillStyle = borderColor;
      ctx.fillRect(CHECKBOX_COL_WIDTH - 1, y, 1, rowHeight);
      ctx.fillRect(gutterWidth - 1, y, 1, rowHeight);

      y += rowHeight;
      rowPos += 1;
    }

    // 3. Draw circular "+" insert-row button on hover near row bottom boundary in the "#" gutter
    const hoverInsertRow = hoverInsertRowRef.current;
    if (p.onInsertRow && hoverInsertRow) {
      const { x: bx, y: by } = hoverInsertRow;
      if (by >= 0 && by <= height) {
        const r = 7.5;
        ctx.beginPath();
        ctx.arc(bx, by, r, 0, Math.PI * 2);
        ctx.fillStyle = '#52525b';
        ctx.fill();
        ctx.strokeStyle = '#ffffff';
        ctx.lineWidth = 1.25;
        ctx.stroke();

        ctx.beginPath();
        ctx.strokeStyle = '#ffffff';
        ctx.lineWidth = 1.5;
        ctx.lineCap = 'round';
        ctx.moveTo(bx - 3.2, by);
        ctx.lineTo(bx + 3.2, by);
        ctx.moveTo(bx, by - 3.2);
        ctx.lineTo(bx, by + 3.2);
        ctx.stroke();
      }
    }

    ctx.restore();
  }, []);

  React.useImperativeHandle(ref, () => ({
    renderFrame: (nextLeft, nextTop) => {
      scrollStateRef.current.left = nextLeft;
      scrollStateRef.current.top = nextTop;
      drawFrame(nextLeft, nextTop);
    },
    setLiveColumnResize: (colIdx, width) => {
      liveColResizeRef.current = { colIdx, width };
      drawFrame(scrollStateRef.current.left, scrollStateRef.current.top);
    },
    clearLiveColumnResize: () => {
      liveColResizeRef.current = null;
    },
    setLiveRowResize: (mode, rowIndex, height, visiblePos = -1) => {
      liveRowResizeRef.current = { mode, rowIndex, height, visiblePos };
      drawFrame(scrollStateRef.current.left, scrollStateRef.current.top);
    },
    clearLiveRowResize: () => {
      liveRowResizeRef.current = null;
    }
  }), [drawFrame]);

  // Repaint whenever data, styles, selection, or viewport size changes.
  React.useEffect(() => {
    if (rafDrawRef.current) cancelAnimationFrame(rafDrawRef.current);
    rafDrawRef.current = requestAnimationFrame(() => {
      rafDrawRef.current = null;
      drawFrame(scrollStateRef.current.left, scrollStateRef.current.top);
    });
    return () => {
      if (rafDrawRef.current) {
        cancelAnimationFrame(rafDrawRef.current);
        rafDrawRef.current = null;
      }
    };
  }, [
    drawFrame,
    fullData,
    selectedColumns,
    columnWidthOffsets,
    rowIndexWidth,
    totalVisibleRows,
    rowHeightLayout,
    viewportWidth,
    viewportHeight,
    scrollLeft,
    scrollTop,
    isRTheme,
    isAyuTheme,
    editingCell,
    jumpToCellTarget,
    rangeSelectionBounds,
    columnColorStyles,
    cellColorStyles,
    cellFontStyles,
    cellTextStyles,
    formattingDefaults,
    columnCellColorStyles,
    columnFontStyles,
    columnTextStyles,
    cellColorRanges,
    cellFontRanges,
    cellTextRanges
  ]);

  const hitTest = React.useCallback((clientX, clientY) => {
    const canvas = canvasRef.current;
    if (!canvas) return null;
    const rect = canvas.getBoundingClientRect();
    const x = clientX - rect.left;
    const y = clientY - rect.top;
    const p = propsRef.current;
    const safeLeft = Math.max(0, scrollStateRef.current.left || 0);
    const safePhysicalTop = Math.max(0, Math.min(scrollStateRef.current.top || 0, p.maxScrollTop || 0));
    const logicalTop = p.maxScrollTop > 0 && p.logicalMaxScrollTop > 0
      ? (safePhysicalTop / p.maxScrollTop) * p.logicalMaxScrollTop
      : 0;
    const targetLogicalY = logicalTop + y;

    if (p.totalVisibleRows <= 0 || p.selectedColumns.length <= 0) return null;

    let low = 0;
    let high = p.totalVisibleRows;
    while (low < high) {
      const mid = (low + high) >> 1;
      if (p.getVisibleRowOffset(mid + 1) <= targetLogicalY) low = mid + 1;
      else high = mid;
    }
    if (low >= p.totalVisibleRows) return null;
    const rowPos = low;
    const originalIndex = p.resolveVisibleRowIndex(rowPos);
    const rowTop = p.getVisibleRowOffset(rowPos) - logicalTop;
    const rowHeight = p.rowHeightLayout?.overrides?.[originalIndex] || p.rowHeightLayout?.defaultHeight || 42;
    const nearRowBottom = Math.abs((rowTop + rowHeight) - y) <= RESIZE_EDGE_PX;

    const gutterWidth = CHECKBOX_COL_WIDTH + p.rowIndexWidth;
    if (x < CHECKBOX_COL_WIDTH) {
      return { zone: 'checkbox', rowPos, originalIndex, nearRowBottom };
    }
    if (x < gutterWidth) {
      // If pointer is inside the currently drawn "+" circle, lock to that exact border row.
      const activeInsertRow = hoverInsertRowRef.current;
      if (p.onInsertRow && activeInsertRow) {
        const dx = x - activeInsertRow.x;
        const dy = y - activeInsertRow.y;
        if (dx * dx + dy * dy <= 10 * 10) {
          return {
            zone: 'insert-row',
            rowPos: activeInsertRow.rowPos,
            originalIndex: activeInsertRow.originalIndex,
            x: activeInsertRow.x,
            y: activeInsertRow.y
          };
        }
      }

      const rowBottomY = rowTop + rowHeight;
      if (p.onInsertRow && x >= CHECKBOX_COL_WIDTH + 4 && x <= gutterWidth - 4) {
        if (Math.abs(rowBottomY - y) <= 10) {
          return {
            zone: 'insert-row',
            rowPos,
            originalIndex,
            x: CHECKBOX_COL_WIDTH + p.rowIndexWidth / 2,
            y: rowBottomY
          };
        }
        // Top half of a shared row border belongs to the row directly above it.
        if (rowPos > 0 && Math.abs(y - rowTop) <= 10) {
          const prevOriginalIndex = p.resolveVisibleRowIndex(rowPos - 1);
          return {
            zone: 'insert-row',
            rowPos: rowPos - 1,
            originalIndex: prevOriginalIndex,
            x: CHECKBOX_COL_WIDTH + p.rowIndexWidth / 2,
            y: rowTop
          };
        }
      }
      return { zone: 'row-header', rowPos, originalIndex, nearRowBottom };
    }

    const contentX = x - gutterWidth + safeLeft;
    const offsets = p.columnWidthOffsets;
    let cLow = 0;
    let cHigh = p.selectedColumns.length;
    while (cLow < cHigh) {
      const mid = (cLow + cHigh) >> 1;
      if (offsets[mid + 1] <= contentX) cLow = mid + 1;
      else cHigh = mid;
    }
    if (cLow >= p.selectedColumns.length) return null;
    const colIdx = cLow;
    const colName = p.selectedColumns[colIdx];
    const colRight = offsets[colIdx + 1];
    const nearColRight = Math.abs(colRight - contentX) <= RESIZE_EDGE_PX;

    return {
      zone: 'cell',
      rowPos,
      originalIndex,
      colIdx,
      colName,
      nearRowBottom,
      nearColRight
    };
  }, []);

  const handleMouseMove = React.useCallback((event) => {
    const hit = hitTest(event.clientX, event.clientY);
    const canvas = canvasRef.current;
    if (canvas) {
      if (hit?.zone === 'insert-row') canvas.style.cursor = 'pointer';
      else if (hit?.zone === 'row-header' && hit.nearRowBottom) canvas.style.cursor = 'row-resize';
      else if (hit?.zone === 'cell' && hit.nearColRight) canvas.style.cursor = 'col-resize';
      else if (hit?.zone === 'cell' && hit.nearRowBottom) canvas.style.cursor = 'row-resize';
      else if (hit?.zone === 'checkbox' || hit?.zone === 'row-header') canvas.style.cursor = 'pointer';
      else canvas.style.cursor = 'cell';
    }

    const prevInsertRow = hoverInsertRowRef.current;
    const nextInsertRow = hit?.zone === 'insert-row'
      ? { rowPos: hit.rowPos, originalIndex: hit.originalIndex, x: hit.x, y: hit.y }
      : null;
    const insertChanged = (prevInsertRow?.originalIndex !== nextInsertRow?.originalIndex)
      || (Boolean(prevInsertRow) !== Boolean(nextInsertRow));

    const nextRowPos = hit ? hit.rowPos : -1;
    const nextColIdx = hit?.zone === 'cell' ? hit.colIdx : -1;
    if (insertChanged || hoverStateRef.current.rowPos !== nextRowPos || hoverStateRef.current.colIndex !== nextColIdx) {
      hoverInsertRowRef.current = nextInsertRow;
      hoverStateRef.current = { rowPos: nextRowPos, colIndex: nextColIdx };
      drawFrame(scrollStateRef.current.left, scrollStateRef.current.top);
    }

    if (event.buttons === 1 && hit?.zone === 'cell') {
      pointerDraggedRef.current = true;
      onCellPointerEnter?.(hit.originalIndex, hit.colName);
    }
  }, [drawFrame, hitTest, onCellPointerEnter]);

  const handleMouseLeave = React.useCallback(() => {
    if (hoverInsertRowRef.current || hoverStateRef.current.rowPos !== -1 || hoverStateRef.current.colIndex !== -1) {
      hoverInsertRowRef.current = null;
      hoverStateRef.current = { rowPos: -1, colIndex: -1 };
      drawFrame(scrollStateRef.current.left, scrollStateRef.current.top);
    }
  }, [drawFrame]);

  const handleMouseDown = React.useCallback((event) => {
    pointerDraggedRef.current = false;
    const hit = hitTest(event.clientX, event.clientY);
    if (!hit) return;
    if (hit.zone === 'insert-row') {
      event.preventDefault();
      event.stopPropagation();
      return;
    }
    if (hit.zone === 'row-header' && hit.nearRowBottom) {
      onRowResizeStart?.(hit.originalIndex, 'single', event);
      return;
    }
    if (hit.zone === 'cell' && hit.nearColRight) {
      event.preventDefault();
      event.stopPropagation();
      onColumnResizeStart?.(hit.colName, event);
      return;
    }
    if (hit.zone === 'cell' && hit.nearRowBottom) {
      onRowResizeStart?.(hit.originalIndex, 'single', event);
      return;
    }
    if (hit.zone === 'cell') {
      onCellPointerDown?.(hit.originalIndex, hit.colName, event);
    }
  }, [hitTest, onCellPointerDown, onColumnResizeStart, onRowResizeStart]);

  const handleMouseUp = React.useCallback(() => {
    onCellPointerUp?.();
  }, [onCellPointerUp]);

  const handleClick = React.useCallback((event) => {
    if (pointerDraggedRef.current) {
      pointerDraggedRef.current = false;
      return;
    }
    const hit = hitTest(event.clientX, event.clientY);
    if (!hit) return;
    if (hit.zone === 'insert-row') {
      event.preventDefault();
      event.stopPropagation();
      propsRef.current.onInsertRow?.(hit.originalIndex);
      return;
    }
    if (hit.zone === 'checkbox') {
      toggleRow?.(hit.originalIndex);
    } else if (hit.zone === 'row-header') {
      onRowHeaderSelect?.(hit.originalIndex, event);
    } else if (hit.zone === 'cell' && !hit.nearColRight && !hit.nearRowBottom) {
      const value = fullData?.[hit.originalIndex]?.[hit.colName];
      beginCellEdit?.(hit.originalIndex, hit.colName, value);
    }
  }, [beginCellEdit, fullData, hitTest, onRowHeaderSelect, toggleRow]);

  const handleContextMenu = React.useCallback((event) => {
    const hit = hitTest(event.clientX, event.clientY);
    if (!hit) return;
    if (hit.zone === 'row-header') {
      onRowHeaderContextMenu?.(hit.originalIndex, event);
    } else if (hit.zone === 'cell') {
      onCellContextMenu?.(hit.originalIndex, hit.colName, event);
    }
  }, [hitTest, onCellContextMenu, onRowHeaderContextMenu]);

  // Compute exact overlay rect for the single actively-edited cell.
  let editorOverlay = null;
  if (editingCell) {
    const colIdx = selectedColumns.indexOf(editingCell.columnName);
    if (colIdx >= 0) {
      const gutterWidth = CHECKBOX_COL_WIDTH + rowIndexWidth;
      const safeLeft = Math.max(0, scrollLeft || 0);
      const safePhysicalTop = Math.max(0, Math.min(scrollTop || 0, maxScrollTop || 0));
      const logicalTop = maxScrollTop > 0 && logicalMaxScrollTop > 0
        ? (safePhysicalTop / maxScrollTop) * logicalMaxScrollTop
        : 0;

      // Find visible row position for editingCell.rowIndex
      let targetRowPos = -1;
      for (let pos = 0; pos < totalVisibleRows; pos += 1) {
        if (resolveVisibleRowIndex(pos) === editingCell.rowIndex) {
          targetRowPos = pos;
          break;
        }
      }

      if (targetRowPos >= 0) {
        const cellX = gutterWidth + columnWidthOffsets[colIdx] - safeLeft;
        const cellW = columnWidthOffsets[colIdx + 1] - columnWidthOffsets[colIdx];
        const cellY = getVisibleRowOffset(targetRowPos) - logicalTop;
        const cellH = rowHeightLayout?.overrides?.[editingCell.rowIndex] || rowHeightLayout?.defaultHeight || 42;
        const currentValue = fullData?.[editingCell.rowIndex]?.[editingCell.columnName];
        const isEmptyCell = isMissingValue(currentValue);
        const cellKey = `${editingCell.rowIndex}::${editingCell.columnName}`;
        const resolvedFontMeta = {
          ...(columnFontStyles?.[editingCell.columnName] || {}),
          ...(cellFontStyles?.[cellKey] || {})
        };
        const resolvedTextMeta = {
          ...(columnTextStyles?.[editingCell.columnName] || {}),
          ...(cellTextStyles?.[cellKey] || {})
        };

        editorOverlay = (
          <div
            style={{
              position: 'absolute',
              left: `${cellX}px`,
              top: `${cellY}px`,
              width: `${cellW}px`,
              height: `${cellH}px`,
              padding: '4px 6px',
              background: '#ffffff',
              boxShadow: 'inset 0 0 0 2px #71717a',
              display: 'flex',
              alignItems: 'center',
              zIndex: 15,
              boxSizing: 'border-box'
            }}
          >
            <input
              key={cellKey}
              autoFocus
              defaultValue={editingValueRef.current}
              placeholder={isEmptyCell ? 'NA' : undefined}
              onChange={(e) => { editingValueRef.current = e.target.value; }}
              onBlur={() => commitCellEdit(editingCell.rowIndex, editingCell.columnName, currentValue)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  e.preventDefault();
                  commitCellEdit(editingCell.rowIndex, editingCell.columnName, currentValue);
                } else if (e.key === 'Escape') {
                  e.preventDefault();
                  cancelCellEdit();
                } else if (!e.altKey && !e.ctrlKey && !e.metaKey && !e.shiftKey) {
                  const input = e.currentTarget;
                  const selectionStart = typeof input.selectionStart === 'number' ? input.selectionStart : null;
                  const selectionEnd = typeof input.selectionEnd === 'number' ? input.selectionEnd : null;
                  const hasCollapsedSelection = selectionStart !== null && selectionEnd !== null && selectionStart === selectionEnd;
                  const canMoveLeft = hasCollapsedSelection ? selectionStart === 0 : true;
                  const canMoveRight = hasCollapsedSelection ? selectionEnd === input.value.length : true;

                  if (e.key === 'ArrowUp') {
                    e.preventDefault();
                    void navigateCellEdit?.(editingCell.rowIndex, editingCell.columnName, currentValue, 'up');
                  } else if (e.key === 'ArrowDown') {
                    e.preventDefault();
                    void navigateCellEdit?.(editingCell.rowIndex, editingCell.columnName, currentValue, 'down');
                  } else if (e.key === 'ArrowLeft' && canMoveLeft) {
                    e.preventDefault();
                    void navigateCellEdit?.(editingCell.rowIndex, editingCell.columnName, currentValue, 'left');
                  } else if (e.key === 'ArrowRight' && canMoveRight) {
                    e.preventDefault();
                    void navigateCellEdit?.(editingCell.rowIndex, editingCell.columnName, currentValue, 'right');
                  }
                }
              }}
              className="data-grid-cell-editor w-full min-w-0 text-[13px] font-sans bg-transparent text-black placeholder:text-slate-400 outline-none"
              style={{
                fontFamily: resolvedFontMeta.fontFamily || formattingDefaults?.fontFamily || undefined,
                fontSize: resolvedFontMeta.fontSize || formattingDefaults?.fontSize || undefined,
                color: resolvedTextMeta.color || formattingDefaults?.color || undefined,
                fontWeight: resolvedTextMeta.fontWeight || formattingDefaults?.fontWeight || undefined,
                fontStyle: resolvedTextMeta.fontStyle || formattingDefaults?.fontStyle || undefined,
                textDecoration: resolvedTextMeta.textDecoration || formattingDefaults?.textDecoration || undefined,
                textTransform: resolvedTextMeta.textTransform || formattingDefaults?.textTransform || undefined
              }}
            />
          </div>
        );
      }
    }
  }

  return (
    <div
      style={{
        position: 'sticky',
        top: 0,
        left: 0,
        width: `${viewportWidth}px`,
        height: `${viewportHeight}px`,
        overflow: 'hidden',
        zIndex: 5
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
        onContextMenu={handleContextMenu}
      />
      {editorOverlay}
    </div>
  );
});

export default DataGridCanvasBody;
