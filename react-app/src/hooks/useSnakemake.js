import { useCallback, useEffect, useState } from 'react';

export default function useSnakemake() {
  const [snakemakeStatus, setSnakemakeStatus] = useState(null);
  const [isSnakemakeChecking, setIsSnakemakeChecking] = useState(false);
  const [snakemakeWorkflows, setSnakemakeWorkflows] = useState([]);
  const [isSnakemakeMenuOpen, setIsSnakemakeMenuOpen] = useState(false);
  const [isSnakemakeListLoading, setIsSnakemakeListLoading] = useState(false);

  const checkSnakemake = useCallback(async () => {
    if (!window.electronAPI?.runTerminalCmd) {
      setSnakemakeStatus({ found: false, version: '', error: 'Installation check unavailable.' });
      return;
    }

    setIsSnakemakeChecking(true);
    try {
      const result = await window.electronAPI.runTerminalCmd('snakemake --version 2>/dev/null');
      const version = (result?.stdout || '').trim().split(/\r?\n/)[0];
      setSnakemakeStatus({ found: Boolean(result?.success && version), version });
    } catch (error) {
      setSnakemakeStatus({ found: false, version: '', error: error?.message || 'Could not check Snakemake.' });
    } finally {
      setIsSnakemakeChecking(false);
    }
  }, []);

  const handleSnakemakeMenuToggle = useCallback(async () => {
    if (isSnakemakeMenuOpen) {
      setIsSnakemakeMenuOpen(false);
      return;
    }
    setIsSnakemakeMenuOpen(true);
    setIsSnakemakeListLoading(true);
    try {
      const response = await window.electronAPI?.getSnakemakeWorkflows?.();
      if (response?.success) {
        setSnakemakeWorkflows(Array.isArray(response.workflows) ? response.workflows : []);
        setSnakemakeStatus({
          found: Boolean(response.found),
          version: response.version || '',
          path: response.path || ''
        });
      } else {
        setSnakemakeWorkflows([]);
        setSnakemakeStatus((previous) => ({
          found: false,
          version: previous?.version || '',
          path: '',
          error: response?.error || 'Snakemake was not found.'
        }));
      }
    } catch (error) {
      setSnakemakeWorkflows([]);
      setSnakemakeStatus((previous) => ({
        found: false,
        version: previous?.version || '',
        path: '',
        error: error?.message || 'Could not list Snakemake workflows.'
      }));
    } finally {
      setIsSnakemakeListLoading(false);
    }
  }, [isSnakemakeMenuOpen]);

  const handleOpenSnakemakeWorkflow = useCallback(async (workflow) => {
    setIsSnakemakeMenuOpen(false);
    try {
      const response = await window.electronAPI?.getSnakemakeWorkflow?.(workflow?.path);
      if (!response?.success) {
        const result = { success: false, error: response?.error || 'Could not open this Snakemake workflow.' };
        window.alert(result.error);
        return result;
      }
      return response;
    } catch (error) {
      const result = { success: false, error: error?.message || 'Could not open this Snakemake workflow.' };
      window.alert(result.error);
      return result;
    }
  }, []);

  useEffect(() => {
    checkSnakemake();
  }, [checkSnakemake]);

  return {
    snakemakeStatus,
    isSnakemakeChecking,
    snakemakeWorkflows,
    isSnakemakeMenuOpen,
    isSnakemakeListLoading,
    handleSnakemakeMenuToggle,
    handleOpenSnakemakeWorkflow
  };
}
