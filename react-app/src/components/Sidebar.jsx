import React from 'react';
import StartingRLogo from './BrandLogo';
import advancedModeIcon from '../assets/icons/advanced-mode.png';
import fileExplorerIcon from '../assets/icons/file-explorer.png';
import fileReaderIcon from '../assets/icons/file-reader.png';
import igvIcon from '../assets/icons/igv.png';
import plotsGalleryIcon from '../assets/icons/plots-gallery.png';
import qualityControlIcon from '../assets/icons/quality-control.png';
import terminalIcon from '../assets/icons/terminal.png';
import vcfIcon from '../assets/icons/vcf.png';

const SIDEBAR_CUSTOM_ICONS = {
  files: fileExplorerIcon,
  console: advancedModeIcon,
  terminal: terminalIcon,
  plots: plotsGalleryIcon,
  file_reader: fileReaderIcon,
  fqc: qualityControlIcon,
  genome_browser: igvIcon,
  variant_review: vcfIcon,
};

const SidebarImageIcon = ({ src, size = 24, className = '', style }) => (
  <span
    aria-hidden="true"
    className={`inline-block shrink-0 bg-current ${className}`}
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
      ...style,
    }}
  />
);

const DemSidebarIcon = ({ size = 36 }) => (
  <svg
    width={size}
    height={size}
    viewBox="2 2 60 60"
    fill="none"
    aria-hidden="true"
    className="shrink-0"
  >
    {/* Binary matrix background around the lens */}
    <g
      fill="currentColor"
      fontFamily="ui-monospace, SFMono-Regular, Menlo, monospace"
      fontSize="11"
      fontWeight="800"
      textAnchor="middle"
      opacity="0.92"
    >
      {/* Row 1 */}
      <text x="9" y="11">0</text><text x="20" y="11">1</text><text x="32" y="11">0</text><text x="44" y="11">1</text><text x="55" y="11">0</text>
      {/* Row 2 */}
      <text x="9" y="23">1</text><text x="55" y="23">1</text>
      {/* Row 3 */}
      <text x="9" y="35">0</text><text x="55" y="35">0</text>
      {/* Row 4 */}
      <text x="9" y="47">1</text><text x="55" y="47">1</text>
      {/* Row 5 */}
      <text x="9" y="59">0</text><text x="20" y="59">1</text><text x="32" y="59">0</text><text x="44" y="59">1</text>
    </g>

    {/* Magnifying glass ring */}
    <circle
      cx="32"
      cy="31"
      r="16.5"
      stroke="currentColor"
      strokeWidth="3.6"
    />

    {/* Magnifying glass handle */}
    <path
      d="M44 43L54.5 53.5"
      stroke="currentColor"
      strokeWidth="5.4"
      strokeLinecap="round"
    />

    {/* Curved sync arrows inside the lens */}
    <path
      d="M21.5 28.5A10.8 10.8 0 0 1 39.2 22.8"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinecap="round"
    />
    <path d="M36.8 20.1L40.6 23.2L35.8 24.7Z" fill="currentColor" />

    <path
      d="M42.5 33.5A10.8 10.8 0 0 1 24.8 39.2"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinecap="round"
    />
    <path d="M27.2 41.9L23.4 38.8L28.2 37.3Z" fill="currentColor" />

    {/* Center gear */}
    <g transform="translate(32 31)" fill="currentColor">
      <circle cx="0" cy="0" r="5" />
      <rect x="-1.4" y="-7.6" width="2.8" height="15.2" rx="0.8" />
      <rect x="-1.4" y="-7.6" width="2.8" height="15.2" rx="0.8" transform="rotate(45)" />
      <rect x="-1.4" y="-7.6" width="2.8" height="15.2" rx="0.8" transform="rotate(90)" />
      <rect x="-1.4" y="-7.6" width="2.8" height="15.2" rx="0.8" transform="rotate(135)" />
      <circle cx="0" cy="0" r="2.3" fill="var(--sidebar-gear-hole, #141414)" />
    </g>
  </svg>
);

