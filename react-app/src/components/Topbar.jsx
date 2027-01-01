import React from 'react';
import {
  Check, ChevronDown, ChevronRight, Container, FileText, FolderOpen, Monitor, Pencil, RefreshCw, UploadCloud
} from 'lucide-react';
import biostatModeIcon from '../assets/icons/biostat-mode.png';
import omicsModeIcon from '../assets/icons/omics-mode.png';

const TopbarImageIcon = ({ src, size = 15 }) => (
  <span
    aria-hidden="true"
    className="inline-block shrink-0 bg-current"
    style={{
      width: size,
      height: size,
      WebkitMaskImage: `url("${src}")`,
      maskImage: `url("${src}")`,
      WebkitMaskSize: 'contain',
      maskSize: 'contain',
      WebkitMaskRepeat: 'no-repeat',
      maskRepeat: 'no-repeat',
      WebkitMaskPosition: 'center',
      maskPosition: 'center',
    }}
  />
);

const Topbar = ({
  topBarGlideRef,
  topBarGlidePillRef,
  topMenuRef,
  mainBarPillClass,
  mainBarActiveClass,
  mainBarIdleClass,
  mainBarDisabledClass,
  activeTopMenu,
  setActiveTopMenu,
  databasePanelOpen,
  setDatabasePanelOpen,
  lateralUploadInputRef,
  handleWorkspaceOpenFolder,
  handleFileChange,
  editablePlotInputRef,
  handleEditablePlotFileChange,
  rWrapperMenuRef,
  isRWrapperMenuOpen,
  setIsRWrapperMenuOpen,
  showWrapperEditor,
  rWrapperType,
  chooseRWrapper,
  setShowWrapperEditor,
  isBiostatWrapperSubmenuOpen,
  setIsBiostatWrapperSubmenuOpen,
  isOmicsWrapperSubmenuOpen,
  setIsOmicsWrapperSubmenuOpen,
  biostatWrapperLabels,
  isBiostatsModeEnabled,
  isBioinformaticsModeEnabled,
  toggleBiostatsMode,
  toggleBioinformaticsMode,
  isRVersionPickerOpen,
  setIsRVersionPickerOpen,
  rVersion,
  rVersionSource,
  rVersionStatus,
  rVersions,
  isRVersionLoading,
  isRVersionUpdating,
  handleSelectRVersion,
  handleUpdateRVersion,
  isMicromambaMenuOpen,
  handleMicromambaMenuToggle,
  micromambaStatus,
  isMicromambaChecking,
  isMicromambaListLoading,
  micromambaEnvironments,
  handleOpenMicromambaEnvScript,
  isSnakemakeMenuOpen,
  handleSnakemakeMenuToggle,
  snakemakeStatus,
  isSnakemakeChecking,
  isSnakemakeListLoading,
  snakemakeWorkflows,
  handleOpenSnakemakeWorkflow,
  agentsMenuRef,
  handleOpenFileReader,
  setIsLateralPanelOpen,
  setIsPlotsOverlayOpen,
  setIsFilesOverlayOpen,
  setActiveLateralPanel,
  setFileReaderDocument,
  setFileReaderDraftContent,
  setFileReaderEditing,
  setFileReaderError,
  setFileReaderSaveStatus,
  windowScale,
  onWindowScaleChange
}) => (
  <header className="fixed top-0 left-14 right-0 z-[220] h-12 border-b border-[#242424] bg-[#141414]">
    <div ref={topBarGlideRef} className="relative h-full px-3 pr-28 sm:px-4 sm:pr-28 flex items-center gap-1 overflow-visible">
      <span
        ref={topBarGlidePillRef}
        aria-hidden="true"
        className={`tab-pill-glide rounded-[4px] border ${mainBarPillClass}`}
      />
      <div ref={topMenuRef} className="relative flex items-center gap-0.5 shrink-0">
        {['File', 'Database'].map((label) => {
          const isFileMenu = label === 'File';
          const isDatabaseMenu = label === 'Database';
          const isActive = isDatabaseMenu ? databasePanelOpen : activeTopMenu === label;
          return (
            <div key={label} className="relative shrink-0">
              <button
                type="button"
                data-tab-pill-key={isFileMenu ? 'file' : 'database'}
                onClick={() => {
                  if (isFileMenu) {
                    setActiveTopMenu((prev) => (prev === label ? '' : label));
                    return;
                  }
                  if (isDatabaseMenu) {
                    setActiveTopMenu('');
                    setDatabasePanelOpen((isOpen) => !isOpen);
                    return;
                  }
                  setActiveTopMenu('');
                }}
                className={`h-8 px-2.5 rounded-[4px] border text-[11px] font-medium tracking-wide transition-colors ${isActive
                  ? mainBarActiveClass
                  : mainBarIdleClass
                  }`}
                title={isDatabaseMenu ? 'Connect to a database' : label}
              >
                {isFileMenu ? (
                  <span className="inline-flex items-center gap-1.5">
                    <FileText size={12} />
                    {label}
                  </span>
                ) : (
                  label
                )}
              </button>

              {isFileMenu && isActive && (
                <div className="absolute left-0 top-full mt-1 z-[210] w-48 rounded-[8px] border border-[#262626] bg-[#161616] shadow-[0_12px_32px_rgba(0,0,0,0.55)] p-1 space-y-0.5">
                  <button
                    type="button"
                    onClick={() => {
                      setActiveTopMenu('');
                      lateralUploadInputRef.current?.click();
                    }}
                    className="w-full inline-flex items-center gap-1.5 rounded-[4px] px-2 py-1.5 text-left text-[11px] font-normal text-[#d4d4d4] hover:bg-[#222222] hover:text-[#f0f0f0] transition-colors"
                    title="Open a dataset file"
                  >
                    <UploadCloud size={12} className="text-[#858585] shrink-0" />
                    Open File
                  </button>
                  <button
                    type="button"
                    onClick={async () => {
                      setActiveTopMenu('');
                      await handleWorkspaceOpenFolder();
                    }}
                    className="w-full inline-flex items-center gap-1.5 rounded-[4px] px-2 py-1.5 text-left text-[11px] font-normal text-[#d4d4d4] hover:bg-[#222222] hover:text-[#f0f0f0] transition-colors"
                    title="Choose workspace folder"
                  >
                    <FolderOpen size={12} className="text-[#858585] shrink-0" />
                    Open Folder
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setActiveTopMenu('');
                      editablePlotInputRef.current?.click();
                    }}
                    className="w-full inline-flex items-center gap-1.5 rounded-[4px] px-2 py-1.5 text-left text-[11px] font-normal text-[#d4d4d4] hover:bg-[#222222] hover:text-[#f0f0f0] transition-colors"
                    title="Open an editable plot, PNG, SVG, or legacy package"
                  >
                    <Pencil size={12} className="text-[#858585] shrink-0" />
                    Open Editable Plot
                  </button>
                </div>
              )}
            </div>
          );
        })}
        <span
          className="inline-flex h-8 w-8 items-center justify-center rounded-[4px] text-[#a3a3a3]"
          title="Container extensions"
          aria-label="Container extensions"
        >
          <Container size={15} strokeWidth={1.8} />
        </span>
        <input
          ref={lateralUploadInputRef}
          type="file"
          accept=".xlsx,.xls,.xlsm,.xlsb,.csv"
          className="hidden"
          onChange={async (e) => {
            await handleFileChange(e);
            if (lateralUploadInputRef.current) lateralUploadInputRef.current.value = '';
          }}
        />
        <input
          ref={editablePlotInputRef}
          type="file"
          accept=".ngplot,application/json,.png,.svg,image/png,image/svg+xml"
          className="hidden"
          onChange={handleEditablePlotFileChange}
        />
      </div>

      <div className="h-4 w-px bg-[#242424] shrink-0 mx-1.5" />

      <div className="relative shrink-0" ref={rWrapperMenuRef}>
        <button
          type="button"
          data-tab-pill-key="r-wrapper"
          onClick={() => setIsRWrapperMenuOpen((open) => !open)}
          aria-haspopup="menu"
          aria-expanded={isRWrapperMenuOpen}
          className={`h-8 px-2.5 rounded-[4px] border inline-flex items-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors ${isRWrapperMenuOpen || showWrapperEditor ? mainBarActiveClass : mainBarIdleClass}`}
          title="Choose an R wrapper"
        >
          <FileText size={12} />
          R Wrapper
          <ChevronDown size={10} className={`text-[#858585] transition-transform ${isRWrapperMenuOpen ? 'rotate-180' : ''}`} />
        </button>
        {isRWrapperMenuOpen && (
          <div
            role="menu"
            aria-label="R wrappers"
            className="absolute left-0 top-full z-[260] mt-1 w-56 overflow-hidden rounded-[8px] border border-[#262626] bg-[#161616] p-1 shadow-[0_12px_32px_rgba(0,0,0,0.55)]"
          >
            <div className="px-2.5 py-2 text-[10px] font-semibold uppercase tracking-[0.12em] text-[#858585]">Choose an R wrapper</div>
            <button
              type="button"
              role="menuitem"
              aria-expanded={isBiostatWrapperSubmenuOpen}
              onClick={() => setIsBiostatWrapperSubmenuOpen((open) => !open)}
              className={`flex w-full items-center gap-2 rounded-[4px] px-2.5 py-2 text-left text-[11px] transition-colors ${rWrapperType.startsWith('biostat_') ? 'bg-[#262626] text-[#f0f0f0]' : 'text-[#c4c4c4] hover:bg-[#222222] hover:text-[#f0f0f0]'}`}
            >
              <FileText size={13} className="shrink-0 text-[#9ca3af]" />
              <span className="flex-1">Biostat R Wrapper</span>
              <ChevronRight size={12} className={`text-[#858585] transition-transform ${isBiostatWrapperSubmenuOpen ? 'rotate-90' : ''}`} />
            </button>
            {isBiostatWrapperSubmenuOpen && (
              <div className="ml-4 border-l border-[#303030] pl-1">
                {Object.entries(biostatWrapperLabels).map(([wrapperType, label]) => (
                  <button
                    key={wrapperType}
                    type="button"
                    role="menuitemradio"
                    aria-checked={rWrapperType === wrapperType}
                    onClick={() => chooseRWrapper(wrapperType)}
                    className={`flex w-full items-center gap-2 rounded-[4px] px-2 py-2 text-left text-[11px] transition-colors ${rWrapperType === wrapperType ? 'bg-[#262626] text-[#f0f0f0]' : 'text-[#a3a3a3] hover:bg-[#222222] hover:text-[#f0f0f0]'}`}
                  >
                    <span className="flex-1">{label.replace(' R Wrapper', '')}</span>
                    {rWrapperType === wrapperType && <Check size={12} className="text-[#d4d4d4]" />}
                  </button>
                ))}
              </div>
            )}
            <button
              type="button"
              role="menuitem"
              aria-expanded={isOmicsWrapperSubmenuOpen}
              onClick={() => setIsOmicsWrapperSubmenuOpen((open) => !open)}
              className={`flex w-full items-center gap-2 rounded-[4px] px-2.5 py-2 text-left text-[11px] transition-colors ${rWrapperType === 'omics' ? 'bg-[#262626] text-[#f0f0f0]' : 'text-[#c4c4c4] hover:bg-[#222222] hover:text-[#f0f0f0]'}`}
            >
              <FileText size={13} className="shrink-0 text-[#9ca3af]" />
              <span className="flex-1">Omics R Wrapper</span>
              <ChevronRight size={12} className={`text-[#858585] transition-transform ${isOmicsWrapperSubmenuOpen ? 'rotate-90' : ''}`} />
            </button>
            {isOmicsWrapperSubmenuOpen && (
              <div className="ml-4 border-l border-[#303030] pl-1">
                <button
                  type="button"
                  role="menuitemradio"
                  aria-checked={rWrapperType === 'omics'}
                  onClick={() => chooseRWrapper('omics')}
                  className={`flex w-full items-center gap-2 rounded-[4px] px-2 py-2 text-left text-[11px] transition-colors ${rWrapperType === 'omics' ? 'bg-[#262626] text-[#f0f0f0]' : 'text-[#a3a3a3] hover:bg-[#222222] hover:text-[#f0f0f0]'}`}
                >
                  <span className="flex-1">DESeq2</span>
                  {rWrapperType === 'omics' && <Check size={12} className="text-[#d4d4d4]" />}
                </button>
              </div>
            )}
            <div className="my-1 border-t border-[#262626]" />
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setShowWrapperEditor((open) => !open);
                setIsRWrapperMenuOpen(false);
              }}
              className="w-full rounded-[4px] px-2.5 py-2 text-left text-[11px] text-[#a3a3a3] transition-colors hover:bg-[#222222] hover:text-[#f0f0f0]"
            >
              {showWrapperEditor ? 'Hide R Wrapper' : 'Open R Wrapper'}
            </button>
          </div>
        )}
      </div>

      <button
        type="button"
        data-tab-pill-key="install-r"
        onClick={handleUpdateRVersion}
        disabled={isRVersionUpdating}
        className={"h-8 px-2.5 rounded-[4px] border inline-flex items-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 " + (
          isRVersionUpdating
            ? mainBarDisabledClass
            : mainBarIdleClass
        )}
        title={rVersionStatus || "Install the latest R release alongside your existing versions and prepare its analysis packages."}
      >
        <RefreshCw size={12} className={isRVersionUpdating ? "animate-spin" : ""} />
        {isRVersionUpdating ? "Installing..." : "Install latest R"}
      </button>

      <div className="relative shrink-0">
        <button
          type="button"
          data-tab-pill-key="r-version"
          onClick={() => setIsRVersionPickerOpen((open) => !open)}
          disabled={isRVersionLoading || isRVersionUpdating}
          aria-haspopup="menu"
          aria-expanded={isRVersionPickerOpen}
          className={"h-8 px-2.5 rounded-[4px] border inline-flex items-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 " + (
            (isRVersionLoading || isRVersionUpdating)
              ? mainBarDisabledClass
              : mainBarIdleClass
          )}
          title={`Choose an installed R version (${rVersionSource})`}
        >
          {isRVersionLoading ? "Checking..." : ("R " + rVersion)}
          <ChevronDown size={12} />
        </button>
        {isRVersionPickerOpen && (
          <div role="menu" aria-label="Installed R versions" className="absolute left-0 top-full z-[240] mt-1 min-w-36 rounded-[8px] border border-[#262626] bg-[#161616] p-1 shadow-[0_12px_32px_rgba(0,0,0,0.55)]">
            {rVersions.map((item) => (
              <button
                key={`${item.version}-${item.source}`}
                type="button"
                role="menuitemradio"
                aria-checked={item.version === rVersion}
                onClick={() => handleSelectRVersion(item.version)}
                className={`w-full rounded-[4px] px-2 py-1.5 text-left text-[11px] transition-colors ${item.version === rVersion ? 'bg-[#262626] font-medium text-[#f0f0f0]' : 'text-[#a3a3a3] hover:bg-[#1f1f1f] hover:text-[#ececec]'}`}
              >
                R {item.version} <span className="ml-1 text-[9.5px] font-normal text-[#737373]">{item.source}</span>
              </button>
            ))}
            {rVersions.length === 0 && <div className="px-2 py-1.5 text-[11px] text-[#737373]">No R versions found</div>}
          </div>
        )}
      </div>

      <div className="relative flex shrink-0 items-center gap-1">
        <button
          type="button"
          data-tab-pill-key="micromamba"
          onClick={handleMicromambaMenuToggle}
          disabled={isMicromambaChecking}
          aria-haspopup="menu"
          aria-expanded={isMicromambaMenuOpen}
          title={micromambaStatus?.found
            ? `Micromamba ${micromambaStatus.version || ''} · Click to list environments`
            : micromambaStatus?.error || 'Click to check Micromamba and list environments'}
          aria-label="List Micromamba environments"
          className={`h-8 px-2.5 rounded-[4px] border inline-flex items-center justify-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 ${mainBarIdleClass} ${isMicromambaChecking ? 'cursor-wait' : ''}`}
        >
          Micromamba
          <span className={`h-1.5 w-1.5 shrink-0 rounded-full ${micromambaStatus === null ? 'bg-[#555555]' : micromambaStatus.found ? 'bg-[#4ec9b0]' : 'bg-[#f14c4c]'}`} />
          <ChevronDown size={11} />
        </button>
        <div className="relative shrink-0">
          <button
            type="button"
            data-tab-pill-key="snakemake"
            onClick={handleSnakemakeMenuToggle}
            disabled={isSnakemakeChecking}
            aria-haspopup="menu"
            aria-expanded={isSnakemakeMenuOpen}
            title={snakemakeStatus?.found
              ? `Snakemake ${snakemakeStatus.version || ''} · Click to list workflows`
              : snakemakeStatus?.error || 'Click to check Snakemake and list workflows'}
            aria-label="List Snakemake workflows"
            className={`h-8 px-2.5 rounded-[4px] border inline-flex items-center justify-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 ${mainBarIdleClass} ${isSnakemakeChecking || isSnakemakeListLoading ? 'cursor-wait' : ''}`}
          >
            Snakemake
            <span className={`h-1.5 w-1.5 shrink-0 rounded-full ${snakemakeStatus === null ? 'bg-[#555555]' : snakemakeStatus.found ? 'bg-[#4ec9b0]' : 'bg-[#f14c4c]'}`} />
            <ChevronDown size={11} />
          </button>
          {isSnakemakeMenuOpen && (
            <div role="menu" aria-label="Snakemake workflows" className="absolute left-0 top-full z-[260] mt-1 w-72 max-w-[calc(100vw-24px)] overflow-hidden rounded-[8px] border border-[#262626] bg-[#161616] shadow-[0_12px_32px_rgba(0,0,0,0.55)]">
              <div className="border-b border-[#242424] bg-[#141414] px-3 py-2">
                <div className="text-[11px] font-medium text-[#c4c4c4]">Workflows</div>
                {snakemakeStatus?.version
                  ? <div className="mt-0.5 truncate text-[10px] text-[#737373]">Snakemake {snakemakeStatus.version}</div>
                  : !snakemakeStatus?.found && <div className="mt-0.5 truncate text-[10px] text-[#f14c4c]">Snakemake was not found on PATH</div>}
              </div>
              <div className="max-h-72 overflow-y-auto p-1 custom-scrollbar">
                {isSnakemakeListLoading ? (
                  <div className="px-3 py-3 text-[11px] text-[#808080]">Loading workflows…</div>
                ) : snakemakeWorkflows.length ? (
                  [...snakemakeWorkflows]
                    .sort((a, b) => String(a.name || '').localeCompare(String(b.name || '')) || String(a.path || '').localeCompare(String(b.path || '')))
                    .map((workflow) => (
                      <button
                        key={workflow.path}
                        type="button"
                        role="menuitem"
                        onClick={async () => {
                          const result = await handleOpenSnakemakeWorkflow(workflow);
                          if (!result?.success) return;
                          const content = String(result.content || '');
                          const openedWorkflow = result.workflow || workflow;
                          setFileReaderError('');
                          setFileReaderDocument({
                            success: true,
                            name: openedWorkflow.fileName || 'Snakefile',
                            filePath: openedWorkflow.path,
                            extension: '',
                            viewerType: 'text',
                            content,
                            isSnakemakeWorkflow: true,
                            snakemakeWorkflowPath: openedWorkflow.path
                          });
                          setFileReaderDraftContent(content);
                          setFileReaderEditing(false);
                          setFileReaderSaveStatus('');
                          setIsPlotsOverlayOpen(false);
                          setIsFilesOverlayOpen(false);
                          setActiveLateralPanel('file_reader');
                          setIsLateralPanelOpen(true);
                        }}
                        className="block w-full rounded-[4px] px-2.5 py-1.5 text-left transition-colors hover:bg-[#1f1f1f]"
                        title={`Open ${workflow.fileName || 'Snakefile'} · ${workflow.path}`}
                      >
                        <span className="block text-[11.5px] font-medium text-[#e0e0e0]">{workflow.name}</span>
                        <span className="mt-0.5 block truncate text-[10px] text-[#737373]">{workflow.relativePath || workflow.path}</span>
                      </button>
                    ))
                ) : (
                  <div className="px-3 py-3 text-[11px] text-[#808080]">No Snakemake workflows were found.</div>
                )}
              </div>
              <div className="border-t border-[#242424] bg-[#141414] px-3 py-1.5 text-[10px] text-[#737373]">Choose a workflow to inspect its Snakefile.</div>
            </div>
          )}
        </div>
        {isMicromambaMenuOpen && (
          <div role="menu" aria-label="Micromamba environments" className="absolute left-0 top-full z-[260] mt-1 w-72 max-w-[calc(100vw-24px)] overflow-hidden rounded-[8px] border border-[#262626] bg-[#161616] shadow-[0_12px_32px_rgba(0,0,0,0.55)]">
            <div className="border-b border-[#242424] bg-[#141414] px-3 py-2">
              <div className="text-[11px] font-medium text-[#c4c4c4]">Environments</div>
              {micromambaStatus?.version && <div className="mt-0.5 truncate text-[10px] text-[#737373]">Micromamba {micromambaStatus.version}</div>}
            </div>
            <div className="max-h-72 overflow-y-auto p-1 custom-scrollbar">
              {isMicromambaListLoading ? (
                <div className="px-3 py-3 text-[11px] text-[#808080]">Loading environments…</div>
              ) : micromambaEnvironments.length ? (
                [...micromambaEnvironments].sort((a, b) => a.name.localeCompare(b.name)).map((environment) => (
                  <button
                    key={`${environment.name}-${environment.prefix}`}
                    type="button"
                    role="menuitem"
                    onClick={async () => {
                      const result = await handleOpenMicromambaEnvScript(environment);
                      if (!result?.success) return;
                      const displayName = environment.name === 'fastq_quality' ? 'FastQC' : environment.name;
                      const content = String(result.content || '');
                      setFileReaderError('');
                      setFileReaderDocument({
                        success: true,
                        name: `${displayName} environment script`,
                        filePath: result.scriptPath,
                        extension: '.sh',
                        viewerType: 'text',
                        content,
                        isMicromambaEnvScript: true,
                        micromambaEnvironmentName: environment.name
                      });
                      setFileReaderDraftContent(content);
                      setFileReaderEditing(false);
                      setFileReaderSaveStatus('');
                      setIsPlotsOverlayOpen(false);
                      setIsFilesOverlayOpen(false);
                      setActiveLateralPanel('file_reader');
                      setIsLateralPanelOpen(true);
                    }}
                    className="block w-full rounded-[4px] px-2.5 py-1.5 text-left transition-colors hover:bg-[#1f1f1f]"
                    title={`Open ${environment.name} script · ${environment.prefix}`}
                  >
                    <span className="block text-[11.5px] font-medium text-[#e0e0e0]">{environment.name === 'fastq_quality' ? 'FastQC' : environment.name}</span>
                    <span className="mt-0.5 block truncate text-[10px] text-[#737373]">{environment.prefix}</span>
                  </button>
                ))
              ) : (
                <div className="px-3 py-3 text-[11px] text-[#808080]">{micromambaStatus?.error || 'No environments found.'}</div>
              )}
            </div>
            <div className="border-t border-[#242424] bg-[#141414] px-3 py-1.5 text-[10px] text-[#737373]">Choose an environment to edit its runner script.</div>
          </div>
        )}
      </div>

      <div ref={agentsMenuRef} className="relative shrink-0">
        <button
          type="button"
          data-tab-pill-key="agents"
          onClick={() => setActiveTopMenu((previous) => previous === 'Agents' ? '' : 'Agents')}
          aria-haspopup="menu"
          aria-expanded={activeTopMenu === 'Agents'}
          className={`h-8 px-2.5 rounded-[4px] border inline-flex items-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 ${activeTopMenu === 'Agents' ? mainBarActiveClass : mainBarIdleClass}`}
          title="Agents"
        >
          Agents
          <ChevronDown size={11} />
        </button>
        {activeTopMenu === 'Agents' && (
          <div role="menu" aria-label="Agents" className="absolute left-0 top-full z-[260] mt-1 w-64 max-w-[calc(100vw-24px)] overflow-hidden rounded-[8px] border border-[#262626] bg-[#161616] shadow-[0_12px_32px_rgba(0,0,0,0.55)]">
            <div className="border-b border-[#242424] bg-[#141414] px-3 py-2">
              <div className="text-[11px] font-medium text-[#c4c4c4]">Agents</div>
            </div>
            <div className="p-1">
              {[
                { id: 'r-editor-agent', name: 'R Editor Agent', instructionFile: 'R Editor Agent.md' },
                { id: 'python-editor-agent', name: 'Python Editor Agent', instructionFile: 'Python Editor Agent.md' },
                { id: 'sql-editor-agent', name: 'SQL Editor Agent', instructionFile: 'SQL Editor Agent.md' },
                { id: 'data-agent', name: 'Data Agent', instructionFile: 'Data Agent.md' }
              ].map(({ id, name, instructionFile }) => (
                <button
                  key={id}
                  type="button"
                  role="menuitem"
                  title={`Open bundled instructions in NGR: agent-instructions/${instructionFile}`}
                  onClick={async () => {
                    setActiveTopMenu('');
                    setIsPlotsOverlayOpen(false);
                    setIsFilesOverlayOpen(false);
                    setActiveLateralPanel('file_reader');
                    setIsLateralPanelOpen(true);
                    const instructionFileResult = await window.electronAPI?.getAgentInstructions?.(id);
                    if (!instructionFileResult?.success || !instructionFileResult.path) {
                      setFileReaderError(instructionFileResult?.error || `Could not locate the ${name} instruction file.`);
                      return;
                    }
                    await handleOpenFileReader(instructionFileResult.path);
                  }}
                  className="block w-full rounded-[4px] px-2.5 py-1.5 text-left text-[11.5px] font-normal text-[#d4d4d4] transition-colors hover:bg-[#1f1f1f] hover:text-[#f0f0f0]"
                >
                  {name}
                </button>
              ))}
            </div>
          </div>
        )}
      </div>

      <button
        type="button"
        data-tab-pill-key="biostats"
        onClick={toggleBiostatsMode}
        className={"h-8 px-2.5 rounded-[4px] border inline-flex items-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 " + (
          isBiostatsModeEnabled
            ? mainBarActiveClass
            : mainBarIdleClass
        )}
        title={isBiostatsModeEnabled ? 'Hide Analysis Configuration' : 'Show Analysis Configuration'}
      >
        <TopbarImageIcon src={biostatModeIcon} size={20} />
        Biostats Mode
      </button>

      <button
        type="button"
        data-tab-pill-key="omics"
        onClick={toggleBioinformaticsMode}
        className={"h-8 px-2.5 rounded-[4px] border inline-flex items-center gap-1.5 text-[11px] font-medium tracking-wide transition-colors shrink-0 " + (
          isBioinformaticsModeEnabled
            ? mainBarActiveClass
            : mainBarIdleClass
        )}
        title={isBioinformaticsModeEnabled ? 'Hide Omics Mode' : 'Show Omics Mode'}
      >
        <TopbarImageIcon src={omicsModeIcon} size={19} />
        Omics Mode
      </button>

      <details
        className="relative ml-auto shrink-0"
        onKeyDown={(event) => {
          if (event.key === 'Escape') {
            event.currentTarget.open = false;
            event.currentTarget.querySelector('summary')?.focus();
          }
        }}
      >
        <summary
          aria-label="Window scale"
          title="Resize the app to fit your monitor"
          className="flex h-8 cursor-pointer list-none items-center gap-1.5 rounded-[4px] border border-[#292929] bg-[#171717] px-2 text-[10px] text-[#d4d4d4] outline-none transition-colors hover:border-[#3a3a3a] hover:bg-[#1d1d1d] focus-visible:border-[#5a5a5a] [&::-webkit-details-marker]:hidden"
        >
          <Monitor size={12} className="text-[#a3a3a3]" aria-hidden="true" />
          <span>{windowScale === 'fit' ? 'Fit monitor' : `${windowScale}%`}</span>
          <ChevronDown size={11} className="text-[#858585]" aria-hidden="true" />
        </summary>
        <div
          role="menu"
          aria-label="Window scale options"
          className="absolute right-0 top-full z-[280] mt-1 w-40 overflow-hidden rounded-[6px] border border-[#303030] bg-[#171717] p-1 shadow-[0_12px_30px_rgba(0,0,0,0.55)]"
        >
          <div className="px-2.5 pb-1.5 pt-1 text-[10px] font-medium text-[#858585]">Scale</div>
          {[
            { value: 'fit', label: 'Fit monitor' },
            { value: '75', label: '75%' },
            { value: '90', label: '90%' },
            { value: '100', label: '100%' },
            { value: '110', label: '110%' },
            { value: '125', label: '125%' },
            { value: '150', label: '150%' },
          ].map((option) => (
            <button
              key={option.value}
              type="button"
              role="menuitemradio"
              aria-checked={windowScale === option.value}
              onClick={(event) => {
                onWindowScaleChange(option.value);
                const menu = event.currentTarget.closest('details');
                if (menu) menu.open = false;
              }}
              className={`flex h-7 w-full items-center justify-between rounded-[3px] px-2.5 text-left text-[11px] transition-colors focus-visible:outline focus-visible:outline-1 focus-visible:outline-[#626262] ${windowScale === option.value ? 'bg-[#252525] text-[#f0f0f0]' : 'text-[#b8b8b8] hover:bg-[#222] hover:text-[#ededed]'}`}
            >
              <span>{option.label}</span>
              {windowScale === option.value && <Check size={12} className="text-[#d4d4d4]" aria-hidden="true" />}
            </button>
          ))}
        </div>
      </details>

    </div>
  </header>
);

export default Topbar;
