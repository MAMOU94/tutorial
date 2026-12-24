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
          className={`absolute left-0 top-[calc(100%+4px)] z-[780] max-h-60 min-w-full overflow-y-auto rounded-[2px] bg-[#141414] p-1 shadow-[0_12px_28px_rgba(0,0,0,0.65)] ${menuClassName}`}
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
    <section className="variant-review-panel flex h-full min-h-0 flex-col overflow-hidden bg-[#1a1a1a] text-[#d4d4d4]">
      {/* Header */}
      <div className="flex shrink-0 flex-col items-stretch gap-1 border-b border-[#242424] bg-[#141414] px-3 py-1.5 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex min-w-0 items-center gap-2">
          <Dna size={15} className="shrink-0 text-[#a0a0a0]" />
          <span className="truncate text-[12px] font-medium tracking-wide text-[#e2e2e2]">Variant Review</span>
        </div>
        <div className="flex shrink-0 items-center gap-1 text-[9.5px] sm:order-3 sm:ml-auto sm:gap-2 sm:text-[10.5px]">
          <button type="button" aria-pressed={previewView === 'vcf'} onClick={() => setPreviewView('vcf')} className={`whitespace-nowrap rounded px-1 py-1 transition-colors ${previewView === 'vcf' ? 'text-[#f0f0f0]' : 'text-[#999999] hover:text-[#e0e0e0]'}`}>VCF records</button>
          <button type="button" aria-pressed={previewView === 'annotations'} onClick={() => setPreviewView('annotations')} className={`whitespace-nowrap rounded px-1 py-1 transition-colors ${previewView === 'annotations' ? 'text-[#f0f0f0]' : 'text-[#999999] hover:text-[#e0e0e0]'}`}>Annotations</button>
        </div>
        <div className="flex items-center gap-1.5 self-start sm:order-2 sm:self-auto">
          <span className="inline-flex shrink-0 items-center gap-2 rounded-[2px] bg-[#1e1e1e] px-2.5 py-1 text-[11px] text-[#b0b0b0]">
            <span className={`h-2 w-2 rounded-full ${toolStatus.loading || installing ? 'animate-pulse bg-[#3794ff]' : toolStatus.ready ? 'bg-[#4ec9b0]' : 'bg-[#f14c4c]'}`} />
            {toolStatus.loading ? 'Checking tools…' : installing ? 'Preparing tools…' : toolStatus.ready ? 'Tools ready' : 'Tools needed'}
          </span>
          {!toolStatus.ready && !toolStatus.loading && <button type="button" disabled={installing} onClick={() => void installTools()} className="rounded px-2 py-1 text-[10px] text-[#bcbcbc] hover:bg-[#242426] hover:text-white disabled:opacity-50">{installing ? 'Setting up…' : 'Set up tools'}</button>}
        </div>
      </div>

      <div className="flex min-h-0 flex-1 overflow-hidden">
      <div className="order-2 relative flex h-full w-[62px] shrink-0">
        <aside id="variant-review-controls" aria-hidden={!activeControlPanel} className={`absolute right-full top-0 z-[80] h-full w-[min(300px,38vw)] min-w-[250px] overflow-hidden bg-[#141414] transition-[transform,opacity,visibility] duration-300 ease-in-out ${activeControlPanel ? 'visible translate-x-0 opacity-100' : 'invisible pointer-events-none translate-x-full opacity-0'}`}>
          <div className="flex h-full w-full flex-col gap-3 overflow-y-auto p-3">
            {activeControlPanel === 'explorer' && (
              <>
                <section className="rounded-md bg-[#19191b] p-2.5">
                  <div className="mb-1.5 flex items-center justify-between text-[10px] font-semibold text-[#888888]"><span>Opened VCFs</span><span className="font-mono text-[#626262]">{openedFiles.length}</span></div>
                  {explorerFiles.length ? <div className="flex max-h-[34vh] flex-col gap-0.5 overflow-y-auto">{explorerFiles.map((file) => <div key={file.path} className={`group flex h-8 items-center gap-1 rounded px-1.5 ${selectedFile?.path === file.path ? 'bg-[#252527] text-[#e2e2e2]' : 'text-[#8f8f8f] hover:bg-[#222224]'}`}><button type="button" onClick={() => activateFileTab(file)} className="flex min-w-0 flex-1 items-center gap-1.5 px-1 text-left text-[10.5px]" title={file.path}><span className={`h-1.5 w-1.5 shrink-0 rounded-full ${file.organizedResult ? 'bg-[#4ec9b0]' : 'bg-[#666666]'}`} /><span className="truncate">{file.name}</span></button><button type="button" aria-label={`Close ${file.name}`} onClick={() => closeFileTab(file)} className="rounded p-0.5 text-[#777777] opacity-70 hover:bg-[#343434] hover:text-white group-hover:opacity-100"><X size={11} /></button></div>)}</div> : <p className="text-[10.5px] text-[#777777]">VCFs opened from App Results appear here.</p>}
                </section>
                <section className="rounded-md bg-[#19191b] p-2.5">
                  <div className="mb-2 flex items-center justify-between"><span className="text-[10px] font-semibold text-[#888888]">App files</span><button type="button" onClick={() => void openAppResults()} className="inline-flex h-7 items-center gap-1.5 rounded px-2 text-[10px] text-[#aaaaaa] hover:bg-[#242426] hover:text-white"><RefreshCw size={11} className={appResultsLoading ? 'animate-spin' : ''} /> Refresh</button></div>
                  <div className="mb-2 truncate text-[9.5px] text-[#656565]">{appResultsRoot}</div>
                  {appResultsLoading ? <div className="flex items-center gap-2 px-2 py-4 text-[10.5px] text-[#9e9e9e]"><Loader2 size={12} className="animate-spin" /> Scanning workspace…</div> : appResults.length === 0 ? <p className="px-2 py-3 text-[10.5px] text-[#777777]">No VCF files found in App Results.</p> : Object.entries(appResults.reduce((groups, result) => { (groups[result.group] ||= []).push(result); return groups; }, {})).map(([group, results]) => <div key={group} className="mb-1 last:mb-0"><div className="truncate px-2 pb-1 pt-1.5 text-[9px] font-medium text-[#737373]" title={group}>{group}</div>{results.map((result) => <button key={result.relativePath} type="button" onClick={() => selectAppResult(result)} className="flex w-full items-center gap-2 rounded px-2 py-1.5 text-left text-[#d4d4d4] hover:bg-[#1f1f1f] hover:text-white"><span className="rounded bg-[#222222] px-1.5 py-0.5 text-[9px] text-[#b8b8b8]">VCF</span><span className="min-w-0 flex-1 truncate text-[10.5px]" title={result.relativePath}>{result.name}</span>{result.indexName && <span className="text-[9px] text-[#4ec9b0]">indexed</span>}</button>)}</div>)}
                </section>
              </>
            )}

            {activeControlPanel === 'import' && (
              <section className="rounded-md bg-[#19191b] p-3">
                <div className="mb-2 text-[11px] font-medium text-[#dddddd]">Import a VCF</div>
                <p className="mb-3 text-[10.5px] leading-relaxed text-[#888888]">Choose a VCF file from your computer and add it to the opened files list.</p>
                <button type="button" onClick={() => void chooseFile()} className="inline-flex h-8 w-full items-center justify-center gap-2 rounded bg-[#303033] px-3 text-[11px] font-medium text-[#e2e2e2] hover:bg-[#3a3a3d]"><FilePlus2 size={14} /> Select local VCF</button>
              </section>
            )}

            {activeControlPanel === 'filters' && (
              <section className="rounded-md bg-[#19191b] p-3">
                <div className="mb-2 flex items-center text-[11px] font-medium text-[#dddddd]">Variant filters{Object.keys(filters).length > 0 && <button type="button" onClick={() => setFilters({})} className="ml-auto text-[10px] text-[#888888] hover:text-white">Clear</button>}</div>
                <p className="mb-3 text-[10.5px] leading-relaxed text-[#888888]">Filters are optional and apply to the organized VCF.</p>
                <div className="flex flex-col gap-2">{Object.entries(filters).map(([field, value]) => <label key={field} className="relative flex min-w-0 flex-col gap-1 rounded bg-[#141416] px-2 py-1.5 text-[10px] text-[#a0a0a0]"><span className="font-medium text-[#b8b8b8]">{FILTER_OPTIONS.find(([key]) => key === field)?.[1]}</span>{field === 'type' ? <CursorDropdown value={value} ariaLabel="Mutation type" placeholder="Any" className="h-7 w-full px-2 text-[11px]" options={[{ value: '', label: 'Any' }, ...['SNP', 'MNP', 'Insertion', 'Deletion', 'Complex', 'Symbolic / SV'].map((type) => ({ value: type, label: type }))]} onChange={(nextValue) => setFilters((current) => ({ ...current, [field]: nextValue }))} /> : field === 'chromosome' ? <CursorDropdown value={value} ariaLabel="Chromosome" placeholder={organizedResult?.chromosomes?.length ? 'Select chromosome' : 'Organize VCF first'} disabled={!organizedResult?.chromosomes?.length} className="h-7 w-full px-2 text-[11px]" options={[{ value: '', label: organizedResult?.chromosomes?.length ? 'Any' : 'Organize VCF first' }, ...(organizedResult?.chromosomes || []).map((chromosome) => ({ value: chromosome, label: chromosome }))]} onChange={(nextValue) => setFilters((current) => ({ ...current, [field]: nextValue }))} /> : <input type={['minQual', 'minDepth', 'minAf'].includes(field) ? 'number' : 'text'} min="0" max={field === 'minAf' ? '1' : undefined} step={field === 'minAf' ? '0.01' : 'any'} value={value} placeholder={field === 'locus' ? 'chr:start-end' : field === 'gene' ? 'Gene name' : '0'} onChange={(event) => setFilters((current) => ({ ...current, [field]: event.target.value }))} className="h-7 w-full px-2 text-[11px] font-mono" />}<button type="button" aria-label={`Remove ${field} filter`} onClick={() => setFilters((current) => Object.fromEntries(Object.entries(current).filter(([key]) => key !== field)))} className="absolute right-1 top-1 rounded p-0.5 text-[#858585] hover:bg-[#2a2a2a] hover:text-white"><X size={11} /></button></label>)}</div>
                <CursorDropdown value="" resetOnSelect ariaLabel="Add filter" placeholder="+ Add filter" className="mt-2 h-8 w-full px-2.5 text-[11px] font-medium" menuClassName="min-w-full" options={FILTER_OPTIONS.filter(([field]) => !(field in filters)).map(([field, label]) => ({ value: field, label }))} onChange={(field) => { if (field) setFilters((current) => ({ ...current, [field]: '' })); }} />
                <button type="button" disabled={!organizedResult || !hasActiveFilters || !toolStatus.ready || Boolean(running) || installing} onClick={() => void runOperation('filter')} className="mt-2 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded bg-[#303033] px-3 text-[11px] font-medium text-[#e2e2e2] hover:bg-[#3a3a3d] disabled:cursor-not-allowed disabled:bg-[#1c1c1c] disabled:text-[#666666]">{running === 'filter' ? <Loader2 size={12} className="animate-spin" /> : <Filter size={12} />}{running === 'filter' ? 'Applying…' : 'Apply Filter'}{filteredResult && <Check size={12} className="text-[#4ec9b0]" />}</button>
              </section>
            )}

            {activeControlPanel === 'compare' && (
              <section className="rounded-md bg-[#19191b] p-3">
                <div className="mb-2 text-[11px] font-medium text-[#dddddd]">Compare VCFs</div>
                <p className="mb-3 text-[10.5px] leading-relaxed text-[#888888]">Open two or more .vcf or .vcf.gz files. Unindexed compressed files are prepared locally before comparison.</p>
                {selectedFile && openedFiles.length > 1 && <><div className="mb-1 text-[10px] text-[#888888]">Compare with</div><CursorDropdown value={comparisonTab?.path || ''} ariaLabel="Choose opened VCF to compare" placeholder="Choose VCF" className="h-8 w-full px-2.5 text-[11px]" menuClassName="min-w-full" options={openedFiles.filter((file) => file.path !== selectedFile.path).map((file) => ({ value: file.path, label: file.name }))} onChange={(filePath) => { setComparisonFile(openedFiles.find((file) => file.path === filePath) || null); setComparisonResult(null); }} /><button type="button" disabled={!comparisonTab || Boolean(running) || installing} onClick={() => void runOperation('compare')} className="mt-2 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded bg-[#242424] px-3 text-[11px] text-[#d0d0d0] hover:bg-[#303030] hover:text-white disabled:opacity-50">{running === 'compare' ? <Loader2 size={12} className="animate-spin" /> : <Table2 size={12} />}{running === 'compare' ? 'Comparing…' : 'Compare selected files'}</button></>}
                <button type="button" disabled={openedFiles.length < 2 || Boolean(running) || installing} onClick={() => void runOperation('compare-all')} className="mt-2 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded bg-[#303033] px-3 text-[11px] text-[#e2e2e2] hover:bg-[#3a3a3d] disabled:opacity-50">{running === 'compare-all' ? <Loader2 size={12} className="animate-spin" /> : <Table2 size={12} />}{running === 'compare-all' ? 'Comparing all…' : 'Compare all open files'}</button>
              </section>
            )}
          </div>
        </aside>
        <nav aria-label="VCF Reviewer controls" className="relative z-[90] flex w-[62px] shrink-0 flex-col items-center gap-1 bg-[#111214] px-1.5 py-2">
          {[
            { key: 'explorer', label: 'Explorer', icon: FolderOpen },
            { key: 'import', label: 'Import', icon: FilePlus2 },
            { key: 'header', label: 'Header', icon: FileText },
            { key: 'filters', label: 'Filters', icon: Filter },
            { key: 'compare', label: 'Compare', icon: Table2 },
          ].map(({ key, label, icon: Icon }) => {
            const isHeaderAction = key === 'header';
            const isActive = isHeaderAction ? activeResultTool === 'header' : activeControlPanel === key;
            return <button key={key} type="button" aria-label={isHeaderAction ? 'Validate and organize VCF header' : label} aria-controls={isHeaderAction ? undefined : 'variant-review-controls'} aria-expanded={isHeaderAction ? undefined : activeControlPanel === key} aria-pressed={isActive} title={isHeaderAction ? 'Validate and organize the selected VCF' : label} disabled={isHeaderAction && (!selectedFile || !toolStatus.ready || Boolean(running) || installing)} onClick={() => {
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
            }} className={`flex h-[58px] w-full flex-col items-center justify-center gap-1 rounded px-0.5 text-center transition-colors disabled:cursor-not-allowed disabled:opacity-40 ${isActive ? 'bg-[#202124] text-[#f1f1f1]' : 'text-[#9a9da3] hover:bg-[#1c1d20] hover:text-white'}`}><Icon size={15} strokeWidth={1.7} />{isHeaderAction && running === 'organize' ? <Loader2 size={11} className="animate-spin" /> : null}<span className="text-[9px] leading-none">{label}</span></button>;
          })}
        </nav>
      </div>
      <main className="order-1 flex min-w-0 flex-1 flex-col overflow-hidden bg-[#1a1a1a]">

      {/* Error banner */}
      {error && (
        <div className="mx-4 mt-3 shrink-0 rounded-[2px] bg-[#241919] px-3.5 py-2.5">
          <div className="flex items-start gap-2 text-[11.5px] leading-relaxed text-[#e6a6a6]">
            <AlertCircle size={14} className="mt-0.5 shrink-0 text-[#f14c4c]" />
            <span>{error}</span>
          </div>
        </div>
      )}

      {activeResultTool === 'compare' && comparisonResult && (
        <section className="mx-4 mt-3 shrink-0 rounded-[2px] bg-white px-3.5 py-3 text-[#202020]">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-[11.5px] font-medium text-[#202020]">{comparisonResult.mode === 'matrix' ? 'All-file overlap matrix' : 'VCF comparison'}</span>
            <span className="min-w-0 flex-1 truncate text-[10px] text-[#666666]" title={comparisonResult.mode === 'matrix' ? comparisonResult.files.join(' · ') : `${comparisonResult.firstFile} vs ${comparisonResult.secondFile}`}>
              {comparisonResult.mode === 'matrix' ? `${comparisonResult.files.length} VCF files · directional variant overlap` : `${comparisonResult.firstFile} ↔ ${comparisonResult.secondFile}`}
            </span>
            <button type="button" onClick={() => onOpenTextInFileReader?.(comparisonResult.reportPath?.split(/[\\/]/).pop() || 'VCF comparison report.txt', comparisonResult.reportText)} className="vr-btn-plain inline-flex h-7 items-center gap-1.5 rounded-[2px] px-2.5 text-[10.5px] text-[#444444] hover:bg-[#eeeeee] hover:text-black">
              <FileText size={12} /> Open report
            </button>
          </div>
          {comparisonResult.mode === 'matrix' ? (
            <>
              <div className="mt-2 max-h-[min(36vh,320px)] overflow-auto rounded-[2px] border border-[#dedede]">
                <table className="w-max min-w-full border-collapse text-left text-[10px]">
                  <thead className="sticky top-0 z-10 bg-[#f2f2f2] text-[#555555]">
                    <tr><th className="sticky left-0 bg-[#f2f2f2] px-2 py-1.5 font-semibold">File</th>{comparisonResult.files.map((file) => <th key={file} title={file} className="max-w-[160px] truncate px-2 py-1.5 font-semibold">{file}</th>)}</tr>
                  </thead>
                  <tbody>{comparisonResult.files.map((file, rowIndex) => <tr key={file} className="border-t border-[#e5e5e5] even:bg-[#fafafa]">
                    <th title={`${file} · ${formatNumber(comparisonResult.totals[rowIndex])} variants`} className="sticky left-0 max-w-[190px] truncate bg-white px-2 py-1.5 text-left font-medium text-[#333333] even:bg-[#fafafa]">{file}</th>
                    {comparisonResult.matrix[rowIndex].map((cell, columnIndex) => <td key={`${file}-${comparisonResult.files[columnIndex]}`} title={`${formatNumber(cell.commonCount)} shared of ${formatNumber(cell.rowTotal)} variants in ${file}`} className={`px-2 py-1.5 text-right font-mono ${rowIndex === columnIndex ? 'font-semibold text-[#333333]' : 'text-[#222222]'}`}>{cell.percent.toFixed(2)}%</td>)}
                  </tr>)}</tbody>
                </table>
              </div>
              <p className="mt-2 text-[9.5px] text-[#666666]">Each cell is the percentage of variants in its row file also found in the column file. The diagonal is 100%. Match rule: exact CHROM, POS, REF, ALT; use the same reference assembly.</p>
            </>
          ) : (
            <>
              <div className="mt-2 grid grid-cols-2 gap-2 text-[10.5px] sm:grid-cols-4">
                {[
                  ['Shared', `${formatNumber(comparisonResult.commonCount)} · ${comparisonResult.commonPercentFirst}% of A`],
                  [`Only ${comparisonResult.firstFile}`, `${formatNumber(comparisonResult.onlyFirstCount)} · ${((comparisonResult.onlyFirstCount * 100) / (comparisonResult.firstTotal || 1)).toFixed(2)}% of A`],
                  [`Only ${comparisonResult.secondFile}`, `${formatNumber(comparisonResult.onlySecondCount)} · ${((comparisonResult.onlySecondCount * 100) / (comparisonResult.secondTotal || 1)).toFixed(2)}% of B`],
                  ['Distinct union', `${formatNumber(comparisonResult.unionTotal)} · ${comparisonResult.commonPercentUnion}% shared`],
                ].map(([label, value]) => <div key={label} className="min-w-0 rounded-[2px] bg-[#1c1c1c] px-2.5 py-2"><div className="truncate text-[#777777]" title={label}>{label}</div><div className="mt-0.5 truncate font-mono text-[#d6d6d6]" title={String(value)}>{value}</div></div>)}
              </div>
              <div className="mt-2 max-h-24 overflow-auto">
                <table className="w-full text-[9.5px] text-[#a8a8a8]"><thead className="text-[#777777]"><tr>{['Type', 'Shared', 'Only A', 'Only B', '% union'].map((heading) => <th key={heading} className="px-2 py-1 text-left font-medium">{heading}</th>)}</tr></thead><tbody>{comparisonResult.typeSummary?.map((item) => <tr key={item.type} className="border-t border-[#252525]"><td className="px-2 py-1">{item.type}</td><td className="px-2 py-1 font-mono">{formatNumber(item.common)}</td><td className="px-2 py-1 font-mono">{formatNumber(item.onlyFirst)}</td><td className="px-2 py-1 font-mono">{formatNumber(item.onlySecond)}</td><td className="px-2 py-1 font-mono">{item.percentOfUnion}%</td></tr>)}</tbody></table>
              </div>
              {comparisonResult.sampleSummary?.length > 0 && <p className="mt-2 text-[9.5px] text-[#888888]">Per-sample non-reference genotype overlap for {comparisonResult.sampleSummary.length} matching sample(s) is included in the report.</p>}
            </>
          )}
        </section>
      )}

      {/* Organized VCF Header accordion */}
      {activeResultTool === 'header' && outputResult?.headerText && (
        <section className="mx-4 mt-3 shrink-0 overflow-hidden rounded-[2px] bg-[#161616]">
          <div className="flex h-9 items-center gap-1 bg-[#161616] px-2">
            <button
              type="button"
              onClick={() => setIsHeaderExpanded((expanded) => !expanded)}
              aria-expanded={isHeaderExpanded}
              className="flex h-full min-w-0 flex-1 items-center gap-2 px-1.5 text-left text-[11.5px] font-medium text-[#d8d8d8] hover:bg-[#1e1e1e]"
            >
              <ChevronDown size={14} className={`shrink-0 text-[#999999] transition-transform ${isHeaderExpanded ? '' : '-rotate-90'}`} />
              <span>Organized VCF header</span>
              <span className="ml-1 truncate text-[10.5px] font-normal text-[#888888]">
                {outputResult.headerText.split('\n').length} lines · reference, definitions &amp; samples
              </span>
            </button>
            <button
              type="button"
              onClick={() => onOpenTextInFileReader?.(`${exportBaseName}_header.txt`, outputResult.headerText)}
              className="vr-btn-plain inline-flex h-7 shrink-0 items-center gap-1.5 rounded-[2px] px-2.5 text-[10.5px] text-[#b8b8b8] hover:bg-[#252526] hover:text-white"
              title="Open organized header in File Reader"
            ><FileText size={12} /> Open</button>
          </div>
          {isHeaderExpanded && (
            <pre className="max-h-[min(28vh,220px)] overflow-auto border-t border-[#222222] bg-[#121212] px-3.5 py-2.5 font-mono text-[10.5px] leading-relaxed text-[#c6c6c6] selection:bg-[#264f78] selection:text-white">{outputResult.headerText}</pre>
          )}
        </section>
      )}

      {activeResultTool === 'compare' && !comparisonResult && (
        <div className="flex min-h-0 flex-1 items-center justify-center px-6 text-center text-[11px] text-[#777777]">Open at least two VCF files, then run a comparison from the Compare panel.</div>
      )}
      {!['header', 'filters', 'compare'].includes(activeResultTool) && (
        <div className="flex min-h-0 flex-1 items-center justify-center px-6 text-center text-[11px] text-[#777777]">Choose Header, Filters, or Compare to show that tool’s results.</div>
      )}

      {/* Variant Preview Table */}
      {(activeResultTool === 'header' || activeResultTool === 'filters') && (
      <div className="mt-3 flex min-h-0 flex-1 flex-col overflow-hidden bg-transparent">
        <div className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-1 bg-transparent px-4 py-2.5">
          <div className="flex items-center gap-2">
            <span className="text-[11px] font-medium text-[#b8b8b8]">Variants</span>
          </div>
          {previewCount !== undefined && (
            <span className="rounded-[2px] bg-[#202020] px-2 py-0.5 text-[10.5px] font-medium text-[#c4c4c4]">
              {formatNumber(previewCount)} variants · showing {rows.length}
            </span>
          )}
          {sampleNames.length > 0 && (
            <span className="hidden max-w-[360px] truncate text-[10.5px] text-[#999999] lg:inline" title={sampleNames.join(', ')}>
              Samples: <span className="font-mono text-[#d0d0d0]">{sampleNames.length}{sampleNames.length === 1 ? ` · ${sampleNames[0]}` : ''}</span>
            </span>
          )}
          {rows.length > 0 && (
            <div className="ml-auto flex shrink-0 items-center gap-1">
              <button
                type="button"
                onClick={() => onOpenTextInFileReader?.(`${exportBaseName}.txt`, variantsText, 'table')}
                className="vr-btn-plain inline-flex h-7 items-center gap-1 rounded-[2px] px-2 text-[10px] text-[#b8b8b8] hover:bg-[#252526] hover:text-white"
                title="Open the displayed variant list in File Reader"
              ><FileText size={11} /> Open</button>
              <button type="button" disabled={Boolean(exporting)} onClick={() => void exportVariants('csv')} className="vr-btn-plain inline-flex h-7 items-center gap-1 rounded-[2px] px-2 text-[10px] text-[#b8b8b8] hover:bg-[#252526] hover:text-white disabled:opacity-50" title="Download displayed variants as CSV">
                {exporting === 'csv' ? <Loader2 size={11} className="animate-spin" /> : <Download size={11} />} CSV
              </button>
              <button type="button" disabled={Boolean(exporting)} onClick={() => void exportVariants('xlsx')} className="vr-btn-plain inline-flex h-7 items-center gap-1 rounded-[2px] px-2 text-[10px] text-[#b8b8b8] hover:bg-[#252526] hover:text-white disabled:opacity-50" title="Download displayed variants as XLSX">
                {exporting === 'xlsx' ? <Loader2 size={11} className="animate-spin" /> : <Table2 size={11} />} XLSX
              </button>
              <button type="button" disabled={Boolean(exporting)} onClick={() => void exportVariants('pdf')} className="vr-btn-plain inline-flex h-7 items-center gap-1 rounded-[2px] px-2 text-[10px] text-[#b8b8b8] hover:bg-[#252526] hover:text-white disabled:opacity-50" title="Download displayed variants as PDF">
                {exporting === 'pdf' ? <Loader2 size={11} className="animate-spin" /> : <Download size={11} />} PDF
              </button>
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
