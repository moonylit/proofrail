use axum::{
    extract::State,
    http::StatusCode,
    Json,
};

use crate::{
    crypto::CryptoService,
    models::{VerifyTrustTokenRequest, VerifyTrustTokenResponse},
    routes::lender::AppState,
};

pub async fn verify_trust_token(
    State(_state): State<AppState>,
    Json(payload): Json<VerifyTrustTokenRequest>,
) -> Result<Json<VerifyTrustTokenResponse>, (StatusCode, Json<serde_json::Value>)> {
    let token = &payload.trust_token;
    let is_valid = CryptoService::verify_trust_token(token).unwrap_or(false);

    let verification_notes = if is_valid {
        "Cryptographic Ed25519 signature is authentic and verified against canonical payload.".to_string()
    } else {
        "Signature verification failed: payload has been modified or signature is invalid.".to_string()
    };

    Ok(Json(VerifyTrustTokenResponse {
        is_valid,
        valid: is_valid,
        issuer: token.payload.issuer.clone(),
        case_id: token.payload.case_id.clone(),
        verdict: token.payload.verdict,
        signed_at: token.payload.issued_at.clone(),
        verification_notes,
    }))
}
