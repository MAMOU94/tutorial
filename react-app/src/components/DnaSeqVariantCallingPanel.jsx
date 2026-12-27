import React, { useEffect, useMemo, useRef, useState } from 'react';
import { AlertCircle, Check, HelpCircle, FolderOpen, Loader2, Play, Plus, Square, Trash2, X } from 'lucide-react';

const emptySample = (index = 1) => ({ id: `sample_${index}`, read1: '', read2: '' });
const fieldInputClass = 'analysis-variable-input w-full text-xs disabled:cursor-not-allowed disabled:opacity-50';
const fieldLabelClass = 'mb-1 block text-[10px] font-semibold text-[#858585]';
const sectionHeadingClass = 'text-[10px] font-bold uppercase tracking-wider text-[#a3a3a3]';

const workflowStage = (rule, label, detail, expected = 1) => ({ rule, id: rule, label, detail, expected });

const buildWorkflowStages = ({ samples, knownSites, snpeffDatabase, downloadSnpEffDatabase, funcotatorDataSources, downloadFuncotatorDataSources }) => {
  const sampleCount = Math.max(1, samples.length);
  const stages = [
    workflowStage('stage_reference', 'Stage reference', 'Copy FASTA into run folder'),
    workflowStage('reference_indexes', 'Reference indexes', 'FASTA index, BWA index, sequence dictionary')
  ];
  if (knownSites.length > 0) {
    stages.push(
      workflowStage('stage_known_sites', 'Stage known sites', 'Copy BQSR VCF resources'),
      workflowStage('index_known_sites', 'Index known sites', 'GATK IndexFeatureFile')
    );
  }
  if (String(snpeffDatabase || '').trim() && downloadSnpEffDatabase) {
    stages.push(workflowStage('download_snpeff_database', 'Download SnpEff database', String(snpeffDatabase).trim()));
  }
  if (downloadFuncotatorDataSources) {
    stages.push(workflowStage('download_funcotator_data_sources', 'Download Funcotator sources', 'Germline bundle for selected assembly'));
  }
  stages.push(
    workflowStage('align_reads', 'Align reads', 'BWA-MEM and coordinate sort', sampleCount),
    workflowStage('mark_duplicates', 'Mark duplicates', 'GATK MarkDuplicates', sampleCount),
    workflowStage('index_marked_bam', 'Index marked BAM', 'samtools index', sampleCount)
  );
  if (knownSites.length > 0) {
    stages.push(
      workflowStage('base_recalibrator', 'BaseRecalibrator', 'GATK BQSR table', sampleCount),
      workflowStage('apply_bqsr', 'ApplyBQSR', 'Recalibrate BAM bases', sampleCount),
      workflowStage('index_recalibrated_bam', 'Index recalibrated BAM', 'samtools index', sampleCount)
    );
  }
  stages.push(
    workflowStage('call_variants', 'HaplotypeCaller', 'Raw per-sample VCF', sampleCount),
    workflowStage('select_snps', 'Select SNPs', 'Separate SNP records', sampleCount),
    workflowStage('select_indels', 'Select indels', 'Separate indel records', sampleCount),
    workflowStage('filter_snps', 'Filter SNPs', 'GATK hard-filter expressions', sampleCount),
    workflowStage('filter_indels', 'Filter indels', 'GATK hard-filter expressions', sampleCount),
    workflowStage('pass_snps', 'Keep passing SNPs', 'Exclude filtered records', sampleCount),
    workflowStage('pass_indels', 'Keep passing indels', 'Exclude filtered records', sampleCount)
  );
  if (String(snpeffDatabase || '').trim()) {
    stages.push(workflowStage('snpeff_annotation', 'SnpEff annotation', 'Annotate SNP and indel VCFs', sampleCount * 2));
  }
  if (String(funcotatorDataSources || '').trim() || downloadFuncotatorDataSources) {
    stages.push(workflowStage('funcotator_annotation', 'Funcotator annotation', 'Annotate SNP and indel VCFs', sampleCount * 2));
  }
  stages.push(workflowStage('all', 'Verify outputs', 'Snakemake final target'));
  return stages;
};

