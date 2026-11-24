use axum::{
    extract::{Path as AxumPath, State},
    http::StatusCode,
    Json,
};
use serde_json::json;
use sqlx::Row;

use crate::{
    crypto::CryptoService,
    db,
    models::*,
    routes::lender::AppState,
    webhooks,
};

/// RFC 8037 JWKS endpoint serving active Ed25519 verification public keys
pub async fn get_jwks(
    State(state): State<AppState>,
) -> Json<JwksResponse> {
    Json(state.crypto.jwks())
}

/// Verify a TrustToken's cryptographic signature and check the revocation registry
pub async fn verify_trust_token(
    State(state): State<AppState>,
    Json(payload): Json<VerifyTrustTokenRequest>,
) -> Result<Json<VerifyTrustTokenResponse>, (StatusCode, Json<serde_json::Value>)> {
    let token = &payload.trust_token;
    let sig_valid = CryptoService::verify_trust_token(token).unwrap_or(false);

    // Check revocation registry by token_id or case_id
    let mut revocation: Option<RevocationRecord> = None;

    if let Some(ref tid) = token.token_id {
        if let Ok(Some(rec)) = db::get_token_revocation(&state.db, tid).await {
            revocation = Some(rec);
        }
    }
    if revocation.is_none() {
        if let Some(ref tid) = token.payload.token_id {
            if let Ok(Some(rec)) = db::get_token_revocation(&state.db, tid).await {
                revocation = Some(rec);
            }
        }
    }
    if revocation.is_none() {
        if let Ok(Some(rec)) = db::get_token_revocation(&state.db, &token.payload.case_id).await {
            revocation = Some(rec);
        }
    }

    let is_revoked = revocation.is_some();
    let is_valid = sig_valid && !is_revoked;

    let verification_notes = if !sig_valid {
        "Signature verification failed: payload has been modified or signature is invalid.".to_string()
    } else if let Some(ref rec) = revocation {
        format!("REVOKED: This trust token was revoked on {} with reason: {}", rec.revoked_at, rec.reason)
    } else {
        "Cryptographic Ed25519 signature is authentic and verified against canonical payload.".to_string()
    };

    Ok(Json(VerifyTrustTokenResponse {
        is_valid,
        valid: is_valid,
        policy_id: token.payload.policy_id.clone(),
        issuer: token.payload.issuer.clone(),
        case_id: token.payload.case_id.clone(),
        verdict: token.payload.verdict,
        signed_at: token.payload.issued_at.clone(),
        verification_notes,
        token_id: token.token_id.clone().or_else(|| token.payload.token_id.clone()),
        key_id: token.key_id.clone().or_else(|| token.payload.key_id.clone()),
        revoked: is_revoked,
        revocation_reason: revocation.as_ref().map(|r| r.reason.clone()),
        revoked_at: revocation.as_ref().map(|r| r.revoked_at.clone()),
    }))
}

