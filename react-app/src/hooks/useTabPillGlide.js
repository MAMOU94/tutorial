import { useCallback, useEffect, useLayoutEffect, useRef } from 'react';

const PILL_TARGET_SELECTOR = '[data-tab-pill-key]';

const isDisabledPillTarget = (target) => {
  if (!target) return true;
  if (target.disabled) return true;
  return target.getAttribute('aria-disabled') === 'true';
};

/**
 * Renders a single background "pill" that glides between elements marked with
 * `data-tab-pill-key` only when `activeKey` changes (e.g. tapping a tool or mode).
 */
export default function useTabPillGlide(activeKey) {
  const containerRef = useRef(null);
  const pillRef = useRef(null);
  const activeKeyRef = useRef(activeKey || '');
  const activeTargetRef = useRef(null);
  const hasPlacedRef = useRef(false);
  const isVisibleRef = useRef(false);

  const findTarget = useCallback((key) => {
    const container = containerRef.current;
    if (!container || !key) return null;
    const targets = container.querySelectorAll(PILL_TARGET_SELECTOR);
    for (let index = 0; index < targets.length; index += 1) {
      const target = targets[index];
      if (target.getAttribute('data-tab-pill-key') === key) return target;
    }
    return null;
  }, []);

  const hidePill = useCallback(() => {
    const pill = pillRef.current;
    if (!pill) return;
    pill.style.opacity = '0';
    isVisibleRef.current = false;
  }, []);

  const placePillAt = useCallback((target, { immediate = false } = {}) => {
    const container = containerRef.current;
    const pill = pillRef.current;
    if (!container || !pill) return;
    if (!target || !target.isConnected) {
      hidePill();
      return;
    }
    const containerRect = container.getBoundingClientRect();
    const targetRect = target.getBoundingClientRect();
    if (targetRect.width <= 0 || targetRect.height <= 0) {
      hidePill();
      return;
    }

    // Hide the pill when its target is scrolled out of a clipping ancestor
    // (for example the scrollable tool list inside the sidebar).
    let ancestor = target.parentElement;
    while (ancestor && ancestor !== container) {
      const ancestorStyle = window.getComputedStyle(ancestor);
      const clipX = /(auto|scroll|hidden|clip)/.test(ancestorStyle.overflowX);
      const clipY = /(auto|scroll|hidden|clip)/.test(ancestorStyle.overflowY);
      if (clipX || clipY) {
        const clipRect = ancestor.getBoundingClientRect();
        if (clipX && (targetRect.left < clipRect.left - 0.5 || targetRect.right > clipRect.right + 0.5)) {
          hidePill();
          return;
        }
        if (clipY && (targetRect.top < clipRect.top - 0.5 || targetRect.bottom > clipRect.bottom + 0.5)) {
          hidePill();
          return;
        }
      }
      ancestor = ancestor.parentElement;
    }

    const width = target.offsetWidth || targetRect.width;
    const height = target.offsetHeight || targetRect.height;
    const x = targetRect.left - containerRect.left + (targetRect.width - width) / 2;
    const y = targetRect.top - containerRect.top + (targetRect.height - height) / 2;

    if (immediate || !hasPlacedRef.current) {
      const previousTransition = pill.style.transition;
      pill.style.transition = 'none';
      pill.style.width = `${width}px`;
      pill.style.height = `${height}px`;
      pill.style.transform = `translate3d(${x}px, ${y}px, 0)`;
      // Flush placement before restoring transition so the pill fades in at
      // the target instead of sliding from (0,0) or a stale hidden position.
      void pill.offsetWidth;
      pill.style.transition = previousTransition;
      pill.style.opacity = '1';
      hasPlacedRef.current = true;
      isVisibleRef.current = true;
      return;
    }

    pill.style.width = `${width}px`;
    pill.style.height = `${height}px`;
    pill.style.transform = `translate3d(${x}px, ${y}px, 0)`;
    pill.style.opacity = '1';
    isVisibleRef.current = true;
  }, [hidePill]);

  useLayoutEffect(() => {
    activeKeyRef.current = activeKey || '';
    const target = findTarget(activeKeyRef.current);
    activeTargetRef.current = target;
    placePillAt(target, { immediate: !hasPlacedRef.current });
  }, [activeKey, findTarget, placePillAt]);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return undefined;

    const handleViewportChange = () => {
      const activeTarget = findTarget(activeKeyRef.current);
      activeTargetRef.current = activeTarget;
      placePillAt(activeTarget, { immediate: true });
    };

    container.addEventListener('scroll', handleViewportChange, true);
    window.addEventListener('resize', handleViewportChange);

    let resizeObserver = null;
    if (typeof ResizeObserver !== 'undefined') {
      resizeObserver = new ResizeObserver(() => {
        const activeTarget = findTarget(activeKeyRef.current);
        activeTargetRef.current = activeTarget;
        placePillAt(activeTarget, { immediate: false });
      });
      resizeObserver.observe(container);
      container.querySelectorAll(PILL_TARGET_SELECTOR).forEach((target) => resizeObserver.observe(target));
    }

    return () => {
      container.removeEventListener('scroll', handleViewportChange, true);
      window.removeEventListener('resize', handleViewportChange);
      if (resizeObserver) resizeObserver.disconnect();
    };
  }, [placePillAt, findTarget]);

  return { containerRef, pillRef };
}
