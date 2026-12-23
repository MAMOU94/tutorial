import { useEffect, useRef, useState } from 'react';
import { AlertCircle, ChevronDown, FolderOpen, Loader2, RefreshCw, Upload, X } from 'lucide-react';

const GENOMES = [
  { id: 'hg38', label: 'Human · hg38' },
  { id: 'hg19', label: 'Human · hg19' },
  { id: 'mm39', label: 'Mouse · mm39' },
  { id: 'mm10', label: 'Mouse · mm10' },
  { id: 'rn6', label: 'Rat · rn6' },
  { id: 'danRer11', label: 'Zebrafish · danRer11' },
  { id: 'dm6', label: 'Fruit fly · dm6' },
  { id: 'ce11', label: 'C. elegans · ce11' },
  { id: 'sacCer3', label: 'Yeast · sacCer3' },
];

const INDEX_FILE_PATTERN = /\.(bai|crai|tbi|csi)$/i;

const TRACK_ACCEPT = [
  '.bam', '.bai', '.cram', '.crai', '.sam',
  '.vcf', '.vcf.gz', '.tbi', '.csi',
  '.bed', '.bed.gz', '.bedpe', '.gff', '.gff3', '.gtf', '.gtf.gz',
  '.bb', '.bigbed', '.bw', '.bigwig', '.wig', '.bedgraph', '.bedgraph.gz',
  '.seg', '.seg.gz', '.maf', '.maf.gz', '.hic', '.tdf', '.gz',
].join(',');

