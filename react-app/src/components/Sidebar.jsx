import React from 'react';
import { FolderOpen } from 'lucide-react';
import StartingRLogo from './BrandLogo';

const Sidebar = ({
  asideRef,
  pillRef,
  mainBarPillClass,
  mainBarActiveClass,
  mainBarIdleClass,
  handleFilesOverlayToggle,
  isFilesOverlayOpen,
  handleDataExplorerIconClick,
  hasLoadedDataset,
  isDatasetSwitching,
  showViewer,
  openDatasetFiles,
  lateralPanelItems,
  isLateralItemActive,
  handleLateralPanelToggle,
  setIsLateralPanelOpen,
  setIsPlotsOverlayOpen,
  setREditorCliMode,
  showCliTerminal,
  renderPlotEditorIcon,
  generatedPlots,
  fastqcHtmlFiles,
}) => (
  <aside ref={asideRef} className="fixed left-0 top-0 z-[170] h-screen w-14 rounded-none border-r border-[#242424] bg-[#141414] flex flex-col items-center py-2">
    <span
      ref={pillRef}
      aria-hidden="true"
      className={`tab-pill-glide rounded-[6px] border ${mainBarPillClass}`}
    />
    <div className="mt-1 mb-2 h-11 w-11 -translate-y-0.5 flex items-center justify-center">
      <StartingRLogo size={20} compact />
    </div>

    <button
      type="button"
      data-tab-pill-key="files"
      onClick={handleFilesOverlayToggle}
      className={`lateral-bar-action h-10 w-10 rounded-[6px] inline-flex items-center justify-center border transition-colors ${isFilesOverlayOpen
        ? mainBarActiveClass
        : mainBarIdleClass
        }`}
      aria-label="File Explorer"
      title="File Explorer"
    >
      <FolderOpen size={18} />
    </button>

    <button
      type="button"
      data-tab-pill-key="data-explorer"
      onClick={handleDataExplorerIconClick}
      disabled={!hasLoadedDataset && !isDatasetSwitching}
      className={`lateral-bar-action relative mt-2 h-10 w-10 rounded-[6px] inline-flex items-center justify-center border text-[11px] font-bold uppercase tracking-[0.03em] transition-colors ${showViewer
        ? mainBarActiveClass
        : mainBarIdleClass
        } ${(!hasLoadedDataset && !isDatasetSwitching) ? 'opacity-45 cursor-not-allowed' : ''
        }`}
      title={(hasLoadedDataset || isDatasetSwitching)
        ? (showViewer && openDatasetFiles.length > 1 ? 'Switch Data Explorer file' : (showViewer ? 'Hide Data Explorer' : 'Open Data Explorer'))
        : 'Load a dataset to use Data Explorer'}
    >
      DEM
      {openDatasetFiles.length > 0 && (
        <span className="absolute -right-1 -top-1 min-w-4 h-4 rounded-full border px-1 text-[9px] font-semibold leading-[14px] shadow-[0_1px_4px_rgba(0,0,0,0.7)]" style={{ backgroundColor: '#bdbdbd', borderColor: '#f0f0f0', color: '#111111' }}>
          {openDatasetFiles.length > 99 ? '99+' : openDatasetFiles.length}
        </span>
      )}
    </button>


    <div className="my-3 h-px w-8 bg-[#242424]" />

    <div className="flex flex-1 flex-col items-center gap-1.5 overflow-y-auto custom-scrollbar px-1">
      {lateralPanelItems.filter((item) => item.key !== 'files').map((item) => {
        const ItemIcon = item.icon;
        const isActive = isLateralItemActive(item.key);
        return (
          <div key={item.key} className="relative">
            <button
              type="button"
              data-tab-pill-key={item.key}
              onClick={() => {
                if (item.key === 'terminal') {
                  setIsLateralPanelOpen(false);
                  setIsPlotsOverlayOpen(false);
                  setREditorCliMode((previous) => !previous);
                } else {
                  handleLateralPanelToggle(item.key);
                }
              }}
              className={`lateral-bar-action relative h-10 w-10 rounded-[6px] inline-flex items-center justify-center border transition-colors ${isActive ? mainBarActiveClass : mainBarIdleClass}`}
              aria-label={item.label}
              aria-expanded={item.key === 'terminal' ? showCliTerminal : undefined}
              aria-pressed={item.key === 'terminal' ? showCliTerminal : undefined}
              title={item.key === 'terminal' ? (showCliTerminal ? 'Hide CLI terminal' : 'Open CLI terminal') : item.label}
            >
              {item.key === 'plot_editor'
                ? renderPlotEditorIcon(18)
                : ItemIcon
                  ? <ItemIcon size={18} />
                  : <span className={`${item.key === 'genome_browser' ? 'text-[12px]' : 'text-[10px]'} font-bold uppercase tracking-[0.03em]`}>{item.key === 'fqc' ? 'FQC' : item.key === 'genome_browser' ? 'IGV' : item.key === 'variant_review' ? 'VCF' : item.key.toUpperCase()}</span>
              }
              {item.key === 'plots' && generatedPlots.length > 0 && (
                <span className="absolute -right-1 -top-1 min-w-4 h-4 rounded-full border px-1 text-[9px] font-semibold leading-[14px] shadow-[0_1px_4px_rgba(0,0,0,0.7)]" style={{ backgroundColor: '#bdbdbd', borderColor: '#f0f0f0', color: '#111111' }}>
                  {generatedPlots.length > 99 ? '99+' : generatedPlots.length}
                </span>
              )}
              {item.key === 'fqc' && fastqcHtmlFiles.length > 0 && (
                <span className="absolute -right-1 -top-1 min-w-4 h-4 rounded-full border px-1 text-[9px] font-semibold leading-[14px] shadow-[0_1px_4px_rgba(0,0,0,0.7)]" style={{ backgroundColor: '#bdbdbd', borderColor: '#f0f0f0', color: '#111111' }}>
                  {fastqcHtmlFiles.length > 99 ? '99+' : fastqcHtmlFiles.length}
                </span>
              )}
            </button>
          </div>
        );
      })}
    </div>

  </aside>
);
export default Sidebar;
