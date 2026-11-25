use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum RiskVerdict {
    Allow,
    Flag,
    Block,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum CaseStatus {
    Pending,
    #[serde(rename = "IN_PROGRESS")]
    InProgress,
    #[serde(rename = "VERDICT_READY")]
    VerdictReady,
    Approved,
    Rejected,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum LenderDecision {
    Approve,
    Reject,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum CheckStatus {
    Passed,
    Flagged,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum WebSocketEventType {
    CaseCreated,
    PdfAnalyzed,
    IdMaskedUploaded,
    LivenessAnalyzed,
    VerdictIssued,
    LenderDecision,
    TrustTokenRevoked,
    LedgerAppended,
    CaseRescored,
    PolicyActivated,
    WebhookRegistered,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct QrPayload {
    pub gateway_url: String,
    pub case_id: String,
    pub flash_challenge: Vec<String>,
    pub expires_at: String,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub qr_url: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lan_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FontOutlier {
    pub page: i64,
    pub font_name: String,
    pub font_size: f64,
    pub bbox: Vec<f64>,
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BalanceAuditRow {
    pub row_index: i64,
    pub date: String,
    pub description: String,
    pub amount: f64,
    pub transaction_type: String,
    pub previous_balance: f64,
    pub calculated_balance: f64,
    pub reported_balance: f64,
    pub discrepancy: f64,
    pub is_math_valid: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScoreSignal {
    pub signal: String,
    pub points: f64,
    pub detail: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CircularTransfer {
    pub counterparty: String,
    pub credit_date: String,
    pub debit_date: String,
    pub credit_amount: f64,
    pub debit_amount: f64,
    pub gap_days: i64,
    pub note: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CashflowAnalysis {
    #[serde(default)]
    pub circular_transfers: Vec<CircularTransfer>,
    #[serde(default)]
    pub window_dressing_detected: bool,
    #[serde(default)]
    pub salary_reversal_detected: bool,
    #[serde(default)]
    pub total_inflow: f64,
    #[serde(default)]
    pub total_outflow: f64,
    #[serde(default)]
    pub round_trip_volume: f64,
    #[serde(default)]
    pub round_trip_ratio: f64,
    #[serde(default)]
    pub cashflow_risk_score: f64,
    #[serde(default)]
    pub verdict: String,
    #[serde(default)]
    pub reasons: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CrossDocConsistency {
    #[serde(default)]
    pub match_score: f64,
    #[serde(default)]
    pub status: String,
    #[serde(default)]
    pub compared_sources: Vec<String>,
    #[serde(default)]
    pub reasons: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PdfSignal {
    pub code: String,
    pub title: String,
    pub detail: String,
    pub points: f64,
    pub severity: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PdfAnnotation {
    pub id: i64,
    #[serde(rename = "type")]
    pub annotation_type: String,
    #[serde(default)]
    pub short_tag: Option<String>,
    pub label: String,
    #[serde(default)]
    pub detail: Option<String>,
    pub page: i64,
    #[serde(default)]
    pub bbox: Vec<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ForensicPdfReport {
    pub case_id: String,
    pub file_name: String,
    pub sha256: String,
    pub tampering_detected: bool,
    pub producer_check_passed: bool,
    pub pdf_producer: String,
    pub font_outliers: Vec<FontOutlier>,
    pub math_audit_passed: bool,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub failed_rows: Option<i64>,
    pub balance_rows: Vec<BalanceAuditRow>,
    pub annotated_pages: Vec<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub annotations: Option<Vec<PdfAnnotation>>,
    pub risk_score: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub verdict: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reasons: Option<Vec<String>>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub incremental_edits_detected: Option<bool>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub eof_count: Option<i64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub whiteout_detected: Option<bool>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub repeat_submission: Option<bool>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub matched_case_ids: Option<Vec<String>>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub account_holder_name: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cashflow_analysis: Option<CashflowAnalysis>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cross_doc_consistency: Option<CrossDocConsistency>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub raw_metadata: Option<serde_json::Value>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub fonts_detected: Option<Vec<FontDetected>>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub page_count: Option<i64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub parsed_row_count: Option<i64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub is_valid_bank_statement: Option<bool>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub document_type_issue: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub total_text_chars: Option<i64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub bank_keyword_hits: Option<i64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pdf_signals: Option<Vec<PdfSignal>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FontDetected {
    pub font: String,
    pub count: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LivenessReport {
    pub case_id: String,
    pub passed: bool,
    pub face_detected: bool,
    pub reflection_confidence: f64,
    pub expected_sequence: Vec<String>,
    pub detected_sequence: Vec<String>,
    pub risk_score: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub verdict: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reasons: Option<Vec<String>>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub moire_score: Option<f64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub motion_detected: Option<bool>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub anti_spoof_notes: Option<Vec<String>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IdMaskingReport {
    pub case_id: String,
    pub sha256: String,
    pub dpdp_compliant: bool,
    pub masked_attributes: Vec<String>,
    pub face_preserved: bool,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub software_flags: Option<Vec<String>>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ela_score: Option<f64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub suspicious_blocks_count: Option<i64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dpdp_masked_area_pct: Option<f64>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub verdict: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reasons: Option<Vec<String>>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ela_heatmap_base64: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub repeat_submission: Option<bool>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub matched_case_ids: Option<Vec<String>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustTokenHeader {
    pub alg: String,
    pub typ: String,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub kid: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PdfForensicsCheck {
    pub status: CheckStatus,
    pub producer_match: bool,
    pub outliers_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BalanceAuditCheck {
    pub status: CheckStatus,
    pub rows_evaluated: usize,
    pub math_violations: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct IdRedactionCheck {
    pub status: CheckStatus,
    pub dpdp_redacted: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LivenessCheck {
    pub status: CheckStatus,
    pub sequence_verified: bool,
    pub confidence: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustTokenChecks {
    pub pdf_forensics: PdfForensicsCheck,
    pub balance_audit: BalanceAuditCheck,
    pub id_redaction: IdRedactionCheck,
    pub liveness: LivenessCheck,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustTokenHashes {
    pub pdf_sha256: String,
    pub id_card_sha256: String,
    pub liveness_sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustTokenPayload {
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub token_id: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub key_id: Option<String>,
    pub issuer: String,
    pub case_id: String,
    pub borrower_id: String,
    pub issued_at: String,
    pub verdict: RiskVerdict,
    pub composite_score: f64,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub policy_id: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub policy_name: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub score_breakdown: Vec<ScoreSignal>,
    pub checks: TrustTokenChecks,
    pub data_hashes: TrustTokenHashes,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TrustToken {
    pub header: TrustTokenHeader,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub token_id: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub key_id: Option<String>,
    pub payload: TrustTokenPayload,
    pub signature: String,
    pub public_key: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Case {
    pub id: String,
    pub borrower_id: String,
    pub borrower_name: String,
    pub requested_amount: f64,
    pub created_at: String,
    pub status: CaseStatus,
    pub verdict: Option<RiskVerdict>,
    pub composite_score: Option<f64>,
    pub final_decision: Option<LenderDecision>,
    pub decision_reason: Option<String>,
    pub decision_timestamp: Option<String>,
    pub qr_payload: QrPayload,
    pub pdf_report: Option<ForensicPdfReport>,
    pub liveness_report: Option<LivenessReport>,
    pub id_report: Option<IdMaskingReport>,
    pub trust_token: Option<TrustToken>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cross_doc_consistency: Option<CrossDocConsistency>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub policy_id: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub policy_name: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub score_breakdown: Vec<ScoreSignal>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lan_url: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub qr_url: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateCaseRequest {
    pub borrower_id: String,
    pub borrower_name: String,
    pub requested_amount: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListCasesResponse {
    pub cases: Vec<Case>,
    pub total: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DecisionRequest {
    pub decision: LenderDecision,
    #[serde(default)]
    pub reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LoadSampleRequest {
    pub sample_type: String, // "clean" or "tampered"
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LoadSampleResponse {
    pub message: String,
    pub case: Case,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerifyTrustTokenRequest {
    pub trust_token: TrustToken,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerifyTrustTokenResponse {
    pub is_valid: bool,
    pub valid: bool,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub policy_id: Option<String>,
    pub issuer: String,
    pub case_id: String,
    pub verdict: RiskVerdict,
    pub signed_at: String,
    pub verification_notes: String,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub token_id: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub key_id: Option<String>,
    #[serde(default)]
    pub revoked: bool,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub revocation_reason: Option<String>,
    #[serde(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub revoked_at: Option<String>,
}

// RFC 8037 JWK
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct JwkKey {
    pub kty: String, // "OKP"
    pub crv: String, // "Ed25519"
    #[serde(rename = "use")]
    pub r#use: String, // "sig"
    pub alg: String, // "EdDSA"
    pub kid: String,
    pub x: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct JwksResponse {
    pub keys: Vec<JwkKey>,
}

// Audit Ledger Entry
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuditLedgerEntry {
    pub seq_id: i64,
    pub case_id: String,
    pub event_type: String,
    pub actor: String,
    pub payload_json: String,
    #[serde(default)]
    pub payload: serde_json::Value,
    pub created_at: String,
    pub prev_hash: String,
    pub entry_hash: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChainVerificationResult {
    pub valid: bool,
    pub total_entries: usize,
    pub head_hash: String,
    #[serde(default)]
    pub broken_at_seq: Option<i64>,
    #[serde(default)]
    pub reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CaseAuditResponse {
    pub case_id: String,
    pub chain_valid: bool,
    pub total_entries: usize,
    pub entries: Vec<AuditLedgerEntry>,
}

// Revocation models
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RevokeTokenRequest {
    #[serde(default)]
    pub case_id: Option<String>,
    #[serde(default)]
    pub token_id: Option<String>,
    pub reason: String,
    #[serde(default)]
    pub actor: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RevocationRecord {
    pub token_id: String,
    pub case_id: String,
    pub reason: String,
    pub revoked_at: String,
    pub revoked_by: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RevokeTokenResponse {
    pub success: bool,
    pub message: String,
    pub token_id: String,
    pub case_id: String,
    pub reason: String,
    pub revoked_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListRevocationsResponse {
    pub revocations: Vec<RevocationRecord>,
    pub total: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WebSocketMessage {
    pub event: WebSocketEventType,
    pub case_id: String,
    pub timestamp: String,
    pub payload: serde_json::Value,
}