const IGV_DARK_THEME_CSS = `
.igv-container {
  box-sizing: border-box;
  position: relative;
  display: flex;
  flex-direction: column;
  flex-wrap: nowrap;
  justify-content: flex-start;
  align-items: stretch;
  width: 100%;
  height: 100%;
  min-height: 0;
  margin: 0;
  padding: 0;
  overflow-x: hidden;
  overflow-y: auto;
  background: #ffffff;
  color: #242424;
  font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", ui-sans-serif, sans-serif;
  font-size: 12px;
  font-weight: 400;
  line-height: normal;
  color-scheme: dark;
}
.igv-container::-webkit-scrollbar { width: 8px; height: 8px; }
.igv-container::-webkit-scrollbar-track { background: transparent; }
.igv-container::-webkit-scrollbar-thumb { background: #3f3f3f; border: 2px solid transparent; background-clip: content-box; border-radius: 999px; }
.igv-container::-webkit-scrollbar-thumb:hover { background: #575757; background-clip: content-box; }

.igv-navbar {
  position: sticky;
  top: 0;
  z-index: 600;
  flex: 0 0 auto;
  display: flex;
  flex-flow: row nowrap;
  justify-content: space-between;
  align-items: center;
  box-sizing: border-box;
  width: 100%;
  height: 36px;
  line-height: 36px;
  margin: 0;
  padding: 0 8px;
  border: 0;
  border-bottom: 1px solid #2b2b2b;
  border-radius: 0;
  background: #181818;
  color: #cccccc;
  font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", ui-sans-serif, sans-serif;
  font-size: 11px;
  font-weight: 400;
  box-shadow: none;
}
.igv-navbar .igv-navbar-left-container {
  display: flex;
  flex-flow: row nowrap;
  justify-content: flex-start;
  align-items: center;
  gap: 5px;
  height: 36px;
  line-height: 36px;
  min-width: 0;
  flex: 0 1 auto;
}
.igv-navbar .igv-navbar-left-container .igv-logo {
  display: flex;
  align-items: center;
  justify-content: center;
  flex: 0 0 auto;
  width: 24px;
  height: 36px;
  margin: 0;
}
.igv-navbar .igv-navbar-left-container .igv-logo svg {
  display: block;
  width: 24px;
  height: 24px;
}
.igv-navbar .igv-navbar-left-container .igv-logo svg g { fill: #d4d4d4; }
.igv-navbar .igv-navbar-left-container .igv-current-genome {
  display: inline-flex !important;
  align-items: center;
  flex: 0 0 auto;
  box-sizing: border-box;
  height: 24px;
  max-width: 110px;
  margin: 0;
  padding: 0 6px;
  overflow: hidden;
  border: 1px solid #2e2e2e;
  border-radius: 5px;
  background: #1f1f1f;
  color: #d4d4d4;
  font-size: 10.5px;
  font-weight: 600;
  line-height: 1;
  text-overflow: ellipsis;
  white-space: nowrap;
  user-select: none;
}
.igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location {
  display: flex;
  flex-flow: row nowrap;
  justify-content: flex-start;
  align-items: center;
  gap: 5px;
  height: 100%;
  min-width: 0;
}
.igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location .igv-chromosome-select-widget-container {
  display: flex;
  flex-flow: column nowrap;
  justify-content: center;
  align-items: center;
  height: 100%;
  width: auto;
  margin: 0;
}
.igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location .igv-chromosome-select-widget-container select {
  display: block;
  width: 96px;
  height: 24px;
  padding: 0 6px;
  border: 0;
  border-radius: 4px;
  outline: none;
  background-color: transparent;
  color: #cccccc;
  font-family: inherit;
  font-size: 11px;
  cursor: pointer;
  color-scheme: dark;
  transition: background-color 0.15s ease, border-color 0.15s ease;
}
.igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location .igv-chromosome-select-widget-container select:hover {
  background-color: #252526;
}
.igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location .igv-chromosome-select-widget-container select:focus-visible {
  outline: none;
  background-color: #252526;
}
.igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location .igv-locus-size-group {
  display: flex;
  flex-flow: row nowrap;
  justify-content: flex-start;
  align-items: center;
  gap: 5px;
  height: 24px;
  margin-left: 0;
}
.igv-search-container {
  display: flex;
  flex-flow: row nowrap;
  justify-content: flex-start;
  align-items: center;
  width: 196px !important;
  min-width: 0;
  height: 24px !important;
  line-height: 24px !important;
}
.igv-container input.igv-search-input {
  flex: 1 1 auto;
  width: auto !important;
  height: 24px !important;
  line-height: 24px !important;
  margin: 0 4px 0 0 !important;
  padding: 0 8px !important;
  border: 1px solid #2e2e2e !important;
  border-radius: 5px !important;
  outline: none;
  background: #1f1f1f !important;
  color: #cccccc !important;
  font-family: inherit !important;
  font-size: 11px !important;
  text-align: left;
  transition: background-color 0.15s ease, border-color 0.15s ease;
}
.igv-container input.igv-search-input::placeholder { color: #6b6b6b; }
.igv-container input.igv-search-input:hover { border-color: #3c3c3c !important; background: #252526 !important; }
.igv-container input.igv-search-input:focus { border-color: #007fd4 !important; background: #1f1f1f !important; }
.igv-search-icon-container {
  display: flex;
  flex-flow: row nowrap;
  justify-content: center;
  align-items: center;
  width: 18px !important;
  height: 18px !important;
  color: #8b8b8b;
  transition: color 0.15s ease;
}
.igv-search-icon-container svg { width: 13px; height: 13px; }
.igv-search-icon-container:hover { color: #e4e4e4; }
.igv-windowsize-panel-container { margin-left: 2px !important; color: #b0b0b0; font-size: 10.5px; white-space: nowrap; }

.igv-navbar .igv-navbar-right-container {
  display: flex;
  flex-flow: row nowrap;
  justify-content: flex-end;
  align-items: center;
  gap: 2px;
  height: 36px;
  min-width: 0;
  flex: 0 0 auto;
}
.igv-navbar .igv-navbar-right-container .igv-navbar-toggle-button-container,
.igv-navbar .igv-navbar-right-container .igv-navbar-toggle-button-container-hidden {
  display: flex;
  flex-flow: row nowrap;
  align-items: center;
  height: 36px;
  gap: 2px;
}
.igv-navbar .igv-navbar-text-button {
  flex: 0 0 auto;
  height: 24px;
  margin: 0;
  align-items: center;
}
.igv-navbar .igv-navbar-icon-button {
  box-sizing: border-box;
  flex: 0 0 auto;
  width: 30px;
  height: 30px;
  margin: 0;
  border: 1px solid transparent;
  border-radius: 5px;
  background-color: transparent;
  background-size: 18px 18px;
  background-position: center;
  background-repeat: no-repeat;
  transition: background-color 0.15s ease, border-color 0.15s ease;
}
.igv-navbar .igv-navbar-icon-button:hover {
  background-color: #2a2d2e;
  border-color: #3c3c3c;
}
.igv-navbar-button {
  box-sizing: border-box;
  height: 24px;
  line-height: 22px;
  padding: 0 8px;
  border: 1px solid transparent;
  border-radius: 5px;
  background: transparent;
  color: #cccccc;
  font-family: inherit;
  font-size: 11px;
  font-weight: 400;
  text-transform: none;
  transition: background-color 0.15s ease, border-color 0.15s ease, color 0.15s ease;
}
.igv-navbar-button:hover { background: #2a2d2e; border-color: #3c3c3c; color: #ffffff; }
.igv-navbar-button-clicked { background: #2a2d2e; border-color: #007fd4; color: #ffffff; }
.igv-navbar .igv-navbar-text-button-svg-inactive rect,
.igv-navbar .igv-navbar-text-button-svg-hover rect,
.igv-navbar #igv-save-svg-group rect,
.igv-navbar #igv-save-png-group rect { transition: fill 0.15s ease, stroke 0.15s ease; }
.igv-navbar .igv-navbar-text-button-svg-inactive rect,
.igv-navbar #igv-save-svg-group rect,
.igv-navbar #igv-save-png-group rect { fill: transparent; stroke: transparent; }
.igv-navbar .igv-navbar-text-button-svg-inactive text,
.igv-navbar .igv-navbar-text-button-svg-hover text,
.igv-navbar #igv-save-svg-group text,
.igv-navbar #igv-save-png-group text { fill: #d0d0d0; font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; font-size: 11px; font-weight: 500; transition: fill 0.15s ease; }
.igv-navbar .igv-navbar-text-button-svg-hover rect,
.igv-navbar #igv-save-svg-group:hover rect,
.igv-navbar #igv-save-png-group:hover rect { fill: #2a2d2e; stroke: #3c3c3c; }
.igv-navbar .igv-navbar-text-button-svg-hover text,
.igv-navbar #igv-save-svg-group:hover text,
.igv-navbar #igv-save-png-group:hover text { fill: #ffffff; }
.igv-navbar .igv-zoom-widget,
.igv-navbar .igv-zoom-widget-900 { color: #b0b0b0; margin-left: 4px; }
.igv-navbar .igv-zoom-widget input { width: 92px; }
.igv-navbar .igv-zoom-widget div:hover,
.igv-navbar .igv-zoom-widget-900 div:hover { color: #e4e4e4; }

.igv-column-container {
  flex: 0 0 auto;
  background: #ffffff;
}
.igv-column-shim { background: #e5e5e5; }
.igv-axis-column,
.igv-column,
.igv-sample-info-column,
.igv-sample-name-column { background: transparent; }
.igv-scrollbar-column {
  background: #ffffff;
  border-left: 1px solid #e5e5e5;
}
.igv-track-drag-column { background: #ffffff; }
.igv-track-drag-column .igv-track-drag-handle {
  position: relative;
  background: transparent !important;
}
.igv-track-drag-column .igv-track-drag-handle::after {
  content: "";
  position: absolute;
  top: 0;
  bottom: 0;
  left: 4px;
  width: 4px;
  border-radius: 999px;
  background: #b7b7b7;
  transition: background-color 0.15s ease;
}
.igv-track-drag-column .igv-track-drag-handle-hover-color::after { background: #777777; }
.igv-track-drag-column .igv-track-drag-handle-selected-color::after { background: #3794ff; }
.igv-gear-menu-column { background: #ffffff; }
.igv-gear-menu-column > div { background: #ffffff; }
.igv-gear-menu-column > div > div { color: #424242; transition: color 0.15s ease; }
.igv-gear-menu-column > div > div:hover { color: #111111; }
.igv-scrollbar-column > div > div {
  width: 6px;
  left: 4px;
  border: 0;
  border-radius: 999px;
  background: #b7b7b7;
  transition: background-color 0.15s ease;
}
.igv-scrollbar-column > div > div:hover { background: #8a8a8a; }

.igv-viewport canvas,
.igv-axis-column canvas {
  filter: none;
}
.igv-viewport-content > canvas { border-radius: 0; }

.igv-track-label,
.igv-track-label-popup-shim,
.igv-attribute-group-label {
  padding: 1px 6px;
  border: 1px solid #333333;
  border-radius: 4px;
  background: rgba(255, 255, 255, 0.96);
  color: #333333;
  font-family: inherit;
  font-size: 10.5px;
  font-weight: 500;
  backdrop-filter: blur(4px);
}
.igv-track-label:hover,
.igv-track-label:focus,
.igv-track-label:active { background: #f0f0f0; border-color: #bdbdbd; color: #111111; }
.igv-track-label-popover,
.igv-ui-popover,
.igv-ui-dropdown,
.igv-menu-popup,
.igv-roi-menu {
  border-color: #3c3c3c;
  border-radius: 6px;
  background: #252526;
  color: #cccccc;
  font-family: inherit;
  font-size: 11px;
  box-shadow: 0 8px 24px rgba(0, 0, 0, 0.45);
}
.igv-track-label-popover__header,
.igv-ui-popover > div:first-child,
.igv-menu-popup-header,
.igv-roi-menu > div:first-child {
  border-color: #3c3c3c;
  background: #2d2d30;
  color: #e4e4e4;
}
.igv-track-label-popover__body,
.igv-ui-popover > div:last-child,
.igv-ui-dropdown > div,
.igv-ui-dropdown > div > div,
.igv-roi-menu > div:last-child,
.igv-roi-menu > div:last-child > div,
.igv-menu-popup > div:not(:first-child) > div,
.igv-menu-popup > div:not(:first-child) > div:hover {
  background: #252526;
  color: #cccccc;
}
.igv-ui-dropdown > div > div:hover,
.igv-menu-popup > div:not(:first-child) > div:hover,
.igv-roi-menu > div:last-child > div:not(:first-child):hover { background: #2a2d2e; }
.igv-track-label-popover__close:hover,
.igv-track-label-popover__close:focus,
.igv-menu-popup-header div:hover,
.igv-roi-menu > div:first-child > div:hover { background: #37373d; color: #ffffff; }
.igv-track-label-popover hr,
.igv-ui-popover hr { border-top-color: #3c3c3c; }
.igv-ruler-tooltip > div {
  border-color: #3c3c3c;
  background: #252526;
  color: #d4d4d4;
  font-family: inherit;
}
.igv-zoom-in-notice-container,
.igv-zoom-in-notice div { background: #252526; color: #cccccc; }
.igv-zoom-in-notice-container > div { color: #cccccc; }
.igv-container-spinner { color: #3794ff; }
.igv-loading-spinner-container > div {
  border: 3px solid rgba(204, 204, 204, 0.16);
  border-top-color: #3794ff;
}
.igv-multi-locus-ruler-label > div,
.igv-multi-locus-ruler-label-square-dot { background: #1f1f1f; color: #cccccc; }
.igv-multi-locus-close-button { background: #252526; color: #8b8b8b; }
.igv-center-line-wide { border-left-color: rgba(204, 204, 204, 0.32); border-right-color: rgba(204, 204, 204, 0.32); }
.igv-center-line-thin { border-left-color: rgba(204, 204, 204, 0.32); }
.igv-cursor-guide-horizontal,
.igv-cursor-guide-vertical { border-color: rgba(174, 175, 173, 0.6); }
.igv-attribute-group-line { border-top-color: #333333; }
.igv-ruler-sweeper { background-color: rgba(55, 148, 255, 0.16); }

.igv-ui-alert-dialog-container,
.igv-ui-generic-dialog-container,
.igv-ui-dialog,
.igv-generic-dialog-container,
.igv-generic-container,
.igv-ui-generic-container,
.igv-ui-colorpicker-container,
.igv-roi-table,
.igv-roi-seg-filter-dialog,
.igv-clear-filters__container,
.igv-user-feedback,
.igv-ui-panel,
.igv-ui-textbox,
.igv-ui-table {
  border-color: #3c3c3c !important;
  border-radius: 8px !important;
  background: #252526 !important;
  color: #cccccc !important;
  font-family: inherit !important;
  box-shadow: 0 14px 40px rgba(0, 0, 0, 0.55);
}
.igv-ui-alert-dialog-container > div:first-child,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-header,
.igv-ui-dialog .igv-ui-dialog-header,
.igv-generic-dialog-container .igv-generic-dialog-header,
.igv-generic-container > div:nth-child(1),
.igv-ui-generic-container > div:nth-child(1),
.igv-roi-table > div:first-child,
.igv-roi-seg-filter-dialog__header,
.igv-clear-filters__track-header,
.igv-roi-table > div:last-child {
  border-color: #3c3c3c !important;
  background: #2d2d30 !important;
  color: #e4e4e4 !important;
}
.igv-ui-alert-dialog-container .igv-ui-alert-dialog-body,
.igv-ui-alert-dialog-container .igv-ui-alert-dialog-body .igv-ui-alert-dialog-body-copy,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-one-liner,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-label-input,
.igv-ui-dialog .igv-ui-dialog-one-liner,
.igv-generic-dialog-container .igv-generic-dialog-one-liner,
.igv-generic-dialog-container .igv-generic-dialog-label-input,
.igv-roi-seg-filter-dialog__one-liner,
.igv-roi-seg-filter-dialog__input,
.igv-roi-menu-row,
.igv-roi-table > div,
.igv-roi-table > div:last-child,
.igv-clear-filters__track-name,
.igv-clear-filters__description,
.igv-user-feedback {
  background: #252526 !important;
  color: #cccccc !important;
}
.igv-clear-filters__region { color: #8b8b8b !important; }
.igv-roi-table > div:first-child { background: #2d2d30 !important; }
.igv-roi-table > div:last-child { background: #2d2d30 !important; }
.igv-roi-table-column-titles { background: #1f1f1f !important; border-color: #333333 !important; }
.igv-roi-table-row-hover { background: rgba(255, 255, 255, 0.04) !important; }
.igv-roi-table-row-selected { background: rgba(38, 79, 120, 0.55) !important; }
.igv-ui-alert-dialog-container > div:last-child,
.igv-ui-dialog .igv-ui-dialog-ok-cancel,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-ok-cancel,
.igv-ui-dialog .igv-ui-dialog-ok,
.igv-generic-dialog-container .igv-generic-dialog-ok-cancel,
.igv-roi-seg-filter-dialog__ok-cancel { background: #252526 !important; }
.igv-ui-alert-dialog-container > div:last-child div,
.igv-ui-dialog .igv-ui-dialog-ok div,
.igv-ui-dialog .igv-ui-dialog-ok-cancel div:first-child,
.igv-generic-dialog-container .igv-ui-generic-dialog-ok-cancel > div:first-child,
.igv-generic-dialog-container .igv-generic-dialog-ok-cancel > div:first-child,
.igv-roi-seg-filter-dialog__ok-cancel > div:first-child,
.igv-clear-filters__button,
.igv-roi-table-button {
  border-color: #0078d4 !important;
  background: #0078d4 !important;
  color: #ffffff !important;
}
.igv-ui-dialog .igv-ui-dialog-ok-cancel div:last-child,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-ok-cancel > div:last-child,
.igv-roi-seg-filter-dialog__ok-cancel > div:last-child,
.igv-clear-filters__button--cancel,
.igv-generic-dialog-container .igv-generic-dialog-ok-cancel > div:last-child {
  border-color: #3c3c3c !important;
  background: #333333 !important;
  color: #cccccc !important;
}
.igv-generic-dialog-container .igv-generic-dialog-ok div,
.igv-ui-alert-dialog-container > div:last-child div:hover,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-ok-cancel > div:first-child:hover,
.igv-roi-seg-filter-dialog__ok-cancel > div:first-child:hover,
.igv-roi-table-button:hover { background: #006cbe !important; }
.igv-ui-dialog .igv-ui-dialog-ok-cancel div:last-child:hover,
.igv-ui-generic-dialog-container .igv-ui-generic-dialog-ok-cancel > div:last-child:hover,
.igv-roi-seg-filter-dialog__ok-cancel > div:last-child:hover,
.igv-generic-dialog-container .igv-generic-dialog-ok-cancel > div:last-child:hover { background: #3e3e3e !important; }

.igv-container input:not([type="checkbox"]):not([type="radio"]):not([type="range"]):not([type="file"]),
.igv-container select,
.igv-container textarea {
  border-color: #3c3c3c !important;
  background-color: #1f1f1f !important;
  color: #cccccc !important;
  color-scheme: dark;
}
.igv-container input:not([type="checkbox"]):not([type="radio"]):not([type="range"]):not([type="file"]):focus,
.igv-container select:focus,
.igv-container textarea:focus {
  border-color: #007fd4 !important;
  outline: none;
  box-shadow: 0 0 0 1px rgba(0, 127, 212, 0.35);
}
.igv-container input[type="checkbox"],
.igv-container input[type="radio"] { accent-color: #0078d4; color-scheme: dark; }
.igv-container input[type="range"] { color-scheme: dark; }

@media (max-width: 1200px) {
  .igv-navbar {
    height: auto;
    min-height: 36px;
    flex-wrap: wrap;
    align-items: flex-start;
    justify-content: flex-start;
    gap: 3px 8px;
    padding: 4px 8px;
    line-height: normal;
  }
  .igv-navbar .igv-navbar-left-container,
  .igv-navbar .igv-navbar-right-container {
    height: auto;
    min-width: 0;
    max-width: 100%;
    flex: 1 1 100%;
    flex-wrap: wrap;
    justify-content: flex-start;
  }
  .igv-navbar .igv-navbar-left-container { min-height: 28px; line-height: normal; }
  .igv-navbar .igv-navbar-left-container .igv-logo { height: 28px; }
  .igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location {
    height: auto;
    min-width: 0;
    flex-wrap: wrap;
  }
  .igv-navbar .igv-navbar-right-container .igv-navbar-toggle-button-container,
  .igv-navbar .igv-navbar-right-container .igv-navbar-toggle-button-container-hidden {
    height: auto;
    max-width: 100%;
    flex-wrap: wrap;
    justify-content: flex-start;
  }
  .igv-navbar .igv-navbar-text-button,
  .igv-navbar .igv-navbar-icon-button { margin-top: 1px; margin-bottom: 1px; }
}

@media (max-width: 640px) {
  .igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location { flex: 1 1 100%; }
  .igv-navbar .igv-navbar-left-container .igv-navbar-genomic-location .igv-locus-size-group {
    min-width: 0;
    max-width: 100%;
    flex: 1 1 auto;
  }
  .igv-search-container { width: min(196px, 42vw) !important; }
  .igv-navbar .igv-zoom-widget,
  .igv-navbar .igv-zoom-widget-900 { max-width: 100%; }
}
`;

