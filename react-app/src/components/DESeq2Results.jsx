import React, { useMemo, useState } from 'react';
import { ChevronLeft, ChevronRight, Download, FileSpreadsheet, FileText, RefreshCw } from 'lucide-react';

const PAGE_SIZE = 50;

const quoteCsvCell = (value) => {
  const text = String(value ?? '');
  return /[",\r\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
};

const safeFileStem = (value) => String(value || 'DESeq2_results')
  .replace(/\.csv$/i, '')
  .replace(/[^a-z0-9._-]+/gi, '_')
  .replace(/^_+|_+$/g, '') || 'DESeq2_results';

const DESeq2ResultTable = ({ table }) => {
  const [page, setPage] = useState(0);
  const [exportMessage, setExportMessage] = useState('');
  const columns = Array.isArray(table?.columns) ? table.columns : [];
  const rows = Array.isArray(table?.rows) ? table.rows : [];
  const pageCount = Math.max(1, Math.ceil(rows.length / PAGE_SIZE));
  const visibleRows = useMemo(() => rows.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE), [page, rows]);

  const downloadCsv = () => {
    const csv = [columns, ...rows.map((row) => columns.map((column) => row?.[column] ?? ''))]
      .map((row) => row.map(quoteCsvCell).join(','))
      .join('\r\n');
    const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = table.fileName || `${safeFileStem(table.title)}.csv`;
    document.body.appendChild(anchor);
    anchor.click();
    anchor.remove();
    URL.revokeObjectURL(url);
    setExportMessage('CSV downloaded');
  };

  const downloadExcel = async () => {
    if (!window.electronAPI?.saveDatasetXlsx) {
      setExportMessage('Excel export is unavailable');
      return;
    }
    try {
      const sheetName = String(table.title || 'DESeq2 results').replace(/[\\/?*\[\]:]/g, ' ').slice(0, 31) || 'Results';
      const excelRows = rows.map((row) => Object.fromEntries(columns.map((column) => {
        const value = row?.[column] ?? '';
        const isIdentifier = /^(gene_?id|gene|id)$/i.test(String(column).trim());
        return [column, !isIdentifier && /^[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?$/i.test(String(value).trim())
          ? Number(value)
          : value];
      })));
      const response = await window.electronAPI.saveDatasetXlsx({
        sheets: [{ name: sheetName, columns, rows: excelRows }],
        suggestedName: safeFileStem(table.fileName),
        sourcePath: ''
      });
      setExportMessage(response?.success ? 'Excel file saved' : (response?.canceled ? '' : response?.error || 'Excel export failed'));
    } catch (error) {
      setExportMessage(error?.message || 'Excel export failed');
    }
  };

  const downloadPdf = async () => {
    try {
      const { jsPDF } = await import('jspdf');
      const isWide = columns.length > 6;
      const doc = new jsPDF({ orientation: isWide ? 'landscape' : 'portrait', unit: 'mm', format: 'a4', compress: true });
      const pageWidth = doc.internal.pageSize.getWidth();
      const pageHeight = doc.internal.pageSize.getHeight();
      const margin = 10;
      const colWidth = (pageWidth - margin * 2) / Math.max(columns.length, 1);
      const rowHeight = 7;
      const writePageBackground = () => {
        doc.setFillColor(0, 0, 0);
        doc.rect(0, 0, pageWidth, pageHeight, 'F');
      };
      const writeHeader = (startY) => {
        doc.setFillColor(22, 22, 22);
        doc.rect(margin, startY, pageWidth - margin * 2, rowHeight, 'F');
        doc.setFont('helvetica', 'bold');
        doc.setFontSize(7);
        doc.setTextColor(235, 235, 235);
        columns.forEach((column, index) => {
          const x = margin + index * colWidth + 1.5;
          doc.text(doc.splitTextToSize(String(column), Math.max(colWidth - 3, 5))[0] || '', x, startY + 4.7);
        });
        return startY + rowHeight;
      };
      let y = 10;
      writePageBackground();
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(13);
      doc.setTextColor(255, 255, 255);
      doc.text(String(table.title || 'DESeq2 results'), margin, y + 5);
      doc.setFont('helvetica', 'normal');
      doc.setFontSize(8);
      doc.setTextColor(155, 155, 155);
      doc.text(`${rows.length} rows`, margin, y + 10);
      y += 14;
      y = writeHeader(y);
      doc.setFont('helvetica', 'normal');
      doc.setFontSize(7);
      rows.forEach((row) => {
        if (y + rowHeight > pageHeight - margin) {
          doc.addPage();
          writePageBackground();
          y = writeHeader(margin);
        }
        doc.setDrawColor(45, 45, 45);
        doc.line(margin, y + rowHeight, pageWidth - margin, y + rowHeight);
        doc.setTextColor(215, 215, 215);
        columns.forEach((column, index) => {
          const value = String(row?.[column] ?? '');
          const fitted = doc.splitTextToSize(value, Math.max(colWidth - 3, 5))[0] || '';
          doc.text(fitted.slice(0, 90), margin + index * colWidth + 1.5, y + 4.7);
        });
        y += rowHeight;
      });
      doc.save(`${safeFileStem(table.fileName)}.pdf`);
      setExportMessage('PDF downloaded');
    } catch (error) {
      setExportMessage(error?.message || 'PDF export failed');
    }
  };

  return (
    <section className="min-w-0 overflow-hidden rounded-lg border border-[#292929] bg-transparent">
      <header className="flex flex-wrap items-center justify-between gap-3 border-b border-[#262626] px-3 py-2.5">
        <div className="min-w-0">
          <h3 className="truncate text-xs font-semibold text-[#e5e5e5]">{table.title}</h3>
          <p className="mt-0.5 text-[10px] text-[#858585]">{rows.length.toLocaleString()} rows · {columns.length} columns</p>
        </div>
        <div className="flex flex-wrap items-center gap-1.5">
          <button type="button" onClick={downloadCsv} className="inline-flex items-center gap-1 rounded border border-[#333] px-2 py-1 text-[10px] text-[#bdbdbd] hover:bg-[#171717] focus-visible:outline focus-visible:outline-1 focus-visible:outline-cyan-400" title="Download this result table as CSV">
            <Download size={11} /> CSV
          </button>
          <button type="button" onClick={downloadExcel} className="inline-flex items-center gap-1 rounded border border-[#333] px-2 py-1 text-[10px] text-[#bdbdbd] hover:bg-[#171717] focus-visible:outline focus-visible:outline-1 focus-visible:outline-cyan-400" title="Download this result table as Excel">
            <FileSpreadsheet size={11} /> Excel
          </button>
          <button type="button" onClick={downloadPdf} className="inline-flex items-center gap-1 rounded border border-[#333] px-2 py-1 text-[10px] text-[#bdbdbd] hover:bg-[#171717] focus-visible:outline focus-visible:outline-1 focus-visible:outline-cyan-400" title="Download this result table as PDF">
            <FileText size={11} /> PDF
          </button>
        </div>
      </header>
      <div className="max-h-[25rem] overflow-auto bg-black">
        <table className="w-full min-w-max border-collapse text-left text-[10px]">
          <thead className="sticky top-0 z-10 bg-[#111] text-[#c8c8c8]">
            <tr>{columns.map((column) => <th key={column} className="border-b border-[#333] px-2.5 py-2 font-semibold">{column}</th>)}</tr>
          </thead>
          <tbody>
            {visibleRows.map((row, rowIndex) => (
              <tr key={`${page}-${rowIndex}`} className="border-b border-[#1e1e1e] last:border-0 hover:bg-[#101010]">
                {columns.map((column) => <td key={column} className="whitespace-nowrap px-2.5 py-1.5 text-[#b9b9b9]">{row?.[column] ?? ''}</td>)}
              </tr>
            ))}
            {rows.length === 0 && <tr><td colSpan={Math.max(columns.length, 1)} className="px-3 py-5 text-center text-[#777]">No rows were returned.</td></tr>}
          </tbody>
        </table>
      </div>
      <footer className="flex items-center justify-between border-t border-[#262626] px-3 py-2">
        <span className="text-[10px] text-[#777]">{exportMessage || `Rows ${rows.length ? page * PAGE_SIZE + 1 : 0}–${Math.min((page + 1) * PAGE_SIZE, rows.length)} of ${rows.length}`}</span>
        <div className="flex items-center gap-2">
          <button type="button" aria-label="Previous results page" onClick={() => setPage((value) => Math.max(0, value - 1))} disabled={page === 0} className="rounded border border-[#333] p-1 text-[#aaa] disabled:opacity-30"><ChevronLeft size={13} /></button>
          <span className="text-[10px] text-[#858585]">{page + 1} / {pageCount}</span>
          <button type="button" aria-label="Next results page" onClick={() => setPage((value) => Math.min(pageCount - 1, value + 1))} disabled={page >= pageCount - 1} className="rounded border border-[#333] p-1 text-[#aaa] disabled:opacity-30"><ChevronRight size={13} /></button>
        </div>
      </footer>
    </section>
  );
};

const DESeq2Results = ({ results, onRefresh }) => {
  const summaryRows = Array.isArray(results?.summaryRows) ? results.summaryRows : [];
  const summaryTable = summaryRows.length > 0 ? {
    id: 'qc-summary',
    title: 'Input verification and exploratory QC',
    fileName: 'QC_summary_table.csv',
    columns: ['Metric', 'Value'],
    rows: summaryRows
  } : null;
  const tables = [
    ...(summaryTable ? [summaryTable] : []),
    ...Object.values(results?.tables || {})
  ];
  const analysisTables = Object.values(results?.tables || {});
  const plots = Object.values(results?.plots || {});
  return (
    <section className="space-y-3 border-t border-[#292929] pt-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h3 className="text-sm font-semibold text-[#ededed]">DESeq2 results</h3>
          {results?.directory && <p className="mt-1 max-w-[42rem] truncate text-[10px] text-[#777]" title={results.directory}>Output folder: {results.directory}</p>}
        </div>
        <button type="button" onClick={onRefresh} disabled={results?.loading} className="inline-flex items-center gap-1.5 rounded border border-[#343434] px-2.5 py-1.5 text-[10px] font-medium text-[#c8c8c8] hover:bg-[#151515] disabled:opacity-50">
          <RefreshCw size={11} className={results?.loading ? 'animate-spin' : ''} />
          {results?.loading ? 'Loading results' : 'Refresh results'}
        </button>
      </div>
      {results?.error && tables.length === 0 && plots.length === 0 && <p className="border-l-2 border-[#555] pl-2 text-[11px] text-[#999]">{results.error}</p>}
      {summaryTable && <DESeq2ResultTable table={summaryTable} />}
      {results?.conclusion && (
        <aside className="rounded-lg border border-[#292929] border-l-2 border-l-cyan-500/70 bg-[#101010] px-3 py-3">
          <h3 className="mb-1 text-[10px] font-semibold uppercase tracking-wide text-[#d5d5d5]">QC conclusion</h3>
          <p className="whitespace-pre-line text-[11px] leading-relaxed text-[#aaa]">{results.conclusion}</p>
        </aside>
      )}
      {analysisTables.map((table) => <DESeq2ResultTable key={table.id} table={table} />)}
      {plots.length > 0 && (
        <div className="grid grid-cols-1 xl:grid-cols-2 gap-3">
          {plots.map((plot) => (
            <figure key={plot.id} className="min-w-0 overflow-hidden border border-[#292929]">
              <figcaption className="border-b border-[#262626] px-3 py-2 text-xs font-medium text-[#ccc]">{plot.title}</figcaption>
              <div className="flex min-h-32 items-center justify-center bg-white p-2">
                <img src={plot.image} alt={plot.title} className="max-h-[28rem] max-w-full object-contain" />
              </div>
            </figure>
          ))}
        </div>
      )}
      {!results?.loading && !results?.error && tables.length === 0 && plots.length === 0 && <p className="text-[11px] text-[#777]">Tables and plots will appear after the DESeq2 script finishes.</p>}
    </section>
  );
};

export default DESeq2Results;
