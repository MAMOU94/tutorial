// Shared R identifier sanitizer used by the editor and AI assistant.
export const sanitizeRIdentifier = (value, fallback = '') => {
  const normalized = String(value || '')
    .trim()
    .replace(/[^A-Za-z0-9._]/g, '_')
    .replace(/^[^A-Za-z.]+/, '');
  return normalized || fallback;
};