function getErrorMessage(error, fallback) {
  if (!error) return fallback;
  if (typeof error === 'string') return error.trim() || fallback;
  const message = error.message || String(error);
  return message.trim() || fallback;
}

function getTrackFailureMessage(fileName, error) {
  const message = getErrorMessage(error, 'Could not load track.');
  if (/Unrecognized track/i.test(message)) {
    return `${fileName}: Unrecognized file format. Use BAM, CRAM, VCF, BED, GTF/GFF, BigWig, BigBed, WIG, SEG, MAF, or Hi-C files.`;
  }
  return `${fileName}: ${message}`;
}

function getFormatLabel(fileName) {
  const lower = String(fileName || '').toLowerCase();
  if (lower.endsWith('.vcf.gz') || lower.endsWith('.vcf')) return 'VCF';
  if (lower.endsWith('.bam')) return 'BAM';
  if (lower.endsWith('.cram')) return 'CRAM';
  if (lower.endsWith('.sam')) return 'SAM';
  if (lower.endsWith('.bedpe')) return 'BEDPE';
  if (lower.endsWith('.bed.gz') || lower.endsWith('.bed')) return 'BED';
  if (lower.endsWith('.gtf.gz') || lower.endsWith('.gtf')) return 'GTF';
  if (lower.endsWith('.gff3.gz') || lower.endsWith('.gff3')) return 'GFF3';
  if (lower.endsWith('.gff.gz') || lower.endsWith('.gff')) return 'GFF';
  if (lower.endsWith('.bw') || lower.endsWith('.bigwig')) return 'BigWig';
  if (lower.endsWith('.bb') || lower.endsWith('.bigbed')) return 'BigBed';
  if (lower.endsWith('.bedgraph.gz') || lower.endsWith('.bedgraph')) return 'bedGraph';
  if (lower.endsWith('.wig')) return 'WIG';
  if (lower.endsWith('.seg.gz') || lower.endsWith('.seg')) return 'SEG';
  if (lower.endsWith('.maf.gz') || lower.endsWith('.maf')) return 'MAF';
  if (lower.endsWith('.hic')) return 'Hi-C';
  if (lower.endsWith('.tdf')) return 'TDF';
  const lastDot = lower.lastIndexOf('.');
  if (lastDot >= 0 && lastDot < lower.length - 1) {
    return lower.slice(lastDot + 1).toUpperCase().slice(0, 8);
  }
  return 'TRACK';
}

