import { useCallback, useEffect, useState } from 'react';

export default function useSnakemake() {
  const [snakemakeStatus, setSnakemakeStatus] = useState(null);

  const checkSnakemake = useCallback(async () => {
    if (!window.electronAPI?.runTerminalCmd) {
      setSnakemakeStatus({ found: false, version: '', error: 'Installation check unavailable.' });
      return;
    }

    try {
      const result = await window.electronAPI.runTerminalCmd('snakemake --version 2>/dev/null');
      const version = (result?.stdout || '').trim().split(/\r?\n/)[0];
      setSnakemakeStatus({ found: Boolean(result?.success && version), version });
    } catch (error) {
      setSnakemakeStatus({ found: false, version: '', error: error?.message || 'Could not check Snakemake.' });
    }
  }, []);

  useEffect(() => {
    checkSnakemake();
  }, [checkSnakemake]);

  return snakemakeStatus;
}
