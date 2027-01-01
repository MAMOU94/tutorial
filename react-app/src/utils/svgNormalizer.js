// Pure-DOM SVG normalization and "cutting" utilities applied to ALL SVGs —
// both app-generated (Biostat, Omics, Advanced Mode R Cairo/svglite & Matplotlib)
// and externally uploaded (Illustrator, Inkscape, GraphPad Prism, BioRender) —
// so every element is cleanly selectable, recolorable, and movable in Combine Plots.

const SVG_NS = 'http://www.w3.org/2000/svg';
const XLINK_NS = 'http://www.w3.org/1999/xlink';

const INHERITABLE_STYLE_PROPS = new Set([
  'fill',
  'fill-opacity',
  'fill-rule',
  'stroke',
  'stroke-width',
  'stroke-opacity',
  'stroke-linecap',
  'stroke-linejoin',
  'stroke-dasharray',
  'opacity',
  'font-family',
  'font-size',
  'font-weight',
  'font-style',
  'text-anchor'
]);

const MAX_CUT_SUBPATHS = 1000;
const MAX_EXPANDED_USES = 8000;

/**
 * Parse simple CSS rule blocks from <style> tags and apply matching properties
 * directly as attributes on target SVG elements (without overwriting explicit inline attrs).
 */
function inlineSvgStyleRules(svgRoot) {
  const styleNodes = Array.from(svgRoot.querySelectorAll('style'));
  if (!styleNodes.length) return;

  const rules = [];
  for (const styleNode of styleNodes) {
    const css = String(styleNode.textContent || '')
      .replace(/\/\*[\s\S]*?\*\//g, '')
      .trim();
    const blockRegex = /([^{}]+)\{([^}]+)\}/g;
    let match;
    while ((match = blockRegex.exec(css)) !== null) {
      const selectorGroup = match[1].trim();
      const body = match[2].trim();
      if (!selectorGroup || selectorGroup.startsWith('@')) continue;

      const declarations = [];
      for (const part of body.split(';')) {
        const colonIdx = part.indexOf(':');
        if (colonIdx === -1) continue;
        const prop = part.slice(0, colonIdx).trim().toLowerCase();
        const val = part.slice(colonIdx + 1).replace(/!important/gi, '').trim();
        if (prop && val && INHERITABLE_STYLE_PROPS.has(prop)) {
          declarations.push([prop, val]);
        }
      }
      if (!declarations.length) continue;

      for (const rawSel of selectorGroup.split(',')) {
        const selector = rawSel.trim();
        if (!selector) continue;
        rules.push({ selector, declarations });
      }
    }
  }

  for (const rule of rules) {
    let matches = [];
    try {
      matches = Array.from(svgRoot.querySelectorAll(rule.selector));
    } catch {
      continue;
    }
    for (const el of matches) {
      for (const [prop, val] of rule.declarations) {
        if (!el.hasAttribute(prop) && !el.style?.[prop]) {
          el.setAttribute(prop, val);
        }
      }
    }
  }
}

/**
 * Expand <use href="#id"> / <use xlink:href="#id"> references into concrete
 * cloned elements (skipping huge glyph clouds safely) so each item is editable.
 */
