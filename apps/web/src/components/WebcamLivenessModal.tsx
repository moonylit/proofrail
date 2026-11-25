import { useCallback, useEffect, useRef, useState, type ChangeEvent } from 'react';
import { Camera, Download, Smartphone, Upload, X } from 'lucide-react';
import { apiUrl, getEffectiveOrigin, uploadLivenessFramesZip } from '../lib/api';

interface WebcamLivenessModalProps {
  open: boolean;
  caseId: string;
  flashSequence: string[];
  onClose: () => void;
  onSuccess: () => void;
}

type Stage = 'initializing' | 'ready' | 'countdown' | 'flashing' | 'uploading' | 'fallback';

const DEFAULT_FLASHES = ['#00FF00', '#0066FF', '#FF00AA'];

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => {
    window.setTimeout(resolve, ms);
  });
}

export function WebcamLivenessModal({
  open,
  caseId,
  flashSequence,
  onClose,
  onSuccess,
}: WebcamLivenessModalProps) {
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const cancelledRef = useRef(false);

  const [stage, setStage] = useState<Stage>('initializing');
  const [countdown, setCountdown] = useState(3);
  const [activeFlashColor, setActiveFlashColor] = useState<string | null>(null);
  const [statusText, setStatusText] = useState('Starting camera...');
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [manualUploading, setManualUploading] = useState(false);

  const colors = flashSequence.length === 3 ? flashSequence : DEFAULT_FLASHES;

  const stopCamera = useCallback(() => {
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((track) => {
        try {
          track.stop();
        } catch {
          // Ignore track stop errors
        }
      });
      streamRef.current = null;
    }
    if (videoRef.current) {
      videoRef.current.srcObject = null;
    }
  }, []);

  useEffect(() => {
    if (!open) {
      cancelledRef.current = true;
      stopCamera();
      return;
    }

    cancelledRef.current = false;
    setStage('initializing');
    setErrorMsg(null);
    setActiveFlashColor(null);
    setStatusText('Requesting webcam permission...');

    const startCamera = async () => {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        setStage('fallback');
        setErrorMsg(
          'Browser webcam access requires HTTPS or localhost. Use the ProofRail Android app or upload 4 selfie frames below.',
        );
        return;
      }

      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          video: { facingMode: 'user', width: { ideal: 640 }, height: { ideal: 480 } },
          audio: false,
        });

        if (cancelledRef.current) {
          stream.getTracks().forEach((t) => t.stop());
          return;
        }

        streamRef.current = stream;
        if (videoRef.current) {
          videoRef.current.srcObject = stream;
          await videoRef.current.play().catch(() => undefined);
        }
        setStage('ready');
        setStatusText('Center your face in the frame, then press Start 3-Second Check.');
      } catch (err) {
        if (cancelledRef.current) return;
        setStage('fallback');
        setErrorMsg(
          err instanceof Error
            ? `Camera unavailable (${err.message}). Use the Android app or upload 4 selfie frames.`
            : 'Camera unavailable. Use the Android app or upload 4 selfie frames.',
        );
      }
    };

    void startCamera();

    return () => {
      cancelledRef.current = true;
      stopCamera();
    };
  }, [open, stopCamera]);

  const captureVideoFrame = (): Promise<Blob> => {
    return new Promise((resolve, reject) => {
      const video = videoRef.current;
      if (!video || video.videoWidth === 0 || video.videoHeight === 0) {
        reject(new Error('Camera stream is not producing frames yet.'));
        return;
      }
      const canvas = document.createElement('canvas');
      canvas.width = video.videoWidth;
      canvas.height = video.videoHeight;
      const ctx = canvas.getContext('2d');
      if (!ctx) {
        reject(new Error('Unable to create capture context.'));
        return;
      }
      ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
      canvas.toBlob(
        (blob) => {
          if (!blob) {
            reject(new Error('Failed to encode captured frame.'));
          } else {
            resolve(blob);
          }
        },
        'image/jpeg',
        0.9,
      );
    });
  };

  const runChallenge = async () => {
    setErrorMsg(null);
    setStage('countdown');

    for (const num of [3, 2, 1]) {
      if (cancelledRef.current) return;
      setCountdown(num);
      setStatusText(`Hold still... starting in ${num}`);
      await sleep(750);
    }

    if (cancelledRef.current) return;
    setStage('flashing');

    try {
      const frames: Blob[] = [];
      setStatusText('Capturing neutral frame...');
      setActiveFlashColor(null);
      await sleep(200);
      frames.push(await captureVideoFrame());

      for (let i = 0; i < colors.length; i += 1) {
        if (cancelledRef.current) return;
        const hex = colors[i];
        setActiveFlashColor(hex);
        setStatusText(`Flashing color ${i + 1} of ${colors.length}... look at screen`);
        await sleep(550);
        if (cancelledRef.current) return;
        frames.push(await captureVideoFrame());
      }

      setActiveFlashColor(null);
      setStage('uploading');
      setStatusText('Uploading encrypted liveness sequence...');
      stopCamera();

      await uploadLivenessFramesZip(caseId, frames, colors);
      if (!cancelledRef.current) {
        onSuccess();
      }
    } catch (err) {
      if (cancelledRef.current) return;
      setActiveFlashColor(null);
      setStage('ready');
      setErrorMsg(err instanceof Error ? err.message : 'Liveness capture failed.');
    }
  };

  const handleManualFramesUpload = async (e: ChangeEvent<HTMLInputElement>) => {
    const files = Array.from(e.target.files || []);
    if (files.length < 3) {
      setErrorMsg('Select at least 3 selfie photos (ideally 4 frames matching the flash sequence).');
      return;
    }
    setManualUploading(true);
    setErrorMsg(null);
    try {
      await uploadLivenessFramesZip(caseId, files.slice(0, 6), colors);
      stopCamera();
      onSuccess();
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Frame upload failed.');
    } finally {
      setManualUploading(false);
    }
  };

  if (!open) return null;

  const gatewayOrigin = encodeURIComponent(getEffectiveOrigin());
  const flashParam = encodeURIComponent(colors.join(','));
  const androidDeepLink = `proofrail://verify?case_id=${encodeURIComponent(caseId)}&gateway_url=${gatewayOrigin}&flash=${flashParam}`;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center p-4 transition-colors duration-150"
      style={{
        backgroundColor: activeFlashColor || 'rgba(9, 9, 11, 0.72)',
      }}
    >
      <div className="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-6 shadow-2xl">
        <div className="flex items-start justify-between gap-4">
          <div>
            <h2 className="text-lg font-semibold text-zinc-950">3-Second Face Liveness</h2>
            <p className="mt-0.5 text-xs text-slate-600">{statusText}</p>
          </div>
          <button
            type="button"
            onClick={() => {
              stopCamera();
              onClose();
            }}
            className="rounded-lg p-1.5 text-slate-400 hover:bg-slate-100 hover:text-zinc-950"
            aria-label="Close webcam liveness"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {stage !== 'fallback' && (
          <div className="relative mt-4 overflow-hidden rounded-xl border border-slate-200 bg-zinc-950">
            <video
              ref={videoRef}
              autoPlay
              playsInline
              muted
              className="aspect-4/3 w-full scale-x-[-1] object-cover"
            />
            {stage === 'countdown' && (
              <div className="absolute inset-0 flex items-center justify-center bg-zinc-950/35">
                <span className="font-mono text-6xl font-bold text-white drop-shadow">{countdown}</span>
              </div>
            )}
            {activeFlashColor && (
              <div
                className="pointer-events-none absolute inset-x-0 bottom-0 h-2"
                style={{ backgroundColor: activeFlashColor }}
              />
            )}
          </div>
        )}

        {errorMsg && (
          <div className="mt-4 rounded-xl border border-amber-200 bg-amber-50 p-3 text-xs text-amber-900">
            {errorMsg}
          </div>
        )}

        {stage === 'ready' && (
          <div className="mt-4 flex flex-col gap-2">
            <button
              type="button"
              onClick={() => void runChallenge()}
              className="inline-flex w-full items-center justify-center gap-2 rounded-lg bg-zinc-950 px-4 py-2.5 text-sm font-medium text-white hover:bg-zinc-800"
            >
              <Camera className="h-4 w-4" />
              <span>Start 3-Second Check</span>
            </button>
            <button
              type="button"
              onClick={() => {
                stopCamera();
                setStage('fallback');
              }}
              className="text-xs font-medium text-slate-500 underline hover:text-zinc-900"
            >
              Use ProofRail Android app or upload selfie frames instead
            </button>
          </div>
        )}

        {(stage === 'countdown' || stage === 'flashing' || stage === 'uploading') && (
          <div className="mt-4 rounded-lg bg-slate-50 p-3 text-center text-xs font-medium text-slate-700">
            {stage === 'uploading'
              ? 'Processing liveness response...'
              : 'Keep your face visible until all 3 flashes finish.'}
          </div>
        )}

        {stage === 'fallback' && (
          <div className="mt-4 space-y-3">
            <a
              href={androidDeepLink}
              className="flex w-full items-center justify-center gap-2 rounded-lg bg-zinc-950 px-4 py-2.5 text-sm font-medium text-white hover:bg-zinc-800"
            >
              <Smartphone className="h-4 w-4" />
              <span>Open in ProofRail Android App</span>
            </a>

            <a
              href={apiUrl('/download/borrower.apk')}
              className="flex w-full items-center justify-center gap-2 rounded-lg border border-slate-300 bg-white px-4 py-2.5 text-sm font-medium text-zinc-900 hover:bg-slate-50"
            >
              <Download className="h-4 w-4" />
              <span>Download Android App (.apk)</span>
            </a>

            <div className="rounded-xl border border-dashed border-slate-300 bg-slate-50/70 p-4">
              <div className="text-xs font-semibold text-zinc-900">Upload 4 Selfie Frames Instead</div>
              <p className="mt-1 text-[11px] text-slate-500">
                Select 4 sequential selfie frames (baseline + 3 flash frames) to pack into frames.zip.
              </p>
              <label className="mt-3 inline-flex cursor-pointer items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-medium text-zinc-800 hover:bg-slate-50">
                <Upload className="h-3.5 w-3.5" />
                <span>{manualUploading ? 'Uploading...' : 'Select Selfie Frames'}</span>
                <input
                  type="file"
                  multiple
                  accept="image/*"
                  disabled={manualUploading}
                  onChange={handleManualFramesUpload}
                  className="hidden"
                />
              </label>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
