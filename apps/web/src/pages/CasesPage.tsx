import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ArrowRight, Plus, RefreshCw, Search } from 'lucide-react';
import { LenderLayout } from '../components/LenderLayout';
import { NewCaseModal } from '../components/NewCaseModal';
import { CaseStatusBadge, CheckDot, VerdictBadge } from '../components/StatusBadge';
import { useFeedStream } from '../hooks/useGatewayStreams';
import { listCases } from '../lib/api';
import { formatInr, formatScore, formatShortDate } from '../lib/format';
import { deriveIdStatus, deriveLivenessStatus, derivePdfStatus, type Case } from '../types/proofrail';

type FilterTab = 'ALL' | 'READY' | 'REVIEW' | 'FRAUD' | 'WAITING';

export function CasesPage() {
  const navigate = useNavigate();
  const [cases, setCases] = useState<Case[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<FilterTab>('ALL');
  const [newModalOpen, setNewModalOpen] = useState(false);

  const loadCases = useCallback(async () => {
    try {
      const data = await listCases(100);
      setCases(data.cases || []);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to reach Gateway API.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void loadCases();
  }, [loadCases]);

  const { wsConnected } = useFeedStream(loadCases, 5000);

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return cases.filter((c) => {
      if (filter === 'READY' && c.status !== 'VERDICT_READY' && c.verdict !== 'ALLOW') return false;
      if (filter === 'REVIEW' && c.verdict !== 'FLAG') return false;
      if (filter === 'FRAUD' && c.verdict !== 'BLOCK') return false;
      if (filter === 'WAITING' && c.status !== 'PENDING' && c.status !== 'IN_PROGRESS') return false;
      if (!q) return true;
      return (
        c.borrower_name.toLowerCase().includes(q) ||
        c.id.toLowerCase().includes(q) ||
        c.borrower_id.toLowerCase().includes(q)
      );
    });
  }, [cases, filter, search]);

  const counts = useMemo(() => {
    return {
      all: cases.length,
      ready: cases.filter((c) => c.status === 'VERDICT_READY' || c.verdict === 'ALLOW').length,
      review: cases.filter((c) => c.verdict === 'FLAG').length,
      fraud: cases.filter((c) => c.verdict === 'BLOCK').length,
      waiting: cases.filter((c) => c.status === 'PENDING' || c.status === 'IN_PROGRESS').length,
    };
  }, [cases]);

  const filterOptions: { key: FilterTab; label: string; count: number }[] = [
    { key: 'ALL', label: 'All', count: counts.all },
    { key: 'READY', label: 'Ready', count: counts.ready },
    { key: 'REVIEW', label: 'Review', count: counts.review },
    { key: 'FRAUD', label: 'Fraud', count: counts.fraud },
    { key: 'WAITING', label: 'Waiting', count: counts.waiting },
  ];

  return (
    <LenderLayout wsConnected={wsConnected}>
      <div className="flex flex-col gap-6">
        <header className="flex flex-col justify-between gap-4 sm:flex-row sm:items-center">
          <div>
            <h1 className="text-2xl font-semibold tracking-tight text-zinc-950">Loan Verification Cases</h1>
            <p className="mt-1 text-sm text-slate-600">
              Live borrower submissions across Bank Statement X-Ray, ID Forgery ELA, Face Liveness, and Trust Certificates.
            </p>
          </div>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => void loadCases()}
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 bg-white px-3 py-2 text-sm font-medium text-slate-700 transition-colors hover:bg-slate-50"
            >
              <RefreshCw className="h-4 w-4" />
              <span>Refresh</span>
            </button>
            <button
              type="button"
              onClick={() => setNewModalOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white shadow-xs transition-colors hover:bg-zinc-800"
            >
              <Plus className="h-4 w-4" />
              <span>New Loan Case</span>
            </button>
          </div>
        </header>

        <section className="rounded-xl border border-slate-200/80 bg-white/85 p-4 shadow-sm backdrop-blur-md">
          <div className="flex flex-col justify-between gap-3 md:flex-row md:items-center">
            <div className="flex flex-wrap gap-1.5">
              {filterOptions.map((tab) => {
                const active = filter === tab.key;
                return (
                  <button
                    key={tab.key}
                    type="button"
                    onClick={() => setFilter(tab.key)}
                    className={`inline-flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-medium transition-colors ${
                      active
                        ? 'bg-zinc-950 text-white'
                        : 'border border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    <span>{tab.label}</span>
                    <span
                      className={`rounded-full px-1.5 py-0.2 font-mono text-[11px] ${
                        active ? 'bg-white/20 text-white' : 'bg-slate-100 text-slate-600'
                      }`}
                    >
                      {tab.count}
                    </span>
                  </button>
                );
              })}
            </div>

            <div className="relative w-full md:w-72">
              <Search className="pointer-events-none absolute top-2.5 left-3 h-4 w-4 text-slate-400" />
              <input
                type="text"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Search borrower or case ID..."
                className="w-full rounded-lg border border-slate-200 bg-white py-2 pr-3 pl-9 text-sm text-zinc-950 outline-none focus:border-zinc-950 focus:ring-2 focus:ring-zinc-950/10"
              />
            </div>
          </div>
        </section>

        {error && (
          <div className="rounded-xl border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {error}
          </div>
        )}

        <section className="overflow-hidden rounded-xl border border-slate-200/80 bg-white/90 shadow-sm backdrop-blur-md">
          {loading ? (
            <div className="p-10 text-center text-sm text-slate-500">Loading loan cases...</div>
          ) : filtered.length === 0 ? (
            <div className="flex flex-col items-center justify-center p-12 text-center">
              <p className="text-sm font-medium text-zinc-900">No loan cases match your filter</p>
              <p className="mt-1 text-xs text-slate-500">
                Create a new loan case and share its QR code or Borrower Portal link to run live verification.
              </p>
              <button
                type="button"
                onClick={() => setNewModalOpen(true)}
                className="mt-4 inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white hover:bg-zinc-800"
              >
                <Plus className="h-4 w-4" />
                <span>New Loan Case</span>
              </button>
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full border-collapse text-left text-sm">
                <thead>
                  <tr className="border-b border-slate-200 bg-slate-50/70 text-xs font-semibold uppercase tracking-wide text-slate-500">
                    <th className="px-4 py-3">Borrower</th>
                    <th className="px-4 py-3">Amount</th>
                    <th className="px-4 py-3">Verification Checks</th>
                    <th className="px-4 py-3">Risk Score</th>
                    <th className="px-4 py-3">Verdict</th>
                    <th className="px-4 py-3">Status</th>
                    <th className="px-4 py-3">Updated</th>
                    <th className="px-4 py-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-200/70">
                  {filtered.map((item) => (
                    <tr
                      key={item.id}
                      onClick={() => navigate(`/cases/${item.id}`)}
                      className="cursor-pointer transition-colors hover:bg-slate-50/90"
                    >
                      <td className="px-4 py-3.5">
                        <div className="font-semibold text-zinc-950">{item.borrower_name}</div>
                        <div className="mt-0.5 font-mono text-xs text-slate-500">
                          {item.id.slice(0, 8)}... ({item.borrower_id})
                        </div>
                      </td>
                      <td className="px-4 py-3.5 font-mono text-xs font-medium text-zinc-900">
                        {formatInr(item.requested_amount)}
                      </td>
                      <td className="px-4 py-3.5">
                        <div className="flex flex-wrap gap-1.5">
                          <CheckDot label="PDF" status={derivePdfStatus(item.pdf_report)} />
                          <CheckDot label="ID" status={deriveIdStatus(item.id_report)} />
                          <CheckDot label="Face" status={deriveLivenessStatus(item.liveness_report)} />
                        </div>
                      </td>
                      <td className="px-4 py-3.5 font-mono text-xs font-semibold text-zinc-900">
                        {formatScore(item.composite_score)}
                      </td>
                      <td className="px-4 py-3.5">
                        <VerdictBadge verdict={item.verdict} />
                      </td>
                      <td className="px-4 py-3.5">
                        <CaseStatusBadge status={item.status} />
                      </td>
                      <td className="px-4 py-3.5 text-xs text-slate-500">
                        {formatShortDate(item.created_at)}
                      </td>
                      <td className="px-4 py-3.5 text-right">
                        <span className="inline-flex items-center gap-1 text-xs font-medium text-zinc-900">
                          Inspect
                          <ArrowRight className="h-3.5 w-3.5" />
                        </span>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      </div>

      <NewCaseModal
        open={newModalOpen}
        onClose={() => setNewModalOpen(false)}
        onCreated={(created) => {
          setNewModalOpen(false);
          navigate(`/cases/${created.id}`);
        }}
      />
    </LenderLayout>
  );
}
