import { useEffect, useState } from 'react';
import { Check, Copy, ExternalLink, Smartphone, X } from 'lucide-react';
import { QRCodeSVG } from 'qrcode.react';
import { checkHealth } from '../lib/api';
import type { Case } from '../types/proofrail';

interface BorrowerQrModalProps {
  open: boolean;
  loanCase: Case;
  onClose: () => void;
}

export function BorrowerQrModal({ open, loanCase, onClose }: BorrowerQrModalProps) {
  const [lanBaseUrl, setLanBaseUrl] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    if (!open) return;
    let active = true;
    checkHealth()
      .then(({ health }) => {
        if (!active) return;
        const candidate = (health.lan_url || health.gateway_url || '').replace(/\/+$/, '');
        if (candidate) setLanBaseUrl(candidate);
      })
      .catch(() => {
        // Fallback to case payload
      });
    return () => {
      active = false;
    };
  }, [open]);

  if (!open) return null;

  const fallbackGateway = (loanCase.qr_payload?.gateway_url || window.location.origin).replace(/\/+$/, '');
  const baseUrl = lanBaseUrl || fallbackGateway;
  const cleanVerifyUrl = `${baseUrl}/verify/${loanCase.id}`;
  const relativePortalPath = `/verify/${loanCase.id}`;

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(cleanVerifyUrl);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      // Clipboard fallback ignored
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-zinc-950/40 p-4 backdrop-blur-xs">
      <div className="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-xl">
        <div className="flex items-start justify-between gap-4">
          <div>
            <h2 className="text-lg font-semibold text-zinc-950">Borrower Verification Link</h2>
            <p className="mt-1 text-sm text-slate-600">
              Scan on a phone on the same Wi-Fi, or open the Borrower Portal directly in this browser.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg p-1.5 text-slate-400 transition-colors hover:bg-slate-100 hover:text-zinc-950"
            aria-label="Close QR dialog"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="mt-5 flex flex-col items-center rounded-xl border border-slate-200 bg-slate-50/70 p-6">
          <div className="rounded-xl border border-slate-200 bg-white p-4 shadow-xs">
            <QRCodeSVG value={cleanVerifyUrl} size={208} level="M" />
          </div>
          <div className="mt-4 flex items-center gap-1.5 text-xs font-medium text-slate-600">
            <Smartphone className="h-3.5 w-3.5" />
            <span>Point phone camera or ProofRail Android App at QR code</span>
          </div>
        </div>

        <div className="mt-4">
          <label className="block text-xs font-semibold uppercase tracking-wide text-slate-500">
            Borrower URL
          </label>
          <div className="mt-1.5 flex items-center gap-2">
            <input
              type="text"
              readOnly
              value={cleanVerifyUrl}
              className="w-full rounded-lg border border-slate-200 bg-slate-50 px-3 py-2 font-mono text-xs text-zinc-800 outline-none"
            />
            <button
              type="button"
              onClick={handleCopy}
              className="inline-flex shrink-0 items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-2 text-xs font-medium text-zinc-800 transition-colors hover:bg-slate-50"
            >
              {copied ? <Check className="h-3.5 w-3.5 text-emerald-600" /> : <Copy className="h-3.5 w-3.5" />}
              <span>{copied ? 'Copied' : 'Copy'}</span>
            </button>
          </div>
        </div>

        <div className="mt-5 flex items-center justify-between gap-2 border-t border-slate-200 pt-4">
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-zinc-800 transition-colors hover:bg-slate-50"
          >
            Close
          </button>
          <a
            href={relativePortalPath}
            target="_blank"
            rel="noreferrer"
            className="inline-flex items-center gap-2 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-zinc-800"
          >
            <span>Open Borrower Portal</span>
            <ExternalLink className="h-4 w-4" />
          </a>
        </div>
      </div>
    </div>
  );
}
