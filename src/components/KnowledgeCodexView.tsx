import { useEffect, useState } from 'react';
import { Search, BookOpen, FileText, ArrowUpRight, ArrowLeft, Layers } from 'lucide-react';
import { KNOWLEDGE_MODULES, PDF_ARCHIVES } from '../data/knowledgeCodex';
import type { KnowledgeDocSummary } from '../types/trading';

interface KnowledgeCodexViewProps {
  initialFilename: string | null;
  onClearInitialFilename: () => void;
  onLoadIndicatorOnChart: (indicatorId: string) => void;
}

/**
 * Safe, zero-HTML-injection Markdown block renderer (pure React elements, zero XSS risk).
 */
function SafeMarkdownRenderer({ markdown }: { markdown: string }) {
  // Strip YAML frontmatter block if present
  const stripped = markdown.replace(/^~~~[\r\n]+/, '').replace(/^---[\s\S]*?---\s*/, '');
  const lines = stripped.split('\n');
  const blocks: Array<{ type: 'h1' | 'h2' | 'h3' | 'li' | 'p' | 'hr' | 'code'; text: string }> = [];

  let inCode = false;
  let codeBuf: string[] = [];

  for (const rawLine of lines) {
    const line = rawLine.replace(/\[cite:\s*\d+\]/g, '');
    if (line.trim().startsWith('```')) {
      if (inCode) {
        blocks.push({ type: 'code', text: codeBuf.join('\n') });
        codeBuf = [];
        inCode = false;
      } else {
        inCode = true;
      }
      continue;
    }
    if (inCode) {
      codeBuf.push(line);
      continue;
    }
    const trimmed = line.trim();
    if (!trimmed) continue;
    if (/^---+$/.test(trimmed)) {
      blocks.push({ type: 'hr', text: '' });
    } else if (trimmed.startsWith('### ')) {
      blocks.push({ type: 'h3', text: trimmed.slice(4).replace(/\*\*/g, '') });
    } else if (trimmed.startsWith('## ')) {
      blocks.push({ type: 'h2', text: trimmed.slice(3).replace(/\*\*/g, '') });
    } else if (trimmed.startsWith('# ')) {
      blocks.push({ type: 'h1', text: trimmed.slice(2).replace(/\*\*/g, '') });
    } else if (/^[-*+]\s+/.test(trimmed)) {
      blocks.push({ type: 'li', text: trimmed.replace(/^[-*+]\s+/, '') });
    } else {
      blocks.push({ type: 'p', text: trimmed });
    }
  }

  const renderInlineBold = (text: string) => {
    const parts = text.split(/(\*\*[^*]+\*\*|`[^`]+`)/g);
    return parts.map((part, i) => {
      if (part.startsWith('**') && part.endsWith('**')) {
        return (
          <strong key={i} className="font-semibold text-slate-900 dark:text-slate-100">
            {part.slice(2, -2)}
          </strong>
        );
      }
      if (part.startsWith('`') && part.endsWith('`')) {
        return (
          <code
            key={i}
            className="rounded bg-slate-100 px-1.5 py-0.5 font-mono text-[12px] text-slate-800 dark:bg-[#161C2C] dark:text-[#E5A93B]"
          >
            {part.slice(1, -1)}
          </code>
        );
      }
      return <span key={i}>{part}</span>;
    });
  };

  return (
    <div className="space-y-3.5 text-sm leading-relaxed text-slate-700 dark:text-slate-300">
      {blocks.map((b, idx) => {
        if (b.type === 'hr') {
          return <hr key={idx} className="my-5 border-slate-200 dark:border-[#1E2638]" />;
        }
        if (b.type === 'h1') {
          return (
            <h1 key={idx} className="pt-2 font-display text-xl font-bold text-slate-900 dark:text-slate-100">
              {b.text}
            </h1>
          );
        }
        if (b.type === 'h2') {
          return (
            <h2
              key={idx}
              className="border-b border-slate-200 pb-1.5 pt-4 font-display text-base font-semibold text-slate-900 dark:border-[#1E2638] dark:text-slate-100"
            >
              {b.text}
            </h2>
          );
        }
        if (b.type === 'h3') {
          return (
            <h3 key={idx} className="pt-2 font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
              {b.text}
            </h3>
          );
        }
        if (b.type === 'code') {
          return (
            <pre
              key={idx}
              className="overflow-x-auto rounded-md border border-slate-200 bg-slate-50 p-3.5 font-mono text-xs text-slate-800 dark:border-[#1E2638] dark:bg-[#0B0E14] dark:text-slate-200"
            >
              {b.text}
            </pre>
          );
        }
        if (b.type === 'li') {
          return (
            <div key={idx} className="flex gap-2.5 pl-1">
              <span className="mt-2 h-1.5 w-1.5 shrink-0 rounded-full bg-slate-400 dark:bg-slate-500" />
              <div className="flex-1">{renderInlineBold(b.text)}</div>
            </div>
          );
        }
        return <p key={idx}>{renderInlineBold(b.text)}</p>;
      })}
    </div>
  );
}

export default function KnowledgeCodexView({
  initialFilename,
  onClearInitialFilename,
  onLoadIndicatorOnChart,
}: KnowledgeCodexViewProps) {
  const [subMode, setSubMode] = useState<'curriculum' | 'library'>('curriculum');
  const [activeModuleId, setActiveModuleId] = useState<string>(KNOWLEDGE_MODULES[0].id);
  const [allDocs, setAllDocs] = useState<KnowledgeDocSummary[]>([]);
  const [seriesFilter, setSeriesFilter] = useState<string>('All');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [openDoc, setOpenDoc] = useState<{
    filename: string;
    title: string;
    author: string;
    content: string;
  } | null>(null);
  const [loadingDoc, setLoadingDoc] = useState<boolean>(false);

  useEffect(() => {
    fetch('/api/knowledge/files')
      .then((r) => r.json())
      .then((data) => {
        if (Array.isArray(data.files)) setAllDocs(data.files);
      })
      .catch(() => {
        // handled silently via empty state
      });
  }, []);

  const loadOriginalDocument = async (filename: string) => {
    setLoadingDoc(true);
    try {
      const res = await fetch(`/api/knowledge/file/${encodeURIComponent(filename)}`);
      if (!res.ok) throw new Error('Could not open document');
      const data = await res.json();
      setOpenDoc({
        filename: data.filename,
        title: data.summary?.title || filename,
        author: data.summary?.author || 'Repository Archive',
        content: data.content || '',
      });
    } catch {
      setOpenDoc(null);
    } finally {
      setLoadingDoc(false);
    }
  };

  useEffect(() => {
    if (initialFilename) {
      setSubMode('library');
      loadOriginalDocument(initialFilename);
      onClearInitialFilename();
    }
  }, [initialFilename, onClearInitialFilename]);

  const activeModule =
    KNOWLEDGE_MODULES.find((m) => m.id === activeModuleId) || KNOWLEDGE_MODULES[0];

  const filteredDocs = allDocs.filter((doc) => {
    const matchSeries = seriesFilter === 'All' || doc.series === seriesFilter;
    const q = searchQuery.trim().toLowerCase();
    const matchQuery =
      !q ||
      doc.title.toLowerCase().includes(q) ||
      doc.filename.toLowerCase().includes(q) ||
      doc.tldr.toLowerCase().includes(q);
    return matchSeries && matchQuery;
  });

  // Document Reader View
  if (openDoc) {
    return (
      <div className="flex flex-col gap-5">
        <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-200 pb-4 dark:border-[#1E2638]">
          <button
            type="button"
            onClick={() => setOpenDoc(null)}
            className="inline-flex items-center gap-1.5 text-sm font-medium text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-100"
          >
            <ArrowLeft className="h-4 w-4" />
            Back to Knowledge Codex
          </button>
          <div className="font-mono text-xs text-slate-500 dark:text-slate-400">
            Source: pvbang/trading-knowledge/knowledges/{openDoc.filename}
          </div>
        </div>

        <article className="mx-auto w-full max-w-4xl rounded-lg border border-slate-200 bg-white p-6 sm:p-8 dark:border-[#1E2638] dark:bg-[#111622]">
          <div className="border-b border-slate-200 pb-5 dark:border-[#1E2638]">
            <div className="text-xs text-slate-500 dark:text-slate-400">
              {openDoc.author} · {openDoc.filename}
            </div>
            <h1 className="mt-1.5 font-display text-2xl font-bold text-slate-900 dark:text-slate-100">
              {openDoc.title}
            </h1>
          </div>
          <div className="mt-6">
            <SafeMarkdownRenderer markdown={openDoc.content} />
          </div>
        </article>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-6">
      {/* Codex Header & Mode Switch */}
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5 dark:border-[#1E2638]">
        <div className="max-w-2xl">
          <h2 className="font-display text-2xl font-bold tracking-tight text-slate-900 dark:text-slate-100">
            Structured Trading Knowledge Codex
          </h2>
          <p className="mt-1.5 text-sm leading-relaxed text-slate-600 dark:text-slate-400">
            Complete taxonomy of all 60 source files cloned from{' '}
            <span className="font-mono text-xs text-slate-800 dark:text-slate-200">
              pvbang/trading-knowledge
            </span>{' '}
            (55 Vietnamese trading lectures + 5 institutional PDF manuals), reorganized into 7 progressive study modules with quantitative additions and executable Pine Script linkages.
          </p>
        </div>

        <div className="flex items-center rounded-lg bg-slate-100 p-1 text-xs dark:bg-[#111622]">
          <button
            type="button"
            onClick={() => setSubMode('curriculum')}
            className={`inline-flex items-center gap-1.5 rounded-md px-3.5 py-1.5 font-medium transition-colors whitespace-nowrap shrink-0 ${
              subMode === 'curriculum'
                ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
            }`}
          >
            <BookOpen className="h-3.5 w-3.5" />
            7-Module Curriculum
          </button>
          <button
            type="button"
            onClick={() => setSubMode('library')}
            className={`inline-flex items-center gap-1.5 rounded-md px-3.5 py-1.5 font-medium transition-colors whitespace-nowrap shrink-0 ${
              subMode === 'library'
                ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
            }`}
          >
            <FileText className="h-3.5 w-3.5" />
            All 60 Source Files
          </button>
        </div>
      </div>

      {subMode === 'curriculum' ? (
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-12">
          {/* Left Rail: 7 Structured Modules */}
          <aside className="flex flex-col gap-1 lg:col-span-4">
            {KNOWLEDGE_MODULES.map((mod) => {
              const active = mod.id === activeModule.id;
              return (
                <button
                  key={mod.id}
                  type="button"
                  onClick={() => setActiveModuleId(mod.id)}
                  className={`rounded-lg border px-4 py-3.5 text-left transition-colors ${
                    active
                      ? 'border-[#E5A93B] bg-white dark:bg-[#111622]'
                      : 'border-transparent hover:border-slate-200 hover:bg-white/60 dark:hover:border-[#1E2638] dark:hover:bg-[#111622]/60'
                  }`}
                >
                  <div className="flex items-center justify-between text-xs text-slate-500 dark:text-slate-400">
                    <span className="font-mono font-semibold text-[#B87D14] dark:text-[#E5A93B]">
                      Module {mod.number}
                    </span>
                    <span className="font-mono tabular-nums">{mod.sourceCount} sources</span>
                  </div>
                  <div className="mt-1 font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
                    {mod.title}
                  </div>
                  <div className="mt-0.5 text-xs text-slate-500 dark:text-slate-400">
                    {mod.vietnameseTitle}
                  </div>
                </button>
              );
            })}
          </aside>

          {/* Right Pane: Module Deep Synthesis */}
          <section className="flex flex-col gap-5 lg:col-span-8">
            <div className="rounded-lg border border-slate-200 bg-white p-6 dark:border-[#1E2638] dark:bg-[#111622]">
              <div className="text-xs text-slate-500 dark:text-slate-400">
                Module {activeModule.number} · {activeModule.sourceCount} repository documents synthesized
              </div>
              <h3 className="mt-1 font-display text-xl font-bold text-slate-900 dark:text-slate-100">
                {activeModule.title}
              </h3>
              <p className="mt-1 text-sm font-medium text-[#B87D14] dark:text-[#E5A93B]">
                {activeModule.vietnameseTitle}
              </p>
              <p className="mt-2.5 text-sm leading-relaxed text-slate-600 dark:text-slate-300">
                {activeModule.subtitle}
              </p>
              <div className="mt-4 border-t border-slate-100 pt-3 text-xs text-slate-600 dark:border-[#1E2638] dark:text-slate-400">
                <span className="font-semibold text-slate-900 dark:text-slate-200">
                  Institutional Supplement:{' '}
                </span>
                {activeModule.expertAdditionNote}
              </div>
            </div>

            {activeModule.lessons.map((lesson) => (
              <article
                key={lesson.id}
                className="rounded-lg border border-slate-200 bg-white p-6 dark:border-[#1E2638] dark:bg-[#111622]"
              >
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div>
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      {lesson.badge} · {lesson.linkedFiles.length} linked source files
                    </div>
                    <h4 className="mt-1 font-display text-lg font-semibold text-slate-900 dark:text-slate-100">
                      {lesson.title}
                    </h4>
                  </div>
                  {lesson.linkedIndicatorId && (
                    <button
                      type="button"
                      onClick={() => onLoadIndicatorOnChart(lesson.linkedIndicatorId!)}
                      className="inline-flex items-center gap-1.5 rounded-md bg-slate-900 px-3 py-1.5 text-xs font-medium text-white hover:bg-slate-800 dark:bg-[#E5A93B] dark:text-slate-950 dark:hover:bg-[#d89b2d] whitespace-nowrap shrink-0"
                    >
                      <Layers className="h-3.5 w-3.5" />
                      Test Indicator on Chart
                    </button>
                  )}
                </div>

                <p className="mt-3 text-sm leading-relaxed text-slate-600 dark:text-slate-300">
                  {lesson.summary}
                </p>

                <div className="mt-5 grid grid-cols-1 gap-5 border-t border-slate-100 pt-5 md:grid-cols-2 dark:border-[#1E2638]">
                  <div>
                    <h5 className="font-display text-xs font-semibold text-slate-900 dark:text-slate-100">
                      Core Market Mechanics
                    </h5>
                    <ul className="mt-2.5 space-y-2 text-xs leading-relaxed text-slate-600 dark:text-slate-300">
                      {lesson.coreMechanics.map((item, idx) => (
                        <li key={idx} className="flex gap-2">
                          <span className="font-mono text-slate-400">0{idx + 1}.</span>
                          <span>{item}</span>
                        </li>
                      ))}
                    </ul>
                  </div>

                  <div className="space-y-4">
                    <div>
                      <h5 className="font-display text-xs font-semibold text-emerald-700 dark:text-emerald-400">
                        Actionable Execution Rules
                      </h5>
                      <ul className="mt-2 space-y-1.5 text-xs leading-relaxed text-slate-600 dark:text-slate-300">
                        {lesson.actionableRules.map((rule, idx) => (
                          <li key={idx}>• {rule}</li>
                        ))}
                      </ul>
                    </div>

                    <div>
                      <h5 className="font-display text-xs font-semibold text-red-700 dark:text-red-400">
                        Retail Traps to Avoid
                      </h5>
                      <ul className="mt-2 space-y-1.5 text-xs leading-relaxed text-slate-600 dark:text-slate-300">
                        {lesson.commonTraps.map((trap, idx) => (
                          <li key={idx}>• {trap}</li>
                        ))}
                      </ul>
                    </div>
                  </div>
                </div>

                {/* Clickable Source File Links */}
                <div className="mt-5 flex flex-wrap items-center gap-x-3 gap-y-1.5 border-t border-slate-100 pt-3.5 text-xs dark:border-[#1E2638]">
                  <span className="text-slate-500 dark:text-slate-400">Original Repo Notes:</span>
                  {lesson.linkedFiles.map((file) => (
                    <button
                      key={file}
                      type="button"
                      onClick={() => loadOriginalDocument(file)}
                      className="inline-flex items-center gap-1 font-mono text-[11px] text-[#B87D14] hover:underline dark:text-[#E5A93B]"
                    >
                      {file}
                      <ArrowUpRight className="h-3 w-3" />
                    </button>
                  ))}
                </div>
              </article>
            ))}
          </section>
        </div>
      ) : (
        /* Full 60-Document Searchable Repository Library */
        <div className="flex flex-col gap-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="relative w-full max-w-md">
              <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Search across all 55 Vietnamese trading notes (FVG, OTE, Inducement, Gold...)"
                className="w-full rounded-md border border-slate-300 bg-white py-2 pl-9 pr-3 text-sm text-slate-900 placeholder:text-slate-400 focus:border-[#E5A93B] focus:outline-none dark:border-[#2A354D] dark:bg-[#111622] dark:text-slate-100"
              />
            </div>

            <div className="flex flex-wrap items-center gap-1 rounded-lg bg-slate-100 p-1 text-xs dark:bg-[#111622]">
              {['All', 'Yoshi SMC/ICT', 'Trading Miền Trung', 'Price Action & Exp', 'NNH Foundation'].map(
                (s) => (
                  <button
                    key={s}
                    type="button"
                    onClick={() => setSeriesFilter(s)}
                    className={`rounded-md px-3 py-1.5 font-medium transition-colors whitespace-nowrap shrink-0 ${
                      seriesFilter === s
                        ? 'bg-white text-slate-900 shadow-xs dark:bg-[#1E2638] dark:text-slate-100'
                        : 'text-slate-600 hover:text-slate-900 dark:text-slate-400 dark:hover:text-slate-200'
                    }`}
                  >
                    {s}
                  </button>
                )
              )}
            </div>
          </div>

          {loadingDoc && (
            <div className="text-xs text-slate-500 dark:text-slate-400">Loading document...</div>
          )}

          {/* Markdown Documents Table */}
          <div className="rounded-lg border border-slate-200 bg-white dark:border-[#1E2638] dark:bg-[#111622]">
            <div className="border-b border-slate-200 px-5 py-3 text-xs font-medium text-slate-500 dark:border-[#1E2638] dark:text-slate-400">
              Showing {filteredDocs.length} of {allDocs.length} Markdown Lecture Notes
            </div>
            <div className="divide-y divide-slate-100 dark:divide-[#1E2638]/70">
              {filteredDocs.map((doc) => (
                <button
                  key={doc.filename}
                  type="button"
                  onClick={() => loadOriginalDocument(doc.filename)}
                  className="flex w-full items-start justify-between gap-4 px-5 py-3.5 text-left transition-colors hover:bg-slate-50 dark:hover:bg-[#161C2C]"
                >
                  <div className="min-w-0 flex-1">
                    <div className="text-xs text-slate-500 dark:text-slate-400">
                      {doc.series} · <span className="font-mono">{doc.filename}</span> ·{' '}
                      {(doc.sizeBytes / 1024).toFixed(1)} KB
                    </div>
                    <div className="mt-0.5 font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
                      {doc.title}
                    </div>
                    {doc.tldr && (
                      <p className="mt-1 line-clamp-2 text-xs text-slate-600 dark:text-slate-400">
                        {doc.tldr}
                      </p>
                    )}
                  </div>
                  <ArrowUpRight className="mt-1 h-4 w-4 shrink-0 text-slate-400" />
                </button>
              ))}
            </div>
          </div>

          {/* 5 Institutional PDF Reference Briefs */}
          <div className="rounded-lg border border-slate-200 bg-white p-5 dark:border-[#1E2638] dark:bg-[#111622]">
            <h3 className="font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
              5 Institutional PDF Books & Research Papers in Repository
            </h3>
            <div className="mt-3 divide-y divide-slate-100 dark:divide-[#1E2638]/70">
              {PDF_ARCHIVES.map((pdf) => (
                <div key={pdf.filename} className="py-3">
                  <div className="text-xs text-slate-500 dark:text-slate-400">
                    {pdf.category} · <span className="font-mono">{pdf.filename}</span>
                  </div>
                  <div className="mt-0.5 font-display text-sm font-semibold text-slate-900 dark:text-slate-100">
                    {pdf.title}
                  </div>
                  <p className="mt-1 text-xs leading-relaxed text-slate-600 dark:text-slate-400">
                    {pdf.summary}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
