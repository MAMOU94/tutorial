import { useEffect, useMemo, useRef, useState } from 'react';
import { AlertCircle, Check, ChevronDown, Dna, Download, FilePlus2, FileText, Filter, FolderOpen, Loader2, RefreshCw, Table2, Wrench, X } from 'lucide-react';

const formatNumber = (value) => {
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed.toLocaleString() : '—';
};

const FILTER_OPTIONS = [
  ['type', 'Mutation type'],
  ['chromosome', 'Chromosome'],
  ['locus', 'Locus'],
  ['gene', 'Gene'],
  ['minQual', 'Minimum QUAL'],
  ['minDepth', 'Minimum depth'],
  ['minAf', 'Minimum allele frequency'],
];

function CursorDropdown({
  value,
  onChange,
  options,
  placeholder = 'Select…',
  ariaLabel,
  disabled = false,
  className = '',
  menuClassName = '',
  resetOnSelect = false,
}) {
  const [open, setOpen] = useState(false);
  const rootRef = useRef(null);

  useEffect(() => {
    if (!open) return undefined;
    const handlePointerDown = (event) => {
      if (!rootRef.current?.contains(event.target)) setOpen(false);
    };
    const handleKeyDown = (event) => {
      if (event.key === 'Escape') setOpen(false);
    };
    document.addEventListener('pointerdown', handlePointerDown);
    document.addEventListener('keydown', handleKeyDown);
    return () => {
      document.removeEventListener('pointerdown', handlePointerDown);
      document.removeEventListener('keydown', handleKeyDown);
    };
  }, [open]);

  const selectedOption = options.find((opt) => opt.value === value);
  const displayLabel = resetOnSelect ? placeholder : (selectedOption?.label ?? placeholder);

  return (
    <div ref={rootRef} className="relative inline-flex shrink-0">
      <button
        type="button"
        aria-label={ariaLabel}
        aria-expanded={open}
        aria-haspopup="listbox"
        disabled={disabled}
        onClick={() => setOpen((prev) => !prev)}
        className={`inline-flex items-center justify-between gap-2 rounded-[2px] bg-[#202020] text-left text-[#e2e2e2] transition-colors hover:bg-[#282828] hover:text-white disabled:cursor-not-allowed disabled:bg-[#1a1a1a] disabled:text-[#666666] ${className}`}
      >
        <span className="truncate">{displayLabel}</span>
        <ChevronDown size={11} className={`shrink-0 text-[#8a8a8a] transition-transform ${open ? 'rotate-180 text-[#d4d4d4]' : ''}`} />
      </button>
      {open && !disabled && (
        <div
          role="listbox"
          className={`vr-dropdown-menu absolute left-0 top-[calc(100%+4px)] z-[780] max-h-60 min-w-full overflow-y-auto rounded-[3px] bg-[#141414] p-1 shadow-[0_12px_28px_rgba(0,0,0,0.65)] ${menuClassName}`}
        >
          {options.length === 0 ? (
            <div className="px-2.5 py-2 text-[11px] text-[#777777]">No options</div>
          ) : options.map((opt) => {
            const isSelected = !resetOnSelect && opt.value === value;
            return (
              <button
                key={opt.value || '__empty__'}
                type="button"
                role="option"
                aria-selected={isSelected}
                onClick={() => {
                  onChange(opt.value);
                  setOpen(false);
                }}
                className={`flex w-full items-center justify-between gap-3 whitespace-nowrap rounded-[2px] px-2.5 py-1.5 text-left text-[11.5px] transition-colors ${isSelected
                  ? 'bg-[#262626] font-medium text-[#f0f0f0]'
                  : 'bg-transparent text-[#d4d4d4] hover:bg-[#1f1f1f] hover:text-[#f0f0f0]'
                  }`}
              >
                <span className="truncate">{opt.label}</span>
                {isSelected && <Check size={12} className="shrink-0 text-[#e0e0e0]" />}
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
}

export default function VariantReviewPanel({ onOpenTextInFileReader }) {
  const [selectedFile, setSelectedFile] = useState(null);
  const [openedFiles, setOpenedFiles] = useState([]);
  const [comparisonFile, setComparisonFile] = useState(null);
  const [comparisonResult, setComparisonResult] = useState(null);
  const [appResultsOpen, setAppResultsOpen] = useState(false);
  const [appResultsLoading, setAppResultsLoading] = useState(false);
  const [appResults, setAppResults] = useState([]);
  const [appResultsRoot, setAppResultsRoot] = useState('Workspace');
  const [organizedResult, setOrganizedResult] = useState(null);
  const [filteredResult, setFilteredResult] = useState(null);
  const [isHeaderExpanded, setIsHeaderExpanded] = useState(true);
  const [previewView, setPreviewView] = useState('vcf');
  const [activeControlPanel, setActiveControlPanel] = useState(null);
  const [activeResultTool, setActiveResultTool] = useState(null);
  const [filters, setFilters] = useState({});
  const [toolStatus, setToolStatus] = useState({ loading: true, ready: false, error: '' });
  const [installing, setInstalling] = useState(false);
  const [running, setRunning] = useState('');
  const [error, setError] = useState('');
  const [exporting, setExporting] = useState('');

  useEffect(() => {
    let active = true;
    const refresh = async () => {
      try {
        const status = await window.electronAPI?.getVariantReviewStatus?.();
        if (!active) return;
        setToolStatus({ loading: false, ready: Boolean(status?.ready), error: status?.error || '' });
      } catch (statusError) {
        if (active) setToolStatus({ loading: false, ready: false, error: statusError?.message || 'Could not check the VCF tools.' });
      }
    };
    void refresh();
    const unsubscribe = window.electronAPI?.onVariantReviewOutput?.((event) => {
      if (event?.type === 'exit' && event.kind === 'setup') {
        setInstalling(false);
        setToolStatus({ loading: false, ready: event.code === 0, error: event.code === 0 ? '' : 'Tool installation did not complete.' });
      }
    });
    return () => {
      active = false;
      unsubscribe?.();
    };
  }, []);

  const outputResult = activeResultTool === 'header'
    ? organizedResult
    : activeResultTool === 'filters'
      ? (filteredResult || organizedResult)
      : null;
  const rows = useMemo(() => outputResult?.preview || [], [outputResult]);
  const previewCount = outputResult?.variantCount;
  const comparisonTab = openedFiles.find((file) => file.path === comparisonFile?.path)
    || openedFiles.find((file) => file.path !== selectedFile?.path)
    || null;
  const explorerFiles = useMemo(() => [...openedFiles].sort((a, b) => Number(b.path === selectedFile?.path) - Number(a.path === selectedFile?.path)), [openedFiles, selectedFile]);
  const hasActiveFilters = Object.entries(filters).some(([field, value]) => field === 'type' ? Boolean(value) : Boolean(String(value || '').trim()));

  const activateFileTab = (file) => {
    if (comparisonFile?.path === file.path && selectedFile?.path && selectedFile.path !== file.path) {
      setComparisonFile(openedFiles.find((opened) => opened.path === selectedFile.path) || selectedFile);
    }
    setSelectedFile(file);
    setOrganizedResult(file.organizedResult || null);
    setFilteredResult(file.filteredResult || null);
    setComparisonResult(null);
    setIsHeaderExpanded(true);
  };

  const openFileTab = (file) => {
    const existing = openedFiles.find((opened) => opened.path === file.path);
    const tab = existing || { ...file, organizedResult: null, filteredResult: null };
    if (!existing) setOpenedFiles((current) => [...current, tab]);
    activateFileTab(tab);
    setComparisonFile(null);
    setFilters((current) => current.chromosome ? { ...current, chromosome: '' } : current);
    setError('');
    return tab;
  };

  const closeFileTab = (file) => {
    const remaining = openedFiles.filter((opened) => opened.path !== file.path);
    setOpenedFiles(remaining);
    if (comparisonFile?.path === file.path) {
      setComparisonFile(null);
      setComparisonResult(null);
    }
    if (selectedFile?.path === file.path) {
      const next = remaining[remaining.length - 1] || null;
      if (next) activateFileTab(next);
      else {
        setSelectedFile(null);
        setOrganizedResult(null);
        setFilteredResult(null);
        setComparisonResult(null);
      }
    }
  };

  const chooseFile = async () => {
    setError('');
    const result = await window.electronAPI?.selectVariantVcf?.();
    if (result?.success) {
      openFileTab({ path: result.path, name: result.name, source: 'local' });
    } else if (!result?.canceled) {
      setError(result?.error || 'Could not open the selected VCF.');
    }
  };

  const openAppResults = async () => {
    setAppResultsOpen(true);
    setAppResultsLoading(true);
    setError('');
    try {
      const response = await window.electronAPI?.listIgvWorkspaceResults?.();
      if (!response?.success) throw new Error(response?.error || 'Could not scan app results.');
      setAppResults((response.results || []).filter((item) => /\.vcf(?:\.gz)?$/i.test(item.name)));
      setAppResultsRoot(response.rootName || 'Workspace');
    } catch (resultsError) {
      setError(resultsError?.message || 'Could not scan app results.');
    } finally {
      setAppResultsLoading(false);
    }
  };

  const selectAppResult = (result) => {
    if (!result?.path) return;
    openFileTab({ path: result.path, name: result.name, source: 'app-results' });
    setAppResultsOpen(false);
  };

  const updateOpenedFile = (filePath, changes) => {
    setOpenedFiles((current) => current.map((file) => file.path === filePath ? { ...file, ...changes } : file));
  };

  const installTools = async () => {
    setError('');
    setInstalling(true);
    try {
      const result = await window.electronAPI?.installVariantReviewTools?.();
      if (!result?.success) {
        setInstalling(false);
        setError(result?.error || 'Could not prepare VCF tools.');
      }
    } catch (installError) {
      setInstalling(false);
      setError(installError?.message || 'Could not prepare VCF tools.');
    }
  };

  const runOperation = async (operation) => {
    const inputPath = operation === 'filter' ? organizedResult?.outputPath : operation === 'compare' ? (organizedResult?.outputPath || selectedFile?.path) : selectedFile?.path;
    if (!inputPath) return;
    if (operation === 'compare' && !comparisonTab?.path) return;
    if (operation === 'compare-all' && openedFiles.length < 2) return;
    const comparisonPath = comparisonTab?.organizedResult?.outputPath || comparisonTab?.path;
    setRunning(operation);
    setError('');
    try {
      const result = await window.electronAPI?.runVariantReview?.({
        operation,
        inputPath,
        comparisonPath: operation === 'compare' ? comparisonPath : '',
        comparisonPaths: operation === 'compare-all' ? openedFiles.map((file) => file.organizedResult?.outputPath || file.path) : [],
        filters: operation === 'filter' ? Object.fromEntries(Object.entries(filters).filter(([, value]) => value !== '')) : {},
      });
      if (!result?.success) {
        setError(result?.error || 'VCF operation failed.');
        if (result?.needsEnvironment) setToolStatus({ loading: false, ready: false, error: result.error || '' });
        return;
      }
      if (operation === 'organize') {
        setOrganizedResult(result);
        setFilteredResult(null);
        updateOpenedFile(selectedFile.path, { organizedResult: result, filteredResult: null });
      } else if (operation === 'compare' || operation === 'compare-all') {
        setComparisonResult(result);
      } else {
        setFilteredResult(result);
        updateOpenedFile(selectedFile.path, { filteredResult: result });
      }
      setIsHeaderExpanded(true);
    } catch (operationError) {
      setError(operationError?.message || 'VCF operation failed.');
    } finally {
      setRunning('');
    }
  };

  const openVariantInIgv = (row) => {
    const position = Number(row.pos);
    if (!row.chrom || !Number.isFinite(position)) return;
    const locus = `${row.chrom}:${Math.max(1, position - 50)}-${position + 50}`;
    window.dispatchEvent(new CustomEvent('app-open-variant-locus', { detail: { locus } }));
  };

  const tableHeaders = outputResult?.vcfColumns?.length
    ? outputResult.vcfColumns
    : ['#CHROM', 'POS', 'ID', 'REF', 'ALT', 'QUAL', 'FILTER', 'INFO'];
  const tableCells = rows.map((row) => tableHeaders.map((_, index) => String(row.record?.[index] ?? '')));
  const sampleNames = outputResult?.sampleNames || [];
  const annotationHeaders = ['Chromosome', 'Locus', 'REF → ALT', 'Type', 'Gene', 'Consequence', 'QUAL', 'FILTER', 'INFO/DP', 'INFO/AF', ...(sampleNames.length ? sampleNames : ['GT'])];
  const annotationCells = rows.map((row) => [
    row.chrom,
    row.pos,
    `${row.ref} → ${row.alt}`,
    row.type,
    row.gene || '—',
    row.consequence || '—',
    row.qual || '.',
    row.filter || '.',
    row.depth || '—',
    row.alleleFrequency || '—',
    ...(sampleNames.length ? sampleNames.map((_, index) => row.sampleGenotypes?.[index] || '.') : [row.genotype || '—']),
  ].map((value) => String(value ?? '')));
  const visibleHeaders = previewView === 'annotations' ? annotationHeaders : tableHeaders;
  const visibleCells = previewView === 'annotations' ? annotationCells : tableCells;
  const exportColumns = visibleHeaders;
  const exportRows = visibleCells.map((cells) => Object.fromEntries(exportColumns.map((label, index) => [label, cells[index] ?? ''])));
  const exportBaseName = `${(selectedFile?.name || 'variants').replace(/\.vcf(?:\.gz)?$/i, '').replace(/[^a-z0-9._-]+/gi, '_')}_variants`;
  const safeTableCells = visibleCells.map((cells) => cells.map((cell) => cell.replace(/[\t\r\n]+/g, ' ')));
  const textWidths = visibleHeaders.map((label, index) => Math.max(label.length, ...safeTableCells.map((cells) => cells[index]?.length || 0)));
  const formatTextRow = (cells) => cells.map((cell, index) => cell.padEnd(textWidths[index])).join('  |  ');
  const variantsText = [
    `${previewView === 'annotations' ? 'Variant annotations' : 'VCF records'} · ${selectedFile?.name || 'VCF'}`,
    `${formatNumber(previewCount)} variants · showing ${rows.length}${sampleNames.length ? ` · ${sampleNames.length} sample(s)` : ''}`,
    formatTextRow(visibleHeaders),
    textWidths.map((width) => '-'.repeat(width)).join('--+--'),
    ...safeTableCells.map(formatTextRow),
  ].join('\n');

  const exportVariants = async (format) => {
    if (!exportRows.length) return;
    setExporting(format);
    setError('');
    try {
      if (format === 'csv' || format === 'xlsx') {
        const api = format === 'csv' ? window.electronAPI?.saveDatasetCsv : window.electronAPI?.saveDatasetXlsx;
        if (!api) throw new Error(`${format.toUpperCase()} export is unavailable in this build.`);
        const result = await api({ rows: exportRows, columns: exportColumns, suggestedName: exportBaseName });
        if (result?.canceled) return;
        if (!result?.success) throw new Error(result?.error || `Could not save ${format.toUpperCase()}.`);
      } else {
        const { jsPDF } = await import('jspdf');
        const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4', compress: true });
        const pageWidth = doc.internal.pageSize.getWidth();
        const pageHeight = doc.internal.pageSize.getHeight();
        const marginX = 8;
        const baseWidths = visibleHeaders.map((header) => {
          if (header === '#CHROM') return 18;
          if (header === 'POS') return 20;
          if (header === 'ID') return 19;
          if (header === 'REF' || header === 'ALT') return 19;
          if (header === 'QUAL') return 16;
          if (header === 'FILTER') return 18;
          if (header === 'INFO') return 56;
          if (header === 'FORMAT') return 22;
          return 24;
        });
        const maxTableWidth = pageWidth - marginX * 2;
        const widthScale = Math.min(1, maxTableWidth / baseWidths.reduce((sum, width) => sum + width, 0));
        const colWidths = baseWidths.map((width) => width * widthScale);
        const lineHeight = 2.6;
        doc.setFont('helvetica', 'bold');
        doc.setFontSize(13);
        doc.text(previewView === 'annotations' ? 'Variant annotations' : 'VCF records', marginX, 10);
        doc.setFont('helvetica', 'normal');
        doc.setFontSize(7);
        doc.text(`${selectedFile?.name || 'VCF'} · ${rows.length} shown of ${formatNumber(previewCount)} variants`, marginX, 15);
        const drawTableHeader = (top) => {
          let x = marginX;
          doc.setFont('helvetica', 'bold');
          doc.setFontSize(5.8);
          visibleHeaders.forEach((label, index) => {
            const width = colWidths[index];
            doc.setFillColor(232, 232, 232);
            doc.setDrawColor(180, 180, 180);
            doc.rect(x, top, width, 7, 'FD');
            doc.text(doc.splitTextToSize(label, width - 2), x + 1, top + 4.5);
            x += width;
          });
          return top + 7;
        };
        let y = drawTableHeader(19);
        doc.setFont('helvetica', 'normal');
        doc.setFontSize(5.8);
        safeTableCells.forEach((cells) => {
          const wrapped = cells.map((cell, index) => doc.splitTextToSize(cell || '—', colWidths[index] - 2));
          const rowHeight = Math.max(6, ...wrapped.map((lines) => lines.length * lineHeight + 2));
          if (y + rowHeight > pageHeight - 8) {
            doc.addPage();
            y = drawTableHeader(8);
            doc.setFont('helvetica', 'normal');
            doc.setFontSize(5.8);
          }
          let x = marginX;
          wrapped.forEach((lines, index) => {
            const width = colWidths[index];
            doc.setDrawColor(205, 205, 205);
            doc.setFillColor(255, 255, 255);
            doc.rect(x, y, width, rowHeight, 'FD');
            doc.setTextColor(25, 25, 25);
            doc.text(lines, x + 1, y + 3.8);
            x += width;
          });
          y += rowHeight;
        });
        doc.save(`${exportBaseName}.pdf`);
      }
    } catch (exportError) {
      setError(exportError?.message || `Could not export ${format.toUpperCase()}.`);
    } finally {
      setExporting('');
    }
  };

  return (
    <section className="variant-review-panel flex h-full min-h-0 flex-col overflow-hidden bg-[#141414] text-[#d4d4d4]">
      {/* Header */}
      <div className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-1.5 bg-[#111113] px-3.5 py-2">
        <div className="flex min-w-0 items-center gap-2">
          <div className="flex h-6 w-6 shrink-0 items-center justify-center rounded-[3px] bg-[#1e2024]">
            <Dna size={13.5} className="text-[#c8cbd0]" />
          </div>
          <span className="truncate text-[12.5px] font-semibold tracking-tight text-[#f0f0f2]">Variant Review</span>
        </div>

        {selectedFile && (
          <div
            className="hidden min-w-0 max-w-[320px] items-center gap-1.5 rounded-[3px] bg-[#1a1b1e] px-2 py-0.5 md:flex"
            title={selectedFile.path}
          >
            <span className={`h-1.5 w-1.5 shrink-0 rounded-full transition-colors ${organizedResult ? 'bg-[#e4e4e7]' : 'bg-[#6e7178]'}`} />
            <span className="truncate font-mono text-[10.5px] text-[#c8cbd0]">{selectedFile.name}</span>
          </div>
        )}

        <div className="flex items-center gap-1.5">
          <span className="inline-flex shrink-0 items-center gap-1.5 rounded-[3px] bg-[#1b1c1f] px-2 py-1 text-[10.5px] font-medium text-[#b4b7bd]">
            <span className={`h-1.5 w-1.5 rounded-full transition-colors ${toolStatus.loading || installing ? 'animate-pulse bg-[#d4d4d4]' : toolStatus.ready ? 'bg-[#e4e4e7]' : 'bg-[#71717a]'}`} />
            {toolStatus.loading ? 'Checking tools…' : installing ? 'Preparing tools…' : toolStatus.ready ? 'Tools ready' : 'Tools needed'}
          </span>
          {!toolStatus.ready && !toolStatus.loading && (
            <button
              type="button"
              disabled={installing}
              onClick={() => void installTools()}
              className="vr-btn-primary inline-flex h-6 shrink-0 items-center gap-1.5 rounded-[3px] px-2.5 text-[10.5px] font-medium transition-colors disabled:opacity-50"
            >
              {installing ? <Loader2 size={11} className="animate-spin" /> : <Wrench size={11} />}
              {installing ? 'Setting up…' : 'Set up tools'}
            </button>
          )}
        </div>

        <div className="ml-auto inline-flex shrink-0 items-center gap-0.5 rounded-[3px] bg-[#1b1c1f] p-0.5">
          <button
            type="button"
            aria-pressed={previewView === 'vcf'}
            onClick={() => setPreviewView('vcf')}
            className={`whitespace-nowrap rounded-[2px] px-2.5 py-1 text-[10.5px] font-medium transition-colors duration-150 ${previewView === 'vcf'
              ? 'bg-[#2a2c32] text-[#f4f4f6]'
              : 'text-[#8f939b] hover:bg-[#23252a] hover:text-[#e0e2e6]'
              }`}
          >
            VCF records
          </button>
          <button
            type="button"
            aria-pressed={previewView === 'annotations'}
            onClick={() => setPreviewView('annotations')}
            className={`whitespace-nowrap rounded-[2px] px-2.5 py-1 text-[10.5px] font-medium transition-colors duration-150 ${previewView === 'annotations'
              ? 'bg-[#2a2c32] text-[#f4f4f6]'
              : 'text-[#8f939b] hover:bg-[#23252a] hover:text-[#e0e2e6]'
              }`}
          >
            Annotations
          </button>
        </div>
      </div>

      <div className="flex min-h-0 flex-1 overflow-hidden">
        <div className="order-2 relative flex h-full w-[64px] shrink-0">
          <aside
            id="variant-review-controls"
            aria-hidden={!activeControlPanel}
            className={`vr-drawer absolute right-full top-0 z-[80] h-full w-[min(312px,40vw)] min-w-[264px] overflow-hidden bg-[#151517] shadow-[-14px_0_36px_rgba(0,0,0,0.5)] ${activeControlPanel
              ? 'visible translate-x-0 scale-100 opacity-100'
              : 'invisible pointer-events-none translate-x-4 scale-[0.985] opacity-0'
              }`}
          >
            <div className="flex h-full w-full flex-col overflow-hidden">
              <div className="flex h-9 shrink-0 items-center justify-between bg-[#121214] px-3.5">
                <span className="text-[11px] font-semibold uppercase tracking-[0.06em] text-[#b4b7bd]">
                  {activeControlPanel === 'explorer'
                    ? 'Explorer'
                    : activeControlPanel === 'import'
                      ? 'Import VCF'
                      : activeControlPanel === 'filters'
                        ? 'Variant Filters'
                        : activeControlPanel === 'compare'
                          ? 'Compare VCFs'
                          : ''}
                </span>
                <button
                  type="button"
                  aria-label="Close control panel"
                  onClick={() => setActiveControlPanel(null)}
                  className="inline-flex h-6 w-6 items-center justify-center rounded-[2px] text-[#8a8d94] transition-colors hover:bg-[#232428] hover:text-[#f0f0f2]"
                >
                  <X size={13} />
                </button>
              </div>

              <div key={activeControlPanel || 'closed'} className="vr-drawer-body flex flex-1 flex-col gap-3 overflow-y-auto p-3">
                {activeControlPanel === 'explorer' && (
                  <>
                    <section className="vr-drawer-card rounded-[3px] bg-[#1a1b1e] p-2.5">
                      <div className="mb-2 flex items-center justify-between">
                        <span className="text-[10px] font-semibold uppercase tracking-[0.06em] text-[#8c9097]">Opened VCFs</span>
                        <span className="rounded-[2px] bg-[#24262b] px-1.5 py-0.5 font-mono text-[9.5px] font-medium text-[#b8bcc2]">{openedFiles.length}</span>
                      </div>
                      {explorerFiles.length ? (
                        <div className="flex max-h-[34vh] flex-col gap-1 overflow-y-auto pr-0.5">
                          {explorerFiles.map((file) => {
                            const isCurrent = selectedFile?.path === file.path;
                            return (
                              <div
                                key={file.path}
                                className={`group flex h-8 items-center gap-1 rounded-[3px] px-1.5 transition-colors ${isCurrent
                                  ? 'bg-[#262930] text-[#f2f3f5]'
                                  : 'text-[#a2a6ad] hover:bg-[#222429] hover:text-[#e4e6ea]'
                                  }`}
                              >
                                <button
                                  type="button"
                                  onClick={() => activateFileTab(file)}
                                  className="flex min-w-0 flex-1 items-center gap-2 px-1 text-left text-[11px]"
                                  title={file.path}
                                >
                                  <span className={`h-1.5 w-1.5 shrink-0 rounded-full transition-colors ${file.organizedResult ? 'bg-[#e4e4e7]' : 'bg-[#666970]'}`} />
                                  <span className="truncate font-mono">{file.name}</span>
                                </button>
                                <button
                                  type="button"
                                  aria-label={`Close ${file.name}`}
                                  onClick={() => closeFileTab(file)}
                                  className="rounded-[2px] p-1 text-[#7d8087] opacity-70 transition-colors hover:bg-[#32353d] hover:text-white group-hover:opacity-100"
                                >
                                  <X size={11} />
                                </button>
                              </div>
                            );
                          })}
                        </div>
                      ) : (
                        <p className="rounded-[3px] bg-[#141517] px-2.5 py-3 text-[10.5px] leading-relaxed text-[#7c8087]">
                          VCFs opened from Import or App Results appear here.
                        </p>
                      )}
                    </section>

                    <section className="vr-drawer-card rounded-[3px] bg-[#1a1b1e] p-2.5">
                      <div className="mb-1.5 flex items-center justify-between gap-2">
                        <span className="text-[10px] font-semibold uppercase tracking-[0.06em] text-[#8c9097]">App Results</span>
                        <button
                          type="button"
                          onClick={() => void openAppResults()}
                          className="inline-flex h-6 items-center gap-1 rounded-[2px] bg-[#24262b] px-2 text-[10px] font-medium text-[#c0c4ca] transition-colors hover:bg-[#2d3036] hover:text-white"
                        >
                          <RefreshCw size={10.5} className={appResultsLoading ? 'animate-spin' : ''} /> Refresh
                        </button>
                      </div>
                      <div className="mb-2 truncate font-mono text-[9.5px] text-[#6d7077]" title={appResultsRoot}>{appResultsRoot}</div>
                      {appResultsLoading ? (
                        <div className="flex items-center gap-2 rounded-[3px] bg-[#141517] px-2.5 py-4 text-[10.5px] text-[#9fa3aa]">
                          <Loader2 size={12} className="animate-spin text-[#c8cbd0]" /> Scanning workspace…
                        </div>
                      ) : appResults.length === 0 ? (
                        <p className="rounded-[3px] bg-[#141517] px-2.5 py-3 text-[10.5px] text-[#7c8087]">
                          No VCF files found in App Results.
                        </p>
                      ) : (
                        <div className="flex flex-col gap-2">
                          {Object.entries(appResults.reduce((groups, result) => { (groups[result.group] ||= []).push(result); return groups; }, {})).map(([group, results]) => (
                            <div key={group}>
                              <div className="truncate px-1.5 pb-1 text-[9.5px] font-medium uppercase tracking-[0.05em] text-[#72767e]" title={group}>{group}</div>
                              <div className="flex flex-col gap-0.5">
                                {results.map((result) => (
                                  <button
                                    key={result.relativePath}
                                    type="button"
                                    onClick={() => selectAppResult(result)}
                                    className="flex w-full items-center gap-2 rounded-[3px] bg-transparent px-2 py-1.5 text-left text-[#d4d6da] transition-colors hover:bg-[#24262b] hover:text-white"
                                  >
                                    <span className="shrink-0 rounded-[2px] bg-[#262930] px-1.5 py-0.5 text-[9px] font-semibold text-[#b8bcc4]">VCF</span>
                                    <span className="min-w-0 flex-1 truncate font-mono text-[10.5px]" title={result.relativePath}>{result.name}</span>
                                    {result.indexName && <span className="shrink-0 rounded-[2px] bg-[#262930] px-1.5 py-0.5 text-[9px] font-medium text-[#d4d6da]">idx</span>}
                                  </button>
                                ))}
                              </div>
                            </div>
                          ))}
                        </div>
                      )}
                    </section>
                  </>
                )}

                {activeControlPanel === 'import' && (
                  <section className="vr-drawer-card rounded-[3px] bg-[#1a1b1e] p-3.5">
                    <div className="mb-1.5 text-[12px] font-semibold text-[#e6e8ec]">Import a VCF</div>
                    <p className="mb-3.5 text-[11px] leading-relaxed text-[#92969e]">
                      Choose a local <span className="font-mono text-[#c4c8cf]">.vcf</span> or <span className="font-mono text-[#c4c8cf]">.vcf.gz</span> file to open it in Variant Review.
                    </p>
                    <button
                      type="button"
                      onClick={() => void chooseFile()}
                      className="vr-btn-primary inline-flex h-[34px] w-full items-center justify-center gap-2 rounded-[3px] px-3 text-[11.5px] font-medium transition-colors"
                    >
                      <FilePlus2 size={14} /> Select local VCF
                    </button>
                  </section>
                )}

                {activeControlPanel === 'filters' && (
                  <section className="vr-drawer-card rounded-[3px] bg-[#1a1b1e] p-3">
                    <div className="mb-1.5 flex items-center justify-between gap-2">
                      <span className="text-[12px] font-semibold text-[#e6e8ec]">Variant filters</span>
                      {Object.keys(filters).length > 0 && (
                        <button
                          type="button"
                          onClick={() => setFilters({})}
                          className="rounded-[2px] px-1.5 py-0.5 text-[10.5px] font-medium text-[#92969e] transition-colors hover:bg-[#26282e] hover:text-white"
                        >
                          Clear all
                        </button>
                      )}
                    </div>
                    <p className="mb-3 text-[10.5px] leading-relaxed text-[#8a8e96]">
                      Optional thresholds applied to the organized VCF copy.
                    </p>

                    {!organizedResult && (
                      <div className="mb-2.5 rounded-[3px] bg-[#151618] px-2.5 py-2 text-[10.5px] leading-snug text-[#9c9fa6]">
                        Organize the VCF header first from the <span className="font-medium text-[#d8dadf]">Header</span> action on the rail.
                      </div>
                    )}

                    <div className="flex flex-col gap-2">
                      {Object.entries(filters).map(([field, value]) => (
                        <label
                          key={field}
                          className="vr-view-enter relative flex min-w-0 flex-col gap-1.5 rounded-[3px] bg-[#141517] px-2.5 py-2 text-[10.5px] text-[#a6aab2]"
                        >
                          <div className="flex items-center justify-between gap-2 pr-5">
                            <span className="font-medium text-[#cfd2d7]">{FILTER_OPTIONS.find(([key]) => key === field)?.[1]}</span>
                          </div>
                          {field === 'type' ? (
                            <CursorDropdown
                              value={value}
                              ariaLabel="Mutation type"
                              placeholder="Any"
                              className="h-[30px] w-full px-2.5 text-[11px]"
                              options={[
                                { value: '', label: 'Any' },
                                ...['SNP', 'MNP', 'Insertion', 'Deletion', 'Complex', 'Symbolic / SV'].map((type) => ({ value: type, label: type })),
                              ]}
                              onChange={(nextValue) => setFilters((current) => ({ ...current, [field]: nextValue }))}
                            />
                          ) : field === 'chromosome' ? (
                            <CursorDropdown
                              value={value}
                              ariaLabel="Chromosome"
                              placeholder={organizedResult?.chromosomes?.length ? 'Select chromosome' : 'Organize VCF first'}
                              disabled={!organizedResult?.chromosomes?.length}
                              className="h-[30px] w-full px-2.5 text-[11px]"
                              options={[
                                { value: '', label: organizedResult?.chromosomes?.length ? 'Any' : 'Organize VCF first' },
                                ...(organizedResult?.chromosomes || []).map((chromosome) => ({ value: chromosome, label: chromosome })),
                              ]}
                              onChange={(nextValue) => setFilters((current) => ({ ...current, [field]: nextValue }))}
                            />
                          ) : (
                            <input
                              type={['minQual', 'minDepth', 'minAf'].includes(field) ? 'number' : 'text'}
                              min="0"
                              max={field === 'minAf' ? '1' : undefined}
                              step={field === 'minAf' ? '0.01' : 'any'}
                              value={value}
                              placeholder={field === 'locus' ? 'chr:start-end' : field === 'gene' ? 'Gene name' : '0'}
                              onChange={(event) => setFilters((current) => ({ ...current, [field]: event.target.value }))}
                              className="h-7 w-full px-2.5 font-mono text-[11px]"
                            />
                          )}
                          <button
                            type="button"
                            aria-label={`Remove ${field} filter`}
                            onClick={() => setFilters((current) => Object.fromEntries(Object.entries(current).filter(([key]) => key !== field)))}
                            className="absolute right-1.5 top-1.5 rounded-[2px] p-1 text-[#7c8087] transition-colors hover:bg-[#2a2c32] hover:text-white"
                          >
                            <X size={11} />
                          </button>
                        </label>
                      ))}
                    </div>

                    <CursorDropdown
                      value=""
                      resetOnSelect
                      ariaLabel="Add filter"
                      placeholder="+ Add filter"
                      className="mt-2.5 h-8 w-full px-2.5 text-[11px] font-medium"
                      menuClassName="min-w-full"
                      options={FILTER_OPTIONS.filter(([field]) => !(field in filters)).map(([field, label]) => ({ value: field, label }))}
                      onChange={(field) => { if (field) setFilters((current) => ({ ...current, [field]: '' })); }}
                    />

                    <button
                      type="button"
                      disabled={!organizedResult || !hasActiveFilters || !toolStatus.ready || Boolean(running) || installing}
                      onClick={() => void runOperation('filter')}
                      className="vr-btn-primary mt-2 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded-[3px] px-3 text-[11.5px] font-medium transition-colors disabled:cursor-not-allowed disabled:bg-[#222327] disabled:text-[#666970]"
                    >
                      {running === 'filter' ? <Loader2 size={12} className="animate-spin" /> : <Filter size={12} />}
                      {running === 'filter' ? 'Applying…' : 'Apply Filter'}
                      {filteredResult && <Check size={12} />}
                    </button>
                  </section>
                )}

                {activeControlPanel === 'compare' && (
                  <section className="vr-drawer-card rounded-[3px] bg-[#1a1b1e] p-3">
                    <div className="mb-1.5 text-[12px] font-semibold text-[#e6e8ec]">Compare VCFs</div>
                    <p className="mb-3 text-[10.5px] leading-relaxed text-[#8a8e96]">
                      Open two or more <span className="font-mono text-[#c4c8cf]">.vcf</span> or <span className="font-mono text-[#c4c8cf]">.vcf.gz</span> files. Unindexed compressed files are prepared locally before comparison.
                    </p>
                    {selectedFile && openedFiles.length > 1 && (
                      <>
                        <div className="mb-1 text-[10px] font-medium uppercase tracking-[0.05em] text-[#8a8e96]">Compare active file with</div>
                        <CursorDropdown
                          value={comparisonTab?.path || ''}
                          ariaLabel="Choose opened VCF to compare"
                          placeholder="Choose VCF"
                          className="h-8 w-full px-2.5 text-[11px]"
                          menuClassName="min-w-full"
                          options={openedFiles.filter((file) => file.path !== selectedFile.path).map((file) => ({ value: file.path, label: file.name }))}
                          onChange={(filePath) => { setComparisonFile(openedFiles.find((file) => file.path === filePath) || null); setComparisonResult(null); }}
                        />
                        <button
                          type="button"
                          disabled={!comparisonTab || Boolean(running) || installing}
                          onClick={() => void runOperation('compare')}
                          className="mt-2.5 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded-[3px] bg-[#262930] px-3 text-[11px] font-medium text-[#e0e2e6] transition-colors hover:bg-[#31353e] hover:text-white disabled:cursor-not-allowed disabled:opacity-45"
                        >
                          {running === 'compare' ? <Loader2 size={12} className="animate-spin" /> : <Table2 size={12} />}
                          {running === 'compare' ? 'Comparing…' : 'Compare selected files'}
                        </button>
                      </>
                    )}
                    <button
                      type="button"
                      disabled={openedFiles.length < 2 || Boolean(running) || installing}
                      onClick={() => void runOperation('compare-all')}
                      className="vr-btn-primary mt-2 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded-[3px] px-3 text-[11px] font-medium transition-colors disabled:cursor-not-allowed disabled:bg-[#222327] disabled:text-[#666970]"
                    >
                      {running === 'compare-all' ? <Loader2 size={12} className="animate-spin" /> : <Table2 size={12} />}
                      {running === 'compare-all' ? 'Comparing all…' : 'Compare all open files'}
                    </button>
                  </section>
                )}
              </div>
            </div>
          </aside>

          <nav
            aria-label="VCF Reviewer controls"
            className="vr-rail relative z-[90] flex w-[64px] shrink-0 flex-col items-center gap-1 bg-[#111113] px-1.5 py-2"
          >
            {[
              { key: 'explorer', label: 'Explorer', icon: FolderOpen },
              { key: 'import', label: 'Import', icon: FilePlus2 },
              { key: 'header', label: 'Header', icon: FileText },
              { key: 'filters', label: 'Filters', icon: Filter },
              { key: 'compare', label: 'Compare', icon: Table2 },
            ].map(({ key, label, icon: Icon }) => {
              const isHeaderAction = key === 'header';
              const isActive = isHeaderAction ? activeResultTool === 'header' : activeControlPanel === key;
              const showSpinner = isHeaderAction && running === 'organize';
              return (
                <button
                  key={key}
                  type="button"
                  aria-label={isHeaderAction ? 'Validate and organize VCF header' : label}
                  aria-controls={isHeaderAction ? undefined : 'variant-review-controls'}
                  aria-expanded={isHeaderAction ? undefined : activeControlPanel === key}
                  aria-pressed={isActive}
                  title={isHeaderAction ? 'Validate and organize the selected VCF' : label}
                  disabled={isHeaderAction && (!selectedFile || !toolStatus.ready || Boolean(running) || installing)}
                  onClick={() => {
                    if (isHeaderAction) {
                      setActiveControlPanel(null);
                      setActiveResultTool('header');
                      void runOperation('organize');
                      return;
                    }
                    const next = activeControlPanel === key ? null : key;
                    setActiveControlPanel(next);
                    setActiveResultTool(next === 'filters' || next === 'compare' ? next : null);
                    if (next === 'explorer' && !appResultsOpen) void openAppResults();
                  }}
                  className={`relative flex h-[54px] w-full flex-col items-center justify-center gap-1.5 rounded-[3px] px-0.5 text-center transition-all duration-150 disabled:cursor-not-allowed disabled:opacity-40 ${isActive
                    ? 'bg-[#22242a] text-[#f4f4f6]'
                    : 'text-[#8e9299] hover:bg-[#1b1c20] hover:text-[#e4e6ea]'
                    }`}
                >
                  <span
                    aria-hidden="true"
                    className={`absolute right-0 top-2 bottom-2 w-[2px] rounded-l bg-[#e4e4e7] transition-all duration-200 ${isActive ? 'scale-y-100 opacity-100' : 'scale-y-0 opacity-0'}`}
                  />
                  {showSpinner ? <Loader2 size={15} className="animate-spin text-[#e4e4e7]" /> : <Icon size={15} strokeWidth={1.7} />}
                  <span className="text-[9.5px] font-medium leading-none">{label}</span>
                </button>
              );
            })}
          </nav>
        </div>

        <main className="order-1 flex min-w-0 flex-1 flex-col overflow-hidden bg-[#141414]">
          {/* Error banner */}
          {error && (
            <div className="vr-view-enter mx-4 mt-3 shrink-0 rounded-[3px] bg-[#1e1e21] px-3.5 py-2.5">
              <div className="flex items-start gap-2 text-[11.5px] leading-relaxed text-[#e4e4e7]">
                <AlertCircle size={14} className="mt-0.5 shrink-0 text-[#c4c4c8]" />
                <span>{error}</span>
              </div>
            </div>
          )}

          {activeResultTool === 'compare' && comparisonResult && (
            <section className="vr-surface-card vr-view-enter mx-4 mt-3 shrink-0 rounded-[3px] bg-white px-4 py-3.5 text-[#1f1f1f]">
              <div className="flex flex-wrap items-center gap-2.5">
                <div className="flex items-center gap-2">
                  <Table2 size={14} className="text-[#4a4a4a]" />
                  <span className="text-[12px] font-semibold text-[#111111]">
                    {comparisonResult.mode === 'matrix' ? 'All-file overlap matrix' : 'VCF comparison'}
                  </span>
                </div>
                <span
                  className="min-w-0 flex-1 truncate font-mono text-[10.5px] text-[#666666]"
                  title={comparisonResult.mode === 'matrix' ? comparisonResult.files.join(' · ') : `${comparisonResult.firstFile} vs ${comparisonResult.secondFile}`}
                >
                  {comparisonResult.mode === 'matrix'
                    ? `${comparisonResult.files.length} VCF files · directional variant overlap`
                    : `${comparisonResult.firstFile} ↔ ${comparisonResult.secondFile}`}
                </span>
                <button
                  type="button"
                  onClick={() => onOpenTextInFileReader?.(comparisonResult.reportPath?.split(/[\\/]/).pop() || 'VCF comparison report.txt', comparisonResult.reportText)}
                  className="inline-flex h-7 items-center gap-1.5 rounded-[3px] bg-[#efefef] px-2.5 text-[10.5px] font-medium text-[#2b2b2b] transition-colors hover:bg-[#e2e2e2] hover:text-[#111111]"
                >
                  <FileText size={12} /> Open report
                </button>
              </div>
              {comparisonResult.mode === 'matrix' ? (
                <>
                  <div className="mt-3 max-h-[min(36vh,320px)] overflow-auto rounded-[3px] bg-white">
                    <table className="w-max min-w-full border-collapse bg-white text-left text-[11px] text-[#1f1f1f]">
                      <thead className="sticky top-0 z-10 bg-[#f2f2f2] text-[#525252]">
                        <tr>
                          <th className="sticky left-0 z-20 bg-[#f2f2f2] px-3 py-2 text-[10.5px] font-semibold">File</th>
                          {comparisonResult.files.map((file) => (
                            <th key={file} title={file} className="max-w-[160px] truncate px-3 py-2 text-right text-[10.5px] font-semibold">{file}</th>
                          ))}
                        </tr>
                      </thead>
                      <tbody>
                        {comparisonResult.files.map((file, rowIndex) => (
                          <tr key={file} className="bg-white transition-colors even:bg-[#f8f8f8] hover:bg-[#ededed]">
                            <th
                              title={`${file} · ${formatNumber(comparisonResult.totals[rowIndex])} variants`}
                              className="sticky left-0 max-w-[200px] truncate bg-inherit px-3 py-2 text-left font-mono text-[10.5px] font-medium text-[#1f1f1f]"
                            >
                              {file}
                            </th>
                            {comparisonResult.matrix[rowIndex].map((cell, columnIndex) => (
                              <td
                                key={`${file}-${comparisonResult.files[columnIndex]}`}
                                title={`${formatNumber(cell.commonCount)} shared of ${formatNumber(cell.rowTotal)} variants in ${file}`}
                                className={`px-3 py-2 text-right font-mono tabular-nums ${rowIndex === columnIndex ? 'font-semibold text-[#777777]' : 'text-[#1a1a1a]'}`}
                              >
                                {cell.percent.toFixed(2)}%
                              </td>
                            ))}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  <p className="mt-2 text-[10px] leading-relaxed text-[#666666]">
                    Each cell is the percentage of variants in its row file also found in the column file. Match rule: exact CHROM, POS, REF, ALT on the same reference assembly.
                  </p>
                </>
              ) : (
                <>
                  <div className="mt-3 grid grid-cols-2 gap-2 sm:grid-cols-4">
                    {[
                      ['Shared', formatNumber(comparisonResult.commonCount), `${comparisonResult.commonPercentFirst}% of A`],
                      [`Only ${comparisonResult.firstFile}`, formatNumber(comparisonResult.onlyFirstCount), `${((comparisonResult.onlyFirstCount * 100) / (comparisonResult.firstTotal || 1)).toFixed(2)}% of A`],
                      [`Only ${comparisonResult.secondFile}`, formatNumber(comparisonResult.onlySecondCount), `${((comparisonResult.onlySecondCount * 100) / (comparisonResult.secondTotal || 1)).toFixed(2)}% of B`],
                      ['Distinct union', formatNumber(comparisonResult.unionTotal), `${comparisonResult.commonPercentUnion}% shared`],
                    ].map(([label, primary, sub]) => (
                      <div key={label} className="vr-kpi-card min-w-0 rounded-[3px] bg-[#f4f4f5] px-3 py-2.5">
                        <div className="truncate text-[10px] font-medium text-[#666666]" title={label}>{label}</div>
                        <div className="mt-1 truncate font-mono text-[15px] font-semibold tabular-nums text-[#111111]">{primary}</div>
                        <div className="mt-0.5 truncate text-[10px] text-[#737373]">{sub}</div>
                      </div>
                    ))}
                  </div>
                  <div className="mt-3 max-h-32 overflow-auto rounded-[3px] bg-white">
                    <table className="w-full border-collapse bg-white text-[10.5px] text-[#2b2b2b]">
                      <thead className="sticky top-0 bg-[#f2f2f2] text-[#525252]">
                        <tr>
                          {['Type', 'Shared', 'Only A', 'Only B', '% union'].map((heading) => (
                            <th key={heading} className="px-3 py-1.5 text-left font-semibold">{heading}</th>
                          ))}
                        </tr>
                      </thead>
                      <tbody>
                        {comparisonResult.typeSummary?.map((item) => (
                          <tr key={item.type} className="bg-white transition-colors even:bg-[#f8f8f8] hover:bg-[#ededed]">
                            <td className="px-3 py-1.5 font-medium text-[#111111]">{item.type}</td>
                            <td className="px-3 py-1.5 font-mono tabular-nums">{formatNumber(item.common)}</td>
                            <td className="px-3 py-1.5 font-mono tabular-nums">{formatNumber(item.onlyFirst)}</td>
                            <td className="px-3 py-1.5 font-mono tabular-nums">{formatNumber(item.onlySecond)}</td>
                            <td className="px-3 py-1.5 font-mono tabular-nums font-medium text-[#111111]">{item.percentOfUnion}%</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                  {comparisonResult.sampleSummary?.length > 0 && (
                    <p className="mt-2 text-[10px] text-[#666666]">
                      Per-sample non-reference genotype overlap for {comparisonResult.sampleSummary.length} matching sample(s) is included in the report.
                    </p>
                  )}
                </>
              )}
            </section>
          )}

          {/* Organized VCF Header accordion */}
          {activeResultTool === 'header' && outputResult?.headerText && (
            <section className="vr-surface-card vr-view-enter mx-4 mt-3 shrink-0 overflow-hidden rounded-[3px] bg-[#18191c]">
              <div className="flex h-9 items-center gap-1.5 px-2">
                <button
                  type="button"
                  onClick={() => setIsHeaderExpanded((expanded) => !expanded)}
                  aria-expanded={isHeaderExpanded}
                  className="flex h-7 min-w-0 flex-1 items-center gap-2 rounded-[2px] px-2 text-left text-[11.5px] font-medium text-[#e0e2e6] transition-colors hover:bg-[#222429]"
                >
                  <ChevronDown size={13.5} className={`shrink-0 text-[#92969e] transition-transform duration-200 ${isHeaderExpanded ? '' : '-rotate-90'}`} />
                  <span className="truncate">Organized VCF header</span>
                  <span className="ml-1 shrink-0 rounded-[2px] bg-[#24262b] px-1.5 py-0.5 font-mono text-[9.5px] font-normal text-[#b4b7bd]">
                    {outputResult.headerText.split('\n').length} lines
                  </span>
                </button>
                <button
                  type="button"
                  onClick={() => onOpenTextInFileReader?.(`${exportBaseName}_header.txt`, outputResult.headerText)}
                  className="inline-flex h-7 shrink-0 items-center gap-1.5 rounded-[2px] bg-[#222429] px-2.5 text-[10.5px] font-medium text-[#c8cbd0] transition-colors hover:bg-[#2d3036] hover:text-white"
                  title="Open organized header in File Reader"
                >
                  <FileText size={11.5} /> Open
                </button>
              </div>
              <div className="vr-accordion" data-open={isHeaderExpanded ? 'true' : 'false'}>
                <div className="vr-accordion-inner">
                  <pre className="max-h-[min(28vh,220px)] overflow-auto bg-white px-4 py-3 font-mono text-[10.5px] leading-relaxed text-[#222222] selection:bg-[#d4d4d8] selection:text-[#111111]">{outputResult.headerText}</pre>
                </div>
              </div>
            </section>
          )}

          {activeResultTool === 'compare' && !comparisonResult && (
            <div className="vr-view-enter flex min-h-0 flex-1 flex-col items-center justify-center gap-2.5 px-6 text-center">
              <div className="flex h-11 w-11 items-center justify-center rounded-[4px] bg-[#1c1d21]">
                <Table2 size={20} className="text-[#686c74]" />
              </div>
              <div className="text-[12.5px] font-medium text-[#c8cbd0]">Ready to compare VCFs</div>
              <p className="max-w-xs text-[11px] leading-relaxed text-[#7c8087]">
                Open at least two VCF files, then run a comparison from the Compare panel.
              </p>
            </div>
          )}
          {!['header', 'filters', 'compare'].includes(activeResultTool) && (
            <div className="vr-view-enter flex min-h-0 flex-1 flex-col items-center justify-center gap-2.5 px-6 text-center">
              <div className="flex h-11 w-11 items-center justify-center rounded-[4px] bg-[#1c1d21]">
                <Dna size={20} className="text-[#686c74]" />
              </div>
              <div className="text-[12.5px] font-medium text-[#c8cbd0]">Variant Review</div>
              <p className="max-w-xs text-[11px] leading-relaxed text-[#7c8087]">
                Choose Header, Filters, or Compare on the right rail to inspect results.
              </p>
            </div>
          )}

          {/* Variant Preview Table */}
          {(activeResultTool === 'header' || activeResultTool === 'filters') && (
            <div key={`${activeResultTool}-${previewView}`} className="vr-view-enter mt-3 flex min-h-0 flex-1 flex-col overflow-hidden bg-[#141414]">
              <div className="flex shrink-0 flex-wrap items-center gap-x-2.5 gap-y-1.5 bg-[#16171a] px-4 py-2">
                <span className="text-[11.5px] font-semibold text-[#e0e2e6]">
                  {previewView === 'annotations' ? 'Annotations' : 'Variants'}
                </span>
                {previewCount !== undefined && (
                  <span className="rounded-[2px] bg-[#22242a] px-2 py-0.5 font-mono text-[10px] font-medium text-[#c4c8cf]">
                    {formatNumber(previewCount)} total · showing {rows.length}
                  </span>
                )}
                {sampleNames.length > 0 && (
                  <span className="hidden max-w-[340px] truncate text-[10.5px] text-[#92969e] lg:inline" title={sampleNames.join(', ')}>
                    Samples: <span className="font-mono text-[#d0d3d8]">{sampleNames.length}{sampleNames.length === 1 ? ` · ${sampleNames[0]}` : ''}</span>
                  </span>
                )}
                {rows.length > 0 && (
                  <div className="ml-auto flex shrink-0 items-center gap-1">
                    <button
                      type="button"
                      onClick={() => onOpenTextInFileReader?.(`${exportBaseName}.txt`, variantsText, 'table')}
                      className="inline-flex h-7 items-center gap-1 rounded-[2px] bg-[#222429] px-2 text-[10.5px] font-medium text-[#c8cbd0] transition-colors hover:bg-[#2d3036] hover:text-white"
                      title="Open the displayed variant list in File Reader"
                    >
                      <FileText size={11} /> Open
                    </button>
                    <button
                      type="button"
                      disabled={Boolean(exporting)}
                      onClick={() => void exportVariants('csv')}
                      className="inline-flex h-7 items-center gap-1 rounded-[2px] bg-[#222429] px-2 text-[10.5px] font-medium text-[#c8cbd0] transition-colors hover:bg-[#2d3036] hover:text-white disabled:opacity-50"
                      title="Download displayed variants as CSV"
                    >
                      {exporting === 'csv' ? <Loader2 size={11} className="animate-spin" /> : <Download size={11} />} CSV
                    </button>
                    <button
                      type="button"
                      disabled={Boolean(exporting)}
                      onClick={() => void exportVariants('xlsx')}
                      className="inline-flex h-7 items-center gap-1 rounded-[2px] bg-[#222429] px-2 text-[10.5px] font-medium text-[#c8cbd0] transition-colors hover:bg-[#2d3036] hover:text-white disabled:opacity-50"
                      title="Download displayed variants as XLSX"
                    >
                      {exporting === 'xlsx' ? <Loader2 size={11} className="animate-spin" /> : <Table2 size={11} />} XLSX
                    </button>
                    <button
                      type="button"
                      disabled={Boolean(exporting)}
                      onClick={() => void exportVariants('pdf')}
                      className="inline-flex h-7 items-center gap-1 rounded-[2px] bg-[#222429] px-2 text-[10.5px] font-medium text-[#c8cbd0] transition-colors hover:bg-[#2d3036] hover:text-white disabled:opacity-50"
                      title="Download displayed variants as PDF"
                    >
                      {exporting === 'pdf' ? <Loader2 size={11} className="animate-spin" /> : <Download size={11} />} PDF
                    </button>
                  </div>
                )}
              </div>
              <div className="min-h-0 flex-1 overflow-auto bg-white">
                {rows.length ? previewView === 'vcf' ? (
                  <table className="w-max min-w-full border-collapse bg-white text-left text-[11.5px] text-[#1f1f1f]">
                    <thead className="sticky top-0 z-10 bg-[#f2f2f2] text-[#525252]">
                      <tr>
                        {tableHeaders.map((heading, index) => (
                          <th
                            key={`${heading}-${index}`}
                            className={`px-3 py-2 text-[10px] font-semibold uppercase tracking-[0.05em] ${heading === 'INFO' ? 'min-w-[320px]' : heading === 'FORMAT' ? 'min-w-[120px]' : index >= 9 ? 'min-w-[150px]' : 'whitespace-nowrap'}`}
                          >
                            {heading}
                          </th>
                        ))}
                      </tr>
                    </thead>
                    <tbody>
                      {rows.map((row, index) => (
                        <tr
                          key={`${row.chrom}-${row.pos}-${index}`}
                          role="button"
                          tabIndex={0}
                          title={`Open ${row.chrom}:${row.pos} in IGV`}
                          onClick={() => openVariantInIgv(row)}
                          onKeyDown={(event) => { if (event.key === 'Enter' || event.key === ' ') openVariantInIgv(row); }}
                          className="cursor-pointer bg-white transition-colors even:bg-[#f8f8f8] hover:bg-[#ededed]"
                        >
                          {tableHeaders.map((heading, columnIndex) => {
                            const cellValue = row.record?.[columnIndex] || '.';
                            const isPass = heading === 'FILTER' && String(cellValue).toUpperCase() === 'PASS';
                            return (
                              <td
                                key={`${heading}-${columnIndex}`}
                                className={`max-w-[520px] px-3 py-2 font-mono text-[11px] ${isPass ? 'font-semibold text-[#111111]' : 'text-[#222222]'} ${columnIndex < 7 ? 'whitespace-nowrap' : 'break-all'} ${heading === 'POS' || heading === 'QUAL' ? 'tabular-nums' : ''}`}
                              >
                                {cellValue}
                              </td>
                            );
                          })}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <table className="w-max min-w-full border-collapse bg-white text-left text-[11.5px] text-[#1f1f1f]">
                    <thead className="sticky top-0 z-10 bg-[#f2f2f2] text-[#525252]">
                      <tr>
                        {annotationHeaders.map((heading) => (
                          <th key={heading} className="whitespace-nowrap px-3 py-2 text-[10px] font-semibold uppercase tracking-[0.05em]">
                            {heading}
                          </th>
                        ))}
                      </tr>
                    </thead>
                    <tbody>
                      {rows.map((row, index) => (
                        <tr
                          key={`annotation-${row.chrom}-${row.pos}-${index}`}
                          className="bg-white transition-colors even:bg-[#f8f8f8] hover:bg-[#ededed]"
                        >
                          {annotationCells[index].map((value, cellIndex) => {
                            const isType = cellIndex === 3;
                            const isGene = cellIndex === 4;
                            const isConsequence = cellIndex === 5;
                            const isFilterPass = cellIndex === 7 && String(value).toUpperCase() === 'PASS';
                            return (
                              <td
                                key={`${annotationHeaders[cellIndex]}-${cellIndex}`}
                                className={`max-w-[520px] px-3 py-2 text-[11px] ${cellIndex < 3 || cellIndex === 6 || cellIndex >= 8 ? 'whitespace-nowrap font-mono tabular-nums text-[#222222]' : ''} ${isGene ? 'font-medium text-[#111111]' : ''} ${isConsequence ? 'max-w-[260px] truncate text-[#4a4a4a]' : ''} ${isFilterPass ? 'font-semibold text-[#111111]' : ''}`}
                                title={value}
                              >
                                {isType ? (
                                  <span className="inline-block rounded-[2px] bg-[#ebebeb] px-1.5 py-0.5 text-[10px] font-medium text-[#222222]">
                                    {value}
                                  </span>
                                ) : value}
                              </td>
                            );
                          })}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <div className="flex h-full min-h-48 flex-col items-center justify-center gap-2.5 bg-white px-6 text-center">
                    <div className="flex h-11 w-11 items-center justify-center rounded-[4px] bg-[#f2f2f4]">
                      <Dna size={20} className="text-[#666666]" />
                    </div>
                    <div className="text-[12.5px] font-medium text-[#222222]">
                      {filteredResult
                        ? 'No variants matched the selected filter thresholds.'
                        : organizedResult
                          ? 'The VCF contains no variant records.'
                          : selectedFile
                            ? 'Organize the VCF header to validate the file and preview variants.'
                            : 'Select a VCF file to begin.'}
                    </div>
                  </div>
                )}
              </div>
              <div className="min-h-0 flex-1 overflow-auto bg-[#1a1a1a]">
                {rows.length ? previewView === 'vcf' ? (
                  <table className="w-max min-w-full border-collapse bg-white text-left text-[11.5px] text-[#222222]">
                    <thead className="sticky top-0 z-10 bg-[#f1f1f1] text-[#555555]">
                      <tr>
                        {tableHeaders.map((heading, index) => (
                          <th key={`${heading}-${index}`} className={`border-b border-[#dddddd] px-3 py-2.5 text-[10.5px] font-semibold tracking-wide ${heading === 'INFO' ? 'min-w-[320px]' : heading === 'FORMAT' ? 'min-w-[120px]' : index >= 9 ? 'min-w-[150px]' : 'whitespace-nowrap'}`}>{heading}</th>
                        ))}
                      </tr>
                    </thead>
                    <tbody>
                      {rows.map((row, index) => (
                        <tr
                          key={`${row.chrom}-${row.pos}-${index}`}
                          role="button"
                          tabIndex={0}
                          title={`Open ${row.chrom}:${row.pos} in IGV`}
                          onClick={() => openVariantInIgv(row)}
                          onKeyDown={(event) => { if (event.key === 'Enter' || event.key === ' ') openVariantInIgv(row); }}
                          className="cursor-pointer border-b border-[#e7e7e7] transition-colors even:bg-[#fafafa] hover:bg-[#f0f0f0]"
                        >
                          {tableHeaders.map((heading, columnIndex) => (
                            <td key={`${heading}-${columnIndex}`} className={`max-w-[520px] border-b border-[#e7e7e7] px-3 py-2 font-mono text-[11px] text-[#222222] ${columnIndex < 7 ? 'whitespace-nowrap' : 'break-all'} ${heading === 'POS' || heading === 'QUAL' ? 'tabular-nums' : ''}`}>
                              {row.record?.[columnIndex] || '.'}
                            </td>
                          ))}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <table className="w-max min-w-full border-collapse bg-white text-left text-[11.5px] text-[#222222]">
                    <thead className="sticky top-0 z-10 bg-[#f1f1f1] text-[#555555]">
                      <tr>{annotationHeaders.map((heading) => <th key={heading} className="whitespace-nowrap border-b border-[#dddddd] px-3 py-2.5 text-[10.5px] font-semibold tracking-wide">{heading}</th>)}</tr>
                    </thead>
                    <tbody>
                      {rows.map((row, index) => <tr key={`annotation-${row.chrom}-${row.pos}-${index}`} className="border-b border-[#e7e7e7] even:bg-[#fafafa] hover:bg-[#f0f0f0]">
                        {annotationCells[index].map((value, cellIndex) => <td key={`${annotationHeaders[cellIndex]}-${cellIndex}`} className={`max-w-[520px] border-b border-[#e7e7e7] px-3 py-2 text-[11px] text-[#222222] ${cellIndex < 3 || cellIndex === 6 ? 'whitespace-nowrap font-mono' : cellIndex === 5 ? 'max-w-[260px] truncate' : ''}`} title={value}>{value}</td>)}
                      </tr>)}
                    </tbody>
                  </table>
                ) : (
                  <div className="flex h-full min-h-44 flex-col items-center justify-center gap-2.5 px-6 text-center">
                    <Dna size={24} className="text-[#525252]" />
                    <div className="text-[12.5px] font-medium text-[#b8b8b8]">
                      {filteredResult
                        ? 'No variants matched the selected filter thresholds.'
                        : organizedResult
                          ? 'The VCF contains no variant records.'
                          : selectedFile
                            ? 'Organize the VCF header to validate the file and preview variants.'
                            : 'Select a VCF file to begin.'}
                    </div>
                  </div>
                )}
              </div>
            </div>
          )}
        </main>
      </div>
    </section>
  );
}
