import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Database, Search, X, Loader2, PlugZap, ChevronDown, GripVertical } from 'lucide-react';

const tableLabel = (table) => [table.catalog, table.schema, table.table].filter(Boolean).join('.');
const databaseSystems = {
  mysql: { label: 'MySQL', driver: 'MySQL ODBC 8.0 Unicode Driver' },
  mariadb: { label: 'MariaDB', driver: 'MariaDB ODBC 3.1 Driver' },
  postgresql: { label: 'PostgreSQL', driver: 'PostgreSQL Unicode' },
  sqlserver: { label: 'SQL Server', driver: 'ODBC Driver 18 for SQL Server' },
  other: { label: 'Other ODBC database', driver: '' }
};
const savedConnectionProfilesKey = 'ngr.database-connection-profiles.v1';
const savedConnectionSelectionKey = 'ngr.database-connection-selection.v1';
const loadSavedConnectionProfiles = () => {
  try {
    if (typeof window === 'undefined') return [];
    const saved = JSON.parse(window.localStorage.getItem(savedConnectionProfilesKey) || '[]');
    if (!Array.isArray(saved)) return [];
    const safeProfiles = saved.map((profile) => ({
      id: String(profile?.id || ''),
      name: String(profile?.name || ''),
      connectionMode: profile?.connectionMode === 'dsn' ? 'dsn' : 'driver',
      system: Object.prototype.hasOwnProperty.call(databaseSystems, profile?.system) ? profile.system : 'other',
      driver: String(profile?.driver || ''),
      dsn: String(profile?.dsn || ''),
      host: String(profile?.host || ''),
      port: String(profile?.port || ''),
      database: String(profile?.database || ''),
      username: String(profile?.username || ''),
      password: String(profile?.password || '')
    })).filter((profile) => profile.id && profile.name);
    return safeProfiles;
  } catch {
    return [];
  }
};
const inputClass = 'w-full rounded-md border border-[#303034] bg-[#090909] px-3 py-2 text-xs text-[#e4e4e7] placeholder:text-[#71717a] outline-none focus:border-[#71717a] focus:ring-1 focus:ring-[#3f3f46] disabled:opacity-50 [color-scheme:dark]';
const labelClass = 'mb-1.5 block text-[11px] font-medium text-[#c4c4c8]';
const odbcValue = (input) => `{${String(input).replaceAll('}', '}}') + '}'}`;

const resolveDatabaseDriver = (system, installedDrivers) => {
  const drivers = Array.isArray(installedDrivers) ? installedDrivers : [];
  const patterns = {
    mysql: [/^mysql.*unicode/i, /^mysql/i, /^maria.*unicode/i, /^maria/i],
    mariadb: [/^maria.*unicode/i, /^maria/i, /^mysql.*unicode/i, /^mysql/i],
    postgresql: [/^postgresql.*unicode/i, /^postgresql/i],
    sqlserver: [/^odbc driver .* for sql server$/i, /^sql server/i]
  }[system] || [];
  for (const pattern of patterns) {
    const match = drivers.find((driverName) => pattern.test(driverName));
    if (match) return match;
  }
  return databaseSystems[system]?.driver || '';
};

