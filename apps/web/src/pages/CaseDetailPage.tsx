import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import {
  AlertTriangle,
  ArrowLeft,
  Check,
  CheckCircle2,
  Copy,
  ExternalLink,
  Eye,
  FileText,
  Maximize2,
  QrCode,
  RotateCcw,
  ScanFace,
  ShieldAlert,
  ShieldCheck,
  X,
  XCircle,
  ZoomIn,
  ZoomOut,
} from 'lucide-react';
import { BorrowerQrModal } from '../components/BorrowerQrModal';
import { LenderLayout } from '../components/LenderLayout';
import { CaseStatusBadge, CheckDot, VerdictBadge } from '../components/StatusBadge';
import { useCaseStream } from '../hooks/useGatewayStreams';
import { apiUrl, getCase, resolveAssetUrl, submitDecision, verifyTrustToken } from '../lib/api';
import { formatInr, formatScore, formatShortDate, normalizeBase64Image } from '../lib/format';
import {
  deriveIdStatus,
  deriveLivenessStatus,
  derivePdfStatus,
  type Case,
  type TrustToken,
  type VerifyTrustTokenResponse,
} from '../types/proofrail';

type DetailTab = 'pdf' | 'id' | 'liveness' | 'trust';
type PdfViewMode = 'xray' | 'original';

interface PlainFraudReason {
  points?: number;
  title: string;
  detail: string;
  severity: 'block' | 'flag';
}

function colorLabel(hex: string): string {
  const upper = hex.trim().toUpperCase();
  if (upper === '#00FF00' || upper === 'GREEN') return 'Green';
  if (upper === '#0066FF' || upper === '#0000FF' || upper === 'BLUE') return 'Blue';
  if (upper === '#FF00AA' || upper === '#FF00FF' || upper === 'MAGENTA') return 'Magenta';
  return hex;
}

