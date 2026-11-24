use axum::{
    extract::{Path as AxumPath, State},
    http::StatusCode,
    Json,
};
use serde_json::json;

use crate::{
    db,
    models::*,
    policy::*,
    routes::lender::AppState,
    verdict,
    webhooks,
};

/// List all underwriting policies and indicate which is active
pub async fn list_policies_handler(
    State(state): State<AppState>,
) -> Result<Json<ListPoliciesResponse>, (StatusCode, Json<serde_json::Value>)> {
    let active_policy = db::get_active_policy(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let policies = db::list_policies(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let total = policies.len();
    Ok(Json(ListPoliciesResponse {
        active_policy_id: active_policy.policy_id,
        policies,
        total,
    }))
}

/// Create or update an underwriting policy profile
pub async fn create_policy_handler(
    State(state): State<AppState>,
    Json(payload): Json<CreatePolicyRequest>,
) -> Result<Json<UnderwritingPolicy>, (StatusCode, Json<serde_json::Value>)> {
    if let Err(err) = payload.rules.validate() {
        return Err((StatusCode::BAD_REQUEST, Json(json!({"error": format!("Invalid policy rules: {}", err)}))));
    }

    let policy = UnderwritingPolicy {
        policy_id: payload.policy_id,
        name: payload.name,
        description: payload.description,
        is_active: false,
        rules: payload.rules,
        updated_at: chrono::Utc::now().to_rfc3339(),
    };

    db::save_policy(&state.db, &policy)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    Ok(Json(policy))
}

/// Atomically activate an underwriting policy profile
pub async fn activate_policy_handler(
    State(state): State<AppState>,
    AxumPath(policy_id): AxumPath<String>,
) -> Result<Json<UnderwritingPolicy>, (StatusCode, Json<serde_json::Value>)> {
    let activated = db::activate_policy(&state.db, &policy_id)
        .await
        .map_err(|e| (StatusCode::NOT_FOUND, Json(json!({"error": e.to_string()}))))?;

    let event_payload = json!({
        "policy_id": &activated.policy_id,
        "name": &activated.name,
        "activated_at": &activated.updated_at,
    });

    // Append to audit ledger
    let _ = db::append_ledger_entry(
        &state.db,
        "SYSTEM",
        "POLICY_ACTIVATED",
        "lender",
        &event_payload.to_string(),
    )
    .await;

    // Broadcast WebSocket event
    state.ws.broadcast(
        WebSocketEventType::PolicyActivated,
        &activated.policy_id,
        event_payload,
    );

    Ok(Json(activated))
}

/// Re-score an existing case with an explicit or currently active underwriting policy
pub async fn rescore_case_handler(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
    body_opt: Option<Json<RescoreCaseRequest>>,
) -> Result<Json<RescoreCaseResponse>, (StatusCode, Json<serde_json::Value>)> {
    let case_opt = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let existing_case = match case_opt {
        Some(c) => c,
        None => return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"})))),
    };

    // Determine target policy
    let target_policy = if let Some(Json(body)) = body_opt {
        if let Some(ref pid) = body.policy_id {
            match db::get_policy(&state.db, pid).await {
                Ok(Some(p)) => p,
                _ => return Err((StatusCode::NOT_FOUND, Json(json!({"error": format!("Policy '{}' not found", pid)})))),
            }
        } else {
            db::get_active_policy(&state.db)
                .await
                .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?
        }
    } else {
        db::get_active_policy(&state.db)
            .await
            .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?
    };

    // Re-evaluate case reports against target policy rules
    let (new_verdict, new_score, new_score_breakdown) = verdict::evaluate_case_with_policy(
        &target_policy.rules,
        existing_case.pdf_report.as_ref(),
        existing_case.liveness_report.as_ref(),
        existing_case.id_report.as_ref(),
    );

    // Sign updated trust token
    let token_payload = verdict::create_trust_token_payload_with_policy(
        &target_policy.rules,
        Some(&target_policy.policy_id),
        &case_id,
        &existing_case.borrower_id,
        existing_case.pdf_report.as_ref(),
        existing_case.liveness_report.as_ref(),
        existing_case.id_report.as_ref(),
    );

    let token = state
        .crypto
        .sign_trust_token(token_payload.clone())
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": format!("Failed to sign token: {}", e)}))))?;

    db::save_trust_token(&state.db, &case_id, &token)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::update_case_verdict(
        &state.db,
        &case_id,
        CaseStatus::VerdictReady,
        new_verdict,
        new_score,
    )
    .await
    .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let rescore_event = json!({
        "case_id": &case_id,
        "policy_id": &target_policy.policy_id,
        "previous_verdict": existing_case.verdict,
        "new_verdict": new_verdict,
        "previous_score": existing_case.composite_score,
        "new_score": new_score,
        "score_breakdown": &new_score_breakdown,
        "rescored_at": chrono::Utc::now().to_rfc3339(),
    });

    // Append to audit ledger
    let _ = db::append_ledger_entry(
        &state.db,
        &case_id,
        "CASE_RESCORED",
        "system",
        &rescore_event.to_string(),
    )
    .await;

    // Broadcast WebSocket events
    state.ws.broadcast(
        WebSocketEventType::CaseRescored,
        &case_id,
        rescore_event.clone(),
    );

    state.ws.broadcast(
        WebSocketEventType::VerdictIssued,
        &case_id,
        json!({
            "verdict": new_verdict,
            "composite_score": new_score,
            "trust_token": &token,
        }),
    );

    // Dispatch webhook event
    webhooks::dispatch_event(
        state.db.clone(),
        state.http_client.clone(),
        "CASE_RESCORED".to_string(),
        Some(case_id.clone()),
        rescore_event.clone(),
    );

    let updated_case = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?
        .unwrap();

    Ok(Json(RescoreCaseResponse {
        case_id,
        policy_id: target_policy.policy_id,
        policy_name: target_policy.name,
        previous_verdict: existing_case.verdict,
        new_verdict,
        previous_score: existing_case.composite_score,
        new_score,
        score_breakdown: new_score_breakdown,
        case: updated_case,
    }))
}