function expandUseElements(svgRoot) {
  // First mark Cairo-style text/word groups (<g> containing 2+ glyph <use> elements)
  // and explicit legend groups (id/class matching /legend/i) so clicking any letter
  // or legend symbol selects, moves, resizes, or recolors the whole unit cleanly.
  const groups = Array.from(svgRoot.querySelectorAll('g'));
  for (const group of groups) {
    if (group.closest('defs, clipPath, mask, pattern, marker')) continue;
    const idOrClass = `${group.getAttribute('id') || ''} ${group.getAttribute('class') || ''}`;
    if (/legend/i.test(idOrClass) && group.children.length > 0 && group.children.length <= 24) {
      group.setAttribute('data-ngr-group', 'true');
      continue;
    }
    const directUses = Array.from(group.children).filter((child) => {
      if (String(child.tagName || '').toLowerCase() !== 'use') return false;
      const href = child.getAttribute('href') || child.getAttributeNS(XLINK_NS, 'href') || '';
      return /^#glyph/i.test(href);
    });
    if (directUses.length >= 2) {
      group.setAttribute('data-ngr-group', 'true');
    }
  }

  const uses = Array.from(svgRoot.querySelectorAll('use'));
  if (!uses.length) return;

  let expandedCount = 0;
  for (const useEl of uses) {
    if (expandedCount >= MAX_EXPANDED_USES) break;
    // Leave glyph <use> inside a marked word group intact so the whole label moves/recolors together.
    if (useEl.parentElement?.getAttribute?.('data-ngr-group') === 'true') continue;
    const rawHref = useEl.getAttribute('href') || useEl.getAttributeNS(XLINK_NS, 'href') || '';
    if (!rawHref.startsWith('#')) continue;
    const targetId = rawHref.slice(1);
    if (!targetId) continue;

    // Avoid querySelector with unescaped CSS IDs.
    const refEl = svgRoot.getElementById?.(targetId) || Array.from(svgRoot.querySelectorAll('[id]')).find((n) => n.id === targetId);
    if (!refEl) continue;

    const parent = useEl.parentNode;
    if (!parent) continue;

    const x = parseFloat(useEl.getAttribute('x') || '0') || 0;
    const y = parseFloat(useEl.getAttribute('y') || '0') || 0;
    const existingTransform = String(useEl.getAttribute('transform') || '').trim();
    const translatePart = x !== 0 || y !== 0 ? `translate(${x}, ${y})` : '';
    const combinedTransform = [existingTransform, translatePart].filter(Boolean).join(' ');

    const clone = document.createElementNS(SVG_NS, 'g');
    if (combinedTransform) clone.setAttribute('transform', combinedTransform);
    for (const attr of Array.from(useEl.attributes)) {
      const name = attr.name.toLowerCase();
      if (name === 'href' || name === 'xlink:href' || name === 'x' || name === 'y' || name === 'transform' || name === 'id') continue;
      clone.setAttribute(attr.name, attr.value);
    }

    const refClone = refEl.cloneNode(true);
    refClone.removeAttribute?.('id');
    // Unwrap <symbol> so it renders inside normal <g>
    if (String(refClone.tagName || '').toLowerCase() === 'symbol') {
      while (refClone.firstChild) clone.appendChild(refClone.firstChild);
    } else {
      clone.appendChild(refClone);
    }

    parent.replaceChild(clone, useEl);
    expandedCount += 1;
  }
}

/**
 * Split a compound SVG path `d` string into separate standalone subpath `d` strings
 * on every top-level `M`/`m` command. Relative `m` commands are promoted to absolute `M`
 * using the tracked current point so every cut subpath stays at its exact original location.
 */
