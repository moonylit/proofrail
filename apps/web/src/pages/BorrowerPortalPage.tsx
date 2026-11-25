import { useCallback, useEffect, useRef, useState, type ChangeEvent, type FormEvent } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import {
  Camera,
  CheckCircle2,
  Clock,
  Download,
  FileText,
  Lock,
  Shield,
  Smartphone,
  Upload,
} from 'lucide-react';
import { WebcamLivenessModal } from '../components/WebcamLivenessModal';
import { useCaseStream } from '../hooks/useGatewayStreams';
import {
  ApiError,
  apiUrl,
  getCase,
  getEffectiveOrigin,
  uploadBankPdf,
  uploadIdCard,
} from '../lib/api';
import { formatInr } from '../lib/format';
import type { Case } from '../types/proofrail';

export function BorrowerPortalPage() {
  const { caseId } = useParams<{ caseId: string }>();
  const navigate = useNavigate();

  // Entry screen when /borrower has no caseId
  const [entryCaseId, setEntryCaseId] = useState('');

  // Active case state
  const [loanCase, setLoanCase] = useState<Case | null>(null);
  const [loading, setLoading] = useState(Boolean(caseId));
  const [loadError, setLoadError] = useState<string | null>(null);

  // Step 1: PDF Upload
  const [pdfFile, setPdfFile] = useState<File | null>(null);
  const [pdfPasswordProtected, setPdfPasswordProtected] = useState(false);
  const [pdfPassword, setPdfPassword] = useState('');
  const [pdfUploading, setPdfUploading] = useState(false);
  const [pdfMessage, setPdfMessage] = useState<string | null>(null);
  const [pdfError, setPdfError] = useState<string | null>(null);

  // Step 2: ID Card + On-Device Canvas Masking
  const idCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const loadedIdImgRef = useRef<HTMLImageElement | null>(null);
  const [hasIdPreview, setHasIdPreview] = useState(false);
  const [dpdpMaskEnabled, setDpdpMaskEnabled] = useState(true);
  const [maskPositionPct, setMaskPositionPct] = useState(62);
  const [maskThicknessPct, setMaskThicknessPct] = useState(12);
  const [idUploading, setIdUploading] = useState(false);
  const [idMessage, setIdMessage] = useState<string | null>(null);
  const [idError, setIdError] = useState<string | null>(null);

  // Step 3: Webcam Liveness Modal
  const [livenessModalOpen, setLivenessModalOpen] = useState(false);
  const [livenessMessage, setLivenessMessage] = useState<string | null>(null);

  const loadCase = useCallback(async () => {
    if (!caseId) return;
    try {
      const data = await getCase(caseId);
      setLoanCase(data);
      setLoadError(null);
    } catch (err) {
      setLoadError(err instanceof Error ? err.message : 'Unable to load verification case.');
    } finally {
      setLoading(false);
    }
  }, [caseId]);

  useEffect(() => {
    if (caseId) {
      setLoading(true);
      void loadCase();
    } else {
      setLoading(false);
    }
  }, [caseId, loadCase]);

  useCaseStream(caseId, loadCase, 2500);

  // Redraw ID canvas whenever masking controls change
  const renderIdCanvas = useCallback(() => {
    const img = loadedIdImgRef.current;
    const canvas = idCanvasRef.current;
    if (!img || !canvas) return;

    const maxWidth = 900;
    const scale = img.width > maxWidth ? maxWidth / img.width : 1;
    canvas.width = Math.max(1, Math.round(img.width * scale));
    canvas.height = Math.max(1, Math.round(img.height * scale));

    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(img, 0, 0, canvas.width, canvas.height);

    if (dpdpMaskEnabled) {
      const barHeight = Math.max(12, Math.round((canvas.height * maskThicknessPct) / 100));
      const maxTop = canvas.height - barHeight;
      const barTop = Math.min(maxTop, Math.max(0, Math.round((canvas.height * maskPositionPct) / 100)));
      const sideMargin = Math.round(canvas.width * 0.06);
      const barWidth = Math.max(20, canvas.width - sideMargin * 2);

      ctx.fillStyle = '#09090B';
      ctx.fillRect(sideMargin, barTop, barWidth, barHeight);
    }
  }, [dpdpMaskEnabled, maskPositionPct, maskThicknessPct]);

  useEffect(() => {
    renderIdCanvas();
  }, [renderIdCanvas]);

  const handleEntrySubmit = (e: FormEvent) => {
    e.preventDefault();
    const cleaned = entryCaseId.trim();
    if (!cleaned) return;
    navigate(`/verify/${encodeURIComponent(cleaned)}`);
  };

  const handlePdfUpload = async (e: FormEvent) => {
    e.preventDefault();
    if (!caseId || !pdfFile) return;

    setPdfUploading(true);
    setPdfError(null);
    setPdfMessage(null);
    try {
      await uploadBankPdf(caseId, pdfFile, pdfPasswordProtected ? pdfPassword : undefined);
      setPdfMessage('Bank statement uploaded and received for verification.');
      await loadCase();
    } catch (err) {
      if (err instanceof ApiError && err.isPasswordError) {
        setPdfPasswordProtected(true);
        setPdfError(
          'This PDF is password-protected or the password was incorrect. Enter the PDF password above and upload again.',
        );
      } else {
        setPdfError(err instanceof Error ? err.message : 'Unable to upload bank statement.');
      }
    } finally {
      setPdfUploading(false);
    }
  };

  const handleIdFileSelect = (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setIdError(null);
    setIdMessage(null);

    const objectUrl = URL.createObjectURL(file);
    const img = new Image();
    img.onload = () => {
      loadedIdImgRef.current = img;
      setHasIdPreview(true);
      window.setTimeout(() => {
        renderIdCanvas();
        URL.revokeObjectURL(objectUrl);
      }, 0);
    };
    img.onerror = () => {
      URL.revokeObjectURL(objectUrl);
      setIdError('Could not read the selected image file.');
    };
    img.src = objectUrl;
  };

  const handleUploadMaskedId = async () => {
    if (!caseId || !idCanvasRef.current || !hasIdPreview) return;
    setIdUploading(true);
    setIdError(null);
    setIdMessage(null);

    try {
      const blob = await new Promise<Blob>((resolve, reject) => {
        idCanvasRef.current?.toBlob(
          (b) => (b ? resolve(b) : reject(new Error('Could not export masked ID image.'))),
          'image/jpeg',
          0.92,
        );
      });

      const maskedAttrs = dpdpMaskEnabled ? ['aadhaar_number', 'id_number'] : [];
      await uploadIdCard(caseId, blob, maskedAttrs, 'masked_id.jpg');
      setIdMessage('Masked ID image uploaded securely.');
      await loadCase();
    } catch (err) {
      setIdError(err instanceof Error ? err.message : 'Unable to upload ID image.');
    } finally {
      setIdUploading(false);
    }
  };

  if (!caseId) {
    return (
      <div className="min-h-screen bg-slate-50 px-4 py-12 text-zinc-950">
        <div className="mx-auto max-w-lg rounded-2xl border border-slate-200/80 bg-white/95 p-6 shadow-sm backdrop-blur-md sm:p-8">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-zinc-950 text-white">
              <Shield className="h-4 w-4" />
            </div>
            <div>
              <h1 className="text-lg font-semibold tracking-tight text-zinc-950">
                ProofRail Borrower Verification
              </h1>
              <p className="text-xs text-slate-500">Secure document &amp; liveness portal</p>
            </div>
          </div>

          <form onSubmit={handleEntrySubmit} className="mt-6 space-y-4">
            <div>
              <label
                htmlFor="case-id-entry"
                className="block text-xs font-semibold uppercase tracking-wide text-slate-600"
              >
                Enter Your Case ID
              </label>
              <input
                id="case-id-entry"
                type="text"
                value={entryCaseId}
                onChange={(e) => setEntryCaseId(e.target.value)}
                placeholder="Paste Case ID shared by your lender..."
                required
                className="mt-1.5 w-full rounded-lg border border-slate-300 bg-white px-3.5 py-2.5 font-mono text-sm text-zinc-950 outline-none focus:border-zinc-950 focus:ring-2 focus:ring-zinc-950/10"
              />
            </div>

            <button
              type="submit"
              className="w-full rounded-lg bg-zinc-950 px-4 py-2.5 text-sm font-medium text-white transition-colors hover:bg-zinc-800"
            >
              Start Verification
            </button>
          </form>
        </div>
      </div>
    );
  }

  if (loading && !loanCase) {
    return (
      <div className="min-h-screen bg-slate-50 px-4 py-12 text-center text-sm text-slate-600">
        Loading your verification checklist...
      </div>
    );
  }

  if (loadError || !loanCase) {
    return (
      <div className="min-h-screen bg-slate-50 px-4 py-12">
        <div className="mx-auto max-w-lg rounded-2xl border border-red-200 bg-white p-6 text-center shadow-sm">
          <p className="text-sm font-semibold text-red-700">
            {loadError || 'Verification link could not be found.'}
          </p>
          <button
            type="button"
            onClick={() => navigate('/borrower')}
            className="mt-4 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white hover:bg-zinc-800"
          >
            Enter Another Case ID
          </button>
        </div>
      </div>
    );
  }

  const pdfDone = Boolean(loanCase.pdf_report);
  const idDone = Boolean(loanCase.id_report);
  const livenessDone = Boolean(loanCase.liveness_report);
  const allSubmitted = pdfDone && idDone && livenessDone;

  const flashChallenge =
    loanCase.qr_payload?.flash_challenge?.length === 3
      ? loanCase.qr_payload.flash_challenge
      : ['#00FF00', '#0066FF', '#FF00AA'];
  const androidDeepLink = `proofrail://verify?case_id=${encodeURIComponent(
    loanCase.id,
  )}&gateway_url=${encodeURIComponent(getEffectiveOrigin())}&flash=${encodeURIComponent(
    flashChallenge.join(','),
  )}`;

  return (
    <div className="min-h-screen bg-slate-50 px-4 py-8 text-zinc-950">
      <div className="mx-auto max-w-lg space-y-5">
        {/* Clean Borrower Header */}
        <header className="rounded-2xl border border-slate-200/80 bg-white/95 p-5 shadow-sm backdrop-blur-md">
          <div className="flex items-center justify-between gap-3">
            <div className="flex items-center gap-2.5">
              <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-zinc-950 text-white">
                <Shield className="h-4 w-4" />
              </div>
              <div>
                <div className="text-sm font-semibold text-zinc-950">ProofRail Verification</div>
                <div className="font-mono text-[11px] text-slate-500">
                  Case {loanCase.id.slice(0, 8)}...
                </div>
              </div>
            </div>
            <span className="rounded-full border border-slate-200 bg-slate-50 px-2.5 py-1 font-mono text-xs font-medium text-zinc-800">
              {formatInr(loanCase.requested_amount)}
            </span>
          </div>
          <div className="mt-3 border-t border-slate-200/70 pt-3 text-sm">
            Hello <span className="font-semibold">{loanCase.borrower_name}</span>, complete the 3
            steps below to submit your verification.
          </div>
        </header>

        {/* Step 1: Bank Statement PDF */}
        <section className="rounded-2xl border border-slate-200/80 bg-white/95 p-5 shadow-sm backdrop-blur-md">
          <div className="flex items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <FileText className="h-4 w-4 text-zinc-900" />
              <h2 className="text-sm font-semibold text-zinc-950">1. Bank Statement PDF</h2>
            </div>
            <StepDonePill done={pdfDone} />
          </div>
          <p className="mt-1 text-xs text-slate-600">
            Upload your recent bank account statement in PDF format.
          </p>

          <form onSubmit={handlePdfUpload} className="mt-4 space-y-3">
            <label className="flex cursor-pointer items-center justify-between rounded-xl border border-dashed border-slate-300 bg-slate-50/70 px-4 py-3 text-xs hover:bg-slate-100/70">
              <span className="truncate font-medium text-zinc-800">
                {pdfFile ? pdfFile.name : 'Choose PDF bank statement...'}
              </span>
              <span className="ml-2 shrink-0 rounded-md border border-slate-300 bg-white px-2.5 py-1 font-medium text-zinc-800">
                Browse
              </span>
              <input
                type="file"
                accept="application/pdf,.pdf"
                onChange={(e) => {
                  setPdfFile(e.target.files?.[0] || null);
                  setPdfError(null);
                  setPdfMessage(null);
                }}
                className="hidden"
              />
            </label>

            <label className="flex items-center gap-2 text-xs font-medium text-slate-700">
              <input
                type="checkbox"
                checked={pdfPasswordProtected}
                onChange={(e) => setPdfPasswordProtected(e.target.checked)}
                className="h-4 w-4 rounded border-slate-300 accent-zinc-950"
              />
              <span>This PDF is password-protected</span>
            </label>

            {pdfPasswordProtected && (
              <div>
                <div className="relative">
                  <Lock className="pointer-events-none absolute top-2.5 left-3 h-4 w-4 text-slate-400" />
                  <input
                    type="password"
                    value={pdfPassword}
                    onChange={(e) => setPdfPassword(e.target.value)}
                    placeholder="Enter bank PDF password"
                    className="w-full rounded-lg border border-slate-300 bg-white py-2 pr-3 pl-9 font-mono text-sm text-zinc-950 outline-none focus:border-zinc-950"
                  />
                </div>
              </div>
            )}

            {pdfError && (
              <div className="rounded-lg border border-amber-200 bg-amber-50 px-3 py-2 text-xs text-amber-900">
                {pdfError}
              </div>
            )}

            {pdfMessage && (
              <div className="rounded-lg border border-emerald-200 bg-emerald-50 px-3 py-2 text-xs font-medium text-emerald-800">
                {pdfMessage}
              </div>
            )}

            <button
              type="submit"
              disabled={!pdfFile || pdfUploading}
              className="inline-flex w-full items-center justify-center gap-2 rounded-lg bg-zinc-950 px-4 py-2.5 text-sm font-medium text-white transition-colors hover:bg-zinc-800 disabled:opacity-50"
            >
              <Upload className="h-4 w-4" />
              <span>{pdfUploading ? 'Uploading PDF...' : pdfDone ? 'Re-Upload Bank Statement' : 'Upload Bank Statement'}</span>
            </button>
          </form>
        </section>

        {/* Step 2: ID Card & On-Device DPDP Privacy Masking */}
        <section className="rounded-2xl border border-slate-200/80 bg-white/95 p-5 shadow-sm backdrop-blur-md">
          <div className="flex items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <Shield className="h-4 w-4 text-zinc-900" />
              <h2 className="text-sm font-semibold text-zinc-950">2. ID Card &amp; Privacy Masking</h2>
            </div>
            <StepDonePill done={idDone} />
          </div>
          <p className="mt-1 text-xs text-slate-600">
            Mask your sensitive ID number directly in this browser before the photo is uploaded (DPDP compliant).
          </p>

          <div className="mt-4 space-y-3">
            <label className="flex cursor-pointer items-center justify-between rounded-xl border border-dashed border-slate-300 bg-slate-50/70 px-4 py-3 text-xs hover:bg-slate-100/70">
              <span className="font-medium text-zinc-800">
                {hasIdPreview ? 'Choose a different ID photo...' : 'Select or capture ID card photo...'}
              </span>
              <span className="ml-2 shrink-0 rounded-md border border-slate-300 bg-white px-2.5 py-1 font-medium text-zinc-800">
                Select Photo
              </span>
              <input
                type="file"
                accept="image/*"
                onChange={handleIdFileSelect}
                className="hidden"
              />
            </label>

            {hasIdPreview && (
              <div className="space-y-3 rounded-xl border border-slate-200 bg-slate-50/70 p-3">
                <canvas
                  ref={idCanvasRef}
                  className="mx-auto max-h-64 w-auto max-w-full rounded-lg border border-slate-200 bg-white"
                />

                <label className="flex items-center gap-2 text-xs font-medium text-zinc-900">
                  <input
                    type="checkbox"
                    checked={dpdpMaskEnabled}
                    onChange={(e) => setDpdpMaskEnabled(e.target.checked)}
                    className="h-4 w-4 rounded border-slate-300 accent-zinc-950"
                  />
                  <span>Mask Sensitive ID Number on This Device (DPDP)</span>
                </label>

                {dpdpMaskEnabled && (
                  <div className="grid gap-3 sm:grid-cols-2">
                    <div>
                      <div className="flex justify-between text-[11px] font-medium text-slate-600">
                        <span>Mask Position</span>
                        <span className="font-mono">{maskPositionPct}%</span>
                      </div>
                      <input
                        type="range"
                        min={5}
                        max={85}
                        value={maskPositionPct}
                        onChange={(e) => setMaskPositionPct(Number(e.target.value))}
                        className="mt-1 w-full accent-zinc-950"
                      />
                    </div>
                    <div>
                      <div className="flex justify-between text-[11px] font-medium text-slate-600">
                        <span>Mask Thickness</span>
                        <span className="font-mono">{maskThicknessPct}%</span>
                      </div>
                      <input
                        type="range"
                        min={6}
                        max={28}
                        value={maskThicknessPct}
                        onChange={(e) => setMaskThicknessPct(Number(e.target.value))}
                        className="mt-1 w-full accent-zinc-950"
                      />
                    </div>
                  </div>
                )}
              </div>
            )}

            {idError && (
              <div className="rounded-lg border border-red-200 bg-red-50 px-3 py-2 text-xs text-red-700">
                {idError}
              </div>
            )}

            {idMessage && (
              <div className="rounded-lg border border-emerald-200 bg-emerald-50 px-3 py-2 text-xs font-medium text-emerald-800">
                {idMessage}
              </div>
            )}

            <button
              type="button"
              disabled={!hasIdPreview || idUploading}
              onClick={() => void handleUploadMaskedId()}
              className="inline-flex w-full items-center justify-center gap-2 rounded-lg bg-zinc-950 px-4 py-2.5 text-sm font-medium text-white transition-colors hover:bg-zinc-800 disabled:opacity-50"
            >
              <Upload className="h-4 w-4" />
              <span>
                {idUploading
                  ? 'Uploading Masked ID...'
                  : idDone
                    ? 'Mask & Re-Upload ID Card'
                    : 'Mask & Upload ID Card'}
              </span>
            </button>
          </div>
        </section>

        {/* Step 3: 3-Second Face Liveness */}
        <section className="rounded-2xl border border-slate-200/80 bg-white/95 p-5 shadow-sm backdrop-blur-md">
          <div className="flex items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <Camera className="h-4 w-4 text-zinc-900" />
              <h2 className="text-sm font-semibold text-zinc-950">3. 3-Second Face Liveness</h2>
            </div>
            <StepDonePill done={livenessDone} />
          </div>
          <p className="mt-1 text-xs text-slate-600">
            Verify live physical presence with a quick 3-color screen flash on webcam or the ProofRail Android app.
          </p>

          {livenessMessage && (
            <div className="mt-3 rounded-lg border border-emerald-200 bg-emerald-50 px-3 py-2 text-xs font-medium text-emerald-800">
              {livenessMessage}
            </div>
          )}

          <div className="mt-4 space-y-2.5">
            <button
              type="button"
              onClick={() => setLivenessModalOpen(true)}
              className="inline-flex w-full items-center justify-center gap-2 rounded-lg bg-zinc-950 px-4 py-2.5 text-sm font-medium text-white transition-colors hover:bg-zinc-800"
            >
              <Camera className="h-4 w-4" />
              <span>{livenessDone ? 'Re-Run Webcam Liveness Check' : 'Start Webcam Liveness Check'}</span>
            </button>

            <div className="grid gap-2 sm:grid-cols-2">
              <a
                href={androidDeepLink}
                className="inline-flex items-center justify-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-2 text-xs font-medium text-zinc-800 hover:bg-slate-50"
              >
                <Smartphone className="h-3.5 w-3.5" />
                <span>Open Android App</span>
              </a>
              <a
                href={apiUrl('/download/borrower.apk')}
                className="inline-flex items-center justify-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-2 text-xs font-medium text-zinc-800 hover:bg-slate-50"
              >
                <Download className="h-3.5 w-3.5" />
                <span>Download APK</span>
              </a>
            </div>
          </div>
        </section>

        {/* Step 4: Live Application Status Card */}
        <section
          className={`rounded-2xl border p-5 shadow-sm ${
            loanCase.status === 'APPROVED'
              ? 'border-emerald-200 bg-emerald-50 text-emerald-950'
              : loanCase.status === 'REJECTED'
                ? 'border-red-200 bg-red-50 text-red-950'
                : allSubmitted
                  ? 'border-sky-200 bg-sky-50 text-sky-950'
                  : 'border-slate-200/80 bg-white/95 text-zinc-950'
          }`}
        >
          <div className="flex items-center gap-2.5 text-sm font-semibold">
            {loanCase.status === 'APPROVED' || allSubmitted ? (
              <CheckCircle2 className="h-5 w-5 shrink-0" />
            ) : (
              <Clock className="h-5 w-5 shrink-0" />
            )}
            <span>
              {loanCase.status === 'APPROVED'
                ? 'Application Approved'
                : loanCase.status === 'REJECTED'
                  ? 'Application Declined'
                  : allSubmitted
                    ? 'All Documents Submitted — Under Lender Review'
                    : 'Complete All 3 Steps Above'}
            </span>
          </div>
          <p className="mt-1.5 text-xs opacity-80">
            {loanCase.status === 'APPROVED'
              ? 'Your verification is complete and your loan application has been approved.'
              : loanCase.status === 'REJECTED'
                ? 'Please contact your lender representative for further information.'
                : allSubmitted
                  ? 'This page updates automatically as soon as your lender finishes reviewing your application.'
                  : 'Once your Bank Statement, Masked ID Card, and Face Liveness are submitted, your application status will appear here.'}
          </p>
        </section>
      </div>

      <WebcamLivenessModal
        open={livenessModalOpen}
        caseId={loanCase.id}
        flashSequence={flashChallenge}
        onClose={() => setLivenessModalOpen(false)}
        onSuccess={() => {
          setLivenessModalOpen(false);
          setLivenessMessage('Face liveness sequence submitted.');
          void loadCase();
        }}
      />
    </div>
  );
}

function StepDonePill({ done }: { done: boolean }) {
  if (done) {
    return (
      <span className="inline-flex items-center gap-1 rounded-full border border-emerald-200 bg-emerald-50 px-2.5 py-0.5 text-xs font-medium text-emerald-700">
        <CheckCircle2 className="h-3 w-3" />
        <span>Submitted</span>
      </span>
    );
  }
  return (
    <span className="inline-flex items-center rounded-full border border-slate-200 bg-slate-100 px-2.5 py-0.5 text-xs font-medium text-slate-600">
      Required
    </span>
  );
}