export function CaseDetailPage() {
  const { caseId } = useParams<{ caseId: string }>();
  const [loanCase, setLoanCase] = useState<Case | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [activeTab, setActiveTab] = useState<DetailTab>('pdf');
  const [qrOpen, setQrOpen] = useState(false);

  const [decisionBusy, setDecisionBusy] = useState(false);
  const [rejectOpen, setRejectOpen] = useState(false);
  const [rejectReason, setRejectReason] = useState('');

  // PDF X-Ray vs Original Uploaded PDF viewer
  const [pdfViewMode, setPdfViewMode] = useState<PdfViewMode>('xray');
  const [pdfPageIdx, setPdfPageIdx] = useState(0);
  const [xrayZoom, setXrayZoom] = useState(1);
  const [zoomedImageUrl, setZoomedImageUrl] = useState<string | null>(null);

  const [idViewMode, setIdViewMode] = useState<'masked' | 'ela'>('masked');

  const [copiedCert, setCopiedCert] = useState(false);
  const [verifyBusy, setVerifyBusy] = useState(false);
  const [verifyResult, setVerifyResult] = useState<VerifyTrustTokenResponse | null>(null);
  const [verifyTamperMode, setVerifyTamperMode] = useState(false);

  const loadCase = useCallback(async () => {
    if (!caseId) return;
    try {
      const data = await getCase(caseId);
      setLoanCase(data);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to load loan case.');
    } finally {
      setLoading(false);
    }
  }, [caseId]);

  useEffect(() => {
    void loadCase();
  }, [loadCase]);

  const { wsConnected } = useCaseStream(caseId, loadCase, 3000);

  const pdfCacheKey = loanCase?.pdf_report?.sha256 || `${loanCase?.id || ''}_pdf`;
  const idCacheKey = loanCase?.id_report?.sha256 || `${loanCase?.id || ''}_id`;

  const annotatedPages = useMemo(() => {
    const pdf = loanCase?.pdf_report;
    if (!pdf || !loanCase) return [];
    const raw = pdf.annotated_pages ?? [];
    const inlinePages = raw.filter((item) => item.startsWith('data:image'));
    if (inlinePages.length > 0) {
      return inlinePages;
    }
    return [apiUrl(`/cases/${loanCase.id}/artifacts/pdf-xray?v=${encodeURIComponent(pdfCacheKey)}`)];
  }, [loanCase, pdfCacheKey]);

  const originalPdfUrl = loanCase
    ? apiUrl(`/cases/${loanCase.id}/artifacts/bank-pdf?v=${encodeURIComponent(pdfCacheKey)}`)
    : '';

  const mathMismatchCount = useMemo(() => {
    const pdf = loanCase?.pdf_report;
    if (!pdf) return 0;
    const rowFailures = pdf.balance_rows.filter((r) => !r.is_math_valid).length;
    return Math.max(pdf.failed_rows ?? 0, rowFailures);
  }, [loanCase]);

  const pdfBlockReasons = useMemo((): PlainFraudReason[] => {
    if (!loanCase?.pdf_report) return [];
    const pdf = loanCase.pdf_report;

    if (pdf.pdf_signals && pdf.pdf_signals.length > 0) {
      return pdf.pdf_signals.map((sig) => ({
        points: sig.points,
        title: sig.title,
        detail: sig.detail,
        severity: sig.severity === 'block' ? 'block' : 'flag',
      }));
    }

    const list: PlainFraudReason[] = [];

    const pointsForSignal = (code: string): number | undefined =>
      loanCase.score_breakdown?.find((s) => s.signal === code)?.points;

    if (pdf.is_valid_bank_statement === false) {
      const isScan = pdf.document_type_issue === 'SCANNED_IMAGE_ONLY';
      list.push({
        points: isScan ? 45 : 85,
        title: isScan
          ? 'Unverifiable Scanned / Image-Only PDF'
          : 'Invalid Document Type — Not a Bank Statement',
        detail: isScan
          ? 'This PDF contains no selectable text layer. Only original digital bank statements can be verified automatically.'
          : 'No bank statement headers, account fields, or transaction ledger rows were detected in this PDF (0 transactions found).',
        severity: isScan ? 'flag' : 'block',
      });
    }

    if (pdf.whiteout_detected) {
      const whiteoutAnn = pdf.annotations?.find((a) => a.type === 'WHITEOUT');
      list.push({
        points: pointsForSignal('PDF_STRUCTURAL_TAMPERING') ?? 35,
        title: `Whiteout Cover-Up Detected (Page ${whiteoutAnn?.page ?? 1})`,
        detail:
          whiteoutAnn?.detail ||
          pdf.reasons?.find((r) => r.toLowerCase().includes('whiteout')) ||
          'Opaque white rectangle pasted over original text with new numeric layer drawn on top.',
        severity: 'block',
      });
    }

    if (mathMismatchCount > 0 || !pdf.math_audit_passed) {
      const badRow = pdf.balance_rows.find((r) => !r.is_math_valid);
      const mathDetail = badRow
        ? `Row ${badRow.row_index + 1} (${badRow.description || badRow.date}): Opening ${formatInr(badRow.previous_balance)} ${badRow.transaction_type === 'CREDIT' ? '+' : '-'} ${formatInr(badRow.amount)} should equal ${formatInr(badRow.calculated_balance)}, but statement shows ${formatInr(badRow.reported_balance)} (off by ${formatInr(badRow.discrepancy)}).`
        : `Running balance arithmetic failed on ${mathMismatchCount} row(s).`;
      list.push({
        points: pointsForSignal('MATH_VIOLATION') ?? 50,
        title: `Running Balance Math Failed (${mathMismatchCount} mismatch row${mathMismatchCount === 1 ? '' : 's'})`,
        detail: mathDetail,
        severity: 'block',
      });
    }

    if (pdf.font_outliers.length > 0) {
      const first = pdf.font_outliers[0];
      list.push({
        points: pointsForSignal('FONT_OUTLIER') ?? 25,
        title: `Font Substitution Detected (${pdf.font_outliers.length} span${pdf.font_outliers.length === 1 ? '' : 's'})`,
        detail: `Text "${first.text}" on page ${first.page} uses mismatched font ${first.font_name} (${first.font_size}pt).`,
        severity: 'flag',
      });
    }

    if (pdf.incremental_edits_detected) {
      list.push({
        points: pointsForSignal('PDF_STRUCTURAL_TAMPERING') ?? 25,
        title: 'Incremental PDF Edit Detected',
        detail: `File contains ${pdf.eof_count ?? 2} save revisions (%%EOF markers), typical of post-export PDF modification.`,
        severity: 'block',
      });
    }

    if (!pdf.producer_check_passed) {
      const creator = (pdf.raw_metadata as Record<string, unknown> | null | undefined)?.creator;
      const toolLabel =
        creator && creator !== 'None' ? `${pdf.pdf_producer} (${String(creator)})` : pdf.pdf_producer;
      list.push({
        points: pointsForSignal('SUSPICIOUS_PDF_PRODUCER') ?? 20,
        title: 'Editing Software Fingerprint',
        detail: `Statement metadata indicates editing software: ${toolLabel}.`,
        severity: 'flag',
      });
    }

    if (pdf.repeat_submission) {
      list.push({
        points: pointsForSignal('DUPLICATE_CROSS_CASE_HASH') ?? 60,
        title: 'Duplicate Document Hash Across Prior Cases',
        detail: `Identical statement SHA-256 already submitted in case(s): ${(pdf.matched_case_ids || []).join(', ')}.`,
        severity: 'block',
      });
    }

    if (pdf.cashflow_analysis?.verdict && pdf.cashflow_analysis.verdict !== 'CLEAN') {
      list.push({
        points:
          pointsForSignal('CIRCULAR_CASHFLOW_FRAUD') ??
          pointsForSignal('SUSPICIOUS_CASHFLOW_ANOMALY') ??
          25,
        title: `Cashflow Anomaly (${pdf.cashflow_analysis.verdict})`,
        detail:
          pdf.cashflow_analysis.reasons[0] ||
          `Circular transfer pairs: ${pdf.cashflow_analysis.circular_transfers.length}`,
        severity: pdf.cashflow_analysis.verdict === 'CIRCULAR_FRAUD' ? 'block' : 'flag',
      });
    }

    return list;
  }, [loanCase, mathMismatchCount]);

  const tamperSignalsCount = pdfBlockReasons.length;

  const compositeReasons = useMemo(() => {
    if (!loanCase) return [];
    const items: string[] = [];
    loanCase.score_breakdown?.forEach((s) => {
      items.push(s.detail || `${s.signal} (+${s.points})`);
    });
    loanCase.pdf_report?.reasons?.forEach((r) => items.push(r));
    loanCase.id_report?.reasons?.forEach((r) => items.push(r));
    loanCase.liveness_report?.reasons?.forEach((r) => items.push(r));
    return Array.from(new Set(items));
  }, [loanCase]);

  const handleDecision = async (decision: 'APPROVE' | 'REJECT', reason?: string) => {
    if (!caseId) return;
    setDecisionBusy(true);
    try {
      const updated = await submitDecision(caseId, {
        decision,
        reason: reason?.trim() || undefined,
      });
      setLoanCase(updated);
      setRejectOpen(false);
      setRejectReason('');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to submit decision.');
    } finally {
      setDecisionBusy(false);
    }
  };

  const handleVerifySignature = async (tamper: boolean) => {
    if (!loanCase?.trust_token) return;
    setVerifyBusy(true);
    setVerifyTamperMode(tamper);
    try {
      let tokenToVerify: TrustToken = loanCase.trust_token;
      if (tamper) {
        const cloned = JSON.parse(JSON.stringify(loanCase.trust_token)) as TrustToken;
        const sig = cloned.signature || 'A';
        const lastChar = sig.slice(-1);
        cloned.signature = sig.slice(0, -1) + (lastChar === 'A' ? 'B' : 'A');
        tokenToVerify = cloned;
      }
      const res = await verifyTrustToken(tokenToVerify);
      setVerifyResult(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Signature verification failed.');
    } finally {
      setVerifyBusy(false);
    }
  };

  const handleCopyCertificate = async () => {
    if (!loanCase?.trust_token) return;
    try {
      await navigator.clipboard.writeText(JSON.stringify(loanCase.trust_token, null, 2));
      setCopiedCert(true);
      window.setTimeout(() => setCopiedCert(false), 2000);
    } catch {
      // Ignore clipboard errors
    }
  };

  if (loading && !loanCase) {
    return (
      <LenderLayout wsConnected={wsConnected}>
        <div className="rounded-xl border border-slate-200 bg-white p-12 text-center text-sm text-slate-500">
          Loading case details...
        </div>
      </LenderLayout>
    );
  }

  if (!loanCase) {
    return (
      <LenderLayout wsConnected={wsConnected}>
        <div className="rounded-xl border border-red-200 bg-red-50 p-8 text-center">
          <p className="text-sm font-semibold text-red-800">{error || 'Case not found.'}</p>
          <Link
            to="/"
            className="mt-4 inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white hover:bg-zinc-800"
          >
            <ArrowLeft className="h-4 w-4" />
            <span>Back to Cases</span>
          </Link>
        </div>
      </LenderLayout>
    );
  }

  const pdf = loanCase.pdf_report;
  const idRep = loanCase.id_report;
  const live = loanCase.liveness_report;
  const trust = loanCase.trust_token;
  const pdfStatus = derivePdfStatus(pdf);
  const idStatus = deriveIdStatus(idRep);
  const liveStatus = deriveLivenessStatus(live);

  const maskedIdUrl = idRep
    ? resolveAssetUrl(`/cases/${loanCase.id}/artifacts/id-card?v=${encodeURIComponent(idCacheKey)}`)
    : '';
  const elaHeatmapUrl = idRep
    ? normalizeBase64Image(idRep.ela_heatmap_base64) ||
      resolveAssetUrl(`/cases/${loanCase.id}/artifacts/id-ela?v=${encodeURIComponent(idCacheKey)}`)
    : '';
  const crossDoc = loanCase.cross_doc_consistency ?? pdf?.cross_doc_consistency;

  return (
    <LenderLayout wsConnected={wsConnected}>
      <div className="space-y-6">
        <header className="flex flex-col justify-between gap-4 rounded-xl border border-slate-200/80 bg-white/90 p-5 shadow-sm backdrop-blur-md lg:flex-row lg:items-center">
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <Link
                to="/"
                className="inline-flex items-center gap-1 rounded-md border border-slate-200 bg-slate-50 px-2.5 py-1 text-xs font-medium text-slate-700 hover:bg-slate-100"
              >
                <ArrowLeft className="h-3.5 w-3.5" />
                <span>Cases</span>
              </Link>
              <CaseStatusBadge status={loanCase.status} />
              <span className="font-mono text-xs text-slate-500">ID: {loanCase.id}</span>
            </div>
            <div className="flex flex-wrap items-baseline gap-3 pt-1">
              <h1 className="text-xl font-semibold tracking-tight text-zinc-950">
                {loanCase.borrower_name}
              </h1>
              <span className="font-mono text-xs text-slate-500">({loanCase.borrower_id})</span>
              <span className="font-mono text-sm font-semibold text-zinc-900">
                {formatInr(loanCase.requested_amount)}
              </span>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => setQrOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3.5 py-2 text-sm font-medium text-zinc-900 transition-colors hover:bg-slate-50"
            >
              <QrCode className="h-4 w-4" />
              <span>Borrower QR</span>
            </button>
            <a
              href={`/verify/${loanCase.id}`}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-3.5 py-2 text-sm font-medium text-white transition-colors hover:bg-zinc-800"
            >
              <span>Open Borrower Portal</span>
              <ExternalLink className="h-3.5 w-3.5" />
            </a>
            <button
              type="button"
              disabled={decisionBusy || loanCase.final_decision === 'APPROVE'}
              onClick={() => void handleDecision('APPROVE')}
              className="inline-flex items-center gap-1.5 rounded-lg bg-emerald-600 px-3.5 py-2 text-sm font-medium text-white transition-colors hover:bg-emerald-700 disabled:opacity-50"
            >
              <CheckCircle2 className="h-4 w-4" />
              <span>{loanCase.final_decision === 'APPROVE' ? 'Approved' : 'Approve'}</span>
            </button>
            <button
              type="button"
              disabled={decisionBusy || loanCase.final_decision === 'REJECT'}
              onClick={() => setRejectOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-lg bg-red-600 px-3.5 py-2 text-sm font-medium text-white transition-colors hover:bg-red-700 disabled:opacity-50"
            >
              <XCircle className="h-4 w-4" />
              <span>{loanCase.final_decision === 'REJECT' ? 'Rejected' : 'Reject'}</span>
            </button>
          </div>
        </header>

        {error && (
          <div className="rounded-xl border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {error}
          </div>
        )}

        <section className="grid gap-4 lg:grid-cols-3">
          <div className="rounded-xl border border-slate-200/80 bg-white/90 p-5 shadow-sm backdrop-blur-md lg:col-span-2">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="flex items-center gap-3">
                <VerdictBadge verdict={loanCase.verdict} />
                <div>
                  <div className="text-sm font-semibold text-zinc-950">
                    Composite Risk Assessment
                  </div>
                  <div className="text-xs text-slate-500">
                    Created {formatShortDate(loanCase.created_at)}
                  </div>
                </div>
              </div>
              <div className="text-right">
                <div className="text-[11px] font-semibold uppercase tracking-wide text-slate-500">
                  Risk Score
                </div>
                <div className="font-mono text-2xl font-bold text-zinc-950">
                  {formatScore(loanCase.composite_score)}
                </div>
              </div>
            </div>

            {loanCase.final_decision && (
              <div
                className={`mt-4 flex items-center justify-between rounded-lg border px-3.5 py-2.5 text-xs font-medium ${
                  loanCase.final_decision === 'APPROVE'
                    ? 'border-emerald-200 bg-emerald-50 text-emerald-800'
                    : 'border-red-200 bg-red-50 text-red-800'
                }`}
              >
                <span>
                  Lender Final Decision:{' '}
                  <strong>{loanCase.final_decision === 'APPROVE' ? 'APPROVED' : 'REJECTED'}</strong>
                  {loanCase.decision_reason ? ` — ${loanCase.decision_reason}` : ''}
                </span>
                {loanCase.decision_timestamp && (
                  <span className="font-mono">{formatShortDate(loanCase.decision_timestamp)}</span>
                )}
              </div>
            )}

            {compositeReasons.length > 0 ? (
              <ul className="mt-4 space-y-1.5 border-t border-slate-200/80 pt-3">
                {compositeReasons.slice(0, 6).map((reason, idx) => (
                  <li key={idx} className="flex items-start gap-2 text-xs text-slate-700">
                    <AlertTriangle className="mt-0.5 h-3.5 w-3.5 shrink-0 text-amber-600" />
                    <span>{reason}</span>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="mt-4 border-t border-slate-200/80 pt-3 text-xs text-slate-500">
                No fraud risk alerts recorded for completed verification checks.
              </p>
            )}
          </div>

          <div className="rounded-xl border border-slate-200/80 bg-white/90 p-5 shadow-sm backdrop-blur-md">
            <div className="text-xs font-semibold uppercase tracking-wide text-slate-500">
              Live Submission Progress
            </div>
            <div className="mt-3 space-y-2.5">
              <div className="flex items-center justify-between rounded-lg border border-slate-200/70 bg-slate-50/60 px-3 py-2">
                <span className="text-xs font-medium text-zinc-800">1. Bank Statement PDF</span>
                <CheckDot label="PDF" status={pdfStatus} />
              </div>
              <div className="flex items-center justify-between rounded-lg border border-slate-200/70 bg-slate-50/60 px-3 py-2">
                <span className="text-xs font-medium text-zinc-800">2. ID Card &amp; Privacy</span>
                <CheckDot label="ID" status={idStatus} />
              </div>
              <div className="flex items-center justify-between rounded-lg border border-slate-200/70 bg-slate-50/60 px-3 py-2">
                <span className="text-xs font-medium text-zinc-800">3. 3-Sec Face Liveness</span>
                <CheckDot label="Face" status={liveStatus} />
              </div>
            </div>
          </div>
        </section>

        <section className="rounded-xl border border-slate-200/80 bg-white/90 shadow-sm backdrop-blur-md">
          <div className="flex flex-wrap gap-1 border-b border-slate-200 px-4 pt-3">
            {[
              { id: 'pdf' as const, label: 'Bank Statement & Math', icon: FileText },
              { id: 'id' as const, label: 'ID Card & Privacy', icon: Eye },
              { id: 'liveness' as const, label: 'Face Liveness', icon: ScanFace },
              { id: 'trust' as const, label: 'Trust Certificate', icon: ShieldCheck },
            ].map((tab) => {
              const Icon = tab.icon;
              const active = activeTab === tab.id;
              return (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => setActiveTab(tab.id)}
                  className={`inline-flex items-center gap-2 border-b-2 px-4 py-2.5 text-sm font-medium transition-colors ${
                    active
                      ? 'border-zinc-950 text-zinc-950'
                      : 'border-transparent text-slate-500 hover:text-zinc-900'
                  }`}
                >
                  <Icon className="h-4 w-4" />
                  <span>{tab.label}</span>
                </button>
              );
            })}
          </div>

          <div className="p-5 sm:p-6">
            {activeTab === 'pdf' && (
              <div>
                {!pdf ? (
                  <EmptyWaitingCard
                    title="Waiting for Borrower Bank Statement"
                    description="Ask the borrower to scan the Borrower QR code or open the Borrower Portal to upload their Bank Statement PDF."
                    onShowQr={() => setQrOpen(true)}
                  />
                ) : (
                  <div className="space-y-6">
                    {pdf.is_valid_bank_statement === false && (
                      <div
                        className={`rounded-xl border p-4 text-sm ${
                          pdf.document_type_issue === 'NOT_A_BANK_STATEMENT'
                            ? 'border-red-300 bg-red-50 text-red-950'
                            : 'border-amber-300 bg-amber-50 text-amber-950'
                        }`}
                      >
                        <div className="flex items-center gap-2 font-semibold">
                          <ShieldAlert
                            className={`h-5 w-5 ${
                              pdf.document_type_issue === 'NOT_A_BANK_STATEMENT'
                                ? 'text-red-700'
                                : 'text-amber-700'
                            }`}
                          />
                          <span>
                            {pdf.document_type_issue === 'NOT_A_BANK_STATEMENT'
                              ? 'Invalid Document Submitted — Not a Bank Statement (Blocked)'
                              : 'Unverifiable Scanned / Image-Only PDF (Review Required)'}
                          </span>
                        </div>
                        <p className="mt-1 text-xs opacity-90">
                          {pdf.document_type_issue === 'NOT_A_BANK_STATEMENT'
                            ? 'A non-bank PDF was uploaded. No bank statement headers, account fields, or transaction ledger rows were detected.'
                            : 'This PDF has no selectable text layer. Only original digital bank statements can be verified automatically.'}
                        </p>
                      </div>
                    )}

                    {/* 4 Fixed Top KPI Cards */}
                    <div className="grid gap-4 sm:grid-cols-4">
                      <MetricBox
                        label="PDF Verdict"
                        value={pdf.verdict || pdfStatus || 'ANALYZED'}
                        tone={
                          pdf.verdict === 'BLOCK'
                            ? 'danger'
                            : pdf.verdict === 'FLAG'
                              ? 'warn'
                              : 'clean'
                        }
                      />
                      <MetricBox
                        label="PDF Risk Score"
                        value={formatScore(pdf.risk_score)}
                        mono
                        tone={
                          pdf.risk_score >= 60
                            ? 'danger'
                            : pdf.risk_score >= 20
                              ? 'warn'
                              : 'clean'
                        }
                      />
                      <MetricBox
                        label="Tamper Signals"
                        value={`${tamperSignalsCount}`}
                        mono
                        tone={
                          tamperSignalsCount > 0
                            ? 'danger'
                            : pdf.verdict === 'ALLOW'
                              ? 'clean'
                              : 'warn'
                        }
                      />
                      <MetricBox
                        label="Math Mismatches"
                        value={`${mathMismatchCount}`}
                        mono
                        tone={
                          mathMismatchCount > 0 || !pdf.math_audit_passed
                            ? 'danger'
                            : pdf.verdict === 'ALLOW'
                              ? 'clean'
                              : undefined
                        }
                      />
                    </div>

                    {/* Prominent "Why This Document Was Blocked / Flagged" Panel */}
                    {(pdf.verdict === 'BLOCK' ||
                      pdf.verdict === 'FLAG' ||
                      pdfBlockReasons.length > 0) && (
                      <div
                        className={`rounded-xl border p-5 ${
                          pdf.verdict === 'BLOCK'
                            ? 'border-red-300 bg-red-50/80 text-red-950'
                            : 'border-amber-300 bg-amber-50/80 text-amber-950'
                        }`}
                      >
                        <div className="flex items-center justify-between gap-2">
                          <div className="flex items-center gap-2">
                            <ShieldAlert
                              className={`h-5 w-5 ${
                                pdf.verdict === 'BLOCK' ? 'text-red-700' : 'text-amber-700'
                              }`}
                            />
                            <h3 className="text-sm font-semibold">
                              {pdf.verdict === 'BLOCK'
                                ? 'Why This Document Was Blocked'
                                : 'Detected Fraud Signals'}
                            </h3>
                          </div>
                          <span className="font-mono text-xs font-semibold">
                            {pdf.file_name}
                          </span>
                        </div>

                        <ul className="mt-3 space-y-2.5">
                          {pdfBlockReasons.map((item, idx) => (
                            <li
                              key={idx}
                              className="flex flex-col gap-1 rounded-lg border border-black/10 bg-white/85 px-3.5 py-2.5 text-xs sm:flex-row sm:items-start sm:gap-3"
                            >
                              {item.points !== undefined && (
                                <span
                                  className={`inline-flex shrink-0 items-center rounded-md px-2 py-0.5 font-mono text-[11px] font-semibold ${
                                    item.severity === 'block'
                                      ? 'bg-red-100 text-red-800'
                                      : 'bg-amber-100 text-amber-900'
                                  }`}
                                >
                                  +{item.points} pts
                                </span>
                              )}
                              <div>
                                <div className="font-semibold text-zinc-950">{item.title}</div>
                                <div className="mt-0.5 text-slate-700">{item.detail}</div>
                              </div>
                            </li>
                          ))}
                        </ul>
                      </div>
                    )}

                    {/* Full-Width X-Ray Viewer vs Original Uploaded PDF Switcher */}
                    <div className="rounded-xl border border-slate-200 bg-slate-50/70 p-4">
                      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
                        <div className="inline-flex rounded-lg border border-slate-200 bg-white p-1">
                          <button
                            type="button"
                            onClick={() => setPdfViewMode('xray')}
                            className={`rounded-md px-3 py-1.5 text-xs font-medium transition-colors ${
                              pdfViewMode === 'xray'
                                ? 'bg-zinc-950 text-white'
                                : 'text-slate-600 hover:text-zinc-950'
                            }`}
                          >
                            Forensic X-Ray (Marked)
                          </button>
                          <button
                            type="button"
                            onClick={() => setPdfViewMode('original')}
                            className={`rounded-md px-3 py-1.5 text-xs font-medium transition-colors ${
                              pdfViewMode === 'original'
                                ? 'bg-zinc-950 text-white'
                                : 'text-slate-600 hover:text-zinc-950'
                            }`}
                          >
                            Original Uploaded PDF
                          </button>
                        </div>

                        {pdfViewMode === 'xray' ? (
                          <div className="flex flex-wrap items-center gap-1.5">
                            {annotatedPages.length > 1 && (
                              <div className="mr-1 flex gap-1">
                                {annotatedPages.map((_, i) => (
                                  <button
                                    key={i}
                                    type="button"
                                    onClick={() => setPdfPageIdx(i)}
                                    className={`rounded-md px-2.5 py-1 text-xs font-medium ${
                                      pdfPageIdx === i
                                        ? 'bg-zinc-950 text-white'
                                        : 'border border-slate-200 bg-white text-slate-700'
                                    }`}
                                  >
                                    Page {i + 1}
                                  </button>
                                ))}
                              </div>
                            )}
                            <button
                              type="button"
                              onClick={() => setXrayZoom((z) => Math.max(0.75, Number((z - 0.25).toFixed(2))))}
                              className="inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2 py-1 text-xs font-medium text-zinc-800 hover:bg-slate-50"
                              aria-label="Zoom out"
                            >
                              <ZoomOut className="h-3.5 w-3.5" />
                            </button>
                            <span className="font-mono text-xs text-slate-700">
                              {Math.round(xrayZoom * 100)}%
                            </span>
                            <button
                              type="button"
                              onClick={() => setXrayZoom((z) => Math.min(2.5, Number((z + 0.25).toFixed(2))))}
                              className="inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2 py-1 text-xs font-medium text-zinc-800 hover:bg-slate-50"
                              aria-label="Zoom in"
                            >
                              <ZoomIn className="h-3.5 w-3.5" />
                            </button>
                            <button
                              type="button"
                              onClick={() => setXrayZoom(1)}
                              className="inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2.5 py-1 text-xs font-medium text-zinc-800 hover:bg-slate-50"
                            >
                              <RotateCcw className="h-3.5 w-3.5" />
                              <span>Reset</span>
                            </button>
                            <button
                              type="button"
                              onClick={() =>
                                setZoomedImageUrl(annotatedPages[pdfPageIdx] || annotatedPages[0])
                              }
                              className="inline-flex items-center gap-1 rounded-md bg-zinc-950 px-2.5 py-1 text-xs font-medium text-white hover:bg-zinc-800"
                            >
                              <Maximize2 className="h-3.5 w-3.5" />
                              <span>Full Screen</span>
                            </button>
                          </div>
                        ) : (
                          <a
                            href={originalPdfUrl}
                            target="_blank"
                            rel="noreferrer"
                            className="inline-flex items-center gap-1.5 rounded-md bg-zinc-950 px-3 py-1.5 text-xs font-medium text-white hover:bg-zinc-800"
                          >
                            <span>Open PDF in New Tab</span>
                            <ExternalLink className="h-3.5 w-3.5" />
                          </a>
                        )}
                      </div>

                      {pdfViewMode === 'xray' ? (
                        <div className="space-y-3">
                          <div className="overflow-auto rounded-lg border border-slate-200 bg-white p-2">
                            <img
                              key={pdfCacheKey}
                              src={annotatedPages[pdfPageIdx] || annotatedPages[0]}
                              alt={`Annotated PDF page ${pdfPageIdx + 1}`}
                              style={{ width: `${Math.round(xrayZoom * 100)}%`, maxWidth: 'none' }}
                              className="mx-auto block h-auto rounded"
                            />
                          </div>

                          {pdf.annotations && pdf.annotations.length > 0 && (
                            <div className="rounded-lg border border-slate-200 bg-white p-3.5">
                              <div className="text-xs font-semibold uppercase tracking-wide text-slate-500">
                                Numbered X-Ray Callouts ({pdf.annotations.length})
                              </div>
                              <ul className="mt-2 space-y-2 text-xs">
                                {pdf.annotations.map((ann) => (
                                  <li key={ann.id} className="flex items-start gap-2.5">
                                    <span className="inline-flex shrink-0 items-center rounded bg-red-600 px-1.5 py-0.5 font-mono text-[11px] font-bold text-white">
                                      #{ann.id}
                                    </span>
                                    <div>
                                      <span className="font-semibold text-zinc-950">{ann.label}</span>
                                      {ann.detail && (
                                        <span className="ml-1.5 text-slate-600">— {ann.detail}</span>
                                      )}
                                    </div>
                                  </li>
                                ))}
                              </ul>
                            </div>
                          )}
                        </div>
                      ) : (
                        <iframe
                          key={originalPdfUrl}
                          src={originalPdfUrl}
                          title="Original Uploaded Bank Statement PDF"
                          className="h-[720px] w-full rounded-lg border border-slate-200 bg-white"
                        />
                      )}
                    </div>

                    <div className="grid gap-4 lg:grid-cols-2">
                      <div className="rounded-xl border border-slate-200 p-4">
                        <h3 className="text-sm font-semibold text-zinc-950">Account Holder &amp; Summary</h3>
                        {crossDoc ? (
                          <div className="mt-3 space-y-1 text-xs text-slate-700">
                            <div>
                              Cross-Doc Status:{' '}
                              <span className="font-mono font-semibold text-zinc-950">
                                {crossDoc.status}
                              </span>{' '}
                              ({Math.round(crossDoc.match_score)}% match)
                            </div>
                            {crossDoc.reasons[0] && (
                              <div className="text-slate-600">{crossDoc.reasons[0]}</div>
                            )}
                          </div>
                        ) : (
                          <p className="mt-3 text-xs text-slate-600">
                            Account holder extracted:{' '}
                            <span className="font-mono font-semibold text-zinc-900">
                              {pdf.account_holder_name || 'Not extracted'}
                            </span>
                          </p>
                        )}
                      </div>

                      <div className="rounded-xl border border-slate-200 p-4">
                        <h3 className="text-sm font-semibold text-zinc-950">Cashflow &amp; Integrity</h3>
                        {pdf.cashflow_analysis ? (
                          <div className="mt-3 space-y-2 text-xs text-slate-700">
                            <div className="flex justify-between">
                              <span className="text-slate-500">Rows Audited</span>
                              <span className="font-mono font-medium">
                                {pdf.parsed_row_count ?? pdf.balance_rows.length}
                              </span>
                            </div>
                            <div className="flex justify-between">
                              <span className="text-slate-500">Total Inflow / Outflow</span>
                              <span className="font-mono font-medium">
                                {formatInr(pdf.cashflow_analysis.total_inflow)} /{' '}
                                {formatInr(pdf.cashflow_analysis.total_outflow)}
                              </span>
                            </div>
                            <div className="flex justify-between">
                              <span className="text-slate-500">Circular Round-Trip Ratio</span>
                              <span className="font-mono font-medium">
                                {(pdf.cashflow_analysis.round_trip_ratio * 100).toFixed(0)}%
                              </span>
                            </div>
                            <div className="flex justify-between">
                              <span className="text-slate-500">PDF EOF Revisions</span>
                              <span className="font-mono font-medium">{pdf.eof_count ?? 1}</span>
                            </div>
                          </div>
                        ) : (
                          <p className="mt-3 text-xs text-slate-500">
                            File: <span className="font-mono">{pdf.file_name}</span> | Producer check:{' '}
                            {pdf.producer_check_passed ? 'Passed' : 'Flagged'}
                          </p>
                        )}
                      </div>
                    </div>

                    <div className="rounded-xl border border-slate-200">
                      <div className="border-b border-slate-200 bg-slate-50/70 px-4 py-3">
                        <h3 className="text-sm font-semibold text-zinc-950">
                          Running Balance Arithmetic Audit
                        </h3>
                      </div>
                      {pdf.balance_rows.length === 0 ? (
                        <div className="p-4 text-xs text-slate-500">
                          No structured running-balance transaction rows extracted from this PDF.
                        </div>
                      ) : (
                        <div className="overflow-x-auto">
                          <table className="w-full border-collapse text-left text-xs">
                            <thead>
                              <tr className="border-b border-slate-200 bg-slate-50 text-[11px] font-semibold uppercase text-slate-500">
                                <th className="px-3 py-2">Row</th>
                                <th className="px-3 py-2">Date / Description</th>
                                <th className="px-3 py-2">Type</th>
                                <th className="px-3 py-2 text-right">Prev Bal</th>
                                <th className="px-3 py-2 text-right">Amount</th>
                                <th className="px-3 py-2 text-right">Calculated</th>
                                <th className="px-3 py-2 text-right">Reported</th>
                                <th className="px-3 py-2 text-right">Delta</th>
                              </tr>
                            </thead>
                            <tbody className="divide-y divide-slate-200/70 font-mono">
                              {pdf.balance_rows.map((row) => {
                                const bad = !row.is_math_valid || Math.abs(row.discrepancy) > 0.01;
                                return (
                                  <tr key={row.row_index} className={bad ? 'bg-red-50/70 text-red-900' : ''}>
                                    <td className="px-3 py-2">{row.row_index + 1}</td>
                                    <td className="px-3 py-2 font-sans">
                                      <div className="font-medium">{row.date || '--'}</div>
                                      <div className="max-w-xs truncate text-slate-500">
                                        {row.description || '--'}
                                      </div>
                                    </td>
                                    <td className="px-3 py-2">{row.transaction_type}</td>
                                    <td className="px-3 py-2 text-right">{formatInr(row.previous_balance)}</td>
                                    <td className="px-3 py-2 text-right">{formatInr(row.amount)}</td>
                                    <td className="px-3 py-2 text-right">{formatInr(row.calculated_balance)}</td>
                                    <td className="px-3 py-2 text-right">{formatInr(row.reported_balance)}</td>
                                    <td className="px-3 py-2 text-right font-semibold">
                                      {row.discrepancy >= 0 ? '+' : ''}
                                      {row.discrepancy.toFixed(2)}
                                    </td>
                                  </tr>
                                );
                              })}
                            </tbody>
                          </table>
                        </div>
                      )}
                    </div>

                    <details className="rounded-xl border border-slate-200 bg-slate-50/60 p-4 text-xs">
                      <summary className="cursor-pointer font-semibold text-zinc-900">
                        Technical PDF Details (Producer, SHA-256, Font Inventory, Score Signals)
                      </summary>
                      <div className="mt-3 space-y-3 text-slate-700">
                        <div className="grid gap-2 sm:grid-cols-2">
                          <div>
                            <span className="font-semibold">Producer:</span>{' '}
                            <span className="font-mono">{pdf.pdf_producer || 'Unknown'}</span>
                          </div>
                          <div>
                            <span className="font-semibold">SHA-256:</span>{' '}
                            <span className="font-mono break-all">{pdf.sha256}</span>
                          </div>
                        </div>
                        {pdf.fonts_detected && pdf.fonts_detected.length > 0 && (
                          <div>
                            <div className="font-semibold">Fonts Detected:</div>
                            <div className="mt-1 flex flex-wrap gap-1.5">
                              {pdf.fonts_detected.map((f, i) => (
                                <span
                                  key={i}
                                  className="rounded border border-slate-200 bg-white px-2 py-0.5 font-mono text-[11px]"
                                >
                                  {f.font} ({f.count})
                                </span>
                              ))}
                            </div>
                          </div>
                        )}
                        {loanCase.score_breakdown.length > 0 && (
                          <div>
                            <div className="font-semibold">Case Score Breakdown:</div>
                            <ul className="mt-1 space-y-1">
                              {loanCase.score_breakdown.map((sig, i) => (
                                <li key={i} className="font-mono text-[11px]">
                                  +{sig.points} pts [{sig.signal}] — {sig.detail}
                                </li>
                              ))}
                            </ul>
                          </div>
                        )}
                      </div>
                    </details>
                  </div>
                )}
              </div>
            )}

            {activeTab === 'id' && (
              <div>
                {!idRep ? (
                  <EmptyWaitingCard
                    title="Waiting for Borrower ID Card"
                    description="The borrower draws redactions directly on their own device before sending the image for Error Level Analysis."
                    onShowQr={() => setQrOpen(true)}
                  />
                ) : (
                  <div className="space-y-6">
                    <div className="grid gap-4 sm:grid-cols-4">
                      <MetricBox label="ID Verdict" value={idRep.verdict || idStatus || 'ANALYZED'} />
                      <MetricBox
                        label="DPDP Privacy Mask"
                        value={idRep.dpdp_compliant ? 'Verified' : 'Unverified'}
                        tone={idRep.dpdp_compliant ? 'clean' : 'warn'}
                      />
                      <MetricBox
                        label="Suspicious ELA Blocks"
                        value={`${idRep.suspicious_blocks_count ?? 0}`}
                        mono
                        tone={(idRep.suspicious_blocks_count ?? 0) > 0 ? 'danger' : 'clean'}
                      />
                      <MetricBox
                        label="ELA Forgery Score"
                        value={
                          idRep.ela_score !== null && idRep.ela_score !== undefined
                            ? idRep.ela_score.toFixed(2)
                            : '--'
                        }
                        mono
                      />
                    </div>

                    <div className="rounded-xl border border-slate-200 bg-slate-50/70 p-4">
                      <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
                        <div>
                          <h3 className="text-sm font-semibold text-zinc-950">ID Inspection Viewer</h3>
                          <p className="text-xs text-slate-500">
                            Toggle between the borrower-masked ID and its Error Level Analysis (ELA) splice heatmap.
                          </p>
                        </div>
                        <div className="inline-flex rounded-lg border border-slate-200 bg-white p-1">
                          <button
                            type="button"
                            onClick={() => setIdViewMode('masked')}
                            className={`rounded-md px-3 py-1 text-xs font-medium ${
                              idViewMode === 'masked'
                                ? 'bg-zinc-950 text-white'
                                : 'text-slate-600 hover:text-zinc-950'
                            }`}
                          >
                            Masked ID
                          </button>
                          <button
                            type="button"
                            disabled={!elaHeatmapUrl}
                            onClick={() => setIdViewMode('ela')}
                            className={`rounded-md px-3 py-1 text-xs font-medium disabled:opacity-40 ${
                              idViewMode === 'ela'
                                ? 'bg-zinc-950 text-white'
                                : 'text-slate-600 hover:text-zinc-950'
                            }`}
                          >
                            Forgery Heatmap (ELA)
                          </button>
                        </div>
                      </div>

                      <div className="flex min-h-64 items-center justify-center overflow-hidden rounded-lg border border-slate-200 bg-white p-4">
                        {idViewMode === 'masked' ? (
                          maskedIdUrl ? (
                            <img
                              key={maskedIdUrl}
                              src={maskedIdUrl}
                              alt="Masked Borrower ID"
                              className="max-h-96 w-auto rounded object-contain"
                            />
                          ) : (
                            <span className="text-xs text-slate-500">ID image unavailable.</span>
                          )
                        ) : elaHeatmapUrl ? (
                          <img
                            key={elaHeatmapUrl}
                            src={elaHeatmapUrl}
                            alt="ELA Forgery Heatmap"
                            className="max-h-96 w-auto rounded object-contain"
                          />
                        ) : (
                          <span className="text-xs text-slate-500">ELA heatmap not generated.</span>
                        )}
                      </div>
                    </div>

                    <div className="grid gap-4 lg:grid-cols-2">
                      <div className="rounded-xl border border-slate-200 p-4 text-xs">
                        <h3 className="text-sm font-semibold text-zinc-950">DPDP Redaction Coverage</h3>
                        <p className="mt-2 text-slate-600">
                          Masked area coverage:{' '}
                          <span className="font-mono font-semibold text-zinc-950">
                            {idRep.dpdp_masked_area_pct !== null && idRep.dpdp_masked_area_pct !== undefined
                              ? `${idRep.dpdp_masked_area_pct.toFixed(1)}%`
                              : '--'}
                          </span>{' '}
                          | Face preserved: {idRep.face_preserved ? 'Yes' : 'No'}
                        </p>
                        <div className="mt-3 flex flex-wrap gap-1.5">
                          {idRep.masked_attributes.map((attr) => (
                            <span
                              key={attr}
                              className="rounded-md border border-emerald-200 bg-emerald-50 px-2 py-0.5 font-mono text-[11px] font-medium text-emerald-800"
                            >
                              {attr}
                            </span>
                          ))}
                        </div>
                      </div>

                      <div className="rounded-xl border border-slate-200 p-4 text-xs">
                        <h3 className="text-sm font-semibold text-zinc-950">Image &amp; Software Checks</h3>
                        <ul className="mt-2 space-y-1.5 text-slate-700">
                          {(!idRep.software_flags || idRep.software_flags.length === 0) &&
                          (!idRep.reasons || idRep.reasons.length === 0) ? (
                            <li className="text-emerald-700">
                              No photo-editing software signatures or pixel splicing detected.
                            </li>
                          ) : (
                            [...(idRep.software_flags || []), ...(idRep.reasons || [])].map((item, i) => (
                              <li key={i} className="flex items-start gap-2">
                                <span className="mt-1 h-1.5 w-1.5 shrink-0 rounded-full bg-amber-500" />
                                <span>{item}</span>
                              </li>
                            ))
                          )}
                        </ul>
                      </div>
                    </div>
                  </div>
                )}
              </div>
            )}

            {activeTab === 'liveness' && (
              <div>
                {!live ? (
                  <EmptyWaitingCard
                    title="Waiting for 3-Second Face Liveness"
                    description="The borrower completes a live 3-color screen flash challenge on webcam or Android camera."
                    onShowQr={() => setQrOpen(true)}
                  />
                ) : (
                  <div className="space-y-6">
                    <div className="grid gap-4 sm:grid-cols-4">
                      <MetricBox
                        label="Liveness Result"
                        value={live.passed ? 'PASSED' : live.verdict || 'FAILED'}
                        tone={live.passed ? 'clean' : 'danger'}
                      />
                      <MetricBox
                        label="Face Detected"
                        value={live.face_detected ? 'Yes' : 'No'}
                        tone={live.face_detected ? 'clean' : 'danger'}
                      />
                      <MetricBox
                        label="Reflection Match"
                        value={`${Math.round(live.reflection_confidence * 100)}%`}
                        mono
                      />
                      <MetricBox
                        label="Screen Moire Score"
                        value={
                          live.moire_score !== null && live.moire_score !== undefined
                            ? live.moire_score.toFixed(2)
                            : '--'
                        }
                        mono
                      />
                    </div>

                    <div className="rounded-xl border border-slate-200 p-4">
                      <h3 className="text-sm font-semibold text-zinc-950">
                        3-Color Optical Reflection Sequence
                      </h3>
                      <p className="mt-1 text-xs text-slate-500">
                        Expected flash colors projected onto borrower face compared against chromatic shifts measured across returned frames.
                      </p>

                      <div className="mt-4 grid gap-3 sm:grid-cols-3">
                        {live.expected_sequence.map((expectedHex, idx) => {
                          const detected = live.detected_sequence[idx] || 'Not measured';
                          return (
                            <div
                              key={idx}
                              className="rounded-lg border border-slate-200 bg-slate-50/70 p-3 text-xs"
                            >
                              <div className="flex items-center gap-2">
                                <span
                                  className="h-4 w-4 rounded border border-slate-300"
                                  style={{ backgroundColor: expectedHex }}
                                />
                                <span className="font-semibold text-zinc-900">
                                  Flash #{idx + 1}: {colorLabel(expectedHex)}
                                </span>
                              </div>
                              <div className="mt-2 font-mono text-[11px] text-slate-600">
                                Expected: {expectedHex}
                              </div>
                              <div className="font-mono text-[11px] text-zinc-900">
                                Detected: {detected}
                              </div>
                            </div>
                          );
                        })}
                      </div>
                    </div>

                    <div className="rounded-xl border border-slate-200 p-4 text-xs">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <h3 className="text-sm font-semibold text-zinc-950">Anti-Spoof Notes</h3>
                        <span className="font-mono text-slate-600">
                          Natural Motion:{' '}
                          {live.motion_detected === null || live.motion_detected === undefined
                            ? '--'
                            : live.motion_detected
                              ? 'Detected'
                              : 'Minimal'}
                        </span>
                      </div>
                      <ul className="mt-2 space-y-1.5 text-slate-700">
                        {(!live.anti_spoof_notes || live.anti_spoof_notes.length === 0) &&
                        (!live.reasons || live.reasons.length === 0) ? (
                          <li className="text-emerald-700">
                            Skin-tone optical flash response matches physical live presence.
                          </li>
                        ) : (
                          [...(live.anti_spoof_notes || []), ...(live.reasons || [])].map((note, i) => (
                            <li key={i} className="flex items-start gap-2">
                              <span className="mt-1 h-1.5 w-1.5 shrink-0 rounded-full bg-slate-400" />
                              <span>{note}</span>
                            </li>
                          ))
                        )}
                      </ul>
                    </div>
                  </div>
                )}
              </div>
            )}

            {activeTab === 'trust' && (
              <div>
                {!trust ? (
                  <EmptyWaitingCard
                    title="Trust Certificate Not Yet Minted"
                    description="ProofRail signs an Ed25519 Trust Certificate once the borrower completes verification checks."
                    onShowQr={() => setQrOpen(true)}
                  />
                ) : (
                  <div className="space-y-6">
                    <div className="grid gap-4 sm:grid-cols-3">
                      <MetricBox
                        label="Signature Algorithm"
                        value={trust.header?.alg || 'EdDSA'}
                        mono
                      />
                      <MetricBox
                        label="Key ID"
                        value={trust.key_id || trust.header?.kid || 'proofrail-v1'}
                        mono
                      />
                      <MetricBox
                        label="Certificate ID"
                        value={trust.token_id ? `${trust.token_id.slice(0, 12)}...` : 'Minted'}
                        mono
                      />
                    </div>

                    <div className="flex flex-wrap items-center gap-2">
                      <button
                        type="button"
                        onClick={() => void handleVerifySignature(false)}
                        disabled={verifyBusy}
                        className="inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white hover:bg-zinc-800 disabled:opacity-50"
                      >
                        <ShieldCheck className="h-4 w-4" />
                        <span>{verifyBusy && !verifyTamperMode ? 'Verifying...' : 'Verify Signature'}</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => void handleVerifySignature(true)}
                        disabled={verifyBusy}
                        className="inline-flex items-center gap-1.5 rounded-lg border border-red-300 bg-white px-4 py-2 text-sm font-medium text-red-700 hover:bg-red-50 disabled:opacity-50"
                      >
                        <ShieldAlert className="h-4 w-4" />
                        <span>{verifyBusy && verifyTamperMode ? 'Testing...' : 'Test 1-Char Tamper'}</span>
                      </button>
                      <button
                        type="button"
                        onClick={handleCopyCertificate}
                        className="inline-flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-zinc-800 hover:bg-slate-50"
                      >
                        {copiedCert ? (
                          <Check className="h-4 w-4 text-emerald-600" />
                        ) : (
                          <Copy className="h-4 w-4" />
                        )}
                        <span>{copiedCert ? 'Copied JSON' : 'Copy Certificate JSON'}</span>
                      </button>
                    </div>

                    {verifyResult && (
                      <div
                        className={`rounded-xl border p-4 text-sm ${
                          verifyResult.is_valid && !verifyResult.revoked
                            ? 'border-emerald-200 bg-emerald-50 text-emerald-900'
                            : 'border-red-200 bg-red-50 text-red-900'
                        }`}
                      >
                        <div className="flex items-center gap-2 font-semibold">
                          {verifyResult.is_valid && !verifyResult.revoked ? (
                            <CheckCircle2 className="h-5 w-5 text-emerald-600" />
                          ) : (
                            <XCircle className="h-5 w-5 text-red-600" />
                          )}
                          <span>
                            {verifyResult.is_valid && !verifyResult.revoked
                              ? 'Ed25519 Signature Validated'
                              : verifyTamperMode
                                ? 'Tamper Detected — Signature Rejected'
                                : 'Signature Invalid or Revoked'}
                          </span>
                        </div>
                        <p className="mt-1 text-xs">{verifyResult.verification_notes}</p>
                        <div className="mt-2 flex flex-wrap gap-4 font-mono text-[11px]">
                          <span>Issuer: {verifyResult.issuer}</span>
                          <span>Verdict: {verifyResult.verdict}</span>
                          <span>Signed: {formatShortDate(verifyResult.signed_at)}</span>
                        </div>
                      </div>
                    )}

                    <details className="rounded-xl border border-slate-200 bg-slate-50/60 p-4 text-xs">
                      <summary className="cursor-pointer font-semibold text-zinc-900">
                        View Raw Certificate JSON
                      </summary>
                      <pre className="mt-3 max-h-96 overflow-auto rounded-lg border border-slate-200 bg-white p-3 font-mono text-[11px] text-zinc-800">
                        {JSON.stringify(trust, null, 2)}
                      </pre>
                    </details>
                  </div>
                )}
              </div>
            )}
          </div>
        </section>
      </div>

      <BorrowerQrModal open={qrOpen} loanCase={loanCase} onClose={() => setQrOpen(false)} />

      {rejectOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-zinc-950/40 p-4 backdrop-blur-xs">
          <div className="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-xl">
            <h2 className="text-lg font-semibold text-zinc-950">Reject Loan Case</h2>
            <p className="mt-1 text-sm text-slate-600">
              Optionally provide a decline reason for the case audit log.
            </p>
            <textarea
              rows={3}
              value={rejectReason}
              onChange={(e) => setRejectReason(e.target.value)}
              placeholder="e.g. Unreconciled bank balance rows or failed ID verification."
              className="mt-4 w-full rounded-lg border border-slate-300 bg-white p-3 text-sm text-zinc-950 outline-none focus:border-zinc-950"
            />
            <div className="mt-4 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => setRejectOpen(false)}
                className="rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-zinc-800 hover:bg-slate-50"
              >
                Cancel
              </button>
              <button
                type="button"
                disabled={decisionBusy}
                onClick={() => void handleDecision('REJECT', rejectReason)}
                className="rounded-lg bg-red-600 px-4 py-2 text-sm font-medium text-white hover:bg-red-700 disabled:opacity-50"
              >
                {decisionBusy ? 'Rejecting...' : 'Confirm Reject'}
              </button>
            </div>
          </div>
        </div>
      )}

      {zoomedImageUrl && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center bg-zinc-950/85 p-4"
          onClick={() => setZoomedImageUrl(null)}
        >
          <button
            type="button"
            onClick={() => setZoomedImageUrl(null)}
            className="absolute top-4 right-4 rounded-lg bg-white p-2 text-zinc-950 shadow-lg"
            aria-label="Close zoom"
          >
            <X className="h-5 w-5" />
          </button>
          <img
            src={zoomedImageUrl}
            alt="Zoomed Forensic View"
            className="max-h-[92vh] max-w-[96vw] rounded-lg bg-white object-contain shadow-2xl"
            onClick={(e) => e.stopPropagation()}
          />
        </div>
      )}
    </LenderLayout>
  );
}

function MetricBox({
  label,
  value,
  mono,
  tone,
}: {
  label: string;
  value: string;
  mono?: boolean;
  tone?: 'clean' | 'warn' | 'danger';
}) {
  const toneCls =
    tone === 'clean'
      ? 'border-emerald-300 bg-emerald-50/60 text-emerald-950'
      : tone === 'warn'
        ? 'border-amber-300 bg-amber-50/60 text-amber-950'
        : tone === 'danger'
          ? 'border-red-300 bg-red-50/70 text-red-950'
          : 'border-slate-200 bg-slate-50/60 text-zinc-950';

  return (
    <div className={`rounded-xl border p-3.5 ${toneCls}`}>
      <div className="text-[11px] font-semibold uppercase tracking-wide opacity-75">{label}</div>
      <div className={`mt-1 text-base font-semibold ${mono ? 'font-mono' : ''}`}>{value}</div>
    </div>
  );
}

function EmptyWaitingCard({
  title,
  description,
  onShowQr,
}: {
  title: string;
  description: string;
  onShowQr: () => void;
}) {
  return (
    <div className="flex flex-col items-center justify-center rounded-xl border border-dashed border-slate-300 bg-slate-50/60 px-6 py-12 text-center">
      <p className="text-sm font-semibold text-zinc-900">{title}</p>
      <p className="mt-1 max-w-md text-xs text-slate-600">{description}</p>
      <button
        type="button"
        onClick={onShowQr}
        className="mt-4 inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-xs font-medium text-white hover:bg-zinc-800"
      >
        <QrCode className="h-3.5 w-3.5" />
        <span>Show Borrower QR</span>
      </button>
    </div>
  );
}
