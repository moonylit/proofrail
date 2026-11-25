import type { CaseStatus, CheckStatus, RiskVerdict } from '../types/proofrail';

export function VerdictBadge({ verdict }: { verdict: RiskVerdict | string | null | undefined }) {
  if (!verdict) {
    return (
      <span className="inline-flex items-center rounded-full border border-slate-200 bg-slate-100 px-2.5 py-0.5 text-xs font-medium text-slate-600">
        Pending
      </span>
    );
  }
  const upper = verdict.toUpperCase();
  if (upper === 'ALLOW') {
    return (
      <span className="inline-flex items-center rounded-full border border-emerald-200 bg-emerald-50 px-2.5 py-0.5 text-xs font-semibold text-emerald-700">
        CLEAN
      </span>
    );
  }
  if (upper === 'FLAG') {
    return (
      <span className="inline-flex items-center rounded-full border border-amber-200 bg-amber-50 px-2.5 py-0.5 text-xs font-semibold text-amber-800">
        REVIEW
      </span>
    );
  }
  return (
    <span className="inline-flex items-center rounded-full border border-red-200 bg-red-50 px-2.5 py-0.5 text-xs font-semibold text-red-700">
      FRAUD
    </span>
  );
}

export function CaseStatusBadge({ status }: { status: CaseStatus | string }) {
  const styles: Record<string, string> = {
    PENDING: 'border-slate-200 bg-slate-100 text-slate-700',
    IN_PROGRESS: 'border-amber-200 bg-amber-50 text-amber-800',
    VERDICT_READY: 'border-sky-200 bg-sky-50 text-sky-800',
    APPROVED: 'border-emerald-200 bg-emerald-50 text-emerald-700',
    REJECTED: 'border-red-200 bg-red-50 text-red-700',
  };
  const labels: Record<string, string> = {
    PENDING: 'Waiting',
    IN_PROGRESS: 'In Progress',
    VERDICT_READY: 'Ready for Review',
    APPROVED: 'Approved',
    REJECTED: 'Declined',
  };
  const cls = styles[status] ?? styles.PENDING;
  const label = labels[status] ?? status;
  return (
    <span className={`inline-flex items-center rounded-md border px-2 py-0.5 text-xs font-medium ${cls}`}>
      {label}
    </span>
  );
}

export function CheckDot({
  label,
  status,
}: {
  label: string;
  status: CheckStatus | string | null | undefined;
}) {
  let dotCls = 'bg-slate-300';
  let textCls = 'text-slate-500';
  let stateText = 'Wait';

  if (status === 'PASSED') {
    dotCls = 'bg-emerald-500';
    textCls = 'text-emerald-700';
    stateText = 'Pass';
  } else if (status === 'FLAGGED') {
    dotCls = 'bg-amber-500';
    textCls = 'text-amber-700';
    stateText = 'Flag';
  } else if (status === 'FAILED') {
    dotCls = 'bg-red-500';
    textCls = 'text-red-700';
    stateText = 'Fail';
  }

  return (
    <span
      className="inline-flex items-center gap-1.5 rounded-md border border-slate-200/80 bg-white px-2 py-0.5 text-xs"
      title={`${label}: ${status ?? 'Waiting'}`}
    >
      <span className={`h-2 w-2 rounded-full ${dotCls}`} />
      <span className="font-medium text-zinc-700">{label}</span>
      <span className={`font-mono text-[11px] ${textCls}`}>{stateText}</span>
    </span>
  );
}