function findIndexFile(file, filesByLowerName) {
  const lower = file.name.toLowerCase();
  const candidates = [];

  if (lower.endsWith('.bam')) {
    candidates.push(`${lower}.bai`, `${lower.slice(0, -4)}.bai`);
  } else if (lower.endsWith('.cram')) {
    candidates.push(`${lower}.crai`, `${lower.slice(0, -5)}.crai`);
  }

  if (lower.endsWith('.gz')) {
    candidates.push(`${lower}.tbi`, `${lower}.csi`);
    const stripped = lower.slice(0, -3);
    candidates.push(`${stripped}.tbi`, `${stripped}.csi`);
  }

  for (const candidate of new Set(candidates)) {
    const indexFile = filesByLowerName.get(candidate);
    if (indexFile) return indexFile;
  }
  return null;
}

function applyIgvDarkTheme(host) {
  const shadowRoot = host?.shadowRoot;
  if (!shadowRoot || shadowRoot.__igvDarkThemeApplied) return;

  try {
    if (typeof CSSStyleSheet !== 'undefined' && 'adoptedStyleSheets' in shadowRoot) {
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(IGV_DARK_THEME_CSS);
      shadowRoot.adoptedStyleSheets = [...Array.from(shadowRoot.adoptedStyleSheets || []), sheet];
      shadowRoot.__igvDarkThemeApplied = true;
      return;
    }
  } catch (adoptedError) {
    // Fall through to an inline <style> element for older Chromium builds.
  }

  const styleElement = document.createElement('style');
  styleElement.dataset.igvTheme = 'dark';
  styleElement.textContent = IGV_DARK_THEME_CSS;
  shadowRoot.appendChild(styleElement);
  shadowRoot.__igvDarkThemeApplied = true;
}