/// Revoke a TrustToken and append to hash-chained audit ledger
pub async fn revoke_trust_token(
    State(state): State<AppState>,
    Json(payload): Json<RevokeTokenRequest>,
) -> Result<Json<RevokeTokenResponse>, (StatusCode, Json<serde_json::Value>)> {
    if payload.reason.trim().is_empty() {
        return Err((StatusCode::BAD_REQUEST, Json(json!({"error": "Revocation reason is required"}))));
    }

    let actor = payload.actor.clone().unwrap_or_else(|| "lender".to_string());

    // Resolve case_id and token_id
    let (case_id, token_id) = if let Some(ref tid) = payload.token_id {
        let cid = if let Some(ref cid) = payload.case_id {
            cid.clone()
        } else {
            let row = sqlx::query(
                "SELECT case_id FROM trust_tokens WHERE json_extract(token_json, '$.token_id') = ? OR json_extract(token_json, '$.payload.token_id') = ? LIMIT 1"
            )
            .bind(tid)
            .bind(tid)
            .fetch_optional(&state.db)
            .await
            .unwrap_or(None);
            row.map(|r| r.get::<String, _>("case_id")).unwrap_or_else(|| "UNKNOWN".to_string())
        };
        (cid, tid.clone())
    } else if let Some(ref cid) = payload.case_id {
        let token_row = sqlx::query(
            "SELECT token_json FROM trust_tokens WHERE case_id = ? ORDER BY id DESC LIMIT 1"
        )
        .bind(cid)
        .fetch_optional(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

        let tid = match token_row {
            Some(r) => {
                let t_json: String = r.get("token_json");
                let parsed: Result<TrustToken, _> = serde_json::from_str(&t_json);
                parsed.ok().and_then(|t| t.token_id.or(t.payload.token_id)).unwrap_or_else(|| cid.clone())
            }
            None => cid.clone(),
        };
        (cid.clone(), tid)
    } else {
        return Err((StatusCode::BAD_REQUEST, Json(json!({"error": "Either case_id or token_id must be provided"}))));
    };

    let record = db::revoke_token(&state.db, &token_id, &case_id, &payload.reason, &actor)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let event_payload = json!({
        "token_id": &record.token_id,
        "case_id": &record.case_id,
        "reason": &record.reason,
        "revoked_at": &record.revoked_at,
        "revoked_by": &record.revoked_by,
    });

    // Append to hash-chained audit ledger
    let _ = db::append_ledger_entry(
        &state.db,
        &case_id,
        "TRUST_TOKEN_REVOKED",
        &actor,
        &event_payload.to_string(),
    )
    .await;

    // Broadcast WebSocket event
    state.ws.broadcast(
        WebSocketEventType::TrustTokenRevoked,
        &case_id,
        event_payload.clone(),
    );

    // Dispatch webhook event
    webhooks::dispatch_event(
        state.db.clone(),
        state.http_client.clone(),
        "TRUST_TOKEN_REVOKED".to_string(),
        Some(case_id.clone()),
        event_payload,
    );

    Ok(Json(RevokeTokenResponse {
        success: true,
        message: "Trust token successfully revoked and recorded in revocation registry.".to_string(),
        token_id: record.token_id,
        case_id: record.case_id,
        reason: record.reason,
        revoked_at: record.revoked_at,
    }))
}

/// List all revoked tokens
pub async fn list_revocations(
    State(state): State<AppState>,
) -> Result<Json<ListRevocationsResponse>, (StatusCode, Json<serde_json::Value>)> {
    let revs = db::list_revocations(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;
    let total = revs.len();
    Ok(Json(ListRevocationsResponse {
        revocations: revs,
        total,
    }))
}

/// Retrieve single revocation record
pub async fn get_revocation_by_id(
    State(state): State<AppState>,
    AxumPath(token_id): AxumPath<String>,
) -> Result<Json<RevocationRecord>, (StatusCode, Json<serde_json::Value>)> {
    let rev = db::get_token_revocation(&state.db, &token_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    match rev {
        Some(r) => Ok(Json(r)),
        None => Err((StatusCode::NOT_FOUND, Json(json!({"error": "Revocation record not found"})))),
    }
}

/// Verify full audit ledger hash chain
pub async fn verify_audit_chain(
    State(state): State<AppState>,
) -> Result<Json<ChainVerificationResult>, (StatusCode, Json<serde_json::Value>)> {
    let result = db::verify_chain(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;
    Ok(Json(result))
}

/// Retrieve case-specific audit ledger trail
pub async fn get_case_audit_trail(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
) -> Result<Json<CaseAuditResponse>, (StatusCode, Json<serde_json::Value>)> {
    let entries = db::get_case_ledger_entries(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let chain_res = db::verify_chain(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    Ok(Json(CaseAuditResponse {
        case_id,
        chain_valid: chain_res.valid,
        total_entries: entries.len(),
        entries,
    }))
}
