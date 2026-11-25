import { useState, type FormEvent } from 'react';
import { X } from 'lucide-react';
import { createCase } from '../lib/api';
import type { Case } from '../types/proofrail';

interface NewCaseModalProps {
  open: boolean;
  onClose: () => void;
  onCreated: (created: Case) => void;
}

export function NewCaseModal({ open, onClose, onCreated }: NewCaseModalProps) {
  const [borrowerName, setBorrowerName] = useState('');
  const [borrowerId, setBorrowerId] = useState('');
  const [requestedAmount, setRequestedAmount] = useState('250000');
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (!open) return null;

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);

    const name = borrowerName.trim();
    const id = borrowerId.trim();
    const amount = Number(requestedAmount);

    if (!name || !id) {
      setError('Borrower name and Borrower ID are required.');
      return;
    }
    if (!Number.isFinite(amount) || amount <= 0) {
      setError('Enter a valid loan amount greater than 0.');
      return;
    }

    setSubmitting(true);
    try {
      const created = await createCase({
        borrower_name: name,
        borrower_id: id,
        requested_amount: amount,
      });
      setBorrowerName('');
      setBorrowerId('');
      setRequestedAmount('250000');
      onCreated(created);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to create loan case.');
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-zinc-950/40 p-4 backdrop-blur-xs">
      <div className="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-xl">
        <div className="flex items-start justify-between gap-4">
          <div>
            <h2 className="text-lg font-semibold text-zinc-950">New Loan Case</h2>
            <p className="mt-1 text-sm text-slate-600">
              Create a verification case to generate a Borrower Portal link and QR code.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg p-1.5 text-slate-400 transition-colors hover:bg-slate-100 hover:text-zinc-950"
            aria-label="Close modal"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="mt-5 space-y-4">
          <div>
            <label htmlFor="borrower-name" className="block text-xs font-semibold uppercase tracking-wide text-slate-600">
              Borrower Name
            </label>
            <input
              id="borrower-name"
              type="text"
              value={borrowerName}
              onChange={(e) => setBorrowerName(e.target.value)}
              placeholder="e.g. Aarav Sharma"
              required
              className="mt-1.5 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 text-sm text-zinc-950 outline-none focus:border-zinc-950 focus:ring-2 focus:ring-zinc-950/10"
            />
          </div>

          <div>
            <label htmlFor="borrower-id" className="block text-xs font-semibold uppercase tracking-wide text-slate-600">
              Borrower ID / Reference
            </label>
            <input
              id="borrower-id"
              type="text"
              value={borrowerId}
              onChange={(e) => setBorrowerId(e.target.value)}
              placeholder="e.g. BRW-2026-014"
              required
              className="mt-1.5 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 font-mono text-sm text-zinc-950 outline-none focus:border-zinc-950 focus:ring-2 focus:ring-zinc-950/10"
            />
          </div>

          <div>
            <label htmlFor="requested-amount" className="block text-xs font-semibold uppercase tracking-wide text-slate-600">
              Requested Loan Amount (INR)
            </label>
            <input
              id="requested-amount"
              type="number"
              min="1"
              step="1000"
              value={requestedAmount}
              onChange={(e) => setRequestedAmount(e.target.value)}
              required
              className="mt-1.5 w-full rounded-lg border border-slate-300 bg-white px-3 py-2 font-mono text-sm text-zinc-950 outline-none focus:border-zinc-950 focus:ring-2 focus:ring-zinc-950/10"
            />
          </div>

          {error && (
            <div className="rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-xs font-medium text-red-700">
              {error}
            </div>
          )}

          <div className="flex items-center justify-end gap-2 pt-2">
            <button
              type="button"
              onClick={onClose}
              className="rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-zinc-800 transition-colors hover:bg-slate-50"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={submitting}
              className="rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-zinc-800 disabled:opacity-50"
            >
              {submitting ? 'Creating...' : 'Create Case'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