export default function GenomeBrowserPanel() {
  const stageRef = useRef(null);
  const browserRef = useRef(null);
  const fileInputRef = useRef(null);
  const trackEntriesRef = useRef([]);
  const trackIdRef = useRef(0);
  const operationRef = useRef(null);
  const dragDepthRef = useRef(0);
  const pendingLocusRef = useRef('');
  const genomeRef = useRef('hg38');
  const activeGenomeConfigRef = useRef('hg38');
  const localGenomeInputRef = useRef(null);

  const [genome, setGenome] = useState('hg38');
  const [localGenomeOption, setLocalGenomeOption] = useState(null);
  const [retryNonce, setRetryNonce] = useState(0);
  const [initStatus, setInitStatus] = useState('loading');
  const [initError, setInitError] = useState('');
  const [genomeLoading, setGenomeLoading] = useState(false);
  const [isLoadingTracks, setIsLoadingTracks] = useState(false);
  const [localTracks, setLocalTracks] = useState([]);
  const [appResultsOpen, setAppResultsOpen] = useState(false);
  const [appResultsLoading, setAppResultsLoading] = useState(false);
  const [appResults, setAppResults] = useState([]);
  const [appResultsRoot, setAppResultsRoot] = useState('Workspace');
  const [appResultsError, setAppResultsError] = useState('');
  const [error, setError] = useState('');
  const [isDragOver, setIsDragOver] = useState(false);

  useEffect(() => {
    const handleRequestedLocus = (event) => {
      const locus = String(event?.detail?.locus || '').trim();
      if (!locus) return;
      const browser = browserRef.current;
      if (!browser) {
        pendingLocusRef.current = locus;
        return;
      }
      void browser.search(locus).catch((searchError) => {
        setError(`Could not navigate IGV to ${locus}: ${getErrorMessage(searchError, 'Locus search failed.')}`);
      });
    };
    window.addEventListener('igv-goto-locus', handleRequestedLocus);
    return () => window.removeEventListener('igv-goto-locus', handleRequestedLocus);
  }, []);

  useEffect(() => {
    let cancelled = false;
    let createdBrowser = null;
    let createdHost = null;
    let igvApi = null;
    let resizeObserver = null;
    let resizeFrame = null;
    let themeFrame = null;

    operationRef.current = null;
    trackEntriesRef.current = [];
    dragDepthRef.current = 0;
    browserRef.current = null;
    setLocalTracks([]);
    setGenomeLoading(false);
    setIsLoadingTracks(false);
    setError('');
    setInitError('');
    setInitStatus('loading');
    setIsDragOver(false);

    const disposeBrowser = (browser) => {
      if (!browser) return;
      try {
        if (igvApi?.removeBrowser) {
          igvApi.removeBrowser(browser);
        } else {
          browser.dispose?.();
          browser.root?.remove?.();
        }
      } catch (disposeError) {
        console.warn('Could not dispose genome browser instance:', disposeError);
      }
    };

    const initialize = async () => {
      try {
        const igvModule = await import('igv');
        if (cancelled) return;
        igvApi = igvModule.default || igvModule;

        const stage = stageRef.current;
        if (!stage) throw new Error('Genome browser container is not available.');

        // Always create a fresh shadow host for each browser instance. IGV only attaches its own
        // stylesheet when it creates the shadow root, so a reused host (StrictMode remount, retry,
        // or reopening after a failed load) would otherwise end up unstyled.
        const host = document.createElement('div');
        host.className = 'igv-shadow-host';
        host.style.width = '100%';
        host.style.height = '100%';
        host.style.minHeight = '0';
        host.style.display = 'block';
        stage.appendChild(host);
        createdHost = host;

        // IGV creates the shadow root before the genome finishes loading. Watch for it so the
        // dark theme is applied immediately instead of flashing the unstyled light UI.
        const ensureTheme = () => {
          themeFrame = null;
          if (cancelled || !host.isConnected) return;
          if (host.shadowRoot) {
            applyIgvDarkTheme(host);
            return;
          }
          themeFrame = requestAnimationFrame(ensureTheme);
        };
        themeFrame = requestAnimationFrame(ensureTheme);

        const activeGenomeConfig = activeGenomeConfigRef.current;
        const browser = await igvApi.createBrowser(host, {
          ...(typeof activeGenomeConfig === 'string'
            ? { genome: activeGenomeConfig }
            : { reference: activeGenomeConfig }),
          showNavigation: true,
          showRuler: true,
          showIdeogram: true,
          showControls: true,
          showChromosomeWidget: true,
          showTrackLabelButton: true,
          showTrackLabels: true,
          showCursorTrackingGuideButton: true,
          showCenterGuideButton: true,
          showSampleNameButton: true,
          showMultiSelectButton: true,
          showSVGButton: true,
        });
        createdBrowser = browser;

        if (cancelled) {
          disposeBrowser(browser);
          host.remove();
          return;
        }

        if (themeFrame !== null) {
          cancelAnimationFrame(themeFrame);
          themeFrame = null;
        }
        applyIgvDarkTheme(host);
        browserRef.current = browser;
        setInitStatus('ready');
        setInitError('');
        if (pendingLocusRef.current) {
          const pendingLocus = pendingLocusRef.current;
          pendingLocusRef.current = '';
          void browser.search(pendingLocus).catch((searchError) => {
            setError(`Could not navigate IGV to ${pendingLocus}: ${getErrorMessage(searchError, 'Locus search failed.')}`);
          });
        }

        requestAnimationFrame(() => {
          if (cancelled || browserRef.current !== browser) return;
          const rect = host.getBoundingClientRect();
          if (rect.width <= 0 || rect.height <= 0) return;
          try {
            browser.visibilityChange?.();
          } catch (visibilityError) {
            console.warn('Could not update genome browser layout:', visibilityError);
          }
        });

        if (typeof ResizeObserver !== 'undefined') {
          resizeObserver = new ResizeObserver(() => {
            if (cancelled || browserRef.current !== browser) return;
            if (resizeFrame !== null) cancelAnimationFrame(resizeFrame);
            resizeFrame = requestAnimationFrame(() => {
              resizeFrame = null;
              if (cancelled || browserRef.current !== browser) return;
              // Keep the instance alive while hidden behind another tool; only lay out when visible.
              const rect = host.getBoundingClientRect();
              if (rect.width <= 0 || rect.height <= 0) return;
              try {
                browser.visibilityChange?.();
              } catch (visibilityError) {
                console.warn('Could not update genome browser layout:', visibilityError);
              }
            });
          });
          resizeObserver.observe(host);
          const igvRoot = host.querySelector('.igv-container');
          if (igvRoot) resizeObserver.observe(igvRoot);
        }
      } catch (initFailure) {
        if (themeFrame !== null) {
          cancelAnimationFrame(themeFrame);
          themeFrame = null;
        }
        if (cancelled) {
          if (createdBrowser) disposeBrowser(createdBrowser);
          if (createdHost) createdHost.remove();
          return;
        }
        if (createdBrowser) {
          disposeBrowser(createdBrowser);
          createdBrowser = null;
        }
        if (createdHost) {
          createdHost.remove();
          createdHost = null;
        }
        browserRef.current = null;
        setInitError(getErrorMessage(initFailure, 'Could not start the genome browser.'));
        setInitStatus('error');
      }
    };

    initialize();

    return () => {
      cancelled = true;
      if (themeFrame !== null) cancelAnimationFrame(themeFrame);
      if (resizeFrame !== null) cancelAnimationFrame(resizeFrame);
      if (resizeObserver) resizeObserver.disconnect();
      if (browserRef.current === createdBrowser) browserRef.current = null;
      if (createdBrowser) disposeBrowser(createdBrowser);
      if (createdHost) createdHost.remove();
    };
  }, [retryNonce]);

  const syncLocalTracksState = () => {
    setLocalTracks(trackEntriesRef.current.map(({ id, name, format, indexFile }) => ({
      id,
      name,
      format,
      indexName: indexFile?.name,
    })));
  };

  const loadTrackFiles = async (incomingFiles) => {
    const files = Array.from(incomingFiles || []).filter((file) => file?.name);
    if (files.length === 0) return;

    const browser = browserRef.current;
    if (!browser || initStatus !== 'ready') {
      setError('The genome browser is not ready yet. Wait for it to finish loading, then try again.');
      return;
    }
    if (operationRef.current) return;

    const operation = { type: 'tracks', browser };
    operationRef.current = operation;
    setIsLoadingTracks(true);
    setError('');

    try {
      const filesByLowerName = new Map();
      for (const file of files) filesByLowerName.set(file.name.toLowerCase(), file);

      const trackFiles = files.filter((file) => !INDEX_FILE_PATTERN.test(file.name));
      if (trackFiles.length === 0) {
        setError('Index files were selected on their own. Select the BAM, CRAM, or compressed VCF/BED together with its .bai, .crai, .tbi, or .csi index.');
        return;
      }

      const failures = [];
      let addedCount = 0;

      for (const file of trackFiles) {
        if (browserRef.current !== browser) return;
        const indexFile = file.indexFile || findIndexFile(file, filesByLowerName);
        const trackConfig = { url: file.url || file, name: file.name };
        if (indexFile) trackConfig.indexURL = indexFile.url || indexFile;

        try {
          const track = await browser.loadTrack(trackConfig);
          if (browserRef.current !== browser) {
            if (track) {
              try { browser.removeTrack?.(track); } catch (removeError) { /* browser is already being disposed */ }
            }
            return;
          }
          if (!track) throw new Error('IGV did not create a track for this file.');

          const entry = {
            id: `local-track-${++trackIdRef.current}`,
            name: file.name,
            file,
            indexFile,
            format: getFormatLabel(file.name),
            track,
          };
          trackEntriesRef.current = [...trackEntriesRef.current, entry];
          syncLocalTracksState();
          addedCount += 1;
        } catch (trackError) {
          failures.push(getTrackFailureMessage(file.name, trackError));
        }
      }

      if (failures.length > 0) {
        const heading = failures.length === 1 ? 'Could not load 1 track:' : `Could not load ${failures.length} tracks:`;
        setError(`${heading}\n${failures.join('\n')}`);
      } else if (addedCount > 0) {
        setError('');
      }

      if (addedCount > 0 && browserRef.current === browser) {
        try { await browser.visibilityChange?.(); } catch (layoutError) { /* non-fatal */ }
      }
    } finally {
      if (operationRef.current === operation) operationRef.current = null;
      if (browserRef.current === browser) setIsLoadingTracks(false);
    }
  };

  const handleTrackFiles = (event) => {
    const files = Array.from(event.target.files || []);
    event.target.value = '';
    if (files.length > 0) void loadTrackFiles(files);
  };

  const refreshAppResults = async () => {
    if (!window.electronAPI?.listIgvWorkspaceResults) {
      setAppResultsError('App Results are available in the desktop app.');
      return;
    }
    setAppResultsLoading(true);
    setAppResultsError('');
    try {
      const response = await window.electronAPI.listIgvWorkspaceResults();
      if (!response?.success) throw new Error(response?.error || 'Could not scan app results.');
      setAppResults(Array.isArray(response.results) ? response.results : []);
      setAppResultsRoot(response.rootName || 'Workspace');
    } catch (resultsError) {
      setAppResultsError(resultsError?.message || 'Could not scan app results.');
    } finally {
      setAppResultsLoading(false);
    }
  };

  const toggleAppResults = () => {
    const opening = !appResultsOpen;
    setAppResultsOpen(opening);
    if (opening) void refreshAppResults();
  };

  const loadAppResult = (result) => {
    setAppResultsOpen(false);
    void loadTrackFiles([{
      name: result.name,
      url: result.url,
      indexFile: result.indexUrl ? { name: result.indexName, url: result.indexUrl } : null,
    }]);
  };

  const handleRemoveTrack = (trackId) => {
    const entry = trackEntriesRef.current.find((item) => item.id === trackId);
    if (!entry) return;

    trackEntriesRef.current = trackEntriesRef.current.filter((item) => item.id !== trackId);
    syncLocalTracksState();

    const browser = browserRef.current;
    if (browser && entry.track) {
      try {
        browser.removeTrack?.(entry.track);
      } catch (removeError) {
        console.warn('Could not remove track:', removeError);
      }
    }
  };

  const loadGenomeSelection = async (nextGenome, genomeConfig = nextGenome, nextLocalGenome = null) => {
    if (!nextGenome) return;
    const previousGenome = genomeRef.current;
    const previousGenomeConfig = activeGenomeConfigRef.current;
    const previousLocalGenomeOption = localGenomeOption;
    if (nextGenome === previousGenome && genomeConfig === previousGenomeConfig && initStatus !== 'error') return;

    if (initStatus === 'error') {
      genomeRef.current = nextGenome;
      activeGenomeConfigRef.current = genomeConfig;
      setGenome(nextGenome);
      if (nextLocalGenome) setLocalGenomeOption(nextLocalGenome);
      setRetryNonce((value) => value + 1);
      return;
    }

    const browser = browserRef.current;
    if (!browser || operationRef.current) return;

    const operation = { type: 'genome', browser };
    operationRef.current = operation;
    genomeRef.current = nextGenome;
    activeGenomeConfigRef.current = genomeConfig;
    setGenome(nextGenome);
    if (nextLocalGenome) setLocalGenomeOption(nextLocalGenome);
    setGenomeLoading(true);
    setError('');

    try {
      await browser.loadGenome(genomeConfig);
      if (browserRef.current !== browser) return;

      const previousEntries = trackEntriesRef.current;
      trackEntriesRef.current = [];

      if (previousEntries.length > 0) {
        const restoredEntries = [];
        const restoreFailures = [];
        for (const entry of previousEntries) {
          if (browserRef.current !== browser) return;
          const trackConfig = { url: entry.file?.url || entry.file, name: entry.name };
          if (entry.indexFile) trackConfig.indexURL = entry.indexFile.url || entry.indexFile;

          try {
            const track = await browser.loadTrack(trackConfig);
            if (browserRef.current !== browser) {
              if (track) {
                try { browser.removeTrack?.(track); } catch (removeError) { /* browser is already being disposed */ }
              }
              return;
            }
            if (!track) throw new Error('IGV did not create a track for this file.');

            restoredEntries.push({ ...entry, track });
          } catch (restoreError) {
            restoreFailures.push(getTrackFailureMessage(entry.name, restoreError));
          }
        }

        if (browserRef.current !== browser) return;
        trackEntriesRef.current = restoredEntries;
        syncLocalTracksState();

        if (restoreFailures.length > 0) {
          setError(`Genome ${nextGenome} loaded, but some local tracks could not be restored:\n${restoreFailures.join('\n')}`);
        }
      } else {
        syncLocalTracksState();
      }

      try { await browser.visibilityChange?.(); } catch (layoutError) { /* non-fatal */ }
    } catch (loadError) {
      if (browserRef.current === browser) {
        genomeRef.current = previousGenome;
        activeGenomeConfigRef.current = previousGenomeConfig;
        setGenome(previousGenome);
        setLocalGenomeOption(previousLocalGenomeOption);
        setError(`Could not load genome ${nextGenome}: ${getErrorMessage(loadError, 'Genome load failed.')}`);
      }
    } finally {
      if (operationRef.current === operation) operationRef.current = null;
      if (browserRef.current === browser) setGenomeLoading(false);
    }
  };

  const handleGenomeChange = (event) => {
    const nextGenome = event.target.value;
    if (nextGenome === '__load_local_reference__') {
      event.target.value = genome;
      localGenomeInputRef.current?.click();
      return;
    }
    if (!nextGenome) return;
    if (localGenomeOption?.id === nextGenome) {
      void loadGenomeSelection(nextGenome, localGenomeOption.reference, localGenomeOption);
      return;
    }
    void loadGenomeSelection(nextGenome, nextGenome);
  };

  const handleLocalGenomeFiles = (event) => {
    const files = Array.from(event.target.files || []);
    event.target.value = '';
    if (files.length === 0) return;

    const fasta = files.find((file) => /\.(fa|fasta|fna|fas)(\.gz)?$/i.test(file.name));
    const twoBit = files.find((file) => /\.2bit$/i.test(file.name));
    const sequenceFile = fasta || twoBit;
    if (!sequenceFile) {
      setError('Select a FASTA (.fa/.fasta) or UCSC .2bit reference file. You can also select its .fai/.gzi indexes and a GTF/GFF annotation file.');
      return;
    }

    const filesByLowerName = new Map(files.map((file) => [file.name.toLowerCase(), file]));
    const sequenceName = sequenceFile.name.toLowerCase();
    const indexFile = fasta
      ? filesByLowerName.get(`${sequenceName}.fai`)
        || filesByLowerName.get(`${sequenceName.replace(/\.gz$/i, '')}.fai`)
      : null;
    const compressedIndexFile = fasta && /\.gz$/i.test(sequenceName)
      ? filesByLowerName.get(`${sequenceName}.gzi`)
        || filesByLowerName.get(`${sequenceName.replace(/\.gz$/i, '')}.gzi`)
      : null;
    const annotationFiles = files.filter((file) => /\.(gtf|gff|gff3|bed)(\.gz)?$/i.test(file.name));
    const localId = `local_${sequenceFile.name.replace(/[^A-Za-z0-9_]+/g, '_').slice(0, 60)}`;
    const reference = {
      id: localId,
      name: sequenceFile.name,
      ...(twoBit ? { twoBitURL: twoBit } : { fastaURL: fasta }),
      ...(indexFile ? { indexURL: indexFile } : {}),
      ...(compressedIndexFile ? { compressedIndexURL: compressedIndexFile } : {}),
      ...(annotationFiles.length > 0 ? {
        tracks: annotationFiles.map((file) => ({
          name: file.name,
          url: file,
          format: file.name.toLowerCase().match(/\.(gtf|gff3?|bed)(?:\.gz)?$/)?.[1],
          indexed: false,
        })),
      } : {}),
    };
    const localOption = { id: localId, name: sequenceFile.name, reference };
    const largeFastaWithoutIndex = Boolean(fasta && !indexFile && sequenceFile.size > 10 * 1024 * 1024);
    void loadGenomeSelection(localId, reference, localOption).then(() => {
      if (largeFastaWithoutIndex && activeGenomeConfigRef.current === reference) {
        setError('No matching .fai index was selected. A large FASTA may take a long time to load; select its .fai file with the FASTA for better performance.');
      }
    });
  };

  const dragEventHasFiles = (event) => Array.from(event.dataTransfer?.types || []).includes('Files');

  const handleDragEnter = (event) => {
    if (!dragEventHasFiles(event)) return;
    event.preventDefault();
    dragDepthRef.current += 1;
    if (initStatus === 'ready' && !operationRef.current) setIsDragOver(true);
  };

  const handleDragOver = (event) => {
    if (!dragEventHasFiles(event)) return;
    event.preventDefault();
    if (initStatus === 'ready' && !operationRef.current) {
      event.dataTransfer.dropEffect = 'copy';
    } else if (event.dataTransfer) {
      event.dataTransfer.dropEffect = 'none';
    }
  };

  const handleDragLeave = (event) => {
    if (!dragEventHasFiles(event)) return;
    dragDepthRef.current = Math.max(0, dragDepthRef.current - 1);
    if (dragDepthRef.current === 0) setIsDragOver(false);
  };

  const handleDrop = (event) => {
    if (!event.dataTransfer) return;
    event.preventDefault();
    dragDepthRef.current = 0;
    setIsDragOver(false);
    const files = Array.from(event.dataTransfer.files || []);
    if (files.length > 0) void loadTrackFiles(files);
  };

  const canAddTracks = initStatus === 'ready' && !genomeLoading && !isLoadingTracks;
  const genomeSelectDisabled = initStatus === 'loading' || genomeLoading || isLoadingTracks;

  let statusLabel = 'Ready';
  let statusDotClass = 'bg-[#3fb950]';
  if (initStatus === 'loading') {
    statusLabel = 'Starting…';
    statusDotClass = 'bg-[#3794ff] animate-pulse';
  } else if (initStatus === 'error') {
    statusLabel = 'Unavailable';
    statusDotClass = 'bg-[#f14c4c]';
  } else if (genomeLoading) {
    statusLabel = 'Loading genome…';
    statusDotClass = 'bg-[#3794ff] animate-pulse';
  } else if (isLoadingTracks) {
    statusLabel = 'Loading tracks…';
    statusDotClass = 'bg-[#3794ff] animate-pulse';
  }

  return (
    <section
      className="genome-browser-panel relative flex h-full min-h-0 flex-col overflow-hidden bg-[#1f1f1f] text-[#cccccc]"
      onDragEnter={handleDragEnter}
      onDragOver={handleDragOver}
      onDragLeave={handleDragLeave}
      onDrop={handleDrop}
    >
      <div className="gb-toolbar flex shrink-0 flex-wrap items-center gap-x-3 gap-y-2 border-b border-[#2b2b2b] bg-[#181818] px-3 py-1.5">
        <label className="flex min-w-0 items-center gap-2">
          <span className="shrink-0 text-[10px] font-semibold uppercase tracking-[0.14em] text-[#8b8b8b]">Genome</span>
          <span className="relative inline-flex">
            <select
              value={genome}
              onChange={handleGenomeChange}
              disabled={genomeSelectDisabled}
              aria-label="Reference genome"
              style={{ colorScheme: 'dark' }}
              className="gb-select h-7 min-w-[9.5rem] appearance-none rounded-md border-0 bg-transparent pl-2.5 pr-7 text-[11px] font-medium text-[#cccccc] outline-none ring-0 transition-colors hover:bg-[#252526] focus-visible:bg-[#252526] focus-visible:ring-0 disabled:cursor-not-allowed disabled:opacity-50"
            >
              {localGenomeOption && (
                <option value={localGenomeOption.id}>Local · {localGenomeOption.name}</option>
              )}
              {GENOMES.map((item) => <option key={item.id} value={item.id}>{item.label}</option>)}
              <option value="__load_local_reference__">Load local reference…</option>
            </select>
            <ChevronDown size={12} className="pointer-events-none absolute right-2 top-1/2 -translate-y-1/2 text-[#8b8b8b]" />
          </span>
        </label>

        <input
          ref={localGenomeInputRef}
          type="file"
          multiple
          className="hidden"
          accept=".fa,.fasta,.fna,.fas,.fa.gz,.fasta.gz,.fna.gz,.fas.gz,.2bit,.fai,.gzi,.gtf,.gtf.gz,.gff,.gff.gz,.gff3,.gff3.gz,.bed,.bed.gz"
          onChange={handleLocalGenomeFiles}
        />

        <input
          ref={fileInputRef}
          type="file"
          multiple
          className="hidden"
          accept={TRACK_ACCEPT}
          onChange={handleTrackFiles}
        />
        <button
          type="button"
          onClick={() => fileInputRef.current?.click()}
          disabled={!canAddTracks}
          title="Add local tracks (BAM, CRAM, VCF, BED, GTF/GFF, BigWig, BigBed, WIG, SEG, MAF, Hi-C…)"
          className="gb-button inline-flex h-7 items-center gap-1.5 rounded-md border border-[#2e2e2e] bg-[#1f1f1f] px-2.5 text-[11px] font-medium text-[#cccccc] transition-colors hover:border-[#3c3c3c] hover:bg-[#252526] hover:text-white disabled:cursor-not-allowed disabled:opacity-50 disabled:hover:border-[#2e2e2e] disabled:hover:bg-[#1f1f1f]"
        >
          {isLoadingTracks
            ? <Loader2 size={12} className="animate-spin text-[#3794ff]" />
            : <Upload size={12} className="text-[#8b8b8b]" />}
          {isLoadingTracks ? 'Loading tracks…' : 'Add local tracks'}
        </button>

        <div className="relative">
          <button
            type="button"
            onClick={() => void toggleAppResults()}
            disabled={!canAddTracks}
            title="Browse IGV-compatible files in the app workspace"
            aria-expanded={appResultsOpen}
            className="gb-button inline-flex h-7 items-center gap-1.5 rounded-md border border-[#2e2e2e] bg-[#1f1f1f] px-2.5 text-[11px] font-medium text-[#cccccc] transition-colors hover:border-[#3c3c3c] hover:bg-[#252526] hover:text-white disabled:cursor-not-allowed disabled:opacity-50"
          >
            <FolderOpen size={12} className="text-[#8b8b8b]" />
            App Results
          </button>
          {appResultsOpen && (
            <div className="absolute left-0 top-[calc(100%+6px)] z-[700] w-[min(420px,calc(100vw-32px))] overflow-hidden rounded-lg border border-[#333333] bg-[#202020] shadow-2xl">
              <div className="flex items-center justify-between border-b border-[#303030] px-3 py-2">
                <div className="min-w-0">
                  <div className="text-[11px] font-semibold text-[#e2e2e2]">App Results</div>
                  <div className="truncate text-[10px] text-[#858585]">IGV tracks in {appResultsRoot}</div>
                </div>
                <button type="button" aria-label="Close App Results" onClick={() => setAppResultsOpen(false)} className="rounded p-1 text-[#858585] hover:bg-[#2b2b2b] hover:text-white"><X size={13} /></button>
              </div>
              <div className="max-h-[min(55vh,420px)] overflow-y-auto p-1.5">
                {appResultsLoading ? (
                  <div className="flex items-center gap-2 px-2 py-4 text-[11px] text-[#999999]"><Loader2 size={13} className="animate-spin text-[#3794ff]" /> Scanning workspace…</div>
                ) : appResultsError ? (
                  <div className="px-2 py-3 text-[11px] text-[#e0a0a0]">{appResultsError}</div>
                ) : appResults.length === 0 ? (
                  <div className="px-2 py-4 text-[11px] text-[#999999]">No IGV-compatible files found in the app workspace.</div>
                ) : Object.entries(appResults.reduce((groups, result) => {
                  (groups[result.group] ||= []).push(result);
                  return groups;
                }, {})).map(([group, results]) => (
                  <div key={group} className="mb-1 last:mb-0">
                    <div className="truncate px-2 pb-1 pt-1.5 text-[9px] font-semibold uppercase tracking-[0.12em] text-[#777777]" title={group}>{group}</div>
                    {results.map((result) => (
                      <button key={result.relativePath} type="button" onClick={() => loadAppResult(result)} className="flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left hover:bg-[#2b2b2b]">
                        <span className="shrink-0 rounded bg-[#303030] px-1.5 py-0.5 text-[9px] font-medium text-[#b8cce4]">{getFormatLabel(result.name)}</span>
                        <span className="min-w-0 flex-1 truncate text-[11px] text-[#d0d0d0]" title={result.relativePath}>{result.name}</span>
                        {result.indexName && <span className="shrink-0 text-[9px] text-[#777777]">indexed</span>}
                      </button>
                    ))}
                  </div>
                ))}
              </div>
              <div className="flex items-center justify-between border-t border-[#303030] px-3 py-1.5">
                <span className="text-[9px] text-[#777777]">BAM · CRAM · VCF · BED · GTF/GFF · BigWig</span>
                <button type="button" onClick={() => void refreshAppResults()} className="text-[10px] text-[#8cbcff] hover:text-white">Refresh</button>
              </div>
            </div>
          )}
        </div>

        <div className="ml-auto flex items-center gap-1.5 text-[10px] text-[#8b8b8b]" aria-live="polite">
          <span className={`h-1.5 w-1.5 shrink-0 rounded-full ${statusDotClass}`} />
          <span>{statusLabel}</span>
        </div>
      </div>

      {localTracks.length > 0 && (
        <div className="gb-tracks-bar flex max-h-[4.4rem] shrink-0 items-start gap-2 overflow-y-auto border-b border-[#252525] bg-[#181818] px-3 py-1.5">
          <span className="shrink-0 pt-1 text-[10px] font-semibold uppercase tracking-[0.12em] text-[#6b6b6b]">Tracks</span>
          <div className="flex min-w-0 flex-wrap items-center gap-1.5">
            {localTracks.map((track) => (
              <span
                key={track.id}
                title={`${track.name}${track.indexName ? ` · index: ${track.indexName}` : ''}`}
                className="gb-chip inline-flex max-w-[280px] items-center gap-1.5 rounded-md border border-[#2e2e2e] bg-[#1f1f1f] py-1 pl-1.5 pr-1 text-[10.5px] text-[#c8c8c8]"
              >
                <span className="gb-chip-format shrink-0 rounded bg-[#252526] px-1 py-px text-[9px] font-semibold uppercase tracking-wide text-[#4daafc]">
                  {track.format}
                </span>
                <span className="truncate">{track.name}</span>
                <button
                  type="button"
                  onClick={() => handleRemoveTrack(track.id)}
                  disabled={genomeLoading || initStatus !== 'ready'}
                  title={`Remove ${track.name}`}
                  aria-label={`Remove ${track.name}`}
                  className="gb-icon-button ml-0.5 inline-flex h-4 w-4 shrink-0 items-center justify-center rounded text-[#8b8b8b] transition-colors hover:bg-[#2a2d2e] hover:text-white disabled:cursor-not-allowed disabled:opacity-40"
                >
                  <X size={10} />
                </button>
              </span>
            ))}
          </div>
        </div>
      )}

      {error && (
        <div role="alert" className="gb-error-banner flex shrink-0 items-start gap-2 border-b border-[#3c2a2a] bg-[#211a1a] px-3 py-2 text-[11px] leading-relaxed text-[#e0a8a8]">
          <AlertCircle size={13} className="mt-0.5 shrink-0 text-[#f48771]" />
          <div className="min-w-0 flex-1 whitespace-pre-wrap break-words">{error}</div>
          <button
            type="button"
            onClick={() => setError('')}
            title="Dismiss error"
            aria-label="Dismiss error"
            className="gb-icon-button gb-icon-button-danger inline-flex h-4 w-4 shrink-0 items-center justify-center rounded text-[#a98c8c] transition-colors hover:bg-[#3a2626] hover:text-white"
          >
            <X size={11} />
          </button>
        </div>
      )}

      <div className="relative min-h-0 flex-1 overflow-hidden bg-[#1f1f1f]">
        <div ref={stageRef} className="igv-browser-host absolute inset-0 overflow-hidden" />

        {initStatus === 'loading' && (
          <div className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-3 bg-[#1f1f1f] px-6 text-center">
            <div className="flex items-center gap-2 text-xs text-[#cccccc]">
              <Loader2 size={15} className="animate-spin text-[#3794ff]" />
              Starting genome browser…
            </div>
            <p className="max-w-sm text-[11px] leading-relaxed text-[#8b8b8b]">
              Loading reference genome data. Remote genomes can take a moment on first open.
            </p>
          </div>
        )}

        {initStatus === 'error' && (
          <div className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-3 bg-[#1f1f1f] px-6 text-center">
            <div className="gb-state-icon flex h-10 w-10 items-center justify-center rounded-full border border-[#3c2a2a] bg-[#211a1a] text-[#f48771]">
              <AlertCircle size={18} />
            </div>
            <div className="text-xs font-semibold text-[#e4e4e4]">Genome browser could not start</div>
            <p className="max-w-md whitespace-pre-wrap break-words text-[11px] leading-relaxed text-[#9d9d9d]">
              {initError || 'Could not load the reference genome.'}
            </p>
            <button
              type="button"
              onClick={() => setRetryNonce((value) => value + 1)}
              className="gb-button mt-1 inline-flex h-7 items-center gap-1.5 rounded-md border border-[#2e2e2e] bg-[#1f1f1f] px-3 text-[11px] font-medium text-[#cccccc] transition-colors hover:border-[#3c3c3c] hover:bg-[#252526] hover:text-white"
            >
              <RefreshCw size={12} />
              Retry
            </button>
            <p className="max-w-sm text-[10px] leading-relaxed text-[#6b6b6b]">
              You can also choose another reference genome above and it will retry automatically.
            </p>
          </div>
        )}

        {initStatus === 'ready' && localTracks.length === 0 && !isDragOver && (
          <div className="gb-drop-hint pointer-events-none absolute bottom-3 left-1/2 z-[5] max-w-[calc(100%-2rem)] -translate-x-1/2 rounded-md border border-[#2e2e2e] bg-[#181818]/95 px-3 py-1.5 text-center text-[10px] text-[#8b8b8b] shadow-[0_8px_24px_rgba(0,0,0,0.35)] backdrop-blur">
            Drop BAM · VCF · BED · GTF · BigWig files here, or use “Add local tracks”
          </div>
        )}

        {isDragOver && (
          <div className="gb-drop-overlay pointer-events-none absolute inset-2 z-20 flex flex-col items-center justify-center gap-2 rounded-lg border-2 border-dashed border-[#3794ff]/60 bg-[#181818]/90 px-6 text-center backdrop-blur-sm">
            <Upload size={20} className="text-[#3794ff]" />
            <div className="text-xs font-semibold text-[#e4e4e4]">Drop to add tracks</div>
            <div className="text-[10px] text-[#8b8b8b]">
              BAM (+ .bai), CRAM (+ .crai), VCF (+ .tbi), BED, GTF/GFF, BigWig, BigBed and more
            </div>
          </div>
        )}
      </div>
    </section>
  );
}
