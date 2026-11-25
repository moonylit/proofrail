export type RiskVerdict = 'ALLOW' | 'FLAG' | 'BLOCK';

export type CaseStatus =
  | 'PENDING'
  | 'IN_PROGRESS'
  | 'VERDICT_READY'
  | 'APPROVED'
  | 'REJECTED';

export type LenderDecision = 'APPROVE' | 'REJECT';

export type CheckStatus = 'PASSED' | 'FLAGGED' | 'FAILED';

export interface HealthResponse {
  status: string;
  service: string;
  lan_ip?: string | null;
  lan_url?: string | null;
  gateway_url?: string | null;
}

export interface QrPayload {
  gateway_url: string;
  case_id: string;
  flash_challenge: string[];
  expires_at: string;
  qr_url?: string | null;
  lan_url?: string | null;
}

export interface FontOutlier {
  page: number;
  font_name: string;
  font_size: number;
  bbox: number[];
  text: string;
}

export interface BalanceAuditRow {
  row_index: number;
  date: string;
  description: string;
  amount: number;
  transaction_type: string;
  previous_balance: number;
  calculated_balance: number;
  reported_balance: number;
  discrepancy: number;
  is_math_valid: boolean;
}

export interface ScoreSignal {
  signal: string;
  points: number;
  detail: string;
}

export interface CircularTransfer {
  counterparty: string;
  credit_date: string;
  debit_date: string;
  credit_amount: number;
  debit_amount: number;
  gap_days: number;
  note: string;
}

export interface CashflowAnalysis {
  circular_transfers: CircularTransfer[];
  window_dressing_detected: boolean;
  salary_reversal_detected: boolean;
  total_inflow: number;
  total_outflow: number;
  round_trip_volume: number;
  round_trip_ratio: number;
  cashflow_risk_score: number;
  verdict: string;
  reasons: string[];
}

export interface CrossDocConsistency {
  match_score: number;
  status: string;
  compared_sources: string[];
  reasons: string[];
}

export interface FontDetected {
  font: string;
  count: number;
}

export interface PdfSignal {
  code: string;
  title: string;
  detail: string;
  points: number;
  severity: string;
}

export interface PdfAnnotation {
  id: number;
  type: string;
  short_tag?: string | null;
  label: string;
  detail?: string | null;
  page: number;
  bbox: number[];
}

export interface ForensicPdfReport {
  case_id: string;
  file_name: string;
  sha256: string;
  tampering_detected: boolean;
  producer_check_passed: boolean;
  pdf_producer: string;
  font_outliers: FontOutlier[];
  math_audit_passed: boolean;
  failed_rows?: number | null;
  balance_rows: BalanceAuditRow[];
  annotated_pages: string[];
  annotations?: PdfAnnotation[] | null;
  risk_score: number;
  verdict?: string | null;
  reasons?: string[] | null;
  incremental_edits_detected?: boolean | null;
  eof_count?: number | null;
  whiteout_detected?: boolean | null;
  repeat_submission?: boolean | null;
  matched_case_ids?: string[] | null;
  account_holder_name?: string | null;
  cashflow_analysis?: CashflowAnalysis | null;
  cross_doc_consistency?: CrossDocConsistency | null;
  raw_metadata?: Record<string, unknown> | null;
  fonts_detected?: FontDetected[] | null;
  page_count?: number | null;
  parsed_row_count?: number | null;
  is_valid_bank_statement?: boolean | null;
  document_type_issue?: string | null;
  total_text_chars?: number | null;
  bank_keyword_hits?: number | null;
  pdf_signals?: PdfSignal[] | null;
}

export interface LivenessReport {
  case_id: string;
  passed: boolean;
  face_detected: boolean;
  reflection_confidence: number;
  expected_sequence: string[];
  detected_sequence: string[];
  risk_score: number;
  verdict?: string | null;
  reasons?: string[] | null;
  moire_score?: number | null;
  motion_detected?: boolean | null;
  anti_spoof_notes?: string[] | null;
}

export interface IdMaskingReport {
  case_id: string;
  sha256: string;
  dpdp_compliant: boolean;
  masked_attributes: string[];
  face_preserved: boolean;
  software_flags?: string[] | null;
  ela_score?: number | null;
  suspicious_blocks_count?: number | null;
  dpdp_masked_area_pct?: number | null;
  verdict?: string | null;
  reasons?: string[] | null;
  ela_heatmap_base64?: string | null;
  repeat_submission?: boolean | null;
  matched_case_ids?: string[] | null;
}

export interface TrustTokenHeader {
  alg: string;
  typ: string;
  kid?: string | null;
}

export interface TrustToken {
  header: TrustTokenHeader;
  token_id?: string | null;
  key_id?: string | null;
  payload: Record<string, unknown>;
  signature: string;
  public_key: string;
}

export interface Case {
  id: string;
  borrower_id: string;
  borrower_name: string;
  requested_amount: number;
  created_at: string;
  status: CaseStatus;
  verdict?: RiskVerdict | null;
  composite_score?: number | null;
  final_decision?: LenderDecision | null;
  decision_reason?: string | null;
  decision_timestamp?: string | null;
  qr_payload: QrPayload;
  pdf_report?: ForensicPdfReport | null;
  liveness_report?: LivenessReport | null;
  id_report?: IdMaskingReport | null;
  trust_token?: TrustToken | null;
  cross_doc_consistency?: CrossDocConsistency | null;
  policy_id?: string | null;
  policy_name?: string | null;
  score_breakdown: ScoreSignal[];
  lan_url?: string | null;
  qr_url?: string | null;
}

export interface CreateCaseRequest {
  borrower_id: string;
  borrower_name: string;
  requested_amount: number;
}

export interface ListCasesResponse {
  cases: Case[];
  total: number;
}

export interface DecisionRequest {
  decision: LenderDecision;
  reason?: string;
}

export interface VerifyTrustTokenResponse {
  is_valid: boolean;
  valid: boolean;
  policy_id?: string | null;
  issuer: string;
  case_id: string;
  verdict: RiskVerdict;
  signed_at: string;
  verification_notes: string;
  token_id?: string | null;
  key_id?: string | null;
  revoked: boolean;
  revocation_reason?: string | null;
  revoked_at?: string | null;
}

export function derivePdfStatus(report: ForensicPdfReport | null | undefined): CheckStatus | null {
  if (!report) return null;
  if (report.verdict === 'BLOCK' || !report.math_audit_passed || report.tampering_detected) {
    return report.verdict === 'FLAG' ? 'FLAGGED' : 'FAILED';
  }
  if (report.verdict === 'FLAG' || !report.producer_check_passed || report.font_outliers.length > 0) {
    return 'FLAGGED';
  }
  return 'PASSED';
}

export function deriveIdStatus(report: IdMaskingReport | null | undefined): CheckStatus | null {
  if (!report) return null;
  if (report.verdict === 'BLOCK' || report.verdict === 'FAIL') return 'FAILED';
  if (report.verdict === 'FLAG' || !report.dpdp_compliant) return 'FLAGGED';
  return 'PASSED';
}

export function deriveLivenessStatus(report: LivenessReport | null | undefined): CheckStatus | null {
  if (!report) return null;
  if (!report.passed || report.verdict === 'SPOOF_SUSPECTED' || report.verdict === 'BLOCK') {
    return 'FAILED';
  }
  if (report.verdict === 'FLAG') return 'FLAGGED';
  return 'PASSED';
}
