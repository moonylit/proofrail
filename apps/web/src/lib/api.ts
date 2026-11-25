import JSZip from 'jszip';
import type {
  Case,
  CreateCaseRequest,
  DecisionRequest,
  ForensicPdfReport,
  HealthResponse,
  IdMaskingReport,
  ListCasesResponse,
  LivenessReport,
  RiskVerdict,
  TrustToken,
  VerifyTrustTokenResponse,
} from '../types/proofrail';

const GATEWAY_OVERRIDE_KEY = 'proofrail_gateway_url';

export class ApiError extends Error {
  status: number;
  isPasswordError: boolean;

  constructor(message: string, status: number, isPasswordError = false) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.isPasswordError = isPasswordError;
  }
}

export function getGatewayOverride(): string {
  try {
    return (localStorage.getItem(GATEWAY_OVERRIDE_KEY) || '').trim().replace(/\/+$/, '');
  } catch {
    return '';
  }
}

export function setGatewayOverride(url: string): void {
  const normalized = url.trim().replace(/\/+$/, '');
  try {
    if (normalized) {
      localStorage.setItem(GATEWAY_OVERRIDE_KEY, normalized);
    } else {
      localStorage.removeItem(GATEWAY_OVERRIDE_KEY);
    }
  } catch {
    // Ignore storage quota / privacy mode errors
  }
}

export function getEffectiveOrigin(): string {
  const override = getGatewayOverride();
  if (override) return override;
  if (typeof window !== 'undefined' && window.location) {
    return window.location.origin;
  }
  return 'http://127.0.0.1:4000';
}

export function apiUrl(path: string): string {
  const cleanPath = path.startsWith('/') ? path : `/${path}`;
  const override = getGatewayOverride();
  return override ? `${override}${cleanPath}` : cleanPath;
}

export function wsUrl(path: string): string {
  const cleanPath = path.startsWith('/') ? path : `/${path}`;
  const override = getGatewayOverride();
  if (override) {
    return `${override.replace(/^http/i, 'ws')}${cleanPath}`;
  }
  const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  return `${proto}//${window.location.host}${cleanPath}`;
}

export function resolveAssetUrl(src: string | null | undefined): string {
  if (!src) return '';
  if (
    src.startsWith('data:') ||
    src.startsWith('http://') ||
    src.startsWith('https://') ||
    src.startsWith('blob:')
  ) {
    return src;
  }
  return apiUrl(src);
}

async function parseErrorResponse(res: Response): Promise<ApiError> {
  let message = `Request failed (${res.status})`;
  try {
    const text = await res.text();
    if (text) {
      try {
        const parsed = JSON.parse(text) as Record<string, unknown>;
        if (typeof parsed.error === 'string' && parsed.error) {
          message = parsed.error;
        } else if (typeof parsed.detail === 'string' && parsed.detail) {
          message = parsed.detail;
        } else if (typeof parsed.message === 'string' && parsed.message) {
          message = parsed.message;
        } else {
          message = text;
        }
      } catch {
        message = text;
      }
    }
  } catch {
    // Fallback to HTTP status
  }
  const lower = message.toLowerCase();
  const isPasswordError =
    res.status === 400 &&
    (lower.includes('password') ||
      lower.includes('encrypted') ||
      lower.includes('protected') ||
      lower.includes('decrypt'));
  return new ApiError(message, res.status, isPasswordError);
}

async function requestJson<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await fetch(apiUrl(path), init);
  if (!res.ok) {
    throw await parseErrorResponse(res);
  }
  return (await res.json()) as T;
}

export async function checkHealth(): Promise<{ health: HealthResponse; latencyMs: number }> {
  const start = performance.now();
  const health = await requestJson<HealthResponse>('/health', {
    cache: 'no-store',
  });
  const latencyMs = Math.max(1, Math.round(performance.now() - start));
  return { health, latencyMs };
}

export async function listCases(limit = 100): Promise<ListCasesResponse> {
  return requestJson<ListCasesResponse>(`/cases?limit=${limit}`, {
    cache: 'no-store',
  });
}

export async function createCase(payload: CreateCaseRequest): Promise<Case> {
  return requestJson<Case>('/cases', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
}

export async function getCase(caseId: string): Promise<Case> {
  return requestJson<Case>(`/cases/${encodeURIComponent(caseId)}`, {
    cache: 'no-store',
  });
}

export async function submitDecision(caseId: string, payload: DecisionRequest): Promise<Case> {
  return requestJson<Case>(`/cases/${encodeURIComponent(caseId)}/decision`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
}

export interface PdfUploadResult {
  status: string;
  report: ForensicPdfReport;
  verdict: RiskVerdict;
}

export async function uploadBankPdf(
  caseId: string,
  file: File,
  password?: string,
): Promise<PdfUploadResult> {
  const form = new FormData();
  form.append('file', file);
  if (password && password.trim().length > 0) {
    form.append('password', password.trim());
  }
  return requestJson<PdfUploadResult>(`/cases/${encodeURIComponent(caseId)}/bank-pdf`, {
    method: 'POST',
    body: form,
  });
}

export async function uploadIdCard(
  caseId: string,
  imageBlob: Blob,
  maskedAttributes: string[],
  filename = 'id_card.jpg',
): Promise<IdMaskingReport> {
  const form = new FormData();
  form.append('file', imageBlob, filename);
  form.append('masked_attributes', JSON.stringify(maskedAttributes));
  return requestJson<IdMaskingReport>(`/cases/${encodeURIComponent(caseId)}/id-card`, {
    method: 'POST',
    body: form,
  });
}

export interface LivenessUploadResult {
  status: string;
  report: LivenessReport;
  verdict: RiskVerdict;
}

export async function uploadLivenessFramesZip(
  caseId: string,
  frames: Blob[],
  challenge: string[],
): Promise<LivenessUploadResult> {
  const zip = new JSZip();
  frames.forEach((blob, idx) => {
    const num = String(idx).padStart(3, '0');
    zip.file(`frame_${num}.jpg`, blob);
  });
  const zipBlob = await zip.generateAsync({ type: 'blob' });
  const form = new FormData();
  form.append('frames', zipBlob, 'frames.zip');
  form.append('challenge', JSON.stringify(challenge));

  return requestJson<LivenessUploadResult>(`/cases/${encodeURIComponent(caseId)}/liveness`, {
    method: 'POST',
    body: form,
  });
}

export async function verifyTrustToken(trustToken: TrustToken): Promise<VerifyTrustTokenResponse> {
  return requestJson<VerifyTrustTokenResponse>('/api/v1/trust/verify', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ trust_token: trustToken }),
  });
}
