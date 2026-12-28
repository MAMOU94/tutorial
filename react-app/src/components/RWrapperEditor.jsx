import React, { useEffect, useRef, useState } from 'react';
import {
  Activity, AlertCircle, Check, RefreshCw, ShieldCheck, Sparkles, X, Zap
} from 'lucide-react';
import CodeMirror from '@uiw/react-codemirror';
import { r } from 'codemirror-lang-r';
import { vscodeDark } from '@uiw/codemirror-theme-vscode';
import { autocompletion } from '@codemirror/autocomplete';

const RWrapperEditor = ({
  wrapperType = 'biostat',
  wrapperLabel,
  onDirtyChange,
  aiModel,
  aiModelsError,
  lastError,
  editorRef,
  editorTheme = vscodeDark,
}) => {
  const [code, setCode] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [isFixing, setIsFixing] = useState(false);
  const [status, setStatus] = useState('');
  const [fileError, setFileError] = useState('');
  const [dirty, setDirty] = useState(false);
  const [pendingFix, setPendingFix] = useState(null);
  const [pendingOriginal, setPendingOriginal] = useState('');
  const [isScanning, setIsScanning] = useState(false);
  const [scanProgress, setScanProgress] = useState({ current: 0, total: 0 });
  const [scanningRange, setScanningRange] = useState(null);
  const [editorScrollTop, setEditorScrollTop] = useState(0);
  const [measuredLineHeight, setMeasuredLineHeight] = useState(22.4);
  const [scanBreaches, setScanBreaches] = useState([]);
  const [currentBreachIndex, setCurrentBreachIndex] = useState(0);
  const internalEditorRef = useRef(null);
  const aiCompletionIndexRef = useRef(1);
  const localEditorRef = editorRef || internalEditorRef;

  const loadWrapper = async (targetType = wrapperType) => {
    if (!window.electronAPI?.readRWrapper) return;
    setIsLoading(true);
    setFileError('');
    try {
      const res = await window.electronAPI.readRWrapper(targetType);
      if (!res.success) {
        setFileError(res.error || 'Failed to load R wrapper');
        return;
      }
      setCode(res.content || '');
      setDirty(false);
      setStatus('Loaded');
    } catch (err) {
      setFileError(err.message || 'Failed to load R wrapper');
    } finally {
      setIsLoading(false);
    }
  };

  useEffect(() => {
    loadWrapper();
  }, [wrapperType]);

  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);

  // Listen for agent fix results
  useEffect(() => {
    if (!window.electronAPI?.onDocAgentFixResult) return;
    const unsubscribe = window.electronAPI.onDocAgentFixResult((data) => {
      setIsFixing(false);
      if (data.error) {
        setFileError(data.error);
        return;
      }

      const result = data.result; // { diagnosis, fix, explanation }
      if (!result || !result.fix) {
        setFileError('Agent could not generate a code fix.');
        return;
      }

      // Clean up code block markers if present
      let cleanCode = result.fix;
      if (cleanCode.includes('```')) {
        cleanCode = cleanCode.replace(/```[a-zA-Z]*\n/g, '').replace(/```/g, '');
      }
      cleanCode = cleanCode.trim();

      setPendingOriginal(code); // Is usually full code context
      setPendingFix({ text: cleanCode, diagnosis: result.diagnosis, explanation: result.explanation });
      setStatus('Fix ready for review');
    });
    return unsubscribe;
  }, [code]);

  const handleFix = async () => {
    if (pendingFix) return;
    setIsFixing(true);
    setFileError('');
    setPendingFix(null);
    setPendingOriginal('');
    setScanBreaches([]);
    setCurrentBreachIndex(0);

    const editorView = localEditorRef.current?.view;
    const fullText = editorView ? editorView.state.doc.toString() : code;

    // ── NOTE: The parity scan ALWAYS runs first (unconditionally). ────────────
    // The Doc Agent is only used AFTER a clean parity scan if there's a live
    // R runtime error that needs explaining — not as a scan bypass.

    if (!window.electronAPI?.compareRWrapper) {
      setFileError('compare-r-wrapper bridge not available. Please restart the app.');
      setIsFixing(false);
      return;
    }


    try {
      const lines = fullText.split('\n');
      const totalLines = lines.length;
      const CHUNK = 25;

      setStatus('⚡ Neural Parity Scan initializing...');
      setScanningRange(null);

      // ── Phase 1: Full deterministic diff (instant) ────────────────────────
      const diffResult = await window.electronAPI.compareRWrapper(fullText, wrapperType);

      if (!diffResult?.success) {
        setFileError(diffResult?.error || 'Parity check failed');
        setScanningRange(null);
        setIsFixing(false);
        return;
      }

      // Store all breaches for stepping through with "Continue"
      const allBreaches = diffResult.allBreaches || (diffResult.firstBreach ? [diffResult.firstBreach] : []);
      setScanBreaches(allBreaches);

      // ── Phase 2: Visual sweep to first breach (or full sweep if clean) ─────
      const targetLine = diffResult.match ? totalLines : (diffResult.firstBreach?.line ?? totalLines);

      for (let i = 0; i < totalLines; i += CHUNK) {
        const startLine = i + 1;
        const endLine = Math.min(i + CHUNK, totalLines);

        const view = localEditorRef.current?.view;
        if (view) {
          const domLine = view.dom.querySelector('.cm-line');
          if (domLine) {
            const h = domLine.getBoundingClientRect().height;
            if (h > 5 && Math.abs(h - measuredLineHeight) > 0.1) setMeasuredLineHeight(h);
          }
          setEditorScrollTop(view.scrollDOM.scrollTop);
        }

        const percent = Math.floor((endLine / totalLines) * 100);
        setScanningRange({ start: startLine, end: endLine });
        setStatus(`⚡ Neural Scanning... ${percent}% [Lines ${startLine}–${endLine} / ${totalLines}]`);

        if (endLine >= targetLine) break; // stop sweep at the first breach
        await new Promise(r => setTimeout(r, 60));
      }

      // ── Phase 3: Handle result ─────────────────────────────────────────────
      if (diffResult.match) {
        setScanningRange(null);
        setStatus('✅ Perfect parity — code matches the original 100%.');
        setIsFixing(false);
        return;
      }

      // Show the first breach
      await showBreach(allBreaches[0], 0, allBreaches.length, lines);
      setIsFixing(false);

    } catch (err) {
      setScanningRange(null);
      setFileError(err.message || 'Neural Scan failed');
      setIsFixing(false);
    }
  };

  // ── Helper: display a specific breach in the pending fix panel ─────────────
  const showBreach = async (breach, index, total, lines) => {
    if (!breach) return;

    setScanningRange({ start: breach.line, end: breach.line });
    setStatus(`🚨 Breach ${index + 1} of ${total} — line ${breach.line}. Fix or tap Continue →`);

    // Compute char offsets for targeted replacement
    let lineStart = 0;
    for (let l = 0; l < breach.line - 1; l++) lineStart += lines[l].length + 1;
    const lineEnd = lineStart + (lines[breach.line - 1] || '').length;

    // Phase 3: Ask trained AI; keep separate from master reference
    const masterCode = breach.ref;
    let aiSuggestion = null;

    if (window.electronAPI?.lintRCode) {
      try {
        const ctx = lines.slice(Math.max(0, breach.line - 6), breach.line + 5).join('\n');
        const aiRes = await window.electronAPI.lintRCode(ctx, breach.line, aiModel, wrapperType);

        if (aiRes?.success && aiRes.text && !/^OK$/i.test(aiRes.text)) {
          // Attempt to parse AI JSON if it's there
          const jsonMatch = aiRes.text.match(/\{[\s\S]*\}/);
          if (jsonMatch) {
            try {
              const parsed = JSON.parse(jsonMatch[0]);
              if (parsed.fixedCode) aiSuggestion = parsed.fixedCode;
            } catch (e) {
              aiSuggestion = aiRes.text.replace(/```r?\n?/gi, '').replace(/```/g, '').trim();
            }
          } else {
            aiSuggestion = aiRes.text.replace(/```r?\n?/gi, '').replace(/```/g, '').trim();
          }
        }
      } catch (_) { /* no AI suggestion */ }
    }


    setPendingOriginal(lines[breach.line - 1] || '');
    setPendingFix({
      text: masterCode, // default to master
      aiText: aiSuggestion, // separate AI path
      range: { from: lineStart, to: lineEnd },
      mode: 'selection',
      diagnosis: `${breach.type} — line ${breach.line}: ${breach.message}`,
      refLine: masterCode,
      userLine: breach.user,
      breachIndex: index,
      totalBreaches: total,
    });

  };

  // ── "Continue →" — advance to the next breach in the list ─────────────────
  const handleContinueScan = async () => {
    const nextIndex = currentBreachIndex + 1;
    if (nextIndex >= scanBreaches.length) {
      // All breaches reviewed
      setScanningRange(null);
      setPendingFix(null);
      setScanBreaches([]);
      setCurrentBreachIndex(0);
      setStatus(`✅ All ${scanBreaches.length} breach(es) reviewed.`);
      return;
    }

    setCurrentBreachIndex(nextIndex);
    setPendingFix(null); // clear current while we sweep to next

    const editorView = localEditorRef.current?.view;
    const lines = (editorView ? editorView.state.doc.toString() : code).split('\n');
    const totalLines = lines.length;
    const nextBreach = scanBreaches[nextIndex];
    const CHUNK = 25;

    // Sweep spotlight from current position to next breach
    const currentLine = scanBreaches[currentBreachIndex]?.line ?? 1;
    for (let i = currentLine; i < totalLines; i += CHUNK) {
      const startLine = i + 1;
      const endLine = Math.min(i + CHUNK, totalLines);

      const view = localEditorRef.current?.view;
      if (view) setEditorScrollTop(view.scrollDOM.scrollTop);

      const percent = Math.floor((endLine / totalLines) * 100);
      setScanningRange({ start: startLine, end: endLine });
      setStatus(`⚡ Calculating parity... ${percent}% [Sweep: ${startLine}–${endLine}]`);

      if (endLine >= nextBreach.line) break;
      await new Promise(r => setTimeout(r, 40));
    }

    await showBreach(nextBreach, nextIndex, scanBreaches.length, lines);
  };

  // ── RE-LOCK GOLDEN REFERENCE ──────────────────────────────────────────────
  // If the user intentionally updates the code, they can "lock" it as the new
  // master reference (the new golden copy).
  const handleResetGolden = async () => {
    if (!window.electronAPI?.resetGolden) return;
    try {
      // Lock should always reflect the latest editor text, not a stale on-disk copy.
      if (window.electronAPI?.saveRWrapper) {
        const saveRes = await window.electronAPI.saveRWrapper(code, wrapperType);
        if (!saveRes?.success) {
          setFileError(saveRes?.error || 'Failed to save current editor content before locking baseline');
          return;
        }
        setDirty(false);
      }
      const res = await window.electronAPI.resetGolden(wrapperType);
      if (res.success) {
        setStatus('✅ Baseline updated. Current code is now the master reference.');
        // Optionally re-run scan to confirm 100% match
        handleFix();
      } else {
        setFileError(res.error || 'Failed to update baseline');
      }
    } catch (err) {
      setFileError(err.message || 'Error updating baseline');
    }
  };





  const splitIntoSections = (text) => {
    const sections = [];
    const lines = text.split('\n');
    let currentSection = [];
    let currentStart = 0;
    let inFunction = false;
    let braceDepth = 0;

    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      const trimmed = line.trim();

      // Detect function start: pattern like "name <- function(...)"
      if (/\w+\s*<-\s*function\s*\(/.test(trimmed)) {
        // Save previous section if it exists
        if (currentSection.length > 0) {
          const sectionText = currentSection.join('\n');
          if (sectionText.trim().length > 10) {
            sections.push({
              start: currentStart,
              end: currentStart + sectionText.length,
              text: sectionText
            });
          }
          currentSection = [];
          currentStart = currentStart + sectionText.length + 1;
        }
        inFunction = true;
        braceDepth = 0;
      }

      // Track brace depth
      for (const char of line) {
        if (char === '{') braceDepth++;
        if (char === '}') braceDepth--;
      }

      currentSection.push(line);

      // Function ends when braces balance
      if (inFunction && braceDepth === 0 && /}/.test(line)) {
        const sectionText = currentSection.join('\n');
        sections.push({
          start: currentStart,
          end: currentStart + sectionText.length,
          text: sectionText
        });
        currentSection = [];
        currentStart = currentStart + sectionText.length + 1;
        inFunction = false;
      }

      // Also split on multiple blank lines (for non-function code)
      if (!inFunction && trimmed === '' && i > 0 && lines[i - 1].trim() === '') {
        if (currentSection.length > 2) {
          const sectionText = currentSection.slice(0, -1).join('\n');
          if (sectionText.trim().length > 10) {
            sections.push({
              start: currentStart,
              end: currentStart + sectionText.length,
              text: sectionText
            });
          }
          currentSection = [];
          currentStart = currentStart + sectionText.length + 1;
        }
      }
    }

    // Add remaining section
    if (currentSection.length > 0) {
      const sectionText = currentSection.join('\n');
      if (sectionText.trim().length > 10) {
        sections.push({
          start: currentStart,
          end: text.length,
          text: sectionText
        });
      }
    }

    return sections.length > 0 ? sections : [{ start: 0, end: text.length, text }];
  };

  const handleScanSections = async () => {
    if (!window.electronAPI?.lintRCode) return;
    if (pendingFix) return;
    setIsScanning(true);
    setFileError('');
    setStatus('Scanning sections...');
    let foundFix = false;
    try {
      const view = localEditorRef.current?.view;
      const fullText = view ? view.state.doc.toString() : code;
      const sections = splitIntoSections(fullText).filter(s => s.text.trim().length > 5);
      setScanProgress({ current: 0, total: sections.length });
      for (let i = 0; i < sections.length; i += 1) {
        setScanProgress({ current: i + 1, total: sections.length });
        const section = sections[i];
        const res = await window.electronAPI.lintRCode(section.text, undefined, aiModel, wrapperType);
        if (!res?.success) {
          setFileError(res?.error || 'Scan failed');
          break;
        }
        const answer = (res.text || '').trim();
        if (/^OK$/i.test(answer)) continue;
        if (answer && answer !== section.text.trim()) {
          setPendingOriginal(section.text);
          setPendingFix({ text: answer, range: { from: section.start, to: section.end }, mode: 'selection' });
          setStatus(`Fix found in section ${i + 1}/${sections.length}`);
          foundFix = true;
          break;
        }
      }
      if (!foundFix) {
        setStatus('No syntax errors found');
      }
    } catch (err) {
      setFileError(err.message || 'Scan failed');
    } finally {
      setIsScanning(false);
    }
  };

  const applyPendingFix = async (modeOverride) => {
    if (!pendingFix) return;
    const view = localEditorRef.current?.view;
    if (!view) return;

    try {
      const mode = modeOverride || pendingFix.mode;
      let newFullCode = code;

      if ((mode === 'selection' || mode === 'selection-ai') && pendingFix.range) {
        const from = Math.max(0, Math.min(view.state.doc.length, pendingFix.range.from));
        const to = Math.max(from, Math.min(view.state.doc.length, pendingFix.range.to));

        // Choose between Master Ref and AI Suggestion
        const fixText = (mode === 'selection-ai' && pendingFix.aiText) ? pendingFix.aiText : pendingFix.text;

        // Construct full code to save
        const before = view.state.sliceDoc(0, from);
        const after = view.state.sliceDoc(to, view.state.doc.length);
        newFullCode = before + fixText + after;

        view.dispatch({ changes: { from, to, insert: fixText } });
      } else {

        // ── FULL RESTORATION ─────────────────────────────────────────────
        // When mode is 'full', we MUST fetch the entire master reference.
        // Using pendingFix.text (a single line) would delete the file.
        if (!window.confirm('🚨 Fully restore this file to the Master Baseline?\n\nThis will synchronize your entire script with the golden reference (discarding all unauthorized changes).')) {
          return;
        }

        if (window.electronAPI?.readGoldenRWrapper) {
          const res = await window.electronAPI.readGoldenRWrapper(wrapperType);
          if (res.success && res.content) {
            newFullCode = res.content;
            view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: res.content } });
          } else {
            setFileError('Full restoration failed: Could not read Golden Master reference.');
            return;
          }
        } else {
          setFileError('Full restoration unavailable: Electron API bridge missing.');
          return;
        }
      }


      // Sync state and mark as dirty instead of auto-saving
      setCode(newFullCode);
      setDirty(true);
      setStatus('Fix applied in editor (unsaved)');
    } catch (e) {
      console.error(e);
      setFileError('Failed to apply fix');
    }


    setPendingFix(null);
    setPendingOriginal('');
  };

  const discardPendingFix = () => {
    setPendingFix(null);
    setPendingOriginal('');
    setStatus('Fix discarded');
  };

  return (
    <div id="r-wrapper-editor" className="space-y-5 border border-[#262626] bg-[#141414] p-5 md:p-6 text-[#d4d4d4] shadow-2xl">
      <div className="flex flex-col gap-4 border-b border-[#262626] pb-4 md:flex-row md:items-center md:justify-between">
        <div className="flex min-w-0 items-center gap-3">
          <div className="flex h-9 w-9 shrink-0 items-center justify-center border border-[#303030] bg-[#1b1b1b] text-[#a3a3a3]">
            <Activity size={17} />
          </div>
          <div className="min-w-0">
            <h3 className="truncate text-sm font-semibold tracking-wide text-[#e5e5e5]">
              {wrapperLabel || (wrapperType === 'omics' ? 'DESeq2 R Wrapper' : 'Biostat R Wrapper')}
            </h3>
            <p className="mt-1 text-[10px] tracking-wide text-[#858585]">Configuration and AI orchestration</p>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={handleFix}
            disabled={isFixing || pendingFix}
            className="inline-flex h-8 items-center gap-2 border border-[#383838] bg-[#1b1b1b] px-3 text-[11px] font-medium text-[#d4d4d4] transition-colors hover:border-[#4a4a4a] hover:bg-[#242424] disabled:cursor-not-allowed disabled:opacity-50"
            title="Scan code against the golden master"
          >
            <Zap size={14} className={isFixing ? 'animate-pulse' : ''} />
            {isFixing ? 'Scanning...' : 'Scan'}
          </button>
          <button
            type="button"
            onClick={() => { if (window.confirm('Update Baseline?\n\nThis will lock the current editor content as the new "Golden Master" reference for future parity scans.')) handleResetGolden(); }}
            disabled={isFixing || pendingFix}
            className="inline-flex h-8 items-center gap-2 border border-[#383838] bg-[#1b1b1b] px-3 text-[11px] font-medium text-[#d4d4d4] transition-colors hover:border-[#4a4a4a] hover:bg-[#242424] disabled:cursor-not-allowed disabled:opacity-50"
            title="Lock current content as the golden master"
          >
            <ShieldCheck size={14} />
            Lock Master
          </button>
          <button
            type="button"
            onClick={loadWrapper}
            disabled={isLoading}
            className="inline-flex h-8 items-center gap-2 border border-[#383838] bg-[#1b1b1b] px-3 text-[11px] font-medium text-[#d4d4d4] transition-colors hover:border-[#4a4a4a] hover:bg-[#242424] disabled:cursor-not-allowed disabled:opacity-50"
            title="Reload wrapper from disk"
          >
            <RefreshCw size={14} className={isLoading ? 'animate-spin' : ''} />
            Reload
          </button>
        </div>
      </div>
      {(aiModelsError || fileError) && (
        <div className="flex items-start gap-3 border border-[#4a3030] bg-[#211818] p-3 text-[#e2b4b4]">
          <AlertCircle size={16} className="mt-0.5 shrink-0 text-[#cb8585]" />
          <div className="text-xs font-semibold">{aiModelsError || fileError}</div>
        </div>
      )}

      {pendingFix && (
        <div className="space-y-4 border border-[#303030] bg-[#181818] p-4 animate-in slide-in-from-top-4 duration-500">
          <div className="flex items-center justify-between flex-wrap gap-3">
            <div className="flex items-center gap-3 text-[#d4d4d4]">
              <div className="border border-[#343434] bg-[#202020] p-2 text-[#a3a3a3]">
                <Sparkles size={16} />
              </div>
              <div>
                <div className="text-[10px] font-semibold uppercase tracking-wide text-[#858585]">
                  {pendingFix.refLine !== undefined
                    ? `🔍 Breach ${(pendingFix.breachIndex ?? 0) + 1} of ${pendingFix.totalBreaches ?? 1}`
                    : 'Recommended AI Fix'}
                </div>
                <div className="text-sm font-extrabold">{pendingFix.diagnosis || 'Suggested code improvement'}</div>
              </div>
            </div>
            <div className="flex gap-2 flex-wrap items-center">
              <button
                onClick={() => applyPendingFix(pendingFix.aiText ? 'selection-ai' : 'selection')}
                className="inline-flex items-center gap-1.5 border border-[#383838] bg-[#242424] px-3 py-1.5 text-xs font-medium text-[#d4d4d4] transition-colors hover:bg-[#303030]"
                title="Apply correction to code"
              >
                <Check size={13} strokeWidth={2.5} />
                Apply
              </button>
              <button
                onClick={discardPendingFix}
                className="inline-flex items-center gap-1.5 border border-[#383838] bg-[#1b1b1b] px-3 py-1.5 text-xs font-medium text-[#a3a3a3] transition-colors hover:bg-[#242424] hover:text-[#d4d4d4]"
                title="Discard correction"
              >
                <X size={13} strokeWidth={2.5} />
                Discard
              </button>
            </div>
          </div>

          {pendingFix.explanation && (
            <p className="pl-11 text-xs text-[#a3a3a3]">{pendingFix.explanation}</p>
          )}

          {/* Unified in-code diff: red lines for deleted/edited, green lines for added, on a dark background */}
          {pendingFix.refLine !== undefined && (
            <div className="overflow-hidden border border-[#303030] bg-[#1a1a1a] font-mono text-xs">
              <div className="flex items-center justify-between border-b border-[#303030] bg-[#1b1b1b] px-4 py-2">
                <div className="flex items-center gap-2">
                  <span className="inline-block h-2 w-2 animate-pulse rounded-full bg-[#a3a3a3]" />
                  <span className="text-[11px] font-medium tracking-wide text-[#c4c4c4]">
                    Direct In-Code Diff · Line {pendingFix.range ? (scanBreaches[currentBreachIndex]?.line || '—') : '—'}
                  </span>
                </div>
                <div className="flex items-center gap-2 text-[10px] font-semibold">
                  <span className="px-2 py-0.5 rounded bg-rose-500/20 text-rose-300 border border-rose-500/30 font-mono">
                    - deleted / edited
                  </span>
                  <span className="px-2 py-0.5 rounded bg-emerald-500/20 text-emerald-300 border border-emerald-500/30 font-mono">
                    + added / corrected
                  </span>
                </div>
              </div>

              <div className="divide-y divide-[#292929] overflow-x-auto font-mono">
                {/* Deleted / edited lines in RED area */}
                {(pendingFix.userLine || '').split('\n').map((line, idx) => (
                  <div key={`del-${idx}`} className="flex items-stretch bg-transparent hover:bg-white/[0.04] border-l-4 border-rose-500 transition-colors">
                    <div className="w-10 shrink-0 select-none px-2 py-1.5 text-center text-xs text-rose-400 font-bold bg-transparent border-r border-[#2a2a2a]">
                      -
                    </div>
                    <pre className="px-3 py-1.5 text-xs text-rose-200 font-mono flex-1 overflow-x-auto leading-relaxed">
                      {line || ' '}
                    </pre>
                  </div>
                ))}

                {/* Added / corrected lines in GREEN area */}
                {((pendingFix.aiText || pendingFix.refLine || pendingFix.text) || '').split('\n').map((line, idx) => (
                  <div key={`add-${idx}`} className="flex items-stretch bg-transparent hover:bg-white/[0.04] border-l-4 border-emerald-500 transition-colors">
                    <div className="w-10 shrink-0 select-none px-2 py-1.5 text-center text-xs text-emerald-400 font-bold bg-transparent border-r border-[#2a2a2a]">
                      +
                    </div>
                    <pre className="px-3 py-1.5 text-xs text-emerald-200 font-mono flex-1 overflow-x-auto leading-relaxed font-semibold">
                      {line || ' '}
                    </pre>
                  </div>
                ))}
              </div>
            </div>
          )}

          {/* AI-generated fix preview (shown when no direct ref/user diff) */}
          {pendingFix.refLine === undefined && (
            <div className="relative overflow-hidden border border-[#303030]">
              <pre className="overflow-x-auto bg-[#181818] p-4 font-mono text-xs text-[#c4c4c4]">
                {pendingFix.text}
              </pre>
            </div>
          )}
        </div>
      )}


      <div className="space-y-3">
        <div className="flex items-center justify-between px-1">
          <div className="flex items-center gap-2">
            <div className={`h-2 w-2 rounded-full ${dirty ? 'animate-pulse bg-[#a3a3a3]' : 'bg-[#5f8f6e]'}`} />
            <span className="text-[10px] font-medium tracking-wide text-[#a3a3a3]">
              {status || (dirty ? 'Unsaved changes' : 'File synchronized')}
            </span>

          </div>
          {lastError && (
            <span className="max-w-[50%] truncate border border-[#4a3030] bg-[#211818] px-2 py-0.5 text-[10px] font-medium text-[#cb8585]">
              Error: {lastError}
            </span>
          )}
        </div>

        <div className={`relative overflow-hidden border border-[#262626] bg-[#181818] ${scanningRange ? 'neural-pulse-border' : ''}`}>
          {scanningRange && (
            <div
              className="neural-scan-highlight absolute z-[1000] left-0 right-0 pointer-events-none"
              style={{
                top: `${((scanningRange.start - 1) * measuredLineHeight) - editorScrollTop}px`,
                height: `${(scanningRange.end - scanningRange.start + 1) * measuredLineHeight}px`,
                opacity: 0.8
              }}
            >
              <div className="neural-scan-line" style={{ top: 0 }} />
            </div>
          )}
          <CodeMirror
            ref={localEditorRef}
            value={code}
            height="520px"
            theme={editorTheme}
            extensions={[
              r(),
              autocompletion({
                override: [
                  async (context) => {
                    if (!window.electronAPI?.getAICompletion) return null;
                    const word = context.matchBefore(/[\w\.]+/);
                    if (!context.explicit && (!word || word.text.length < 2)) return null;
                    try {
                      const cursor = context.pos;
                      const from = Math.max(0, cursor - 6000);
                      const snippet = context.state.sliceDoc(from, cursor);
                      if (!snippet.trim()) return null;
                      const response = await window.electronAPI.getAICompletion(snippet, aiModel, aiCompletionIndexRef.current);
                      if (!response.success || !response.text && !response.completion) return null;

                      const text = response.text || response.completion || "";
                      aiCompletionIndexRef.current += 1;

                      const insertText = text.replace(/^\s+/, '');
                      return {
                        from: word ? word.from : cursor,
                        options: [{ label: insertText, type: "text", apply: insertText }]
                      };
                    } catch (e) {
                      return null;
                    }
                  }
                ]
              })
            ]}
            onChange={(value) => {
              setCode(value);
              setDirty(true);
              if (!value.trim()) {
                aiCompletionIndexRef.current = 1;
              }
            }}
            basicSetup={{
              lineNumbers: true,
              highlightActiveLineGutter: true,
              highlightSpecialChars: true,
              history: true,
              foldGutter: true,
              drawSelection: true,
              dropCursor: true,
              allowMultipleSelections: true,
              indentOnInput: true,
              syntaxHighlighting: true,
              bracketMatching: true,
              closeBrackets: true,
              autocompletion: true,
              rectangularSelection: true,
              crosshairCursor: true,
              highlightActiveLine: true,
              highlightSelectionMatches: true,
              closeBracketsKeymap: true,
              defaultKeymap: true,
              searchKeymap: true,
              historyKeymap: true,
              foldKeymap: true,
              completionKeymap: true,
              lintKeymap: true,
            }}
          />
          {isLoading && (
            <div className="absolute inset-0 z-20 flex items-center justify-center bg-[#141414]/85 backdrop-blur-[1px]">
              <div className="flex flex-col items-center gap-3">
                <RefreshCw className="animate-spin text-[#a3a3a3]" size={24} />
                <span className="text-xs font-medium text-[#a3a3a3]">Loading wrapper…</span>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

export default RWrapperEditor;
