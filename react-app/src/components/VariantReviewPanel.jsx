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
  const [appResultsOpen, setAppResultsOpen] = useState(false);
  const [appResultsLoading, setAppResultsLoading] = useState(false);
  const [appResults, setAppResults] = useState([]);
  const [appResultsRoot, setAppResultsRoot] = useState('Workspace');
  const [organizedResult, setOrganizedResult] = useState(null);
  const [filteredResult, setFilteredResult] = useState(null);
  const [isHeaderExpanded, setIsHeaderExpanded] = useState(true);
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

  const rows = useMemo(() => filteredResult?.preview || organizedResult?.preview || [], [filteredResult, organizedResult]);
  const previewCount = filteredResult?.variantCount ?? organizedResult?.variantCount;
  const outputResult = filteredResult || organizedResult;
  const hasActiveFilters = Object.entries(filters).some(([field, value]) => field === 'type' ? Boolean(value) : Boolean(String(value || '').trim()));

  const chooseFile = async () => {
    setError('');
    const result = await window.electronAPI?.selectVariantVcf?.();
    if (result?.success) {
      setSelectedFile({ path: result.path, name: result.name });
      setOrganizedResult(null);
      setFilteredResult(null);
      setFilters((current) => current.chromosome ? { ...current, chromosome: '' } : current);
      setIsHeaderExpanded(true);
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
    setSelectedFile({ path: result.path, name: result.name });
    setOrganizedResult(null);
    setFilteredResult(null);
    setFilters((current) => current.chromosome ? { ...current, chromosome: '' } : current);
    setFilteredResult(null);
    setIsHeaderExpanded(true);
    setAppResultsOpen(false);
    setError('');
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
    const inputPath = operation === 'filter' ? organizedResult?.outputPath : selectedFile?.path;
    if (!inputPath) return;
    setRunning(operation);
    setError('');
    try {
      const result = await window.electronAPI?.runVariantReview?.({
        operation,
        inputPath,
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
      } else {
        setFilteredResult(result);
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

  const exportColumns = [
    ['Chromosome', (row) => row.chrom], ['Locus', (row) => row.pos], ['REF → ALT', (row) => `${row.ref} → ${row.alt}`], ['Type', (row) => row.type],
    ['Gene', (row) => row.gene], ['Consequence', (row) => row.consequence], ['GT', (row) => row.genotype], ['QUAL', (row) => row.qual],
    ['FILTER', (row) => row.filter], ['INFO/DP', (row) => row.depth], ['INFO/AF', (row) => row.alleleFrequency],
  ];
  const exportRows = rows.map((row) => Object.fromEntries(exportColumns.map(([label, getValue]) => [label, getValue(row) ?? ''])));
  const exportBaseName = `${(selectedFile?.name || 'variants').replace(/\.vcf(?:\.gz)?$/i, '').replace(/[^a-z0-9._-]+/gi, '_')}_variants`;
  const tableHeaders = exportColumns.map(([label]) => label);
  const tableCells = exportRows.map((row) => tableHeaders.map((label) => String(row[label] ?? '').replace(/[\t\r\n]+/g, ' ')));
  const textWidths = tableHeaders.map((label, index) => Math.max(label.length, ...tableCells.map((cells) => cells[index].length)));
  const formatTextRow = (cells) => cells.map((cell, index) => cell.padEnd(textWidths[index])).join('  |  ');
  const variantsText = [
    `Variant preview from ${selectedFile?.name || 'VCF'}`,
    `${rows.length} displayed of ${formatNumber(previewCount)} variants`,
    formatTextRow(tableHeaders),
    textWidths.map((width) => '-'.repeat(width)).join('--+--'),
    ...tableCells.map(formatTextRow),
  ].join('\n');

  const exportVariants = async (format) => {
    if (!exportRows.length) return;
    setExporting(format);
    setError('');
    try {
      if (format === 'csv' || format === 'xlsx') {
        const api = format === 'csv' ? window.electronAPI?.saveDatasetCsv : window.electronAPI?.saveDatasetXlsx;
        if (!api) throw new Error(`${format.toUpperCase()} export is unavailable in this build.`);
        const result = await api({ rows: exportRows, columns: exportColumns.map(([label]) => label), suggestedName: exportBaseName });
        if (result?.canceled) return;
        if (!result?.success) throw new Error(result?.error || `Could not save ${format.toUpperCase()}.`);
      } else {
        const { jsPDF } = await import('jspdf');
        const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4', compress: true });
        const pageWidth = doc.internal.pageSize.getWidth();
        const pageHeight = doc.internal.pageSize.getHeight();
        const marginX = 8;
        const colWidths = [19, 22, 24, 17, 24, 58, 14, 18, 19, 21, 21];
        const lineHeight = 2.6;
        doc.setFont('helvetica', 'bold');
        doc.setFontSize(13);
        doc.text('Variant preview', marginX, 10);
        doc.setFont('helvetica', 'normal');
        doc.setFontSize(7);
        doc.text(`${selectedFile?.name || 'VCF'} · ${rows.length} shown of ${formatNumber(previewCount)} variants`, marginX, 15);
        const drawTableHeader = (top) => {
          let x = marginX;
          doc.setFont('helvetica', 'bold');
          doc.setFontSize(5.8);
          tableHeaders.forEach((label, index) => {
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
        tableCells.forEach((cells) => {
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
      <div className="flex h-[38px] shrink-0 items-center justify-between border-b border-[#242424] bg-[#141414] px-4">
        <div className="flex items-center gap-2">
          <Dna size={15} className="shrink-0 text-[#a0a0a0]" />
          <span className="text-[12px] font-medium tracking-wide text-[#e2e2e2]">Variant Review</span>
        </div>
        <span className="inline-flex items-center gap-2 rounded-[2px] bg-[#1e1e1e] px-2.5 py-1 text-[11px] text-[#b0b0b0]">
          <span className={`h-2 w-2 rounded-full ${toolStatus.loading || installing ? 'animate-pulse bg-[#3794ff]' : toolStatus.ready ? 'bg-[#4ec9b0]' : 'bg-[#f14c4c]'}`} />
          {toolStatus.loading ? 'Checking tools…' : installing ? 'Preparing tools…' : toolStatus.ready ? 'Tools ready' : 'Tools needed'}
        </span>
      </div>

      {/* File Selection Bar */}
      <div className="flex shrink-0 flex-wrap items-center gap-2.5 border-b border-[#242424] bg-[#181818] px-4 py-2.5">
        <button
          type="button"
          onClick={() => void chooseFile()}
          className="inline-flex h-8 items-center gap-2 rounded-[2px] bg-[#222222] px-3 text-[11.5px] font-medium text-[#e2e2e2] transition-colors hover:bg-[#2c2c2c] hover:text-white"
        >
          <FilePlus2 size={14} className="text-[#a0a0a0]" /> Select VCF
        </button>
        <div className="relative">
          <button
            type="button"
            onClick={() => void openAppResults()}
            className="inline-flex h-8 items-center gap-2 rounded-[2px] bg-[#222222] px-3 text-[11.5px] font-medium text-[#d4d4d4] transition-colors hover:bg-[#2c2c2c] hover:text-white"
          >
            <FolderOpen size={14} className="text-[#9e9e9e]" /> App Results
          </button>
          {appResultsOpen && (
            <div className="absolute left-0 top-[calc(100%+6px)] z-[760] w-[min(420px,calc(100vw-32px))] overflow-hidden rounded-[2px] bg-[#141414] shadow-[0_12px_28px_rgba(0,0,0,0.65)]">
              <div className="flex items-center justify-between bg-[#111111] px-3.5 py-2">
                <div className="min-w-0">
                  <div className="text-[11.5px] font-medium text-[#e0e0e0]">VCF App Results</div>
                  <div className="truncate text-[10px] text-[#7e7e7e]">{appResultsRoot}</div>
                </div>
                <button
                  type="button"
                  aria-label="Close VCF results"
                  onClick={() => setAppResultsOpen(false)}
                  className="rounded-[2px] p-1 text-[#858585] hover:bg-[#222222] hover:text-[#f0f0f0]"
                >
                  <X size={13} />
                </button>
              </div>
              <div className="max-h-[min(55vh,420px)] overflow-y-auto p-1">
                {appResultsLoading ? (
                  <div className="flex items-center gap-2 px-3 py-4 text-[11.5px] text-[#9e9e9e]">
                    <Loader2 size={13} className="animate-spin text-[#a0a0a0]" /> Scanning workspace…
                  </div>
                ) : appResults.length === 0 ? (
                  <div className="px-3 py-4 text-[11.5px] text-[#8f8f8f]">No VCF files found in the app workspace.</div>
                ) : Object.entries(appResults.reduce((groups, result) => {
                  (groups[result.group] ||= []).push(result);
                  return groups;
                }, {})).map(([group, results]) => (
                  <div key={group} className="mb-1 last:mb-0">
                    <div className="truncate px-2.5 pb-1 pt-1.5 text-[10px] font-medium uppercase tracking-[0.08em] text-[#737373]" title={group}>{group}</div>
                    {results.map((result) => (
                      <button
                        key={result.relativePath}
                        type="button"
                        onClick={() => selectAppResult(result)}
                        className="flex w-full items-center gap-2 rounded-[2px] bg-transparent px-2.5 py-1.5 text-left text-[#d4d4d4] transition-colors hover:bg-[#1f1f1f] hover:text-[#f0f0f0]"
                      >
                        <span className="shrink-0 rounded-[2px] bg-[#222222] px-1.5 py-0.5 text-[9.5px] font-medium text-[#b8b8b8]">VCF</span>
                        <span className="min-w-0 flex-1 truncate text-[12px]" title={result.relativePath}>{result.name}</span>
                        {result.indexName && <span className="shrink-0 text-[10px] text-[#4ec9b0]">indexed</span>}
                      </button>
                    ))}
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
        {selectedFile ? (
          <div className="flex min-w-0 flex-1 items-center gap-2 rounded-[2px] bg-[#141414] px-2.5 py-1.5" title={selectedFile.path}>
            <span className="shrink-0 text-[10px] font-semibold uppercase tracking-wider text-[#7e7e7e]">File</span>
            <span className="min-w-0 truncate font-mono text-[11.5px] text-[#e2e2e2]">{selectedFile.name}</span>
          </div>
        ) : (
          <span className="text-[11px] text-[#808080]">No VCF file selected</span>
        )}
      </div>

      {/* Tool setup warning */}
      {!toolStatus.ready && !toolStatus.loading && (
        <div className="mx-4 mt-3 flex flex-wrap items-center gap-3 rounded-[2px] bg-[#221919] px-3.5 py-3">
          <div className="min-w-0 flex-1">
            <div className="text-[12px] font-medium text-[#f0d6d6]">Local VCF tools are needed</div>
            <div className="mt-0.5 text-[11px] text-[#b09a9a]">Set up the processing tools once to enable header checks and filtering.</div>
            {toolStatus.error && <div className="mt-1 text-[11px] text-[#e09c9c]">{toolStatus.error}</div>}
          </div>
          <button
            type="button"
            disabled={installing}
            onClick={() => void installTools()}
            className="inline-flex h-8 shrink-0 items-center gap-1.5 rounded-[2px] bg-[#242424] px-3 text-[11.5px] font-medium text-[#d0d0d0] transition-colors hover:bg-[#303030] hover:text-white disabled:opacity-50"
          >
            {installing ? <Loader2 size={13} className="animate-spin" /> : <Wrench size={13} />}
            {installing ? 'Setting up…' : 'Set up tools'}
          </button>
        </div>
      )}

      {/* Single-row Workflow Bar: Organize + Validate & Organize | Filter + Options + Apply Filter */}
      <div className="shrink-0 border-b border-[#242424] bg-[#161616] px-4 py-2.5">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
          {/* Step 1: Organize & Validate directly after */}
          <div className="flex shrink-0 items-center gap-2">
            <span className="inline-flex h-5 w-5 items-center justify-center rounded-[2px] bg-[#222222] text-[10.5px] font-semibold text-[#c8c8c8]">1</span>
            <span className="text-[12px] font-medium text-[#e0e0e0]">Organize</span>
            <button
              type="button"
              disabled={!selectedFile || !toolStatus.ready || Boolean(running) || installing}
              onClick={() => void runOperation('organize')}
              className="inline-flex h-7 items-center gap-1.5 rounded-[2px] bg-[#242424] px-2.5 text-[11.5px] font-medium text-[#e2e2e2] transition-colors hover:bg-[#303030] hover:text-white disabled:cursor-not-allowed disabled:bg-[#1c1c1c] disabled:text-[#666666]"
            >
              {running === 'organize' ? <Loader2 size={12} className="animate-spin text-[#a0a0a0]" /> : <RefreshCw size={12} />}
              {running === 'organize' ? 'Organizing…' : 'Validate & Organize'}
            </button>
            {organizedResult && <Check size={13} className="text-[#4ec9b0]" title="Header organized" />}
          </div>

          <span className="hidden h-5 w-px bg-[#2c2c2c] sm:inline-block" />

          {/* Step 2: Filter + active options + Apply Filter in same row */}
          <div className="flex min-w-0 flex-1 flex-wrap items-center gap-2">
            <span className="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-[2px] bg-[#222222] text-[10.5px] font-semibold text-[#c8c8c8]">2</span>
            <span className="shrink-0 text-[12px] font-medium text-[#e0e0e0]">Filter</span>

            {Object.entries(filters).map(([field, value]) => (
              <label
                key={field}
                className="flex items-center gap-1.5 rounded-[2px] bg-[#1e1e1e] py-0.5 pl-2 pr-1 text-[11px] text-[#b0b0b0]"
              >
                <span className="font-medium text-[#c8c8c8]">{FILTER_OPTIONS.find(([key]) => key === field)?.[1]}</span>
                {field === 'type' ? (
                  <CursorDropdown
                    value={value}
                    ariaLabel="Mutation type"
                    placeholder="Any"
                    className="h-6 min-w-[116px] px-2 text-[11px]"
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
                    className="h-6 min-w-[126px] px-2 text-[11px]"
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
                    placeholder={field === 'locus' ? 'chr:start-end' : field === 'chromosome' ? 'chr22, X…' : field === 'gene' ? 'Gene name' : '0'}
                    onChange={(event) => setFilters((current) => ({ ...current, [field]: event.target.value }))}
                    className="h-6 w-[118px] px-1.5 text-[11px] font-mono"
                  />
                )}
                <button
                  type="button"
                  aria-label={`Remove ${field} filter`}
                  onClick={() => setFilters((current) => Object.fromEntries(Object.entries(current).filter(([key]) => key !== field)))}
                  className="rounded-[2px] p-0.5 text-[#858585] hover:bg-[#2a2a2a] hover:text-white"
                >
                  <X size={11} />
                </button>
              </label>
            ))}

            <CursorDropdown
              value=""
              resetOnSelect
              ariaLabel="Add filter"
              placeholder="+ Add filter"
              className="h-7 min-w-[118px] px-2.5 text-[11.5px] font-medium"
              menuClassName="min-w-[180px]"
              options={FILTER_OPTIONS.filter(([field]) => !(field in filters)).map(([field, label]) => ({ value: field, label }))}
              onChange={(field) => { if (field) setFilters((current) => ({ ...current, [field]: '' })); }}
            />

            {Object.keys(filters).length > 0 && (
              <button
                type="button"
                onClick={() => setFilters({})}
                className="h-7 rounded-[2px] px-2 text-[11px] text-[#9a9a9a] hover:bg-[#242424] hover:text-white"
              >
                Clear
              </button>
            )}

            <button
              type="button"
              disabled={!organizedResult || !hasActiveFilters || !toolStatus.ready || Boolean(running) || installing}
              onClick={() => void runOperation('filter')}
              className="inline-flex h-7 shrink-0 items-center gap-1.5 rounded-[2px] bg-[#242424] px-3 text-[11.5px] font-medium text-[#d0d0d0] transition-colors hover:bg-[#303030] hover:text-white disabled:cursor-not-allowed disabled:bg-[#1c1c1c] disabled:text-[#666666]"
            >
              {running === 'filter' ? <Loader2 size={12} className="animate-spin" /> : <Filter size={12} />}
              {running === 'filter' ? 'Applying…' : 'Apply Filter'}
              {filteredResult && <Check size={12} className="text-[#4ec9b0]" />}
            </button>
          </div>
        </div>
      </div>

      {/* Error banner */}
      {error && (
        <div className="mx-4 mt-3 shrink-0 rounded-[2px] bg-[#241919] px-3.5 py-2.5">
          <div className="flex items-start gap-2 text-[11.5px] leading-relaxed text-[#e6a6a6]">
            <AlertCircle size={14} className="mt-0.5 shrink-0 text-[#f14c4c]" />
            <span>{error}</span>
          </div>
        </div>
      )}

      {/* Organized VCF Header accordion */}
      {outputResult?.headerText && (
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

      {/* Variant Preview Table */}
      <div className="mt-3 flex min-h-0 flex-1 flex-col overflow-hidden border-t border-[#242424] bg-[#181818]">
        <div className="flex shrink-0 flex-wrap items-center gap-x-3 gap-y-1 border-b border-[#242424] bg-[#151515] px-4 py-2.5">
          <div className="flex items-center gap-2">
            <span className="text-[11px] font-medium text-[#b8b8b8]">Variants</span>
          </div>
          {previewCount !== undefined && (
            <span className="rounded-[2px] bg-[#202020] px-2 py-0.5 text-[10.5px] font-medium text-[#c4c4c4]">
              {formatNumber(previewCount)} variants · showing {rows.length}
            </span>
          )}
          {outputResult?.sampleName && (
            <span className="hidden text-[10.5px] text-[#999999] lg:inline">
              Sample: <span className="font-mono text-[#d0d0d0]">{outputResult.sampleName}</span>
            </span>
          )}
          <span className="hidden text-[10.5px] text-[#7a7a7a] xl:inline">ANN/CSQ annotations</span>
          {rows.length > 0 && (
            <div className="ml-auto flex shrink-0 items-center gap-1">
              <button
                type="button"
                onClick={() => onOpenTextInFileReader?.(`${exportBaseName}.txt`, variantsText)}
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
          {rows.length ? (
            <table className="w-full min-w-[1080px] border-collapse text-left text-[11.5px]">
              <thead className="sticky top-0 z-10 bg-[#181818] text-[#9e9e9e]">
                <tr>
                  {['Chromosome', 'Locus', 'REF → ALT', 'Type', 'Gene', 'Consequence', 'GT', 'QUAL', 'FILTER', 'INFO/DP', 'INFO/AF'].map((heading) => (
                    <th key={heading} className="border-b border-[#2a2a2a] px-3 py-2.5 text-[10.5px] font-semibold uppercase tracking-wider">{heading}</th>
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
                    className="cursor-pointer border-b border-[#222222] transition-colors even:bg-[#171717] hover:bg-[#232325]"
                  >
                    <td className="px-3 py-2 font-mono text-[#e0e0e0]">{row.chrom}</td>
                    <td className="px-3 py-2 font-mono tabular-nums text-[#d4d4d4]">{row.pos}</td>
                    <td className="px-3 py-2 font-mono text-[#d4d4d4]">{row.ref} <span className="text-[#777777]">→</span> {row.alt}</td>
                    <td className="px-3 py-2">
                      <span className="inline-block rounded-[2px] bg-[#242424] px-1.5 py-0.5 text-[10.5px] text-[#d4d4d4]">
                        {row.type}
                      </span>
                    </td>
                    <td className="px-3 py-2 font-medium text-[#e0e0e0]">{row.gene || '—'}</td>
                    <td className="max-w-[260px] truncate px-3 py-2 text-[#b8b8b8]" title={row.consequence}>{row.consequence || '—'}</td>
                    <td className="px-3 py-2 font-mono text-[#c8c8c8]">{row.genotype || '—'}</td>
                    <td className="px-3 py-2 tabular-nums text-[#d4d4d4]">{row.qual}</td>
                    <td className="px-3 py-2">
                      <span className={String(row.filter || '').toUpperCase() === 'PASS' ? 'font-medium text-[#4ec9b0]' : 'text-[#c8c8c8]'}>
                        {row.filter}
                      </span>
                    </td>
                    <td className="px-3 py-2 tabular-nums text-[#d4d4d4]">{row.depth || '—'}</td>
                    <td className="px-3 py-2 tabular-nums text-[#d4d4d4]">{row.alleleFrequency || '—'}</td>
                  </tr>
                ))}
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
    </section>
  );
}