export function splitCompoundPathData(dString) {
  const src = String(dString || '').trim();
  if (!src) return [];

  const cmdRegex = /([MmZzLlHhVvCcSsQqTtAa])([^MmZzLlHhVvCcSsQqTtAa]*)/g;
  const segments = [];
  let match;
  while ((match = cmdRegex.exec(src)) !== null) {
    const cmd = match[1];
    const nums = (match[2].match(/[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?/g) || []).map(Number);
    segments.push({ cmd, nums });
  }
  if (segments.length <= 1) return [src];

  const subpaths = [];
  let current = [];
  let curX = 0;
  let curY = 0;
  let startX = 0;
  let startY = 0;

  const flush = () => {
    if (current.length) {
      subpaths.push(current.join(' ').trim());
      current = [];
    }
  };

  for (const { cmd, nums } of segments) {
    if (cmd === 'M' || cmd === 'm') {
      flush();
      const isRel = cmd === 'm';
      if (nums.length >= 2) {
        const mx = isRel ? curX + nums[0] : nums[0];
        const my = isRel ? curY + nums[1] : nums[1];
        curX = mx;
        curY = my;
        startX = mx;
        startY = my;
        current.push(`M ${mx} ${my}`);
        // Subsequent coordinate pairs after M/m are implicit L/l commands.
        if (nums.length > 2) {
          const rest = [];
          for (let i = 2; i + 1 < nums.length; i += 2) {
            curX = isRel ? curX + nums[i] : nums[i];
            curY = isRel ? curY + nums[i + 1] : nums[i + 1];
            rest.push(`${curX} ${curY}`);
          }
          if (rest.length) current.push(`L ${rest.join(' ')}`);
        }
      }
      continue;
    }

    current.push(nums.length ? `${cmd} ${nums.join(' ')}` : cmd);

    // Track current point so a following relative `m` converts accurately.
    switch (cmd) {
      case 'Z':
      case 'z':
        curX = startX;
        curY = startY;
        break;
      case 'L':
      case 'T':
        for (let i = 0; i + 1 < nums.length; i += 2) {
          curX = nums[i];
          curY = nums[i + 1];
        }
        break;
      case 'l':
      case 't':
        for (let i = 0; i + 1 < nums.length; i += 2) {
          curX += nums[i];
          curY += nums[i + 1];
        }
        break;
      case 'H':
        if (nums.length) curX = nums[nums.length - 1];
        break;
      case 'h':
        for (const n of nums) curX += n;
        break;
      case 'V':
        if (nums.length) curY = nums[nums.length - 1];
        break;
      case 'v':
        for (const n of nums) curY += n;
        break;
      case 'C':
        for (let i = 0; i + 5 < nums.length; i += 6) {
          curX = nums[i + 4];
          curY = nums[i + 5];
        }
        break;
      case 'c':
        for (let i = 0; i + 5 < nums.length; i += 6) {
          curX += nums[i + 4];
          curY += nums[i + 5];
        }
        break;
      case 'S':
      case 'Q':
        for (let i = 0; i + 3 < nums.length; i += 4) {
          curX = nums[i + 2];
          curY = nums[i + 3];
        }
        break;
      case 's':
      case 'q':
        for (let i = 0; i + 3 < nums.length; i += 4) {
          curX += nums[i + 2];
          curY += nums[i + 3];
        }
        break;
      case 'A':
        for (let i = 0; i + 6 < nums.length; i += 7) {
          curX = nums[i + 5];
          curY = nums[i + 6];
        }
        break;
      case 'a':
        for (let i = 0; i + 6 < nums.length; i += 7) {
          curX += nums[i + 5];
          curY += nums[i + 6];
        }
        break;
      default:
        break;
    }
  }
  flush();
  return subpaths.length ? subpaths : [src];
}

/**
 * Cut compound <path> elements in the SVG into individually selectable <path> elements.
 * Skips paths with `fill-rule="evenodd"` or holes when unsafe, or keeps single-path intact.
 */
export function splitCompoundPathElement(pathEl) {
  if (!pathEl || String(pathEl.tagName || '').toLowerCase() !== 'path') return [];
  const d = pathEl.getAttribute('d') || '';
  const subpaths = splitCompoundPathData(d);
  if (subpaths.length <= 1 || subpaths.length > MAX_CUT_SUBPATHS) return [];

  const parent = pathEl.parentNode;
  if (!parent) return [];

  const created = [];
  for (const subD of subpaths) {
    const clone = document.createElementNS(SVG_NS, 'path');
    for (const attr of Array.from(pathEl.attributes)) {
      if (attr.name === 'd' || attr.name === 'id') continue;
      clone.setAttribute(attr.name, attr.value);
    }
    clone.setAttribute('d', subD);
    parent.insertBefore(clone, pathEl);
    created.push(clone);
  }
  parent.removeChild(pathEl);
  return created;
}

function cutAllCompoundPaths(svgRoot) {
  const paths = Array.from(svgRoot.querySelectorAll('path'));
  for (const pathEl of paths) {
    // Skip elements inside <defs>, <clipPath>, <mask>, <pattern>, <marker>.
    if (pathEl.closest('defs, clipPath, mask, pattern, marker')) continue;
    // Preserve compound paths with explicit evenodd holes (e.g. donuts / rings / letter counters).
    const fillRule = String(pathEl.getAttribute('fill-rule') || '').toLowerCase();
    if (fillRule === 'evenodd') continue;
    // Preserve multi-subpath glyph/icon paths that are very tiny or heavily styled with fill (e.g., letters).
    const d = pathEl.getAttribute('d') || '';
    const mCount = (d.match(/[Mm]/g) || []).length;
    if (mCount <= 1 || mCount > MAX_CUT_SUBPATHS) continue;
    splitCompoundPathElement(pathEl);
  }
}

/**
 * Push inheritable style attributes (fill, stroke, font-*, opacity) down from <g>
 * containers onto leaf shapes so editing a single element never fights a parent group.
 */
function propagateGroupStyles(svgRoot) {
  const groups = Array.from(svgRoot.querySelectorAll('g'));
  for (const group of groups) {
    if (group.closest('defs, clipPath, mask, pattern, marker')) continue;
    for (const attr of Array.from(group.attributes)) {
      const prop = attr.name.toLowerCase();
      if (!INHERITABLE_STYLE_PROPS.has(prop)) continue;
      for (const child of Array.from(group.children)) {
        if (!child.hasAttribute(prop)) {
          child.setAttribute(prop, attr.value);
        }
      }
      group.removeAttribute(attr.name);
    }
  }
}

/**
 * Promote inline `style="..."` declarations (e.g. from R Cairo / svglite / Matplotlib)
 * to explicit SVG presentation attributes so direct editing works uniformly.
 */
function promoteInlineStyles(svgRoot) {
  const styled = Array.from(svgRoot.querySelectorAll('[style]'));
  for (const el of styled) {
    if (el.closest('defs, clipPath, mask, pattern, marker')) continue;
    const rawStyle = String(el.getAttribute('style') || '');
    if (!rawStyle) continue;
    for (const part of rawStyle.split(';')) {
      const colonIdx = part.indexOf(':');
      if (colonIdx === -1) continue;
      const prop = part.slice(0, colonIdx).trim().toLowerCase();
      const val = part.slice(colonIdx + 1).replace(/!important/gi, '').trim();
      if (prop && val && INHERITABLE_STYLE_PROPS.has(prop) && !el.hasAttribute(prop)) {
        el.setAttribute(prop, val);
      }
    }
  }
}

/**
 * Run the full SVG cutting & normalization pipeline on ANY <svg> DOM node
 * (external uploads and internal Biostat / Omics / Advanced Mode SVGs).
 * Safe to run multiple times (idempotent).
 */
export function normalizeSvg(svgRoot) {
  if (!svgRoot || svgRoot.getAttribute('data-ngr-normalized') === 'true') return svgRoot;
  try {
    inlineSvgStyleRules(svgRoot);
    expandUseElements(svgRoot);
    promoteInlineStyles(svgRoot);
    propagateGroupStyles(svgRoot);
    cutAllCompoundPaths(svgRoot);
    svgRoot.setAttribute('data-ngr-normalized', 'true');
  } catch (err) {
    console.warn('[svgNormalizer] Normalization skipped:', err);
  }
  return svgRoot;
}

export const normalizeExternalSvg = normalizeSvg;

/**
 * Run the SVG cutting & normalization algorithm on a `data:image/svg+xml...` URL
 * and return the normalized data URL. Returns the original value if not an SVG.
 */
export function normalizeSvgDataUrl(source) {
  const safe = String(source || '').trim();
  if (!safe.toLowerCase().startsWith('data:image/svg+xml')) return source;
  const commaIdx = safe.indexOf(',');
  if (commaIdx === -1) return source;
  const header = safe.slice(0, commaIdx).toLowerCase();
  const body = safe.slice(commaIdx + 1);
  try {
    let markup = '';
    if (header.includes(';base64')) {
      const bin = atob(body);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i += 1) bytes[i] = bin.charCodeAt(i);
      markup = new TextDecoder('utf-8').decode(bytes);
    } else {
      markup = decodeURIComponent(body);
    }
    const parser = new DOMParser();
    const doc = parser.parseFromString(markup, 'image/svg+xml');
    const svg = doc.querySelector('svg');
    if (!svg || doc.querySelector('parsererror')) return source;
    normalizeSvg(svg);
    if (!svg.getAttribute('xmlns')) svg.setAttribute('xmlns', SVG_NS);
    const out = new XMLSerializer().serializeToString(svg);
    const outBytes = new TextEncoder().encode(out);
    let outBin = '';
    for (let i = 0; i < outBytes.length; i += 1) outBin += String.fromCharCode(outBytes[i]);
    return `data:image/svg+xml;base64,${btoa(outBin)}`;
  } catch {
    return source;
  }
}