const PlotEditorSidebarIcon = ({ size = 24, style }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 64 64"
    fill="none"
    aria-hidden="true"
    className="shrink-0"
    style={style}
  >
    {/* Window frame (clipped so diagonal pencil pops cleanly over the right edge) */}
    <defs>
      <mask id="plot-editor-pencil-cut">
        <rect x="0" y="0" width="64" height="64" fill="white" />
        <g transform="translate(49.5 34.5) rotate(42)">
          <rect x="-6.5" y="-17" width="13" height="27" rx="3" fill="black" />
          <polygon points="-6.5,9 6.5,9 0,20" fill="black" />
        </g>
      </mask>
    </defs>

    <g mask="url(#plot-editor-pencil-cut)">
      {/* Rounded outer window */}
      <rect x="6" y="10" width="44" height="42" rx="4.5" stroke="currentColor" strokeWidth="3.6" />
      {/* Solid top bar */}
      <path d="M6 14.5C6 12 8 10 10.5 10H45.5C48 10 50 12 50 14.5V19H6V14.5Z" fill="currentColor" />
      {/* 3 window dots */}
      <circle cx="12.5" cy="14.5" r="1.7" fill="var(--sidebar-gear-hole, #141414)" />
      <circle cx="18.2" cy="14.5" r="1.7" fill="var(--sidebar-gear-hole, #141414)" />
      <circle cx="23.9" cy="14.5" r="1.7" fill="var(--sidebar-gear-hole, #141414)" />

      {/* L-shaped axes */}
      <path d="M13 24V45.5H43" stroke="currentColor" strokeWidth="2.8" strokeLinecap="round" strokeLinejoin="round" />

      {/* 4 vertical bars */}
      <rect x="16.5" y="37" width="5.2" height="6.2" rx="0.6" fill="currentColor" />
      <rect x="24.2" y="32.5" width="5.2" height="10.7" rx="0.6" fill="currentColor" />
      <rect x="31.9" y="34.5" width="5.2" height="8.7" rx="0.6" fill="currentColor" />
      <rect x="39.6" y="28.5" width="5.2" height="14.7" rx="0.6" fill="currentColor" />

      {/* Connected rising trend line + nodes */}
      <path d="M19.1 32.5L26.8 25.5L34.5 29L42.2 22.8" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
      <circle cx="19.1" cy="32.5" r="2.8" fill="currentColor" />
      <circle cx="26.8" cy="25.5" r="2.8" fill="currentColor" />
      <circle cx="34.5" cy="29" r="2.8" fill="currentColor" />
      <circle cx="42.2" cy="22.8" r="2.8" fill="currentColor" />
    </g>

    {/* Diagonal pencil overlapping bottom-right */}
    <g transform="translate(49.5 34.5) rotate(42)">
      {/* Eraser top */}
      <path d="M-4.6 -11.5C-4.6 -13.1 -3.3 -14.4 -1.7 -14.4H1.7C3.3 -14.4 4.6 -13.1 4.6 -11.5V-9.2H-4.6V-11.5Z" fill="currentColor" />
      {/* Body */}
      <rect x="-4.6" y="-7.2" width="9.2" height="15.2" fill="currentColor" />
      {/* Tip outline */}
      <path d="M-4.6 8L0 17.2L4.6 8H-4.6Z" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" fill="none" />
      {/* Graphite point */}
      <path d="M-1.8 13.6L0 17.2L1.8 13.6H-1.8Z" fill="currentColor" />
    </g>
  </svg>
);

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
      <SidebarImageIcon src={fileExplorerIcon} size={23} />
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
      aria-label="Data Explorer (DEM)"
    >
      <DemSidebarIcon size={31} />
      {openDatasetFiles.length > 0 && (
        <span className="absolute -right-1 -top-1 min-w-4 h-4 rounded-full border px-1 text-[9px] font-semibold leading-[14px] shadow-[0_1px_4px_rgba(0,0,0,0.7)]" style={{ backgroundColor: '#bdbdbd', borderColor: '#f0f0f0', color: '#111111' }}>
          {openDatasetFiles.length > 99 ? '99+' : openDatasetFiles.length}
        </span>
      )}
    </button>


    <div className="my-3 h-px w-8 bg-[#242424]" />

    <div className="flex w-full flex-1 flex-col items-center gap-1.5 overflow-y-auto overflow-x-hidden [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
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
                ? <PlotEditorSidebarIcon size={27} style={{ transform: 'translate(1.5px, 1px)' }} />
                : SIDEBAR_CUSTOM_ICONS[item.key]
                  ? <SidebarImageIcon
                      src={SIDEBAR_CUSTOM_ICONS[item.key]}
                      size={item.key === 'console' ? 27 : 23}
                      style={item.key === 'console' ? { transform: 'translateX(1.5px)' } : undefined}
                    />
                  : ItemIcon
                    ? <ItemIcon size={23} />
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