function WorkflowProgress({ stages, percent, status }) {
  const clampedPercent = Math.max(0, Math.min(100, Math.round(Number(percent) || 0)));
  const stageStates = stages.map((stage) => (
    status === 'success' || stage.done >= stage.expected
      ? 'complete'
      : stage.failed
        ? 'error'
        : stage.active > 0
          ? 'active'
          : 'pending'
  ));
  const activeStages = stages.filter((stage) => stage.active > 0);
  const headline = status === 'success'
    ? 'Variant calling complete'
    : status === 'error'
      ? 'Variant calling stopped'
      : activeStages.length > 0
        ? activeStages.map((stage) => `${stage.label} (${stage.done + stage.active}/${stage.expected})`).join(' · ')
        : 'Starting Snakemake…';
  const railWidth = `${Math.max(100, stages.length * 136)}px`;
  return (
    <div className="analysis-progress-shell w-full" role="status" aria-live="polite">
      <div className="flex items-center justify-between gap-3 text-xs">
        <span className="flex min-w-0 items-center gap-2 truncate font-semibold text-zinc-300">
          {status === 'success' ? <Check size={13} className="shrink-0 text-[#d4d4d4]" /> : status === 'error' ? <AlertCircle size={13} className="shrink-0 text-[#a3a3a3]" /> : <Loader2 size={13} className="shrink-0 animate-spin" />}
          <span className="truncate">{headline}</span>
        </span>
        <span className="shrink-0 font-mono font-bold text-zinc-400">{clampedPercent}%</span>
      </div>
      <div className="mt-2 overflow-x-auto pb-2 custom-scrollbar">
        <div className="relative h-[88px]" style={{ minWidth: railWidth }}>
          <div className="pointer-events-none absolute inset-x-1 top-1/2 -translate-y-1/2">
            <div className="analysis-progress-track h-1.5 w-full overflow-hidden rounded-full">
              <div className="analysis-progress-fill h-full rounded-full transition-[width] duration-300" style={{ width: `${clampedPercent}%` }} />
            </div>
          </div>
          <div className="relative grid h-full w-full items-center" style={{ gridTemplateColumns: `repeat(${stages.length}, minmax(0, 1fr))` }}>
            {stages.map((stage, index) => {
              const stageState = stageStates[index];
              const labelPosition = index % 2 === 0 ? 'top-0' : 'bottom-0';
              return (
                <div key={stage.id} className="relative flex h-full min-w-0 justify-center" title={`${stage.label} — ${stage.detail} (${stage.done}/${stage.expected} jobs)`}>
                  <span className={`absolute ${labelPosition} left-0 z-10 w-full px-0.5 text-center text-[9px] leading-tight ${stageState === 'pending' ? 'text-[#777777]' : 'text-[#e5e5e5]'}`}>
                    <span className="block truncate font-semibold sm:text-[10px]">{stage.label}</span>
                    <span className="mt-0.5 block truncate text-[8px] text-[#777777]">{stage.detail}</span>
                    <span className="mt-0.5 block font-mono text-[8px] text-[#858585]">{stage.done}/{stage.expected} jobs</span>
                  </span>
                  <span className={`relative z-10 inline-flex h-3.5 w-3.5 shrink-0 self-center items-center justify-center rounded-full border transition-colors ${stageState === 'complete' ? 'border-[#d4d4d4] bg-[#d4d4d4] text-[#111111]' : stageState === 'active' ? 'border-[#e5e5e5] bg-[#191919] text-[#e5e5e5]' : stageState === 'error' ? 'border-[#a3a3a3] bg-[#191919] text-[#d4d4d4]' : 'border-[#4a4a4a] bg-[#191919]'}`}>
                    {stageState === 'complete' ? <Check size={8} strokeWidth={3.5} /> : stageState === 'active' ? <span className="h-1.5 w-1.5 animate-pulse rounded-full bg-[#e5e5e5]" /> : stageState === 'error' ? <X size={8} strokeWidth={3.5} /> : null}
                  </span>
                </div>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}

function FileField({ label, value, placeholder, onBrowse, disabled = false, compact = false, hint = '' }) {
  const fileName = value ? value.split(/[\\/]/).pop() : '';
  return (
    <div className="min-w-0">
      <span className={compact ? 'mb-1 block text-[10px] font-semibold text-[#858585]' : fieldLabelClass}>{label}</span>
      <div className="flex min-w-0 items-center gap-2">
        <div
          className="analysis-variable-input min-w-0 flex-1 truncate text-xs"
          title={value || ''}
        >
          <span className={fileName ? '' : 'text-[#858585]'}>{fileName || placeholder}</span>
        </div>
        <button
          type="button"
          disabled={disabled}
          onClick={onBrowse}
          className="analysis-workflow-choice tone-cyan inline-flex min-h-10 shrink-0 items-center justify-center gap-1.5 text-[10px] font-bold disabled:cursor-not-allowed disabled:opacity-50"
        >
          <FolderOpen size={12} /> Browse
        </button>
      </div>
      {hint && !compact && <span className="mt-1 block text-[10px] text-[#777777]">{hint}</span>}
    </div>
  );
}

export default function DnaSeqVariantCallingPanel() {
  const [status, setStatus] = useState(null);
  const [samples, setSamples] = useState([emptySample()]);
  const [scanningSampleFolder, setScanningSampleFolder] = useState(false);
  const [sampleFolder, setSampleFolder] = useState('');
  const [sampleFolderNotice, setSampleFolderNotice] = useState('');
  const [reference, setReference] = useState('');
  const [targets, setTargets] = useState('');
  const [knownSites, setKnownSites] = useState([]);
  const [snpeffDatabase, setSnpeffDatabase] = useState('');
  const [downloadSnpEffDatabase, setDownloadSnpEffDatabase] = useState(false);
  const [funcotatorDataSources, setFuncotatorDataSources] = useState('');
  const [downloadFuncotatorDataSources, setDownloadFuncotatorDataSources] = useState(false);
  const [funcotatorReferenceVersion, setFuncotatorReferenceVersion] = useState('hg19');
  const [outputDirectory, setOutputDirectory] = useState('');
  const [threads, setThreads] = useState(4);
  const [running, setRunning] = useState(false);
  const [error, setError] = useState('');
  const [outputs, setOutputs] = useState([]);
  const [workflow, setWorkflow] = useState({ status: 'idle', stages: [], percent: 0, completedSteps: 0, totalSteps: 0 });
  const workflowStreamBuffersRef = useRef({ stdout: '', stderr: '' });
  const workflowStagesRef = useRef([]);
  const pendingRuleByStreamRef = useRef({ stdout: '', stderr: '' });
  const jobRulesRef = useRef(new Map());
  const activeRuleCountsRef = useRef({});
  const completedRuleCountsRef = useRef({});
  const failedRulesRef = useRef(new Set());
  const completedStepsRef = useRef(0);
  const totalStepsRef = useRef(0);

  useEffect(() => {
    let active = true;
    window.electronAPI?.getDnaSeqVariantCallingStatus?.().then((result) => {
      if (active) setStatus(result);
    }).catch((statusError) => {
      if (active) setStatus({ success: false, error: statusError?.message || 'Could not check the variant-calling tools.' });
    });
    const unsubscribe = window.electronAPI?.onDnaSeqVariantCallingOutput?.((event) => {
      if (event?.text) {
        const streamKey = event.type === 'stderr' ? 'stderr' : 'stdout';
        const bufferedText = `${workflowStreamBuffersRef.current[streamKey]}${event.text}`;
        const lines = bufferedText.split(/\r?\n/);
        workflowStreamBuffersRef.current[streamKey] = lines.pop() || '';
        for (const line of lines) {
          const ruleHeader = line.match(/^\s*(?:local)?rule\s+([A-Za-z0-9_]+):/);
          if (ruleHeader) pendingRuleByStreamRef.current[streamKey] = ruleHeader[1];

          const jobId = line.match(/\bjobid:\s*(\d+)/);
          if (jobId && pendingRuleByStreamRef.current[streamKey]) {
            const rule = pendingRuleByStreamRef.current[streamKey];
            jobRulesRef.current.set(jobId[1], rule);
            activeRuleCountsRef.current[rule] = (activeRuleCountsRef.current[rule] || 0) + 1;
            pendingRuleByStreamRef.current[streamKey] = '';
          }

          const failedRule = line.match(/Error in rule\s+([A-Za-z0-9_]+)/);
          if (failedRule) failedRulesRef.current.add(failedRule[1]);

          const finished = line.match(/Finished job\s+(\d+)\./);
          if (finished) {
            const rule = jobRulesRef.current.get(finished[1]);
            if (rule) {
              completedRuleCountsRef.current[rule] = (completedRuleCountsRef.current[rule] || 0) + 1;
              activeRuleCountsRef.current[rule] = Math.max(0, (activeRuleCountsRef.current[rule] || 1) - 1);
              jobRulesRef.current.delete(finished[1]);
            }
          }

          const stepSummary = line.match(/(\d+)\s+of\s+(\d+)\s+steps\s+\((\d+)%\)\s+done/);
          if (stepSummary) {
            completedStepsRef.current = Number(stepSummary[1]) || completedStepsRef.current;
            totalStepsRef.current = Number(stepSummary[2]) || totalStepsRef.current;
          }
        }

        const totalSteps = totalStepsRef.current || workflowStagesRef.current.reduce((total, stage) => total + stage.expected, 0);
        const stages = workflowStagesRef.current.map((stage) => ({
          ...stage,
          done: completedRuleCountsRef.current[stage.rule] || 0,
          active: activeRuleCountsRef.current[stage.rule] || 0,
          failed: failedRulesRef.current.has(stage.rule)
        }));
        const percent = totalSteps > 0 ? Math.min(99, Math.round((completedStepsRef.current / totalSteps) * 100)) : 0;
        setWorkflow((current) => current.status === 'running'
          ? { ...current, stages, percent, completedSteps: completedStepsRef.current, totalSteps }
          : current);
      }
      if (event?.type === 'exit') {
        setRunning(false);
        if (event.code === 0 && Array.isArray(event.outputs)) setOutputs(event.outputs);
        if (event.code !== 0) {
          setError(event.error || 'The variant-calling pipeline did not finish successfully.');
          setWorkflow((current) => (current.stages.length === 0 ? current : { ...current, status: 'error' }));
        } else {
          setWorkflow((current) => (current.stages.length === 0 ? current : {
            ...current,
            status: 'success',
            percent: 100,
            completedSteps: current.totalSteps || current.completedSteps,
            stages: current.stages.map((stage) => ({ ...stage, done: stage.expected, active: 0, failed: false }))
          }));
        }
      }
    });
    return () => {
      active = false;
      unsubscribe?.();
    };
  }, []);

  const toolStatus = status?.tools || {};
  const ready = Boolean(status?.snakemake && toolStatus.bwa && toolStatus.samtools && toolStatus.gatk);
  const annotationReady = !snpeffDatabase || Boolean(toolStatus.snpeff);
  const validSamples = samples.length > 0 && samples.every((sample) => /^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(sample.id) && sample.read1 && sample.read2);
  const canRun = ready && annotationReady && validSamples && reference && outputDirectory && !running && Number(threads) >= 1;
  const toolSummary = useMemo(() => {
    if (!status) return 'Checking local tools…';
    const missing = [];
    if (!status.snakemake) missing.push('Snakemake');
    if (!toolStatus.bwa) missing.push('BWA');
    if (!toolStatus.samtools) missing.push('samtools');
    if (!toolStatus.gatk) missing.push('GATK');
    if (snpeffDatabase && !toolStatus.snpeff) missing.push('SnpEff (selected for annotation)');
    return missing.length ? `Missing: ${missing.join(', ')}` : 'Ready · GATK variant workflow';
  }, [status, toolStatus, snpeffDatabase]);

  const updateSample = (index, key, value) => setSamples((current) => current.map((sample, sampleIndex) => sampleIndex === index ? { ...sample, [key]: value } : sample));
  const chooseFastq = async (index, key) => {
    const result = await window.electronAPI?.selectDnaSeqFastq?.();
    if (result?.success) {
      setSampleFolderNotice('');
      updateSample(index, key, result.path);
    } else if (!result?.canceled) setError(result?.error || 'Could not select the FASTQ file.');
  };
  const loadSamplesFromFolder = async () => {
    if (running || scanningSampleFolder) return;
    setError('');
    const selection = await window.electronAPI?.selectDnaSeqFastqFolder?.();
    if (!selection?.success) {
      if (!selection?.canceled) setError(selection?.error || 'Could not open the FASTQ folder picker.');
      return;
    }
    setScanningSampleFolder(true);
    try {
      const result = await window.electronAPI?.scanDnaSeqFastqFolder?.({ folder: selection.path });
      if (!result?.success) {
        setError(result?.error || 'Could not scan the FASTQ folder.');
        return;
      }
      const detected = Array.isArray(result.samples) ? result.samples : [];
      const unmatchedCount = Array.isArray(result.unmatched) ? result.unmatched.length : 0;
      if (!detected.length) {
        setSampleFolder(selection.path);
        setSampleFolderNotice('');
        setError(unmatchedCount > 0
          ? `No paired R1/R2 FASTQ files were found. ${unmatchedCount} unpaired FASTQ file${unmatchedCount === 1 ? ' was' : 's were'} ignored.`
          : 'No paired R1/R2 FASTQ files were found in the selected folder.');
        return;
      }
      setSamples(detected.map((sample) => ({
        id: String(sample?.id || ''),
        read1: String(sample?.read1 || ''),
        read2: String(sample?.read2 || '')
      })));
      setSampleFolder(selection.path);
      setSampleFolderNotice(`Loaded ${detected.length} paired sample${detected.length === 1 ? '' : 's'} from ${selection.path.split(/[\\/]/).pop() || selection.path}${unmatchedCount ? ` · ignored ${unmatchedCount} unpaired FASTQ file${unmatchedCount === 1 ? '' : 's'}` : ''}.`);
    } catch (scanError) {
      setError(scanError?.message || 'Could not scan the FASTQ folder.');
    } finally {
      setScanningSampleFolder(false);
    }
  };
  const chooseReference = async () => {
    const result = await window.electronAPI?.selectDnaSeqReference?.();
    if (result?.success) setReference(result.path);
    else if (!result?.canceled) setError(result?.error || 'Could not select the reference FASTA.');
  };
  const chooseTargets = async () => {
    const result = await window.electronAPI?.selectDnaSeqTargets?.();
    if (result?.success) setTargets(result.path);
    else if (!result?.canceled) setError(result?.error || 'Could not select the target BED file.');
  };
  const chooseKnownSites = async () => {
    const result = await window.electronAPI?.selectDnaSeqKnownSites?.();
    if (result?.success) setKnownSites((current) => [...new Set([...current, ...(result.paths || [result.path]).filter(Boolean)])]);
    else if (!result?.canceled) setError(result?.error || 'Could not select the known-sites VCF.');
  };
  const chooseFuncotatorDataSources = async () => {
    const result = await window.electronAPI?.selectDnaSeqFuncotatorDataSources?.();
    if (result?.success) setFuncotatorDataSources(result.path);
    else if (!result?.canceled) setError(result?.error || 'Could not select the Funcotator data-sources directory.');
  };
  const chooseOutputDirectory = async () => {
    const result = await window.electronAPI?.selectDnaSeqOutputDirectory?.();
    if (result?.success) setOutputDirectory(result.path);
    else if (!result?.canceled) setError(result?.error || 'Could not select the output folder.');
  };

  const run = async () => {
    if (!canRun) return;
    setError('');
    setOutputs([]);
    const stages = buildWorkflowStages({
      samples,
      knownSites,
      snpeffDatabase,
      downloadSnpEffDatabase,
      funcotatorDataSources,
      downloadFuncotatorDataSources
    });
    workflowStreamBuffersRef.current = { stdout: '', stderr: '' };
    workflowStagesRef.current = stages;
    pendingRuleByStreamRef.current = { stdout: '', stderr: '' };
    jobRulesRef.current = new Map();
    activeRuleCountsRef.current = {};
    completedRuleCountsRef.current = {};
    failedRulesRef.current = new Set();
    completedStepsRef.current = 0;
    totalStepsRef.current = stages.reduce((total, stage) => total + stage.expected, 0);
    setWorkflow({
      status: 'running',
      stages: stages.map((stage) => ({ ...stage, done: 0, active: 0, failed: false })),
      percent: 0,
      completedSteps: 0,
      totalSteps: totalStepsRef.current
    });
    setRunning(true);
    const result = await window.electronAPI?.runDnaSeqVariantCalling?.({
      caller: 'gatk',
      samples,
      reference,
      targets,
      knownSites,
      snpeffDatabase: snpeffDatabase.trim(),
      downloadSnpEffDatabase,
      funcotatorDataSources,
      downloadFuncotatorDataSources,
      funcotatorReferenceVersion: funcotatorReferenceVersion.trim() || 'hg19',
      outputDirectory,
      threads: Number(threads)
    });
    if (!result?.success) {
      setRunning(false);
      workflowStagesRef.current = [];
      setWorkflow({ status: 'idle', stages: [], percent: 0, completedSteps: 0, totalSteps: 0 });
      setError(result?.error || 'Could not start the variant-calling workflow.');
    }
  };

  const stop = async () => {
    await window.electronAPI?.stopDnaSeqVariantCalling?.();
  };

  return (
    <div className="grid grid-cols-1 lg:grid-cols-2 gap-3">
      <section className="lg:col-span-2 rounded-lg border border-[#292929] p-3">
        <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
          <div className={sectionHeadingClass}>Paired-end samples</div>
          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              disabled={running || scanningSampleFolder}
              onClick={() => void loadSamplesFromFolder()}
              title="Select one folder and load every R1/R2 FASTQ pair found inside"
              className="analysis-workflow-choice tone-cyan inline-flex items-center gap-1 text-[10px] font-semibold disabled:cursor-not-allowed disabled:opacity-50"
            >
              {scanningSampleFolder ? <Loader2 size={12} className="animate-spin" /> : <FolderOpen size={12} />} {scanningSampleFolder ? 'Scanning…' : 'Load folder'}
            </button>
            <button
              type="button"
              disabled={running || scanningSampleFolder}
              onClick={() => {
                setSampleFolderNotice('');
                setSamples((current) => [...current, emptySample(current.length + 1)]);
              }}
              className="analysis-workflow-choice tone-cyan inline-flex items-center gap-1 text-[10px] font-semibold disabled:cursor-not-allowed disabled:opacity-50"
            >
              <Plus size={12} /> Add sample
            </button>
          </div>
        </div>
        {sampleFolderNotice && (
          <p className="mb-3 rounded-lg border border-[#292929] bg-[#111] px-2.5 py-1.5 text-[10px] text-[#a3a3a3]" title={sampleFolder}>
            {sampleFolderNotice}
          </p>
        )}
        <div className="space-y-2">
          {samples.map((sample, index) => (
            <div key={`sample-row-${index}`} className="grid gap-2 sm:grid-cols-[minmax(100px,0.65fr)_minmax(0,1.4fr)_minmax(0,1.4fr)_auto] sm:items-end">
              <label className="min-w-0">
                <span className="mb-1 block text-[10px] font-semibold text-[#858585]">Sample ID</span>
                <input
                  value={sample.id}
                  onChange={(event) => updateSample(index, 'id', event.target.value)}
                  disabled={running}
                  className={fieldInputClass}
                />
              </label>
              <FileField label="Read 1" value={sample.read1} placeholder="FASTQ R1" onBrowse={() => void chooseFastq(index, 'read1')} disabled={running} compact />
              <FileField label="Read 2" value={sample.read2} placeholder="FASTQ R2" onBrowse={() => void chooseFastq(index, 'read2')} disabled={running} compact />
              <button
                type="button"
                aria-label={`Remove ${sample.id}`}
                disabled={running || samples.length < 2}
                onClick={() => {
                  setSampleFolderNotice('');
                  setSamples((current) => current.filter((_, sampleIndex) => sampleIndex !== index));
                }}
                className="mb-0.5 inline-flex h-10 w-10 items-center justify-center rounded-[0.625rem] bg-[#252525] text-[#858585] transition-colors hover:bg-red-500/10 hover:text-red-300 disabled:cursor-not-allowed disabled:opacity-30"
              >
                <Trash2 size={12} />
              </button>
            </div>
          ))}
        </div>
      </section>

      <section className="lg:col-span-2 rounded-lg border border-[#292929] p-3">
        <div className={`mb-3 ${sectionHeadingClass}`}>Reference, targets & output</div>
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
          <FileField
            label="Reference FASTA"
            value={reference}
            placeholder="Choose the same assembly used for your samples"
            onBrowse={chooseReference}
            disabled={running}
            hint="Uncompressed FASTA (.fa, .fasta, or .fna)."
          />
          <FileField
            label="Target intervals (optional BED)"
            value={targets}
            placeholder="Call across the whole reference"
            onBrowse={chooseTargets}
            disabled={running}
            hint="Leave empty to call across the full reference."
          />
          <FileField
            label="Output folder"
            value={outputDirectory}
            placeholder="Choose where this run will be saved"
            onBrowse={chooseOutputDirectory}
            disabled={running}
            hint="Each run creates a timestamped folder inside."
          />
        </div>
      </section>

      <section className="lg:col-span-2 rounded-lg border border-[#292929] p-3">
        <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
          <div className={sectionHeadingClass}>Run parameters</div>
          <span className="inline-flex items-center gap-1.5 text-[10px] font-semibold text-[#858585]">
            <span className={`h-1.5 w-1.5 rounded-full ${ready ? 'bg-emerald-400' : 'bg-red-400'}`} />
            {toolSummary}
          </span>
        </div>
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <label className="block min-w-0 space-y-1">
            <span className={fieldLabelClass}>Variant caller</span>
            <div className="analysis-variable-input text-xs">
              <span>GATK HaplotypeCaller</span>
            </div>
          </label>
          <label className="block min-w-0 space-y-1">
            <span className={fieldLabelClass}>Threads</span>
            <input
              type="number"
              min="1"
              max="128"
              value={threads}
              onChange={(event) => setThreads(Math.max(1, Math.min(128, Number(event.target.value) || 1)))}
              className={fieldInputClass}
              aria-label="Threads"
            />
          </label>
        </div>
      </section>

      <section className="lg:col-span-2 rounded-lg border border-[#292929] p-3">
        <div className={`mb-3 ${sectionHeadingClass}`}>Optional resources & annotation</div>
        <div className="grid grid-cols-1 lg:grid-cols-3 gap-3">
          <div className="min-w-0">
            <span className={fieldLabelClass}>Known-sites VCFs (BQSR, optional)</span>
            <div className="flex min-w-0 items-center gap-2">
              <div className="analysis-variable-input min-w-0 flex-1 truncate text-xs" title={knownSites.join('\n')}>
                <span className={knownSites.length > 0 ? '' : 'text-[#858585]'}>
                  {knownSites.length > 0 ? `${knownSites.length} VCF${knownSites.length === 1 ? '' : 's'} selected` : 'No VCFs selected'}
                </span>
              </div>
              <button
                type="button"
                disabled={running}
                onClick={() => void chooseKnownSites()}
                className="analysis-workflow-choice tone-cyan inline-flex min-h-10 shrink-0 items-center justify-center gap-1.5 text-[10px] font-bold disabled:cursor-not-allowed disabled:opacity-50"
              >
                <FolderOpen size={12} /> Add VCFs
              </button>
            </div>
            <span className="mt-1 block text-[10px] text-[#777777]">Reference resources for recalibration; leave empty to skip BQSR.</span>
            {knownSites.length > 0 && (
              <div className="mt-2 max-h-28 space-y-1 overflow-y-auto pr-1 custom-scrollbar">
                {knownSites.map((filePath) => (
                  <div key={filePath} className="flex min-w-0 items-center gap-2 rounded-[0.625rem] bg-[#191919] px-2.5 py-2 text-[10px] text-[#bdbdbd]">
                    <span className="min-w-0 flex-1 truncate" title={filePath}>{filePath.split(/[\\/]/).pop()}</span>
                    <button
                      type="button"
                      disabled={running}
                      aria-label={`Remove ${filePath}`}
                      onClick={() => setKnownSites((current) => current.filter((entry) => entry !== filePath))}
                      className="shrink-0 text-[#858585] hover:text-white disabled:opacity-50"
                    >
                      <X size={12} />
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>

          <div className="min-w-0">
            <label className="block min-w-0">
              <span className={fieldLabelClass}>SnpEff database (optional)</span>
              <input
                value={snpeffDatabase}
                onChange={(event) => setSnpeffDatabase(event.target.value)}
                disabled={running}
                placeholder="e.g. hg19"
                className={fieldInputClass}
              />
            </label>
            <span className="mt-1 block text-[10px] text-[#777777]">Leave empty to skip SnpEff annotation.</span>
            {snpeffDatabase && (
              <label className="mt-2 flex items-start gap-2 text-[10px] leading-relaxed text-[#a3a3a3]">
                <input
                  type="checkbox"
                  checked={downloadSnpEffDatabase}
                  onChange={(event) => setDownloadSnpEffDatabase(event.target.checked)}
                  disabled={running}
                  className="mt-0.5 h-3.5 w-3.5 shrink-0 accent-cyan-500"
                />
                <span>Download this database into the run folder before annotation (requires internet)</span>
              </label>
            )}
          </div>

          <div className="min-w-0">
            <FileField
              label="Funcotator data sources (optional)"
              value={funcotatorDataSources}
              placeholder={downloadFuncotatorDataSources ? 'Download germline sources into run folder' : 'Choose data sources directory'}
              onBrowse={chooseFuncotatorDataSources}
              disabled={running || downloadFuncotatorDataSources}
              hint="Leave empty to skip Funcotator annotation."
            />
            <label className="mt-2 flex items-start gap-2 text-[10px] leading-relaxed text-[#a3a3a3]">
              <input
                type="checkbox"
                checked={downloadFuncotatorDataSources}
                onChange={(event) => setDownloadFuncotatorDataSources(event.target.checked)}
                disabled={running}
                className="mt-0.5 h-3.5 w-3.5 shrink-0 accent-cyan-500"
              />
              <span>Download and validate GATK germline data sources before annotation (requires internet)</span>
            </label>
            {(funcotatorDataSources || downloadFuncotatorDataSources) && (
              <label className="mt-2 block min-w-0">
                <span className={fieldLabelClass}>Funcotator reference version</span>
                <input
                  value={funcotatorReferenceVersion}
                  onChange={(event) => setFuncotatorReferenceVersion(event.target.value)}
                  disabled={running}
                  placeholder="hg19 or hg38"
                  className={fieldInputClass}
                />
              </label>
            )}
          </div>
        </div>
      </section>
      {status && !ready && (
        <div className="lg:col-span-2 flex items-start gap-2 rounded-lg border border-amber-500/25 bg-amber-500/5 px-3 py-2 text-[11px] text-amber-700 dark:text-amber-300">
          <HelpCircle size={13} className="mt-0.5 shrink-0" />
          <span>{toolSummary}. Variant calling stays disabled until the required local tools are available.</span>
        </div>
      )}

      {error && (
        <div role="alert" className="lg:col-span-2 flex items-start gap-2 rounded-lg border border-red-500/25 bg-red-500/5 px-3 py-2 text-[11px] text-red-700 dark:text-red-300">
          <AlertCircle size={13} className="mt-0.5 shrink-0" />
          {error}
        </div>
      )}

      {!validSamples && (
        <p className="lg:col-span-2 rounded-lg border border-[#292929] bg-[#111] px-3 py-2 text-[11px] text-[#858585]">
          Give each sample a simple ID and select both paired FASTQ files.
        </p>
      )}

      <div className="lg:col-span-2 flex flex-wrap items-center justify-center gap-3 border-t border-[#292929] pt-4">
        {!running ? (
          <button
            type="button"
            disabled={!canRun}
            onClick={() => void run()}
            className="analysis-generate-button inline-flex items-center justify-center gap-2 rounded-[2px] px-6 py-2 text-xs font-semibold transition-colors cursor-pointer w-full sm:w-auto disabled:cursor-not-allowed disabled:opacity-50"
          >
            <Play size={12} /> Run variant calling
          </button>
        ) : (
          <button
            type="button"
            onClick={() => void stop()}
            className="inline-flex items-center justify-center gap-2 rounded-[2px] border border-red-500/40 bg-red-500/10 px-5 py-2 text-xs font-semibold text-red-700 transition-colors hover:bg-red-500/20 dark:text-red-300"
          >
            <Square size={11} /> Stop run
          </button>
        )}
        {outputs.length > 0 && <span className="inline-flex items-center gap-1 text-[11px] text-emerald-600 dark:text-emerald-400"><Check size={12} /> {outputs.length} VCF file{outputs.length === 1 ? '' : 's'} created</span>}
      </div>

      {workflow.status !== 'idle' && workflow.stages.length > 0 && (
        <section className="lg:col-span-2 rounded-lg border border-[#292929] p-3">
          <div className={`mb-3 ${sectionHeadingClass}`}>Workflow progress</div>
          <WorkflowProgress
            stages={workflow.stages}
            percent={workflow.percent}
            status={workflow.status}
          />
        </section>
      )}

      {outputs.length > 0 && (
        <div className="lg:col-span-2 space-y-1">
          {outputs.map((filePath) => (
            <div key={filePath} className="truncate font-mono text-[10px] text-[#777777]" title={filePath}>{filePath}</div>
          ))}
        </div>
      )}
    </div>
  );
}