function DatabaseSystemSelect({ value, onChange, disabled }) {
  const [isOpen, setIsOpen] = useState(false);
  const [activeIndex, setActiveIndex] = useState(0);
  const rootRef = useRef(null);
  const options = Object.entries(databaseSystems);
  const selectedIndex = Math.max(0, options.findIndex(([key]) => key === value));

  useEffect(() => {
    if (!isOpen) return undefined;
    const closeOutside = (event) => {
      if (!rootRef.current?.contains(event.target)) setIsOpen(false);
    };
    document.addEventListener('pointerdown', closeOutside);
    return () => document.removeEventListener('pointerdown', closeOutside);
  }, [isOpen]);

  const selectOption = (index) => {
    const [key] = options[index];
    onChange(key);
    setIsOpen(false);
  };

  const handleKeyDown = (event) => {
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      event.preventDefault();
      const delta = event.key === 'ArrowDown' ? 1 : -1;
      setActiveIndex((current) => (isOpen
        ? (current + delta + options.length) % options.length
        : (selectedIndex + delta + options.length) % options.length));
      setIsOpen(true);
    } else if (event.key === 'Home' || event.key === 'End') {
      event.preventDefault();
      setActiveIndex(event.key === 'Home' ? 0 : options.length - 1);
      setIsOpen(true);
    } else if (event.key === 'Enter' || event.key === ' ') {
      if (isOpen) {
        event.preventDefault();
        selectOption(activeIndex);
      }
    } else if (event.key === 'Escape' && isOpen) {
      event.preventDefault();
      event.stopPropagation();
      setIsOpen(false);
    }
  };

  return (
    <div ref={rootRef} className="relative">
      <button
        type="button"
        disabled={disabled}
        aria-haspopup="listbox"
        aria-expanded={isOpen}
        aria-label="Database type"
        onClick={() => { setActiveIndex(selectedIndex); setIsOpen((current) => !current); }}
        onKeyDown={handleKeyDown}
        className={`${inputClass} flex items-center justify-between text-left`}
      >
        <span>{databaseSystems[value]?.label || databaseSystems.other.label}</span>
        <ChevronDown size={14} className="ml-2 shrink-0 text-[#a1a1aa]" />
      </button>
      {isOpen && (
        <div role="listbox" aria-label="Database type options" onKeyDown={handleKeyDown} className="absolute left-0 right-0 top-full z-[180] mt-1 max-h-48 overflow-y-auto rounded-md border border-[#3a3a3a] bg-[#171717] p-1 shadow-[0_12px_32px_rgba(0,0,0,0.75)]">
          {options.map(([key, option], index) => (
            <button
              key={key}
              type="button"
              role="option"
              aria-selected={value === key}
              onMouseEnter={() => setActiveIndex(index)}
              onFocus={() => setActiveIndex(index)}
              onClick={() => selectOption(index)}
              className={`block min-h-8 w-full rounded px-2.5 py-1.5 text-left text-xs focus-visible:outline focus-visible:outline-1 focus-visible:outline-[#a1a1aa] ${activeIndex === index ? 'bg-[#292929] text-[#f4f4f5]' : 'text-[#d4d4d8] hover:bg-[#252525]'}`}
            >
              {option.label}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

function SavedConnectionSelect({ profiles, value, onChange, disabled }) {
  const [isOpen, setIsOpen] = useState(false);
  const [activeIndex, setActiveIndex] = useState(0);
  const rootRef = useRef(null);
  const selectedIndex = profiles.findIndex((profile) => profile.id === value);
  const selectedProfile = selectedIndex >= 0 ? profiles[selectedIndex] : null;

  useEffect(() => {
    if (!isOpen) return undefined;
    const closeOutside = (event) => {
      if (!rootRef.current?.contains(event.target)) setIsOpen(false);
    };
    document.addEventListener('pointerdown', closeOutside);
    return () => document.removeEventListener('pointerdown', closeOutside);
  }, [isOpen]);

  const selectOption = (index) => {
    const profile = profiles[index];
    if (!profile) return;
    onChange(profile.id);
    setIsOpen(false);
  };

  const handleKeyDown = (event) => {
    if (!profiles.length) return;
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      event.preventDefault();
      const delta = event.key === 'ArrowDown' ? 1 : -1;
      setActiveIndex((current) => (isOpen
        ? (current + delta + profiles.length) % profiles.length
        : ((selectedIndex < 0 ? (delta > 0 ? -1 : 0) : selectedIndex) + delta + profiles.length) % profiles.length));
      setIsOpen(true);
    } else if (event.key === 'Home' || event.key === 'End') {
      event.preventDefault();
      setActiveIndex(event.key === 'Home' ? 0 : profiles.length - 1);
      setIsOpen(true);
    } else if ((event.key === 'Enter' || event.key === ' ') && isOpen) {
      event.preventDefault();
      selectOption(activeIndex);
    } else if (event.key === 'Escape' && isOpen) {
      event.preventDefault();
      event.stopPropagation();
      setIsOpen(false);
    }
  };

  return (
    <div ref={rootRef} className="relative min-w-0 flex-1">
      <button
        type="button"
        disabled={disabled || profiles.length === 0}
        aria-haspopup="listbox"
        aria-expanded={isOpen}
        aria-label="Load a saved connection"
        onClick={() => { setActiveIndex(selectedIndex < 0 ? 0 : selectedIndex); setIsOpen((current) => !current); }}
        onKeyDown={handleKeyDown}
        className={`${inputClass} flex items-center justify-between text-left`}
      >
        <span className={selectedProfile ? 'truncate text-[#e4e4e7]' : 'truncate text-[#858585]'}>
          {selectedProfile?.name || (profiles.length ? 'Choose a connection' : 'No saved connections yet')}
        </span>
        <ChevronDown size={14} className="ml-2 shrink-0 text-[#a1a1aa]" />
      </button>
      {isOpen && (
        <div role="listbox" aria-label="Saved connections" onKeyDown={handleKeyDown} className="absolute left-0 right-0 top-full z-[180] mt-1 max-h-48 overflow-y-auto rounded-md border border-[#3a3a3a] bg-[#171717] p-1 shadow-[0_12px_32px_rgba(0,0,0,0.75)]">
          {profiles.map((profile, index) => (
            <button
              key={profile.id}
              type="button"
              role="option"
              aria-selected={value === profile.id}
              onMouseEnter={() => setActiveIndex(index)}
              onFocus={() => setActiveIndex(index)}
              onClick={() => selectOption(index)}
              className={`block min-h-8 w-full rounded px-2.5 py-1.5 text-left text-xs focus-visible:outline focus-visible:outline-1 focus-visible:outline-[#a1a1aa] ${activeIndex === index ? 'bg-[#292929] text-[#f4f4f5]' : 'text-[#d4d4d8] hover:bg-[#252525]'}`}
            >
              {profile.name}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

export function ApplyDatabaseEditsButton({ source, accessMode = source?.accessMode || 'read-only', disabledReason = '', writeTiming = 'realtime', onToggleAccessMode }) {
  if (!source) return null;
  const writeModeTitle = accessMode === 'read-write'
    ? `Database write-back is on (${writeTiming}). Unchecked DEM rows are removed from the database; checking them again restores them from the local dataset. Click to switch to read only.`
    : 'Database is read only. Click to enable database write-back.';
  return (
    <button
      type="button"
      onClick={() => onToggleAccessMode?.(accessMode === 'read-write' ? 'read-only' : 'read-write')}
      disabled={Boolean(disabledReason)}
      aria-pressed={accessMode === 'read-write'}
      title={disabledReason || writeModeTitle}
      className="inline-flex items-center px-1.5 py-1 text-[10px] font-medium text-zinc-400 transition-colors hover:text-zinc-200 disabled:cursor-not-allowed disabled:opacity-50"
    >
      {accessMode === 'read-write' ? 'Live DB write' : 'DB read only'}
    </button>
  );
}

export default function DatabaseConnectionPanel({
  onLoadTable,
  datasetName = '',
  rows,
  columns,
  isOpen,
  onOpenChange,
  databaseSource = null,
  databaseAccessMode = 'read-only',
  databaseWriteError = '',
  databaseWriteDisabledReason = '',
  onDatabaseAccessModeChange,
  databaseWriteTiming = 'realtime',
  onDatabaseWriteTimingChange,
  onRunDatabaseWrite,
  databaseRefreshToken = 0,
  onConnected,
  onDisconnect
}) {
  const [localOpen, setLocalOpen] = useState(false);
  const open = typeof isOpen === 'boolean' ? isOpen : localOpen;
  const setOpen = (nextOpen) => {
    if (typeof onOpenChange === 'function') onOpenChange(nextOpen);
    else setLocalOpen(nextOpen);
  };
  const [connectionMode, setConnectionMode] = useState('driver');
  const [system, setSystem] = useState('mysql');
  const [driver, setDriver] = useState(databaseSystems.mysql.driver);
  const [availableDrivers, setAvailableDrivers] = useState([]);
  const [dsn, setDsn] = useState('');
  const [host, setHost] = useState('localhost');
  const [port, setPort] = useState('');
  const [database, setDatabase] = useState('');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [extraOptions, setExtraOptions] = useState('');
  const [destinationTable, setDestinationTable] = useState('');
  const [savedConnections, setSavedConnections] = useState([]);
  const [savedConnectionName, setSavedConnectionName] = useState('');
  const [selectedSavedConnectionId, setSelectedSavedConnectionId] = useState('');
  const [savingProfile, setSavingProfile] = useState(false);
  const [connected, setConnected] = useState(() => Boolean(databaseSource?.connectionId));
  const [connectionId, setConnectionId] = useState(() => String(databaseSource?.connectionId || ''));
  const [tables, setTables] = useState([]);
  const [selectedTable, setSelectedTable] = useState(null);
  const [search, setSearch] = useState('');
  const [busy, setBusy] = useState(false);
  const [savingDataset, setSavingDataset] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [panelPosition, setPanelPosition] = useState({ x: 56, y: 48 });
  const panelRef = useRef(null);
  const dragOffsetRef = useRef(null);
  const dragFrameRef = useRef(0);
  const pendingPositionRef = useRef(null);
  const dragCleanupRef = useRef(null);
  const profileCredentialLoadRef = useRef(0);
  const filteredTables = useMemo(() => tables.filter((table) => tableLabel(table).toLowerCase().includes(search.toLowerCase())), [tables, search]);

  const loadSavedConnection = async (profileId, profiles = savedConnections) => {
    const loadId = ++profileCredentialLoadRef.current;
    setSelectedSavedConnectionId(profileId);
    try {
      const selected = await window.electronAPI?.selectDatabaseProfile?.(profileId);
      if (selected && !selected.success) setError(selected.error || 'Could not select the saved connection.');
    } catch (selectError) {
      setError(selectError?.message || 'Could not select the saved connection.');
    }
    const profile = profiles.find((item) => item.id === profileId);
    if (!profile) return;
    setConnectionMode(profile.connectionMode || 'driver');
    setSystem(profile.system);
    setDriver(profile.driver);
    setDsn(profile.dsn || '');
    setHost(profile.host);
    setPort(profile.port);
    setDatabase(profile.database);
    setSavedConnectionName(profile.name);
    let savedUsername = '';
    let savedPassword = '';
    try {
      const credentials = await window.electronAPI?.getDatabaseProfileCredentials?.(profile.id);
      if (loadId !== profileCredentialLoadRef.current) return;
      if (credentials?.success && credentials.hasCredentials) {
        savedUsername = credentials.username || '';
        savedPassword = credentials.password || '';
      } else if (credentials && !credentials.success) {
        setError(credentials.error || 'Could not load the saved database login.');
      }
    } catch { /* Keep connection fields loaded and ask for the login if needed. */ }
    setUsername(savedUsername);
    setExtraOptions('');
    setPassword(savedPassword);
    setError('');
    setNotice(savedUsername || savedPassword
      ? `Loaded "${profile.name}" and its saved login.`
      : `Loaded "${profile.name}". Enter the database login to connect.`);
  };

  useEffect(() => {
    let cancelled = false;
    const restoreSavedConnection = async () => {
      const stored = await window.electronAPI?.listDatabaseProfiles?.();
      if (!stored?.success) throw new Error(stored?.error || 'Could not load saved database connections.');
      let profiles = Array.isArray(stored.profiles) ? stored.profiles : [];
      let selectedId = profiles.some((profile) => profile.id === stored.selectedConnectionId) ? stored.selectedConnectionId : '';
      if (!profiles.length) {
        const legacyProfiles = loadSavedConnectionProfiles();
        let legacySelectedId = '';
        try { legacySelectedId = window.localStorage.getItem(savedConnectionSelectionKey) || ''; } catch { /* Ignore missing legacy browser storage. */ }
        for (const legacy of legacyProfiles) {
          const { username: legacyUsername, password: legacyPassword, ...profile } = legacy;
          const savedProfile = await window.electronAPI?.saveDatabaseProfile?.(profile);
          if (!savedProfile?.success) throw new Error(savedProfile?.error || 'Could not migrate a saved connection.');
          if (legacyUsername || legacyPassword) {
            const credentials = await window.electronAPI?.saveDatabaseProfileCredentials?.(profile.id, {
              username: legacyUsername,
              password: legacyPassword
            });
            if (!credentials?.success) throw new Error(credentials?.error || 'Could not migrate a saved login to encrypted storage.');
          }
        }
        profiles = legacyProfiles.map(({ username, password, ...profile }) => profile);
        selectedId = profiles.some((profile) => profile.id === legacySelectedId) ? legacySelectedId : (profiles[0]?.id || '');
        if (profiles.length) {
          try {
            window.localStorage.removeItem(savedConnectionProfilesKey);
            window.localStorage.removeItem(savedConnectionSelectionKey);
          } catch { /* Migrated profiles are stored in app data now. */ }
        }
      }
      if (cancelled) return;
      setSavedConnections(profiles);
      if (selectedId) await loadSavedConnection(selectedId, profiles);
    };
    restoreSavedConnection().catch((restoreError) => {
      if (!cancelled) setError(restoreError?.message || 'Could not restore the saved database connection.');
    });
    return () => { cancelled = true; };
    // Load profiles from app data; import old renderer-local profiles once.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const saveConnectionProfile = async () => {
    const name = savedConnectionName.trim();
    if (!name || (connectionMode === 'driver' ? !driver.trim() : !dsn.trim()) || savingProfile) return;
    const previous = savedConnections.find((item) => item.name.toLowerCase() === name.toLowerCase());
    const profile = {
      id: previous?.id || `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
      name,
      connectionMode,
      system,
      driver: driver.trim(),
      dsn: dsn.trim(),
      host: host.trim(),
      port: port.trim(),
      database: database.trim()
    };
    const nextConnections = [profile, ...savedConnections.filter((item) => item.id !== profile.id)];
    setSavingProfile(true);
    setError('');
    try {
      const savedProfile = await window.electronAPI?.saveDatabaseProfile?.(profile);
      if (!savedProfile?.success) throw new Error(savedProfile?.error || 'Could not save the database connection.');
      const result = await window.electronAPI?.saveDatabaseProfileCredentials?.(profile.id, {
        username: username.trim(),
        password
      });
      if (!result?.success) {
        if (previous) await window.electronAPI?.saveDatabaseProfile?.(previous);
        else await window.electronAPI?.deleteDatabaseProfileCredentials?.(profile.id);
        throw new Error(result?.error || 'Could not securely save the database login.');
      }
      setSavedConnections(nextConnections);
      setSelectedSavedConnectionId(profile.id);
      setSavedConnectionName('');
      setNotice(result.hasCredentials
        ? `Saved "${name}" with login details encrypted by this device.`
        : `Saved "${name}". No login details were provided.`);
    } catch (saveError) {
      setError(saveError?.message || 'Could not securely save the database login.');
    } finally {
      setSavingProfile(false);
    }
  };

  const deleteSavedConnection = async () => {
    if (!selectedSavedConnectionId || savingProfile) return;
    const nextConnections = savedConnections.filter((item) => item.id !== selectedSavedConnectionId);
    const deletedId = selectedSavedConnectionId;
    setSavingProfile(true);
    try {
      const result = await window.electronAPI?.deleteDatabaseProfileCredentials?.(deletedId);
      if (!result?.success) {
        setError(result?.error || 'Could not delete the saved database login.');
        return;
      }
      setSavedConnections(nextConnections);
      const nextSelectedId = nextConnections[0]?.id || '';
      if (nextSelectedId) await loadSavedConnection(nextSelectedId, nextConnections);
      else {
        setSelectedSavedConnectionId('');
        setSavedConnectionName('');
        setUsername('');
        setPassword('');
        setNotice('Saved connection deleted.');
      }
    } catch (deleteError) {
      setError(deleteError?.message || 'Could not delete the saved database login.');
    } finally {
      setSavingProfile(false);
    }
  };
  const suggestedTableName = useMemo(() => String(datasetName || '')
    .split(/[\\/]/).pop()
    .replace(/\.[^.]+$/, '')
    .replace(/[^A-Za-z0-9_]/g, '_')
    .replace(/^[^A-Za-z_]+/, '_')
    .slice(0, 63), [datasetName]);
  const connectionString = useMemo(() => {
    const attributes = connectionMode === 'dsn'
      ? [`DSN=${odbcValue(dsn)}`]
      : [
        `DRIVER=${odbcValue(driver)}`,
        host.trim() ? `SERVER=${odbcValue(host.trim())}` : '',
        port.trim() ? `PORT=${odbcValue(port.trim())}` : '',
        database.trim() ? `DATABASE=${odbcValue(database.trim())}` : ''
      ];
    const extras = extraOptions.split(';').map((item) => item.trim()).filter(Boolean);
    if (username.trim()) attributes.push(`UID=${odbcValue(username.trim())}`);
    if (password) attributes.push(`PWD=${odbcValue(password)}`);
    return [...attributes.filter(Boolean), ...extras].join(';');
  }, [connectionMode, database, driver, dsn, extraOptions, host, password, port, username]);

  useEffect(() => {
    if (open && !destinationTable) setDestinationTable(suggestedTableName || 'dataset_data');
  }, [destinationTable, open, suggestedTableName]);

  // When the panel reopens while a database table is already loaded, restore
  // the connected state so that the Read / write toggle is not incorrectly
  // disabled. The panel content is unmounted on close which resets local state,
  // so we sync back from the app-level databaseSource prop on open.
  useEffect(() => {
    if (!open) return;
    const sourceId = String(databaseSource?.connectionId || '');
    if (!sourceId) return;
    if (!connected) {
      setConnected(true);
      setConnectionId(sourceId);
    }
    if (tables.length === 0 && typeof window.electronAPI?.listDatabaseTables === 'function') {
      window.electronAPI.listDatabaseTables(sourceId).then((result) => {
        if (result?.success) setTables(result.tables || []);
      }).catch(() => {});
    }
  }, [open]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!databaseRefreshToken || !connectionId || typeof window.electronAPI?.listDatabaseTables !== 'function') return;
    let cancelled = false;
    window.electronAPI.listDatabaseTables(connectionId).then((result) => {
      if (cancelled || !result?.success) return;
      const refreshedTables = Array.isArray(result.tables) ? result.tables : [];
      setTables(refreshedTables);
      onConnected?.({ connectionId, dialect: system, tables: refreshedTables });
    }).catch(() => {});
    return () => { cancelled = true; };
  }, [databaseRefreshToken]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    let cancelled = false;
    const listDrivers = window.electronAPI?.listDatabaseDrivers;
    if (typeof listDrivers !== 'function') return undefined;
    Promise.resolve(listDrivers()).then((result) => {
      if (cancelled || !result?.success) return;
      const installedDrivers = Array.isArray(result.drivers) ? result.drivers : [];
      setAvailableDrivers(installedDrivers);
      setDriver((current) => {
        const isPreset = Object.values(databaseSystems).some((option) => option.driver === current);
        return isPreset ? resolveDatabaseDriver(system, installedDrivers) : current;
      });
    }).catch(() => {});
    return () => { cancelled = true; };
  }, [system]);

  useEffect(() => {
    if (!open) return undefined;
    const closeOnEscape = (event) => {
      if (event.key === 'Escape') setOpen(false);
    };
    window.addEventListener('keydown', closeOnEscape);
    return () => window.removeEventListener('keydown', closeOnEscape);
  }, [open]);

  useEffect(() => () => {
    if (dragFrameRef.current) window.cancelAnimationFrame(dragFrameRef.current);
    if (typeof dragCleanupRef.current === 'function') dragCleanupRef.current();
  }, []);

  const startPanelDrag = (event) => {
    if (event.button !== 0) return;
    if (event.target.closest('button, input, select, textarea')) return;
    const panelNode = panelRef.current;
    const bounds = panelNode?.getBoundingClientRect();
    if (!panelNode || !bounds) return;
    const coordinateLayer = panelNode.parentElement?.getBoundingClientRect();
    dragOffsetRef.current = {
      x: event.clientX - bounds.left,
      y: event.clientY - bounds.top,
      originX: coordinateLayer?.left || 0,
      originY: coordinateLayer?.top || 0
    };
    panelNode.dataset.dragging = 'true';
    panelNode.style.transition = 'none';
    document.body.style.userSelect = 'none';
    document.body.style.cursor = 'grabbing';

    const handlePointerMove = (moveEvent) => {
      const dragOffset = dragOffsetRef.current;
      const activePanel = panelRef.current;
      if (!dragOffset || !activePanel) return;
      moveEvent.preventDefault();
      const panelBounds = activePanel.getBoundingClientRect();
      const maxX = Math.max(0, window.innerWidth - dragOffset.originX - panelBounds.width);
      const maxY = Math.max(0, window.innerHeight - dragOffset.originY - 72);
      pendingPositionRef.current = {
        x: Math.min(maxX, Math.max(0, moveEvent.clientX - dragOffset.originX - dragOffset.x)),
        y: Math.min(maxY, Math.max(0, moveEvent.clientY - dragOffset.originY - dragOffset.y))
      };
      if (dragFrameRef.current) return;
      dragFrameRef.current = window.requestAnimationFrame(() => {
        dragFrameRef.current = 0;
        const position = pendingPositionRef.current;
        if (position && panelRef.current) {
          panelRef.current.style.transform = `translate3d(${position.x}px, ${position.y}px, 0)`;
        }
      });
    };

    const handlePointerUp = () => {
      const position = pendingPositionRef.current;
      if (dragFrameRef.current) {
        window.cancelAnimationFrame(dragFrameRef.current);
        dragFrameRef.current = 0;
      }
      if (position && panelRef.current) {
        panelRef.current.style.transform = `translate3d(${position.x}px, ${position.y}px, 0)`;
        setPanelPosition(position);
        pendingPositionRef.current = null;
      }
      if (panelRef.current) {
        panelRef.current.dataset.dragging = 'false';
        panelRef.current.style.transition = 'transform 300ms cubic-bezier(0.22, 1, 0.36, 1)';
      }
      dragOffsetRef.current = null;
      document.removeEventListener('pointermove', handlePointerMove);
      document.removeEventListener('pointerup', handlePointerUp);
      document.removeEventListener('pointercancel', handlePointerUp);
      document.body.style.userSelect = '';
      document.body.style.cursor = '';
      dragCleanupRef.current = null;
    };

    document.addEventListener('pointermove', handlePointerMove);
    document.addEventListener('pointerup', handlePointerUp);
    document.addEventListener('pointercancel', handlePointerUp);
    dragCleanupRef.current = handlePointerUp;
    event.preventDefault();
  };

  const connect = async (event) => {
    event.preventDefault();
    if (connectionMode === 'driver' && !driver.trim()) {
      setError('Enter the exact name of an installed ODBC driver.');
      return;
    }
    if (connectionMode === 'dsn' && !dsn.trim()) {
      setError('Enter a configured data source name.');
      return;
    }
    setBusy(true);
    setError('');
    setNotice('');
    try {
      const result = await window.electronAPI?.connectDatabase?.(connectionString, system);
      if (!result?.success) throw new Error(result?.error || 'Could not connect.');
      setConnectionId(result.connectionId);
      const response = await window.electronAPI.listDatabaseTables(result.connectionId);
      if (!response?.success) throw new Error(response?.error || 'Connected, but could not list tables.');
      setConnected(true);
      setTables(response.tables || []);
      onConnected?.({ connectionId: result.connectionId, dialect: system, tables: response.tables || [] });
      setNotice(`${response.tables?.length || 0} tables and views found.`);
    } catch (err) {
      setError(err?.message || 'Could not connect to the database.');
    } finally {
      setBusy(false);
    }
  };

  const loadTable = async () => {
    if (!selectedTable) return;
    setBusy(true);
    setError('');
    try {
      const result = await window.electronAPI?.readDatabaseTable?.({ ...selectedTable, connectionId });
      if (!result?.success) throw new Error(result?.error || 'Could not read this table.');
      const loaded = await onLoadTable?.({
        target: selectedTable,
        connectionId,
        dialect: result.dialect || system,
        name: tableLabel(selectedTable),
        columns: result.columns || [],
        rows: result.rows || [],
        primaryKeys: result.primaryKeys || [],
        truncated: Boolean(result.truncated),
        omittedBinaryValues: Boolean(result.omittedBinaryValues)
      });
      if (loaded !== false) {
        setNotice(`Loaded ${result.rows?.length || 0} rows${result.truncated ? ' (preview limited for safety)' : ''}${result.omittedBinaryValues ? '. Binary values are shown as placeholders' : ''}.`);
        setOpen(false);
      }
    } catch (err) {
      setError(err?.message || 'Could not read this table.');
    } finally {
      setBusy(false);
    }
  };

  const saveDataset = async () => {
    if (!connected || databaseAccessMode !== 'read-write' || !rows?.length || !columns?.length) return;
    const tableName = destinationTable.trim();
    if (!window.confirm(`Save ${rows.length} rows as a new database table named "${tableName}"? A row ID will be added. Existing tables will not be changed.`)) return;
    setBusy(true);
    setSavingDataset(true);
    setError('');
    setNotice('');
    try {
      const result = await window.electronAPI?.saveDatasetToDatabase?.({
        connectionId,
        tableName,
        columns,
        rows
      });
      if (!result?.success) throw new Error(result?.error || 'Could not save this dataset.');
      try {
        const refreshed = await window.electronAPI.listDatabaseTables(connectionId);
        if (refreshed?.success) setTables(refreshed.tables || []);
      } catch (_) { }
      setDestinationTable('');
      setNotice(`Saved ${result.inserted} rows to ${result.tableName}; added ${result.primaryKey} for row matching.`);
    } catch (err) {
      setError(err?.message || 'Could not save this dataset.');
    } finally {
      setSavingDataset(false);
      setBusy(false);
    }
  };

  const disconnect = async () => {
    setBusy(true);
    try {
      await window.electronAPI?.disconnectDatabase?.();
    } finally {
      setConnected(false);
      setTables([]);
      setSelectedTable(null);
      setConnectionId('');
      setPassword('');
      onDisconnect?.();
      setBusy(false);
    }
  };

  return (
    <>
      {open && (
        <div className="pointer-events-none fixed inset-0 z-[150]">
          <section
            ref={panelRef}
            role="dialog"
            aria-modal="false"
            aria-labelledby="database-connect-title"
            style={{ left: 0, top: 0, transform: `translate3d(${panelPosition.x}px, ${panelPosition.y}px, 0)`, transition: 'transform 300ms cubic-bezier(0.22, 1, 0.36, 1)' }}
            className="pointer-events-auto fixed left-0 top-0 flex h-[min(62vh,calc(100vh-2rem))] max-h-[calc(100vh-2rem)] w-[min(88rem,calc(100vw-3rem))] flex-col overflow-hidden rounded-[8px] border border-[#262626] bg-[#161616] text-[#e0e0e0] shadow-[0_16px_40px_rgba(0,0,0,0.55)] will-change-transform"
            data-dragging="false"
          >
            <header
              onPointerDown={startPanelDrag}
              className="flex cursor-move touch-none select-none items-center justify-between border-b border-[#242424] bg-[#141414] px-4 py-3"
            >
              <div className="flex items-center gap-2"><GripVertical size={14} aria-hidden="true" className="text-[#71717a]" /><Database size={17} className="text-[#a1a1aa]" /><div><h2 id="database-connect-title" className="text-sm font-medium">Connect to a database</h2><p className="mt-1 text-xs text-[#a1a1aa]">Enter the connection details, then choose a table to load.</p></div></div>
              <button type="button" aria-label="Close" onClick={() => setOpen(false)} className="rounded-md p-1.5 text-[#a1a1aa] hover:bg-[#252525] hover:text-[#e4e4e7]"><X size={16} /></button>
            </header>
            <div className="grid min-h-0 flex-1 grid-cols-1 gap-3 overflow-y-auto p-3 xl:grid-cols-[minmax(0,1.2fr)_minmax(15rem,0.7fr)_minmax(19rem,1fr)] xl:overflow-hidden">
              <form id="database-connection-form" onSubmit={connect} className="min-w-0 space-y-2.5 xl:overflow-y-auto xl:pr-1">
                <div className="grid grid-cols-2 gap-2 rounded-md border border-[#292929] bg-[#0d0d0d] p-1.5">
                  <button type="button" disabled={connected || busy} onClick={() => setConnectionMode('driver')} aria-pressed={connectionMode === 'driver'} className={`rounded px-3 py-2 text-xs focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#a1a1aa] disabled:opacity-50 ${connectionMode === 'driver' ? 'bg-[#252525] text-[#e4e4e7]' : 'text-[#a1a1aa] hover:text-[#e4e4e7]'}`}>Driver details</button>
                  <button type="button" disabled={connected || busy} onClick={() => setConnectionMode('dsn')} aria-pressed={connectionMode === 'dsn'} className={`rounded px-3 py-2 text-xs focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#a1a1aa] disabled:opacity-50 ${connectionMode === 'dsn' ? 'bg-[#252525] text-[#e4e4e7]' : 'text-[#a1a1aa] hover:text-[#e4e4e7]'}`}>Existing DSN</button>
                </div>
                {connectionMode === 'driver' ? (
                  <>
                    <div className="grid grid-cols-2 gap-3">
                      <label className="block"><span className={labelClass}>Database type</span><DatabaseSystemSelect value={system} disabled={connected || busy} onChange={(nextSystem) => { setSystem(nextSystem); setDriver(resolveDatabaseDriver(nextSystem, availableDrivers)); }} /></label>
                      <label className="block"><span className={labelClass}>ODBC driver</span><input list="database-odbc-drivers" value={driver} disabled={connected || busy} onChange={(event) => setDriver(event.target.value)} autoComplete="off" placeholder="Choose or type an installed driver" className={inputClass} /><datalist id="database-odbc-drivers">{availableDrivers.map((driverName) => <option key={driverName} value={driverName} />)}</datalist></label>
                    </div>
                    <div className="grid grid-cols-[1fr_112px] gap-3">
                      <label className="block"><span className={labelClass}>Host</span><input value={host} disabled={connected || busy} onChange={(event) => setHost(event.target.value)} autoComplete="off" placeholder="localhost or server address" className={inputClass} /></label>
                      <label className="block"><span className={labelClass}>Port</span><input value={port} disabled={connected || busy} onChange={(event) => setPort(event.target.value)} inputMode="numeric" autoComplete="off" placeholder="Optional" className={inputClass} /></label>
                    </div>
                    <label className="block"><span className={labelClass}>Database or catalog</span><input value={database} disabled={connected || busy} onChange={(event) => setDatabase(event.target.value)} autoComplete="off" placeholder="Database name" className={inputClass} /></label>
                  </>
                ) : (
                  <div className="space-y-3">
                    <label className="block"><span className={labelClass}>Database type</span><DatabaseSystemSelect value={system} disabled={connected || busy} onChange={setSystem} /></label>
                    <label className="block"><span className={labelClass}>Data source name (DSN)</span><input value={dsn} disabled={connected || busy} onChange={(event) => setDsn(event.target.value)} autoComplete="off" placeholder="Configured ODBC data source" className={inputClass} /></label>
                  </div>
                )}
                <div className="grid grid-cols-2 gap-3">
                  <label className="block"><span className={labelClass}>Username</span><input value={username} disabled={connected || busy} onChange={(event) => setUsername(event.target.value)} autoComplete="username" placeholder="Database user" className={inputClass} /></label>
                  <label className="block"><span className={labelClass}>Password</span><input type="password" value={password} disabled={connected || busy} onChange={(event) => setPassword(event.target.value)} autoComplete="current-password" placeholder="Database password" className={inputClass} /></label>
                </div>
                <label className="block"><span className={labelClass}>Additional ODBC options <span className="font-normal text-[#77827e]">(optional)</span></span><input value={extraOptions} disabled={connected || busy} onChange={(event) => setExtraOptions(event.target.value)} autoComplete="off" placeholder="For example: Encrypt=yes" className={inputClass} /></label>
                <p className="text-[10px] leading-relaxed text-[#a1a1aa]">Passwords stay in memory for this app session. Install the matching ODBC driver on this computer.</p>
              </form>
              <section className="min-w-0 space-y-3 rounded-[6px] border border-[#242424] bg-[#141414] p-3">
                <div className="flex items-center justify-between gap-2">
                  <h3 className="text-xs font-medium text-[#e4e4e7]">Database access</h3>
                  {!connected ? (
                    <button type="submit" form="database-connection-form" disabled={busy} className="inline-flex shrink-0 items-center gap-1.5 rounded-md bg-[#292929] px-3 py-2 text-xs font-medium text-[#f4f4f5] hover:bg-[#3a3a3a] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#a1a1aa] disabled:opacity-50">{busy ? <Loader2 size={13} className="animate-spin" /> : <PlugZap size={13} />}Connect</button>
                  ) : (
                    <button type="button" disabled={busy} onClick={disconnect} className="shrink-0 rounded-md border border-[#303034] px-3 py-2 text-xs text-[#d4d4d8] hover:bg-[#252525]">Disconnect</button>
                  )}
                </div>
                <div className="grid grid-cols-2 gap-1 rounded-md border border-[#292929] bg-[#090909] p-1">
                  <button type="button" disabled={!connected} aria-pressed={databaseAccessMode === 'read-only'} onClick={() => onDatabaseAccessModeChange?.('read-only')} className={`rounded px-2 py-2 text-[11px] font-medium disabled:opacity-40 ${databaseAccessMode === 'read-only' ? 'bg-[#292929] text-[#f4f4f5]' : 'text-[#a1a1aa] hover:text-[#e4e4e7]'}`}>Read only</button>
                  <button type="button" disabled={!connected || Boolean(databaseWriteDisabledReason)} aria-pressed={databaseAccessMode === 'read-write'} onClick={() => onDatabaseAccessModeChange?.('read-write')} title={databaseWriteDisabledReason || 'Write actual DEM data edits to this database table'} className={`rounded px-2 py-2 text-[11px] font-medium disabled:cursor-not-allowed disabled:opacity-40 ${databaseAccessMode === 'read-write' ? 'bg-[#343434] text-[#fff]' : 'text-[#a1a1aa] hover:text-[#e4e4e7]'}`}>Read / write</button>
                </div>
                <p className="min-h-8 text-[10px] leading-relaxed text-[#a1a1aa]">{!connected ? 'Connect to choose database access.' : databaseSource ? (databaseWriteDisabledReason ? `Read/write unavailable: ${databaseWriteDisabledReason}` : (databaseAccessMode === 'read-write' ? (databaseWriteTiming === 'realtime' ? `DEM data edits and visible columns sync to ${tableLabel(databaseSource.target)} automatically. Reselect a hidden column to add it back; row selection and search do not change the database.` : `Data edits and visible columns wait for Run edit. Reselect a column before running to cancel its staged removal.`) : `DEM edits stay local for ${tableLabel(databaseSource.target)}.`)) : databaseWriteDisabledReason || (databaseAccessMode === 'read-write' ? 'Write access is on. Save creates a new table.' : 'DEM edits stay local until write access is enabled.')}</p>
                {databaseSource && databaseAccessMode === 'read-write' && (
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="mr-auto text-[10px] text-[#888]">Write trigger</span>
                    <div className="inline-flex rounded-md border border-[#292929] bg-[#090909] p-0.5">
                      {['realtime', 'manual'].map((timing) => (
                        <button key={timing} type="button" disabled={Boolean(databaseWriteDisabledReason)} aria-pressed={databaseWriteTiming === timing} onClick={() => onDatabaseWriteTimingChange?.(timing)} className={`rounded px-2 py-1 text-[10px] ${databaseWriteTiming === timing ? 'bg-[#292929] text-[#f4f4f5]' : 'text-[#a1a1aa] hover:text-[#e4e4e7]'} disabled:opacity-40`}>{timing === 'realtime' ? 'Realtime' : 'Manual'}</button>
                      ))}
                    </div>
                    {databaseWriteTiming === 'manual' && <button type="button" disabled={Boolean(databaseWriteDisabledReason)} onClick={onRunDatabaseWrite} title={databaseWriteDisabledReason || 'Write the current grid data now'} className="rounded-md border border-[#383838] bg-[#242424] px-2.5 py-1 text-[10px] font-medium text-[#e4e4e7] hover:bg-[#303030] disabled:opacity-40">Run edit</button>}
                  </div>
                )}
                <div className="space-y-2.5 border-t border-[#292929] pt-3">
                  <h4 className="text-xs font-medium text-[#d4d4d8]">Saved connections</h4>
                  <div className="flex min-w-0 gap-2">
                    <SavedConnectionSelect profiles={savedConnections} value={selectedSavedConnectionId} onChange={loadSavedConnection} disabled={connected || busy || savingProfile} />
                    <button type="button" disabled={connected || busy || savingProfile || !selectedSavedConnectionId} onClick={deleteSavedConnection} className="shrink-0 rounded-md border border-[#303034] px-2.5 text-[11px] text-[#d4d4d8] hover:bg-[#1c1c1c] focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#777] disabled:opacity-40">Delete</button>
                  </div>
                  {connected && <p className="text-[10px] leading-relaxed text-[#a1a1aa]">Disconnect the active database before switching saved connections.</p>}
                  <div className="flex min-w-0 gap-2">
                    <input aria-label="Connection profile name" value={savedConnectionName} onChange={(event) => setSavedConnectionName(event.target.value)} disabled={busy || savingProfile} autoComplete="off" placeholder="Name this connection" className={`${inputClass} min-w-0 flex-1`} />
                    <button type="button" disabled={busy || savingProfile || !savedConnectionName.trim() || (connectionMode === 'driver' ? !driver.trim() : !dsn.trim())} onClick={saveConnectionProfile} className="shrink-0 rounded-md border border-[#383838] bg-[#242424] px-3 text-[11px] font-medium text-[#e4e4e7] hover:bg-[#303030] focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#777] disabled:opacity-40">{savingProfile ? 'Saving…' : 'Save'}</button>
                  </div>
                  <p className="text-[10px] leading-relaxed text-[#888]">Connection details are saved in this app. Login details are encrypted with this device’s OS credential store.</p>
                </div>
                {connected && (
                  <div className="space-y-2 border-t border-[#292929] pt-2.5">
                    <p className="text-[10px] text-[#a1a1aa]">Save {rows?.length || 0} rows as a new table</p>
                    <div className="flex min-w-0 gap-2">
                      <input aria-label="New table name" value={destinationTable} onChange={(event) => setDestinationTable(event.target.value)} disabled={busy} autoComplete="off" placeholder="New table name" className={`${inputClass} min-w-0 flex-1`} />
                      <button type="button" disabled={busy || databaseAccessMode !== 'read-write' || !rows?.length || !columns?.length || !destinationTable.trim()} onClick={saveDataset} className="inline-flex shrink-0 items-center gap-1.5 rounded-md bg-[#292929] px-2.5 py-2 text-[11px] font-medium text-[#f4f4f5] hover:bg-[#3a3a3a] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#a1a1aa] disabled:opacity-50">{savingDataset ? <Loader2 size={13} className="animate-spin" /> : <Database size={13} />}Save table</button>
                    </div>
                  </div>
                )}
              </section>
              <div className="flex min-h-[240px] min-w-0 flex-col overflow-hidden rounded-[6px] border border-[#242424] bg-[#141414] xl:min-h-0">
                <div className="border-b border-[#292929] p-3.5">
                  <div className="mb-3 flex items-center justify-between"><h3 className="text-xs font-medium text-[#e4e4e7]">Tables and views</h3><span className="text-[11px] tabular-nums text-[#a1a1aa]">{tables.length}</span></div>
                  <div className="relative"><Search size={14} className="absolute left-3 top-2.5 text-[#71717a]" /><input value={search} onChange={(event) => setSearch(event.target.value)} aria-label="Search tables" placeholder="Search by name or schema" disabled={!connected} className={`${inputClass} pl-9`} /></div>
                </div>
                <div className="min-h-[180px] max-h-[min(28vh,20rem)] flex-1 overflow-y-auto overscroll-contain p-2.5">
                  {!connected ? <p className="p-3 text-xs text-[#a1a1aa]">Connect to browse available tables.</p> : filteredTables.length === 0 ? <p className="p-3 text-xs text-[#a1a1aa]">No matching tables.</p> : filteredTables.map((table, index) => (
                    <button key={`${table.catalog}:${table.schema}:${table.table}:${index}`} type="button" onClick={() => setSelectedTable(table)} aria-pressed={selectedTable === table} className={`mb-1 flex min-h-9 w-full items-center justify-between rounded-md px-3 py-2 text-left text-xs focus-visible:outline focus-visible:outline-2 focus-visible:outline-[#a1a1aa] ${selectedTable === table ? 'bg-[#292929] text-[#f4f4f5]' : 'text-[#d4d4d8] hover:bg-[#1f1f1f]'}`}>
                      <span className="min-w-0 truncate">{tableLabel(table)}</span><span className="ml-3 shrink-0 text-[10px] text-[#a1a1aa]">{table.type}</span>
                    </button>
                  ))}
                </div>
                <div className="border-t border-[#292929] p-3"><button type="button" disabled={busy || !selectedTable} onClick={loadTable} className="w-full rounded-md bg-[#292929] px-3 py-2.5 text-xs font-medium text-[#f4f4f5] hover:bg-[#3a3a3a] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#a1a1aa] disabled:opacity-50">{busy ? 'Working…' : 'Load selected table'}</button></div>
              </div>
            </div>
            <footer aria-live="polite" className="min-h-10 border-t border-[#242424] bg-[#141414] px-4 py-2 text-xs">
              {databaseWriteError ? <p role="alert" className="text-[#e5a4a4]"><span className="font-semibold">Database write failed.</span> {databaseWriteError}</p> : error ? <p className="text-[#e5a4a4]">{error}</p> : notice ? <p className="text-[#d4d4d8]">{notice}</p> : connected && databaseSource ? <p className="text-[#a1a1aa]">{databaseAccessMode !== 'read-write' ? 'DEM stays editable; database changes are off.' : databaseWriteTiming === 'realtime' ? 'Data edits and visible columns sync automatically; row selection and search do not.' : 'Data edits and visible columns sync when you click Run edit; reselect a column before running to cancel its removal.'}</p> : <p className="text-[#a1a1aa]">Choose a table to load it into Data Explorer.</p>}
            </footer>
          </section>
        </div>
      )}
    </>
  );
}
