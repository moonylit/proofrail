import { useState } from 'react';
import { CheckCircle2, Download, ShieldAlert, ShieldCheck, XCircle } from 'lucide-react';
import { LenderLayout } from '../components/LenderLayout';
import { listCases, verifyTrustToken } from '../lib/api';
import { formatShortDate } from '../lib/format';
import type { TrustToken, VerifyTrustTokenResponse } from '../types/proofrail';

export function VerifyCertificatePage() {
  const [jsonInput, setJsonInput] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<VerifyTrustTokenResponse | null>(null);
  const [tamperedTest, setTamperedTest] = useState(false);

  const handleLoadLatest = async () => {
    setBusy(true);
    setError(null);
    setResult(null);
    try {
      const { cases } = await listCases(50);
      const match = cases.find((c) => Boolean(c.trust_token));
      if (!match || !match.trust_token) {
        setError('No completed case with a minted Trust Certificate was found yet.');
        return;
      }
      setJsonInput(JSON.stringify(match.trust_token, null, 2));
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to fetch cases from Gateway.');
    } finally {
      setBusy(false);
    }
  };

  const runVerification = async (tamper: boolean) => {
    setError(null);
    setResult(null);
    setTamperedTest(tamper);

    let parsed: TrustToken;
    try {
      parsed = JSON.parse(jsonInput) as TrustToken;
    } catch {
      setError('Paste a valid JSON Trust Certificate before verifying.');
      return;
    }

    if (!parsed || typeof parsed !== 'object' || !parsed.signature || !parsed.payload) {
      setError('Certificate JSON must include "header", "payload", "signature", and "public_key".');
      return;
    }

    if (tamper) {
      const cloned = JSON.parse(JSON.stringify(parsed)) as TrustToken;
      const sig = cloned.signature;
      const last = sig.slice(-1);
      cloned.signature = sig.slice(0, -1) + (last === 'A' ? 'B' : 'A');
      parsed = cloned;
      setJsonInput(JSON.stringify(parsed, null, 2));
    }

    setBusy(true);
    try {
      const res = await verifyTrustToken(parsed);
      setResult(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Verification request failed.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <LenderLayout>
      <div className="space-y-6">
        <header className="flex flex-col justify-between gap-4 sm:flex-row sm:items-center">
          <div>
            <h1 className="text-2xl font-semibold tracking-tight text-zinc-950">
              Verify Trust Certificate
            </h1>
            <p className="mt-1 text-sm text-slate-600">
              Partner verifier for signed ProofRail Ed25519 Trust Certificates. Validate authenticity or test 1-character tamper rejection.
            </p>
          </div>
          <button
            type="button"
            disabled={busy}
            onClick={() => void handleLoadLatest()}
            className="inline-flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-zinc-900 transition-colors hover:bg-slate-50 disabled:opacity-50"
          >
            <Download className="h-4 w-4" />
            <span>Load Latest Case Certificate</span>
          </button>
        </header>

        <section className="rounded-xl border border-slate-200/80 bg-white/90 p-5 shadow-sm backdrop-blur-md">
          <label
            htmlFor="trust-cert-input"
            className="block text-xs font-semibold uppercase tracking-wide text-slate-600"
          >
            Ed25519 Trust Certificate JSON
          </label>
          <textarea
            id="trust-cert-input"
            rows={12}
            value={jsonInput}
            onChange={(e) => setJsonInput(e.target.value)}
            placeholder='{"header":{"alg":"EdDSA"},"payload":{...},"signature":"...","public_key":"..."}'
            className="mt-2 w-full rounded-xl border border-slate-300 bg-slate-50/50 p-3.5 font-mono text-xs text-zinc-900 outline-none focus:border-zinc-950 focus:bg-white focus:ring-2 focus:ring-zinc-950/10"
          />

          <div className="mt-4 flex flex-wrap items-center gap-2">
            <button
              type="button"
              disabled={busy || !jsonInput.trim()}
              onClick={() => void runVerification(false)}
              className="inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-zinc-800 disabled:opacity-50"
            >
              <ShieldCheck className="h-4 w-4" />
              <span>{busy && !tamperedTest ? 'Verifying...' : 'Verify Certificate'}</span>
            </button>
            <button
              type="button"
              disabled={busy || !jsonInput.trim()}
              onClick={() => void runVerification(true)}
              className="inline-flex items-center gap-1.5 rounded-lg border border-red-300 bg-white px-4 py-2 text-sm font-medium text-red-700 transition-colors hover:bg-red-50 disabled:opacity-50"
            >
              <ShieldAlert className="h-4 w-4" />
              <span>Tamper 1 Char &amp; Re-Verify</span>
            </button>
          </div>
        </section>

        {error && (
          <div className="rounded-xl border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
            {error}
          </div>
        )}

        {result && (
          <section
            className={`rounded-xl border p-5 shadow-sm ${
              result.is_valid && !result.revoked
                ? 'border-emerald-200 bg-emerald-50 text-emerald-950'
                : 'border-red-200 bg-red-50 text-red-950'
            }`}
          >
            <div className="flex items-center gap-2.5 text-base font-semibold">
              {result.is_valid && !result.revoked ? (
                <CheckCircle2 className="h-5 w-5 text-emerald-600" />
              ) : (
                <XCircle className="h-5 w-5 text-red-600" />
              )}
              <span>
                {result.is_valid && !result.revoked
                  ? 'Valid ProofRail Ed25519 Signature'
                  : 'Invalid or Tampered Certificate'}
              </span>
            </div>
            <p className="mt-1.5 text-sm">{result.verification_notes}</p>
            <div className="mt-4 grid gap-3 border-t border-black/10 pt-3 font-mono text-xs sm:grid-cols-3">
              <div>
                <span className="opacity-70">Case ID: </span>
                <span>{result.case_id || '--'}</span>
              </div>
              <div>
                <span className="opacity-70">Verdict: </span>
                <span>{result.verdict || '--'}</span>
              </div>
              <div>
                <span className="opacity-70">Signed At: </span>
                <span>{formatShortDate(result.signed_at)}</span>
              </div>
              <div>
                <span className="opacity-70">Issuer: </span>
                <span>{result.issuer}</span>
              </div>
              <div>
                <span className="opacity-70">Key ID: </span>
                <span>{result.key_id || '--'}</span>
              </div>
              <div>
                <span className="opacity-70">Revoked: </span>
                <span>{result.revoked ? 'Yes' : 'No'}</span>
              </div>
            </div>
          </section>
        )}
      </div>
    </LenderLayout>
  );
}
