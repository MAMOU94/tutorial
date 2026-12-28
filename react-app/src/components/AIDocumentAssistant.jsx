import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  BookOpen, Check, ChevronDown, Code, Cpu, Database, FileSearch, FileText, Globe, Plus, RefreshCw, Send, Settings, Shield, Upload, X, Zap
} from 'lucide-react';
import { sanitizeRIdentifier } from '../utils/rIdentifiers';

const AIDocumentAssistant = ({
  isOpen,
  onClose,
  activeCode = '',
  cloudUrl = '',
  cloudApiKey = '',
  activeSheetName = '',
  columns = [],
  editorLanguageLabel = 'R',
  file = null,
  isDataExplorerConnected = false,
  rConsoleEditorRef = null,
}) => {
  const PANEL_MIN_CONVERSATION_WIDTH = 220;
  const PANEL_MAX_CONVERSATION_WIDTH = 520;
  const PANEL_MIN_SELECTOR_WIDTH = 250;
  const PANEL_MAX_SELECTOR_WIDTH = 520;
  const PANEL_MIN_CHAT_WIDTH = 360;
  const PANEL_HANDLE_WIDTH = 10;

  const [messages, setMessages] = useState([]);
  const [input, setInput] = useState('');
  const [agentStatus, setAgentStatus] = useState('idle'); // idle | initializing | ready | error | processing
  const [statusMessage, setStatusMessage] = useState('');
  const [documents, setDocuments] = useState([]);
  const [error, setError] = useState('');
  const endRef = useRef(null);

  // Conversation History States
  const [chatSessions, setChatSessions] = useState([
    { id: '1', title: 'New Analysis Session', date: 'Just now', active: true },
  ]);
  const [activeSessionId, setActiveSessionId] = useState('1');

  // Model Selector States
  const [aiModels, setAiModels] = useState([]);
  const [selectedModel, setSelectedModel] = useState('r-assistant-neural');
  const [isModelsLoading, setIsModelsLoading] = useState(false);
  const [showModelDropdown, setShowModelDropdown] = useState(false);
  const dropdownRef = useRef(null);

  // Online/Local mode toggle
  const [aiMode, setAiMode] = useState('local'); // 'local' | 'online'
  const [onlineProvider, setOnlineProvider] = useState('gemini'); // 'gemini' | 'chatgpt' | 'deepseek' | 'qwen' | 'openai' | 'anthropic' | 'nvidia'
  const isOnlineMode = aiMode === 'online';


  // High-Speed Direct Mode vs Contextual RAG Mode
  const [useAssistantContext, setUseAssistantContext] = useState(true);

  const geminiResponseRef = useRef(null); // shared ref for all online provider accumulation
  const [localDataFiles, setLocalDataFiles] = useState([]); // files from /AI agent/data
  const [injectedFileNames, setInjectedFileNames] = useState(new Set()); // track injected files
  const [currentWorkspaceName, setCurrentWorkspaceName] = useState('Workspace');
  const [showCloudSettings, setShowCloudSettings] = useState(false);
  const [tempCloudUrl, setTempCloudUrl] = useState(cloudUrl);
  const [tempCloudApiKey, setTempCloudApiKey] = useState(cloudApiKey);
  const [isSyncing, setIsSyncing] = useState(false);
  const [conversationPanelWidth, setConversationPanelWidth] = useState(280);
  const [selectorPanelWidth, setSelectorPanelWidth] = useState(320);
  const panelMainRef = useRef(null);
  const resizeDragRef = useRef(null);

  // Fetch initial workspace root name
  useEffect(() => {
    if (!isOpen) return;
    const fetchRoot = async () => {
      if (window.electronAPI?.getAIKnowledgeRoot) {
        const root = await window.electronAPI.getAIKnowledgeRoot();
        if (root && root.rootName) {
          setCurrentWorkspaceName(root.rootName);
          return;
        }
      }
      if (window.electronAPI?.getWorkspaceRoot) {
        const fallbackRoot = await window.electronAPI.getWorkspaceRoot();
        if (fallbackRoot && fallbackRoot.rootName) {
          setCurrentWorkspaceName(fallbackRoot.rootName);
        }
      }
    };
    fetchRoot();
  }, [isOpen]);

  const startPanelResize = useCallback((panel, event) => {
    if (!panelMainRef.current) return;
    event.preventDefault();
    const bounds = panelMainRef.current.getBoundingClientRect();
    resizeDragRef.current = {
      panel,
      startX: event.clientX,
      startConversationWidth: conversationPanelWidth,
      startSelectorWidth: selectorPanelWidth,
      containerWidth: bounds.width,
    };
    document.body.style.userSelect = 'none';
    document.body.style.cursor = 'col-resize';
  }, [conversationPanelWidth, selectorPanelWidth]);

  useEffect(() => {
    const stopResize = () => {
      resizeDragRef.current = null;
      document.body.style.userSelect = '';
      document.body.style.cursor = '';
    };

    const handleMouseMove = (event) => {
      const drag = resizeDragRef.current;
      if (!drag) return;

      const delta = event.clientX - drag.startX;
      const clamp = (value, min, max) => Math.max(min, Math.min(max, value));

      if (drag.panel === 'conversation') {
        const maxConversation = Math.max(
          PANEL_MIN_CONVERSATION_WIDTH,
          Math.min(
            PANEL_MAX_CONVERSATION_WIDTH,
            drag.containerWidth - drag.startSelectorWidth - PANEL_MIN_CHAT_WIDTH - PANEL_HANDLE_WIDTH
          )
        );
        setConversationPanelWidth(
          clamp(drag.startConversationWidth + delta, PANEL_MIN_CONVERSATION_WIDTH, maxConversation)
        );
        return;
      }

      const maxSelector = Math.max(
        PANEL_MIN_SELECTOR_WIDTH,
        Math.min(
          PANEL_MAX_SELECTOR_WIDTH,
          drag.containerWidth - drag.startConversationWidth - PANEL_MIN_CHAT_WIDTH - PANEL_HANDLE_WIDTH
        )
      );
      setSelectorPanelWidth(
        clamp(drag.startSelectorWidth - delta, PANEL_MIN_SELECTOR_WIDTH, maxSelector)
      );
    };

    window.addEventListener('mousemove', handleMouseMove);
    window.addEventListener('mouseup', stopResize);
    return () => {
      window.removeEventListener('mousemove', handleMouseMove);
      window.removeEventListener('mouseup', stopResize);
      stopResize();
    };
  }, []);

  // Fetch local Ollama models on open
  useEffect(() => {
    if (!isOpen) return;

    let isMounted = true;
    const fetchModels = async () => {
      if (!window.electronAPI?.getAIModels) return;
      setIsModelsLoading(true);
      try {
        const response = await window.electronAPI.getAIModels();
        const models = Array.isArray(response)
          ? response
          : (Array.isArray(response?.models) ? response.models : []);
        if (!isMounted) return;
        setAiModels(models);
        if (models.length > 0) {
          setSelectedModel((previousModel) => {
            if (previousModel && models.includes(previousModel)) return previousModel;
            const defaultQwen = models.find((m) => String(m).toLowerCase().includes('qwen'));
            return defaultQwen || models[0];
          });
        } else if (response && response.success === false) {
          console.warn('Failed to fetch AI models', response.error || 'Unknown model loading error');
        }
      } catch (err) {
        console.warn('Failed to fetch AI models', err);
      } finally {
        if (isMounted) setIsModelsLoading(false);
      }
    };

    fetchModels();

    return () => { isMounted = false; };
  }, [isOpen]);

  // Fetch local data files for optional Gemini injection
  useEffect(() => {
    if (!isOpen) return;

    let isMounted = true;
    const fetchLocalFiles = async () => {
      if (!window.electronAPI?.readAgentDataFiles) return;
      try {
        const response = await window.electronAPI.readAgentDataFiles();
        if (response.success && isMounted) {
          setLocalDataFiles(response.files || []);
        }
      } catch (err) {
        console.warn('Failed to fetch local data files', err);
      }
    };

    fetchLocalFiles();

    return () => { isMounted = false; };
  }, [isOpen, aiMode]);

  // Listen for Online AI responses (Gemini, ChatGPT, DeepSeek, Qwen)
  useEffect(() => {
    if (!isOpen) return;

    const handleStreamingResponse = (text, isFinal) => {
      if (!text && !isFinal) return;

      // Use text snapshot directly from the provider (no concatenation needed)
      const currentText = text || '';

      setMessages(prev => {
        const copy = [...prev];
        const last = copy[copy.length - 1];
        if (last && last.role === 'assistant' && last.streaming) {
          copy[copy.length - 1] = { ...last, text: currentText, streaming: !isFinal };
        } else {
          copy.push({ role: 'assistant', text: currentText, streaming: !isFinal });
        }
        return copy;
      });

      if (isFinal) setAgentStatus('online-ready');
    };

    const unsubs = [
      window.electronAPI?.onGeminiResponse?.(handleStreamingResponse),
      window.electronAPI?.onChatGPTResponse?.(handleStreamingResponse),
      window.electronAPI?.onDeepSeekResponse?.(handleStreamingResponse),
      window.electronAPI?.onQwenResponse?.(handleStreamingResponse),
      window.electronAPI?.onClaudeResponse?.(handleStreamingResponse)
    ].filter(fn => typeof fn === 'function');

    return () => { unsubs.forEach(unsub => unsub()); };
  }, [isOpen]);

  // Click outside listener for dropdown
  useEffect(() => {
    const handleClickOutside = (event) => {
      if (dropdownRef.current && !dropdownRef.current.contains(event.target)) {
        setShowModelDropdown(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  // Initialize agent when panel opens
  useEffect(() => {
    if (!isOpen) return;

    // Clean up on close
    return () => {
      if (window.electronAPI?.stopDocAgent) {
        window.electronAPI.stopDocAgent();
      }
    };
  }, [isOpen]);

  // Listen for status updates
  useEffect(() => {
    if (!isOpen || !window.electronAPI?.onDocAgentStatus) return;

    const unsubscribe = window.electronAPI.onDocAgentStatus((data) => {
      if (data.status) {
        setAgentStatus(data.status);
        setStatusMessage(data.message || '');
        if (data.documents) {
          setDocuments(data.documents);
        }
      }
    });

    return () => {
      if (typeof unsubscribe === 'function') unsubscribe();
    };
  }, [isOpen]);

  // Listen for responses
  useEffect(() => {
    if (!isOpen) return;

    const unsubChunk = window.electronAPI.onDocAgentResponseChunk?.((data) => {
      if (data.chunk) {
        setMessages(prev => {
          const last = prev[prev.length - 1];
          // Check if the last message is an assistant message we can append to
          if (last && last.role === 'assistant') {
            const newPrev = prev.slice(0, -1);
            return [...newPrev, { ...last, text: last.text + data.chunk }];
          } else {
            // Otherwise start a new assistant message
            return [...prev, { role: 'assistant', text: data.chunk }];
          }
        });
      }
    });

    const unsubDone = window.electronAPI.onDocAgentResponseDone?.((data) => {
      setAgentStatus('ready');
      // Ensure final text is set exactly to what the agent returned (prevents edge case glitches)
      if (data.answer) {
        setMessages(prev => {
          const last = prev[prev.length - 1];
          if (last && last.role === 'assistant') {
            const newPrev = prev.slice(0, -1);
            return [...newPrev, { ...last, text: data.answer }];
          }
          return prev;
        });
      }
    });

    const unsubFull = window.electronAPI.onDocAgentResponse?.((data) => {
      if (data.answer) {
        setMessages(prev => {
          const last = prev[prev.length - 1];
          if (last && last.role === 'assistant' && last.text === data.answer) return prev; // Avoid duplicate
          return [...prev, { role: 'assistant', text: data.answer }];
        });
        setAgentStatus('ready');
      }
    });

    return () => {
      if (typeof unsubChunk === 'function') unsubChunk();
      if (typeof unsubDone === 'function') unsubDone();
      if (typeof unsubFull === 'function') unsubFull();
    };
  }, [isOpen]);

  // Listen for errors
  useEffect(() => {
    if (!isOpen || !window.electronAPI?.onDocAgentError) return;

    const unsubscribe = window.electronAPI.onDocAgentError((data) => {
      if (data.error) {
        setError(data.error);
        setMessages(prev => [...prev, { role: 'system', text: `Error: ${data.error}` }]);
        setAgentStatus('error');
      }
    });

    return () => {
      if (typeof unsubscribe === 'function') unsubscribe();
    };
  }, [isOpen]);

  // Listen for document list updates
  useEffect(() => {
    if (!isOpen || !window.electronAPI?.onDocAgentDocuments) return;

    const unsubscribe = window.electronAPI.onDocAgentDocuments((data) => {
      if (data.documents) {
        setDocuments(data.documents.map(d => d.name || d));
      }
    });

    return () => {
      if (typeof unsubscribe === 'function') unsubscribe();
    };
  }, [isOpen]);

  // Auto-scroll to bottom
  useEffect(() => {
    if (isOpen) endRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isOpen]);

  const handleInitialize = async () => {
    if (!window.electronAPI?.initializeDocAgent) return;

    setError('');
    setMessages([]);
    setAgentStatus('initializing');
    setStatusMessage('Initializing document agent...');

    const result = await window.electronAPI.initializeDocAgent(selectedModel);
    if (!result.success) {
      setError(result.error || 'Failed to initialize agent');
      setAgentStatus('error');
    }
  };

  const buildAgentSystemPrompt = () => {
    const lang = editorLanguageLabel || 'R';
    const editorCode = rConsoleEditorRef?.current
      ? rConsoleEditorRef.current.state.doc.toString()
      : (activeCode || '');
    const connectedDataFrameName = isDataExplorerConnected
      ? sanitizeRIdentifier(activeSheetName || file?.name || 'dataset')
      : '';
    const connectedSourceFile = isDataExplorerConnected
      ? String(file?.path || file?.name || '').trim()
      : '';
    const datasetCtx = isDataExplorerConnected && (activeSheetName || file?.name)
      ? `\n\nACTIVE DATA EXPLORER SHEET: "${activeSheetName || file?.name}"\nREUSE THIS ${lang === 'R' ? 'R DATAFRAME OBJECT' : 'DATAFRAME OBJECT'}: ${connectedDataFrameName || 'dataset'}\nSOURCE FILE: "${file?.name || '(created/in-memory dataset)'}"\nSOURCE FILE PATH: "${connectedSourceFile || '(not available)'}"\nWhen code uses connected data, use ${connectedDataFrameName || 'dataset'} instead of inventing a generic df/data name. The sheet name is not proof that an R object already exists. If the user asks to upload/import/reload the original file, read SOURCE FILE PATH and select the ACTIVE DATA EXPLORER SHEET, then assign it to ${connectedDataFrameName || 'dataset'} (for example: ${connectedDataFrameName || 'dataset'} <- readxl::read_excel(SOURCE_FILE_PATH, sheet = "${activeSheetName || 'active_sheet'}")).${Array.isArray(columns) && columns.length > 0 ? `\nColumns: ${columns.join(', ')}` : ''}`
      : '';
    const codeCtx = editorCode.trim()
      ? `\n\nCURRENT EDITOR SCRIPT (${lang}):\n\`\`\`${lang.toLowerCase()}\n${editorCode.slice(0, 6000)}\n\`\`\``
      : '';
    return [
      `You are an expert ${lang} / data-science programming agent embedded inside an IDE.`,
      `Your role: answer questions, explain code, debug errors, suggest improvements, and write production-quality ${lang} code when asked.`,
      `Always be concise, accurate, and practical. Format code blocks properly.`,
      `If the user asks you to write or modify code, output it in a fenced \`\`\`${lang.toLowerCase()}\`\`\` block.`,
      datasetCtx,
      codeCtx
    ].filter(Boolean).join('\n');
  };

  const handleSendDirectChat = async (question) => {
    setMessages(prev => [...prev, { role: 'assistant', text: '' }]);

    try {
      const url = cloudUrl || 'http://localhost:11434/api/generate';
      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          ...(cloudApiKey ? { 'Authorization': `Bearer ${cloudApiKey}` } : {})
        },
        body: JSON.stringify({
          model: selectedModel,
          prompt: question,
          system: buildAgentSystemPrompt(),
          stream: true
        })
      });

      if (!response.ok) throw new Error(`HTTP error! status: ${response.status}`);

      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      let fullText = '';

      while (true) {
        const { done, value } = await reader.read();
        if (done) break;

        const chunk = decoder.decode(value, { stream: true });
        // Handle Ollama line-delimited JSON
        const lines = chunk.split('\n');
        for (const line of lines) {
          if (!line.trim()) continue;
          try {
            const data = JSON.parse(line);
            if (data.response) {
              fullText += data.response;
              setMessages(prev => {
                const next = [...prev];
                next[next.length - 1] = { ...next[next.length - 1], text: fullText };
                return next;
              });
            }
          } catch (e) {
            console.warn('Failed to parse JSON chunk', e);
          }
        }
      }
      setAgentStatus('ready');
    } catch (err) {
      setError(err.message);
      setMessages(prev => [...prev, { role: 'system', text: `Direct connection error: ${err.message}` }]);
      setAgentStatus('ready');
    }
  };

  const buildOnlineFileOnlyPrompt = (question) => {
    const providedSources = Array.from(injectedFileNames || []);
    const sourceLines = providedSources.length > 0
      ? providedSources.map((name) => `- ${name}`).join('\n')
      : '- (none)';

    return [
      'FILE-ONLY MODE (STRICT)',
      'Use ONLY content from files that were injected/uploaded in this chat.',
      'Do NOT use outside knowledge, assumptions, or training data.',
      'If the answer is not explicitly in the provided files, reply exactly: "I don\'t know based on the provided files."',
      '',
      'Provided files:',
      sourceLines,
      '',
      `User question: ${question}`
    ].join('\n');
  };

  const handleSend = async () => {
    if (!input.trim()) return;

    // ONLINE (Gemini/Cloud Provider) mode
    if (isOnlineMode) {
      const question = input.trim();

      if (useAssistantContext && injectedFileNames.size === 0) {
        setMessages(prev => [
          ...prev,
          { role: 'user', text: question },
          {
            role: 'system',
            text: 'Files mode is strict: inject or upload at least one file first, then ask your question.'
          }
        ]);
        setInput('');
        setAgentStatus('online-ready');
        return;
      }

      const agentPrefix = buildAgentSystemPrompt();
      const outboundPrompt = useAssistantContext
        ? buildOnlineFileOnlyPrompt(question)
        : `${agentPrefix}\n\nUser: ${question}`;

      setMessages(prev => [...prev, { role: 'user', text: question }]);
      setInput('');
      setAgentStatus('processing');
      geminiResponseRef.current = null;

      if (window.electronAPI?.openExtensionBrowser) {
        window.electronAPI.openExtensionBrowser(
          '', // default URL for provider
          outboundPrompt,
          true, // background: true
          onlineProvider // use the selected provider
        );
        setAgentStatus('online-ready');
      } else {
        setMessages(prev => [...prev, { role: 'system', text: 'Online AI integration unavailable.' }]);
        setAgentStatus('online-ready');
      }
      return;
    }

    // LOCAL / CLOUD OLLAMA mode
    const question = input.trim();
    setMessages(prev => [...prev, { role: 'user', text: question }]);
    setInput('');

    if (!useAssistantContext) {
      // High-speed direct mode
      setAgentStatus('processing');
      await handleSendDirectChat(question);
      return;
    }

    // Context-aware Doc Agent mode
    if (agentStatus !== 'ready') {
      setMessages(prev => [
        ...prev,
        { role: 'system', text: 'Document agent is not ready yet. Click "Initialize Agent" and wait until indexing completes.' }
      ]);
      return;
    }

    setAgentStatus('processing');
    const result = await window.electronAPI.queryDocAgent({
      question,
      strictFilesOnly: true
    });
    if (!result.success) {
      setError(result.error || 'Query failed');
      setMessages(prev => [...prev, { role: 'system', text: `Error: ${result.error}` }]);
      setAgentStatus('ready');
    }
  };

  const handleInjectFile = async (file) => {
    if (!isOnlineMode || !window.electronAPI?.openExtensionBrowser) return;

    // Choose injection strategy based on file type
    const extension = String(file?.extension || '').toLowerCase();
    const nativeFormats = ['.png', '.jpg', '.jpeg', '.xlsx', '.xls', '.docx', '.zip'];
    const hasTextContent = typeof file?.content === 'string' && file.content.trim().length > 0;
    const isPdf = extension === '.pdf';
    const shouldUseNativeUpload = Boolean(file?.fullPath) && (nativeFormats.includes(extension) || (isPdf && !hasTextContent));

    if (shouldUseNativeUpload) {
      // Native File Injection (simulated drop)
      const prompt = `I am attaching a file: ${file.name}. For this chat, use only the provided files. If an answer is not in the files, reply exactly: "I don't know based on the provided files."`;
      window.electronAPI.openExtensionBrowser(
        '',
        prompt,
        true,
        onlineProvider,
        file.fullPath
      );
    } else if (hasTextContent || file?.isActiveScript) {
      // Text-based Injection (pasted text context)
      const truncationNote = file?.wasTruncated
        ? '\n\n(Note: The file content was truncated to fit the assistant context window.)'
        : '';
      const sourceNote = file?.extractedFrom === 'pdf'
        ? '\n(Source: Text extracted from a PDF in the local workspace.)'
        : '';
      const injectionPrompt = file.isActiveScript
        ? `I am sharing my current R code script as context.\n\n===== ACTIVE SCRIPT =====\n${file.content}\n\nSTRICT FILE-ONLY RULE: Use only content from provided files in this chat. If the answer is missing, reply exactly: "I don't know based on the provided files."`
        : `I am providing file content as context.\n\n===== FILE: ${file.name} =====\n${file.content}\n\nSTRICT FILE-ONLY RULE: Use only content from provided files in this chat. If the answer is missing, reply exactly: "I don't know based on the provided files."${sourceNote}${truncationNote}\n\n[System Note: This file was injected as raw text. For deep analysis of large documents without truncation, switch to 'FILES' mode in the header to activate the RAG Document Agent.]`;

      window.electronAPI.openExtensionBrowser(
        '',
        injectionPrompt,
        true,
        onlineProvider
      );
    } else {
      const fallbackPrompt = `I am trying to share a local file named "${file.name}", but no text content could be extracted. Use only provided files in this chat; if needed content is missing, reply exactly: "I don't know based on the provided files."`;
      window.electronAPI.openExtensionBrowser('', fallbackPrompt, true, onlineProvider);
    }

    setInjectedFileNames(prev => new Set([...prev, file.name]));
  };


  // Allow component to stay mounted for transition logic
  // if (!isOpen) return null;

  return (
    <div
      className={`fixed left-14 top-12 right-0 bottom-0 z-[160] flex items-stretch justify-center px-2 md:px-4 transition-opacity duration-300 ${isOpen ? 'pointer-events-auto' : 'pointer-events-none'
        }`}
    >
      <div
        className={`h-full w-[min(96vw,1240px)] border border-[#333333] bg-[#131313] shadow-2xl transform transition-all duration-500 ease-out flex flex-col ${isOpen ? 'translate-x-0 opacity-100' : 'translate-x-[35%] opacity-0'
          }`}
      >
        {/* Header / Title Bar */}
        <div className="flex items-center justify-between h-14 px-4 border-b border-[#333333] bg-[#1A1A1A]">
          <div className="grid grid-cols-3 items-center w-full">
            {/* Left: Branding & Status */}
            <div className="flex items-center gap-3">
              <div className={`p-1.5 rounded border transition-all duration-300 ${useAssistantContext
                ? 'bg-[#00F5FF]/10 text-[#00F5FF] border-[#00F5FF]/30 shadow-[0_0_10px_rgba(0,245,255,0.2)]'
                : 'bg-[#FFB340]/10 text-[#FFB340] border-[#FFB340]/30 shadow-[0_0_10px_rgba(255,179,64,0.2)]'
                }`}>
                {useAssistantContext ? <BookOpen size={16} /> : <Zap size={16} />}
              </div>
              <div className="flex flex-col">
                <span className="text-[10px] font-black uppercase tracking-[0.2em] text-[#E0E0E0]">
                  {useAssistantContext ? 'System Assistant' : 'Native Intelligence'}
                </span>
                <span className="text-[9px] text-[#666666] font-bold uppercase tracking-wider">
                  {useAssistantContext ? 'Project Context Enabled' : 'Raw Model Speed'}
                </span>
              </div>
            </div>

            {/* Center: Mode Selectors */}
            <div className="flex justify-center">
              <div className="flex items-center gap-4">
                <div className="flex items-center gap-2 bg-[#131313] p-0.5 rounded-full border border-[#333333] shadow-inner font-black">
                  <button
                    onClick={() => setUseAssistantContext(true)}
                    className={`flex items-center gap-1.5 px-3 py-1 rounded-full text-[8px] font-black uppercase tracking-widest transition-all duration-300 ${useAssistantContext
                      ? 'bg-[#00F5FF] text-black shadow-[0_2px_8px_rgba(0,245,255,0.4)]'
                      : 'text-[#555555] hover:text-[#888888]'
                      }`}
                  >
                    <FileSearch size={10} />
                    <span>Files</span>
                  </button>
                  <button
                    onClick={() => setUseAssistantContext(false)}
                    className={`flex items-center gap-1.5 px-3 py-1 rounded-full text-[8px] font-black uppercase tracking-widest transition-all duration-300 ${!useAssistantContext
                      ? 'bg-[#FFB340] text-black shadow-[0_2px_8px_rgba(255,179,64,0.4)]'
                      : 'text-[#555555] hover:text-[#888888]'
                      }`}
                  >
                    <Zap size={10} />
                    <span>Native</span>
                  </button>
                </div>

                {useAssistantContext && (
                  <button
                    onClick={async () => {
                      if (!window.electronAPI?.selectAIKnowledgeFolder) return;
                      const result = await window.electronAPI.selectAIKnowledgeFolder();
                      if (result.success && result.rootName) {
                        setCurrentWorkspaceName(result.rootName);
                        setAgentStatus('stopped');
                        setStatusMessage(`Knowledge folder set to: ${result.rootName}. Please click Initialize.`);
                        setDocuments([]);
                        setMessages([]);
                      }
                    }}
                    className="flex items-center gap-2 px-3 py-1.5 rounded-full text-[#666666] hover:text-[#00F5FF] hover:bg-[#00F5FF]/10 transition-all duration-300 border border-[#333333] bg-[#1A1A1A] group active:scale-95"
                    title="Change Knowledge Base Folder"
                  >
                    <Database size={13} className="group-hover:rotate-12 transition-transform text-[#00F5FF]" />
                    <div className="flex flex-col items-start leading-tight">
                      <span className="text-[6px] text-[#555555] font-bold uppercase tracking-tighter">Source Folder</span>
                      <span className="text-[9px] font-black uppercase tracking-[0.05em] sm:block truncate max-w-[150px]">
                        {currentWorkspaceName || 'Select Folder...'}
                      </span>
                    </div>
                  </button>
                )}
              </div>
            </div>

            {/* Right: Close Action */}
            <div className="flex justify-end">
              <button
                onClick={onClose}
                className="p-2 text-slate-400 hover:text-white hover:bg-[#333333] rounded-lg transition-all active:scale-95"
              >
                <X size={18} />
              </button>
            </div>
          </div>
        </div>

        {/* Main Content Hub */}
        <div ref={panelMainRef} className="flex-1 flex overflow-hidden min-w-0">
          {/* Left Sidebar: Conversation History */}
          <div
            className="shrink-0 border-r border-[#333333] bg-[#0A0A0A] flex flex-col"
            style={{ width: `${conversationPanelWidth}px` }}
          >
            <div className="p-4 border-b border-[#222222]">
              <button
                onClick={() => {
                  const newId = String(Date.now());
                  const newSession = {
                    id: newId,
                    title: 'New Analysis Session',
                    date: 'Just now',
                    active: true
                  };
                  setChatSessions(prev => [newSession, ...prev]);
                  setActiveSessionId(newId);
                  setMessages([]);
                  setInput('');
                  setAgentStatus('idle');
                }}
                className="w-full flex items-center justify-center gap-2 px-4 py-2.5 rounded-xl bg-[#1A1A1A] hover:bg-[#222222] border border-[#333333] text-[9px] font-black uppercase tracking-[0.15em] text-[#E0E0E0] transition-all active:scale-[0.98]"
              >
                <Plus size={14} className="text-[#00F5FF]" />
                New Chat
              </button>
            </div>

            <div className="flex-1 overflow-y-auto p-2 custom-scrollbar space-y-1">
              <div className="px-3 py-2">
                <span className="text-[8px] font-black uppercase tracking-widest text-[#555555]">Recent History</span>
              </div>
              {chatSessions.map((session) => (
                <button
                  key={session.id}
                  onClick={() => setActiveSessionId(session.id)}
                  className={`w-full group text-left p-3 rounded-xl transition-all duration-300 border ${activeSessionId === session.id
                    ? 'bg-[#00F5FF]/5 border-[#00F5FF]/20 shadow-[0_0_15px_rgba(0,245,255,0.05)]'
                    : 'border-transparent hover:bg-[#151515] hover:border-[#222222]'
                    }`}
                >
                  <div className="flex flex-col gap-1">
                    <div className={`text-[10px] font-bold truncate transition-colors ${activeSessionId === session.id ? 'text-[#00F5FF]' : 'text-[#888888] group-hover:text-[#CCCCCC]'
                      }`}>
                      {session.title}
                    </div>
                    <div className="flex items-center justify-between">
                      <span className="text-[8px] font-bold text-[#444444] uppercase tracking-tighter">{session.date}</span>
                      {activeSessionId === session.id && (
                        <div className="w-1 h-1 rounded-full bg-[#00F5FF] animate-pulse shadow-[0_0_5px_#00F5FF]" />
                      )}
                    </div>
                  </div>
                </button>
              ))}
            </div>

            <div className="flex-1" />
          </div>

          <div
            className="w-[5px] shrink-0 cursor-col-resize bg-[#1a1a1a] hover:bg-[#00F5FF]/50 transition-colors"
            title="Drag to resize conversation list"
            onMouseDown={(event) => startPanelResize('conversation', event)}
          />

          {/* Chat Area */}
          <div className="flex-1 flex flex-col min-w-[360px] bg-[#131313]">
            {/* Messages Area - Dark R console style */}
            <div className="flex-1 overflow-y-auto p-4 space-y-3 bg-[#131313] custom-scrollbar">
              {messages.length === 0 && (agentStatus === 'idle' || agentStatus === 'stopped' || agentStatus === 'error') && (
                <div className="h-full flex flex-col items-center justify-center text-center space-y-4 animate-in fade-in zoom-in-95 duration-500">
                  <Cpu size={48} className="text-[#00F5FF] opacity-50" />
                  <div className="space-y-1.5">
                    <h3 className="text-sm font-black uppercase tracking-[0.15em] text-[#E0E0E0]">Ready for Analysis</h3>
                    <p className="text-[10px] text-[#888888] font-bold uppercase tracking-wider max-w-xs leading-relaxed opacity-80">
                      Initialize the document agent to index your environment and provide intelligent R code context.
                    </p>
                  </div>
                  <button
                    onClick={handleInitialize}
                    className="px-6 py-2.5 rounded-md bg-[#00F5FF] text-[#000000] text-[10px] font-black uppercase tracking-[0.15em] hover:bg-[#00D4DD] transition-all border border-[#00F5FF]/30"
                  >
                    Initialize Agent
                  </button>
                </div>
              )}

              {messages.map((msg, idx) => (
                <div
                  key={idx}
                  className={`flex ${msg.role === 'user' ? 'justify-end' : 'justify-start'} animate-in slide-in-from-bottom-2 duration-200`}
                >
                  <div
                    className={`max-w-[85%] lg:max-w-[75%] p-3 rounded-lg ${msg.role === 'user'
                      ? 'bg-[#00F5FF]/15 text-[#E0E0E0] rounded-tr-sm border border-[#00F5FF]/20'
                      : msg.role === 'system'
                        ? 'bg-[#2A1F00] text-[#FFB340] border border-[#FFB340]/20 text-[11px] italic'
                        : 'bg-[#1A1A1A] text-[#CCCCCC] border border-[#333333] rounded-tl-sm'
                      }`}
                  >
                    <div className="text-[12px] leading-relaxed font-medium whitespace-pre-wrap break-words">{msg.text}</div>
                  </div>
                </div>
              ))}
              {agentStatus === 'processing' && (
                <div className="flex justify-start animate-pulse">
                  <div className="bg-[#1A1A1A] text-[#888888] px-4 py-2.5 rounded-lg border border-[#333333] rounded-tl-sm text-[10px] font-black uppercase tracking-[0.15em]">
                    AI is thinking...
                  </div>
                </div>
              )}
              <div ref={endRef} />
            </div>

            {/* Input Block - R console dark style */}
            <div className="p-3 border-t border-[#333333] bg-[#1A1A1A]">
              <div className="flex items-center gap-2 max-w-4xl mx-auto">
                <div className="flex-1 relative">
                  <input
                    type="text"
                    value={input}
                    onChange={(e) => setInput(e.target.value)}
                    onKeyDown={(e) => e.key === 'Enter' && handleSend()}
                    placeholder={
                      useAssistantContext
                        ? "Ask the System Assistant (Browsing Files)..."
                        : "Native Mode: High-Speed Direct Intelligence..."
                    }
                    disabled={isOnlineMode ? agentStatus === 'processing' : (useAssistantContext ? agentStatus !== 'ready' : agentStatus === 'processing')}
                    className={`w-full px-3.5 py-2.5 border-2 rounded text-[#E0E0E0] outline-none transition-all text-[11px] disabled:opacity-40 disabled:cursor-not-allowed appearance-none ${useAssistantContext
                      ? 'border-[#555555] focus:border-[#00F5FF] focus:ring-1 focus:ring-[#00F5FF]/20'
                      : 'border-[#555555] focus:border-[#FFB340] focus:ring-1 focus:ring-[#FFB340]/20'
                      }`}
                    style={{ WebkitAppearance: 'none', backgroundImage: 'none', background: '#1a1a1a' }}
                  />
                </div>
                <button
                  onClick={handleSend}
                  disabled={!input.trim() || agentStatus === 'processing'}
                  className={`flex items-center justify-center px-4 py-2.5 border rounded transition-all active:scale-95 disabled:opacity-40 disabled:cursor-not-allowed ${useAssistantContext
                    ? 'bg-[#00F5FF]/10 border-[#00F5FF]/20 text-[#00F5FF] hover:bg-[#00F5FF]/15 hover:border-[#00F5FF]/30'
                    : 'bg-[#FFB340]/10 border-[#FFB340]/20 text-[#FFB340] hover:bg-[#FFB340]/15 hover:border-[#FFB340]/30'
                    }`}
                >
                  <div className="flex items-center gap-1.5">
                    <span className="text-[9px] font-black uppercase tracking-wider hidden sm:block">Send</span>
                    <Send size={13} />
                  </div>
                </button>
              </div>

              <div className="mt-2.5 flex items-center justify-center gap-4">
                {useAssistantContext ? (
                  <div className="flex items-center gap-1.5 px-3 py-1 rounded-full bg-[#00F5FF]/5 border border-[#00F5FF]/10 animate-pulse">
                    <div className="w-1.5 h-1.5 rounded-full bg-[#00F5FF] shadow-[0_0_8px_#00F5FF]"></div>
                    <span className="text-[8px] font-black uppercase tracking-widest text-[#00F5FF]">
                      {documents.length > 0 ? `${documents.length} Docs Indexed & Active` : 'Initializing Context...'}
                    </span>
                  </div>
                ) : (
                  <div className="flex items-center gap-1.5 px-3 py-1 rounded-full bg-[#FFB340]/5 border border-[#FFB340]/10">
                    <div className="w-1.5 h-1.5 rounded-full bg-[#FFB340] shadow-[0_0_8px_#FFB340]"></div>
                    <span className="text-[8px] font-black uppercase tracking-widest text-[#FFB340]">
                      Direct AI: Maximum Speed
                    </span>
                  </div>
                )}
              </div>
            </div>
          </div>

          <div
            className="w-[5px] shrink-0 cursor-col-resize bg-[#1a1a1a] hover:bg-[#00F5FF]/50 transition-colors"
            title="Drag to resize AI selector panel"
            onMouseDown={(event) => startPanelResize('selector', event)}
          />

          {/* Sidebar Space - R console style */}
          <div
            className="shrink-0 border-l border-[#333333] flex flex-col bg-[#0D0D0D]"
            style={{ width: `${selectorPanelWidth}px` }}
          >

            {/* Sidebar Header — Compute Source Selection */}
            <div className="p-3 border-b border-[#222222] bg-[#0A0A0A]/80 backdrop-blur-sm">
              <div className="flex flex-col gap-3">
                <div className="relative p-1 bg-[#151515] rounded-xl border border-[#333333] shadow-inner">
                  <div className="flex relative z-10">
                    <button
                      onClick={() => setAiMode('local')}
                      className={`flex-1 flex items-center justify-center gap-2 py-2 text-[9px] font-black uppercase tracking-[0.2em] transition-all duration-300 rounded-lg ${!isOnlineMode ? 'text-black' : 'text-[#555555] hover:text-[#888888]'
                        }`}
                    >
                      <Cpu size={11} className={!isOnlineMode ? 'animate-pulse' : ''} />
                      <span>Ollama</span>
                    </button>
                    <button
                      onClick={() => setAiMode('online')}
                      className={`flex-1 flex items-center justify-center gap-2 py-2 text-[9px] font-black uppercase tracking-[0.2em] transition-all duration-300 rounded-lg ${isOnlineMode ? 'text-black' : 'text-[#555555] hover:text-[#888888]'
                        }`}
                    >
                      <Globe size={11} className={isOnlineMode ? 'animate-pulse' : ''} />
                      <span>Online</span>
                    </button>
                  </div>
                  {/* Sliding Backplate */}
                  <div
                    className={`absolute top-1 bottom-1 w-[calc(50%-4px)] rounded-lg transition-all duration-500 ease-[cubic-bezier(0.34,1.56,0.64,1)] shadow-[0_0_15px_rgba(0,0,0,0.5)] ${isOnlineMode
                      ? 'left-[calc(50%+2px)] bg-gradient-to-br from-[#22c55e] to-[#16a34a] shadow-[0_0_20px_rgba(34,197,94,0.3)]'
                      : 'left-1 bg-gradient-to-br from-[#00F5FF] to-[#00D4DD] shadow-[0_0_20px_rgba(0,245,255,0.3)]'
                      }`}
                  />
                </div>

                <div className="relative" ref={dropdownRef}>
                  <div className="flex items-center justify-between px-1">
                    <div className="flex items-center gap-2">
                      <div className={`w-1.5 h-1.5 rounded-full ${isOnlineMode ? 'bg-[#22c55e] shadow-[0_0_8px_#22c55e]' : 'bg-[#00F5FF] shadow-[0_0_8px_#00F5FF]'
                        } animate-pulse`} />
                      <span className="text-[8px] font-black uppercase tracking-widest text-[#666666]">
                        System {isOnlineMode ? 'Cloud' : 'Local'} Pulse
                      </span>
                    </div>
                    <button
                      onClick={() => setShowCloudSettings(!showCloudSettings)}
                      className={`p-1.5 rounded-md transition-all duration-300 ${showCloudSettings ? 'bg-[#22c55e]/10 text-[#22c55e]' : 'text-[#444444] hover:text-[#777777] hover:bg-[#222222]'
                        }`}
                      title="Nebula Configuration Hub"
                    >
                      <Settings size={12} className={showCloudSettings ? 'rotate-90 transition-transform' : 'transition-transform'} />
                    </button>
                  </div>

                  {/* Advanced Cloud Selection Settings — Floating Hub */}
                  {showCloudSettings && (
                    <div className="absolute top-[calc(100%+8px)] right-0 w-[calc(100%+12px)] -mr-1.5 shadow-[0_20px_50px_rgba(0,0,0,0.9)] rounded-xl border border-[#22c55e]/25 p-4 z-[60] bg-[#000000] animate-in fade-in slide-in-from-top-3 duration-300">
                      <div className="space-y-4">
                        <div className="flex items-center gap-2 mb-1 border-b border-[#222222] pb-3">
                          <div className="p-1.5 rounded-lg bg-[#22c55e]/10 border border-[#22c55e]/20">
                            <Database size={12} className="text-[#22c55e]" />
                          </div>
                          <div>
                            <div className="text-[10px] font-black uppercase tracking-[0.15em] text-[#E0E0E0]">Nebula Hub</div>
                            <div className="text-[8px] font-bold text-[#444444] uppercase tracking-wider">Cloud Compute Config</div>
                          </div>
                        </div>

                        <div className="space-y-2">
                          <label className="text-[7px] font-black uppercase tracking-[0.2em] text-[#3a5a5a] ml-1">Access Protocol (API Key)</label>
                          <div className="relative group">
                            <div className="absolute inset-y-0 left-0 pl-2.5 flex items-center pointer-events-none">
                              <Shield size={10} className="group-focus-within:text-[#22c55e] transition-colors" />
                            </div>
                            <input
                              type="password"
                              value={tempCloudApiKey}
                              onChange={(e) => setTempCloudApiKey(e.target.value)}
                              className="w-full bg-[#000000] border border-[#111111] focus:border-[#22c55e]/30 rounded-lg pl-8 pr-3 py-2 text-[10px] text-[#00F5FF] outline-none transition-all font-mono"
                            />
                          </div>
                        </div>
                        <button
                          onClick={async () => {
                            setIsSyncing(true);
                            if (window.electronAPI?.setCloudAIUrl) {
                              await window.electronAPI.setCloudAIUrl(tempCloudUrl, tempCloudApiKey, 'cloud');
                            }
                            setTimeout(() => {
                              setIsSyncing(false);
                              setShowCloudSettings(false);
                            }, 800);
                          }}
                          className="w-full py-2.5 rounded-lg bg-[#22c55e]/15 border border-[#22c55e]/30 text-[#22c55e] text-[9px] font-black uppercase tracking-[0.1em] hover:bg-[#22c55e]/25 transition-all flex items-center justify-center gap-2 shadow-[0_4px_12px_rgba(34,197,94,0.1)]"
                        >
                          {isSyncing ? <RefreshCw size={10} className="animate-spin" /> : <Zap size={10} />}
                          {isSyncing ? 'Synchronizing Source...' : 'Synchronize Node'}
                        </button>
                      </div>
                    </div>
                  )}
                </div>
              </div>
            </div>

            <div className="flex-1 overflow-y-auto p-4 space-y-4 custom-scrollbar">
              {/* Provider/Model Selector */}
              <div className="space-y-3">
                <div className="relative group" ref={dropdownRef}>
                  <button
                    onClick={() => setShowModelDropdown(!showModelDropdown)}
                    className={`w-full flex items-center justify-between px-3 py-2.5 rounded-md bg-[#1A1A1A] border hover:border-[#00F5FF]/30 transition-all text-left ${showModelDropdown ? 'border-[#00F5FF]/30 shadow-[0_0_8px_rgba(0,245,255,0.1)]' : 'border-[#333333]'}`}
                  >
                    <div className="flex flex-col min-w-0">
                      <span className="text-[8px] font-black uppercase tracking-[0.15em] text-[#666666] leading-none mb-1 flex items-center gap-1.5">
                        {isOnlineMode ? 'Online Provider' : 'Local Model'}
                        {!isOnlineMode && isModelsLoading && <RefreshCw size={9} className="animate-spin text-[#00F5FF]" />}
                      </span>
                      <span className="text-[10px] font-black uppercase tracking-wider text-[#00F5FF] truncate pr-2">
                        {isOnlineMode ? onlineProvider : selectedModel}
                      </span>
                    </div>
                    <ChevronDown size={12} className={`shrink-0 text-[#666666] group-hover:text-[#00F5FF] transition-transform duration-200 ${showModelDropdown ? 'rotate-180' : ''}`} />
                  </button>
                  {showModelDropdown && (
                    <div className="absolute top-[calc(100%+6px)] left-0 w-full shadow-[0_8px_24px_rgba(0,0,0,0.6)] rounded-md border border-[#333333] p-1 z-50 animate-in fade-in slide-in-from-top-2 duration-150 bg-[#131313]">
                      <div className="max-h-[200px] overflow-y-auto custom-scrollbar pr-1">
                        {isOnlineMode ? (
                          [
                            { id: 'gemini', label: 'Gemini' },
                            { id: 'chatgpt', label: 'ChatGPT' },
                            { id: 'openai', label: 'OpenAI' },
                            { id: 'anthropic', label: 'Anthropic' },
                            { id: 'deepseek', label: 'DeepSeek' },
                            { id: 'qwen', label: 'Qwen' },
                            { id: 'nvidia', label: 'NVIDIA' }
                          ].map(({ id: provider, label: providerLabel }) => (
                            <button
                              key={provider}
                              onClick={() => { setOnlineProvider(provider); setShowModelDropdown(false); }}
                              className={`w-full text-left px-2.5 py-2 rounded text-[10px] font-black uppercase tracking-wider transition-all mb-0.5 last:mb-0 ${provider === onlineProvider ? 'bg-[#00F5FF]/15 text-[#00F5FF]' : 'text-[#888888] hover:bg-[#1A1A1A] hover:text-[#CCCCCC]'}`}
                            >
                              {providerLabel}
                            </button>
                          ))
                        ) : (
                          aiModels && aiModels.length > 0 ? (
                            aiModels.map(model => (
                              <button
                                key={model}
                                onClick={() => { setSelectedModel(model); setShowModelDropdown(false); }}
                                className={`w-full text-left px-2.5 py-2 rounded text-[10px] font-black uppercase tracking-wider transition-all mb-0.5 last:mb-0 ${model === selectedModel ? 'bg-[#00F5FF]/15 text-[#00F5FF]' : 'text-[#888888] hover:bg-[#1A1A1A] hover:text-[#CCCCCC]'}`}
                              >
                                <span className="truncate block">{model}</span>
                              </button>
                            ))
                          ) : (
                            <div className="px-2.5 py-3 text-center">
                              <span className="text-[9px] font-bold text-[#666666] uppercase tracking-wider">No local models found</span>
                            </div>
                          )
                        )}
                      </div>
                    </div>
                  )}
                </div>
              </div>

              {/* Health & Status - R console style */}
              <div className="space-y-3">
                <div className="p-3 rounded-md bg-[#0A0A0A] border border-[#333333] space-y-2">
                  <div className="flex items-center justify-between">
                    <span className="text-[9px] font-bold text-[#CCCCCC] capitalize">{agentStatus}</span>
                    <div className={`w-1.5 h-1.5 rounded-full ${agentStatus === 'ready' || agentStatus === 'online-ready' ? 'bg-[#22c55e] shadow-[0_0_6px_rgba(34,197,94,0.5)]' :
                      agentStatus === 'error' ? 'bg-red-500 shadow-[0_0_6px_rgba(239,68,68,0.5)]' : 'bg-[#444444]'
                      }`} />
                  </div>
                  {statusMessage && (
                    <p className="text-[9px] text-[#888888] font-medium leading-relaxed italic border-t border-[#333333] pt-2">{statusMessage}</p>
                  )}
                </div>
              </div>

              {/* Document Index / Local Knowledge - R console style */}
              <div className="space-y-3">
                <div className="flex items-center gap-1.5 px-0.5">
                  <Database size={11} className="text-[#00F5FF]" />
                  <span className="text-[8px] font-black uppercase tracking-wider text-[#666666]">
                    {isOnlineMode ? 'Local Knowledge' : 'Knowledge'}
                  </span>
                </div>
                <div className="space-y-1.5">
                  {isOnlineMode && (
                    <button
                      onClick={() => handleInjectFile({ name: 'Active R Script', content: activeCode, isActiveScript: true })}
                      className={`w-full group flex items-center gap-2.5 p-2 rounded-md border transition-all text-left ${injectedFileNames.has('Active R Script')
                        ? 'bg-[#22c55e]/10 border-[#22c55e]/25'
                        : 'bg-[#0A0A0A] border-[#333333] hover:border-[#00F5FF]/25'
                        }`}
                    >
                      <div className={`p-1.5 rounded ${injectedFileNames.has('Active R Script') ? 'bg-[#22c55e]/15' : 'bg-[#1A1A1A] group-hover:bg-[#00F5FF]/10 border border-[#333333]'} transition-colors`}>
                        {injectedFileNames.has('Active R Script') ? <Check size={12} className="text-[#22c55e]" /> : <Code size={12} className="text-[#888888] group-hover:text-[#00F5FF]" />}
                      </div>
                      <div className="flex-1 min-w-0">
                        <div className={`text-[9px] font-black uppercase tracking-wider ${injectedFileNames.has('Active R Script') ? 'text-[#22c55e]' : 'text-[#CCCCCC] group-hover:text-[#E0E0E0]'}`}>Active R Script</div>
                        <div className="text-[8px] text-[#666666] font-bold uppercase tracking-tight truncate">Current Editor Code</div>
                      </div>
                      {injectedFileNames.has('Active R Script') && (
                        <span className="text-[7px] font-black text-[#22c55e]/70 uppercase tracking-wider bg-[#22c55e]/5 px-1 py-0.5 rounded border border-[#22c55e]/10">Injected</span>
                      )}
                    </button>
                  )}
                  {isOnlineMode ? (
                    localDataFiles.length === 0 ? (
                      <div className="px-3 py-6 rounded-md bg-[#0A0A0A] border border-dashed border-[#444444] text-center">
                        <p className="text-[9px] text-[#666666] font-bold uppercase tracking-wider">No local data files</p>
                      </div>
                    ) : (
                      localDataFiles.map((file, idx) => {
                        const isInjected = injectedFileNames.has(file.name);
                        const extension = String(file.extension || '').toLowerCase();
                        const fileExt = extension ? extension.replace('.', '').toUpperCase() : 'DATA';
                        const nativeFormats = ['.png', '.jpg', '.jpeg', '.xlsx', '.xls', '.docx', '.zip'];
                        const hasTextContent = typeof file.content === 'string' && file.content.trim().length > 0;
                        const shouldUseNativeUpload = Boolean(file.fullPath) && (nativeFormats.includes(extension) || (extension === '.pdf' && !hasTextContent));

                        return (
                          <button
                            key={idx}
                            onClick={() => handleInjectFile(file)}
                            title={shouldUseNativeUpload ? `Upload ${file.name} to AI` : `Inject ${file.name} as text`}
                            className={`w-full group flex items-center gap-2.5 p-2 rounded-md border transition-all text-left ${isInjected
                              ? 'bg-[#22c55e]/10 border-[#22c55e]/25'
                              : 'bg-[#0A0A0A] border-[#333333] hover:border-[#00F5FF]/25'
                              }`}
                          >
                            <div className={`p-1.5 rounded ${isInjected ? 'bg-[#22c55e]/15' : 'bg-[#1A1A1A] group-hover:bg-[#00F5FF]/10 border border-[#333333]'} transition-colors`}>
                              {isInjected ? (
                                <Check size={12} className="text-[#22c55e]" />
                              ) : shouldUseNativeUpload ? (
                                <Upload size={12} className="text-[#888888] group-hover:text-[#FFB340]" />
                              ) : (
                                <FileText size={12} className="text-[#888888] group-hover:text-[#00F5FF]" />
                              )}
                            </div>
                            <div className="flex-1 min-w-0">
                              <div className={`text-[9px] font-black uppercase tracking-wider truncate ${isInjected ? 'text-[#22c55e]' : 'text-[#CCCCCC] group-hover:text-[#E0E0E0]'}`}>
                                {file.name}
                              </div>
                              <div className="text-[8px] text-[#666666] font-bold uppercase tracking-tight flex items-center gap-1.5">
                                <span className="text-[#00F5FF]/60 font-black">{fileExt}</span>
                                <span className="opacity-50">•</span>
                                <span>Local Workspace File</span>
                              </div>
                            </div>
                            {isInjected && (
                              <span className="text-[7px] font-black text-[#22c55e]/70 uppercase tracking-wider bg-[#22c55e]/5 px-1 py-0.5 rounded border border-[#22c55e]/10">
                                {shouldUseNativeUpload ? 'Uploaded' : 'Injected'}
                              </span>
                            )}
                          </button>
                        );
                      })
                    )
                  ) : (
                    documents.length === 0 ? (
                      <div className="px-3 py-6 rounded-md bg-[#0A0A0A] border border-dashed border-[#444444] text-center">
                        <p className="text-[9px] text-[#666666] font-bold uppercase tracking-wider">No index</p>
                      </div>
                    ) : (
                      documents.slice(0, 10).map((doc, idx) => (
                        <div
                          key={idx}
                          className="group flex items-center gap-2.5 p-2 rounded-md bg-[#0A0A0A] border border-[#333333] hover:border-[#00F5FF]/25 transition-all cursor-default"
                        >
                          <div className="p-1 rounded bg-[#00F5FF]/10 text-[#00F5FF] opacity-70">
                            <FileText size={9} />
                          </div>
                          <span className="text-[8px] font-bold text-[#888888] truncate transition-colors">{doc}</span>
                        </div>
                      ))
                    )
                  )}
                </div>
              </div>

              {/* Interaction Presets - R console style */}
              {agentStatus === 'ready' && (
                <div className="space-y-3">
                  <div className="flex items-center gap-1.5 px-0.5">
                    <Zap size={11} className="text-[#00F5FF]" />
                    <span className="text-[8px] font-black uppercase tracking-wider text-[#666666]">Quick Intel</span>
                  </div>
                  <div className="grid gap-1.5">
                    {[
                      "Statistical tests",
                      "Wrapper architecture",
                      "Handle R errors?",
                    ].map((question, idx) => (
                      <button
                        key={idx}
                        onClick={() => setInput(question)}
                        className="w-full p-2 text-left text-[8px] font-bold text-[#888888] rounded-md bg-[#0A0A0A] border border-[#333333] hover:bg-[#00F5FF]/10 hover:text-[#00F5FF] hover:border-[#00F5FF]/20 transition-all active:scale-[0.98]"
                      >
                        {question}
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </div>

            <div className="p-2.5 border-t border-[#333333]">
              <button
                onClick={handleInitialize}
                disabled={agentStatus === 'initializing'}
                className="w-full py-2 rounded-md bg-[#0A0A0A] hover:bg-[#1A1A1A] text-[#888888] text-[8px] font-black uppercase tracking-wider transition-all border border-[#333333]"
              >
                {agentStatus === 'ready' ? 'Sync Agent' : 'Init'}
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
};

export default AIDocumentAssistant;
