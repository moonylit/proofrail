use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use axum::{
    body::Body,
    extract::{Path as AxumPath, Query, State},
    http::{header, StatusCode},
    response::Response,
    Json,
};
use base64::Engine;
use chrono::{Duration, Utc};
use reqwest::multipart::{Form, Part};
use serde::Deserialize;
use serde_json::json;
use uuid::Uuid;

use crate::{
    crypto::CryptoService,
    db,
    models::*,
    verdict,
    webhooks,
    ws::WsHub,
};

#[derive(Clone)]
pub struct AppState {
    pub db: sqlx::SqlitePool,
    pub crypto: Arc<CryptoService>,
    pub ws: Arc<WsHub>,
    pub http_client: reqwest::Client,
    pub forensics_url: String,
    pub gateway_url: String,
    pub upload_dir: PathBuf,
    pub lan_ip: String,
    pub lan_url: String,
}

impl axum::extract::FromRef<AppState> for Arc<WsHub> {
    fn from_ref(state: &AppState) -> Self {
        state.ws.clone()
    }
}

#[derive(Deserialize)]
pub struct ListQuery {
    pub status: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Deserialize)]
pub struct SampleQuery {
    pub mode: Option<String>,
}

pub async fn create_case(
    State(state): State<AppState>,
    Json(payload): Json<CreateCaseRequest>,
) -> Result<(StatusCode, Json<Case>), (StatusCode, Json<serde_json::Value>)> {
    let case_id = Uuid::new_v4().to_string();
    let now = Utc::now();
    let created_at = now.to_rfc3339();
    let expires_at = (now + Duration::hours(24)).to_rfc3339();

    let qr_url = format!("{}/verify/{}", state.lan_url, case_id);
    let qr_payload = QrPayload {
        gateway_url: state.lan_url.clone(),
        case_id: case_id.clone(),
        flash_challenge: vec![
            "#00FF00".to_string(),
            "#0066FF".to_string(),
            "#FF00AA".to_string(),
        ],
        expires_at,
        qr_url: Some(qr_url.clone()),
        lan_url: Some(state.lan_url.clone()),
    };

    let active_policy = db::get_active_policy(&state.db).await.ok();
    let (policy_id, policy_name) = match active_policy {
        Some(p) => (Some(p.policy_id), Some(p.name)),
        None => (Some("balanced_standard".to_string()), Some("Balanced Standard".to_string())),
    };

    let case = Case {
        id: case_id.clone(),
        borrower_id: payload.borrower_id,
        borrower_name: payload.borrower_name,
        requested_amount: payload.requested_amount,
        created_at,
        status: CaseStatus::Pending,
        verdict: None,
        composite_score: None,
        policy_id,
        policy_name,
        final_decision: None,
        decision_reason: None,
        decision_timestamp: None,
        qr_payload,
        pdf_report: None,
        liveness_report: None,
        id_report: None,
        trust_token: None,
        cross_doc_consistency: None,
        score_breakdown: vec![],
        lan_url: Some(state.lan_url.clone()),
        qr_url: Some(qr_url),
    };

    db::insert_case(&state.db, &case)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let case_json = serde_json::to_string(&case).unwrap_or_default();
    let _ = db::append_ledger_entry(&state.db, &case.id, "CASE_CREATED", "lender", &case_json).await;

    state.ws.broadcast(
        WebSocketEventType::CaseCreated,
        &case.id,
        serde_json::to_value(&case).unwrap_or(serde_json::Value::Null),
    );

    Ok((StatusCode::CREATED, Json(case)))
}

pub async fn list_cases(
    State(state): State<AppState>,
    Query(query): Query<ListQuery>,
) -> Result<Json<ListCasesResponse>, (StatusCode, Json<serde_json::Value>)> {
    let limit = query.limit.unwrap_or(50);
    let cases = db::list_cases(&state.db, query.status.as_deref(), limit)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let total = cases.len();
    Ok(Json(ListCasesResponse { cases, total }))
}

pub async fn get_case_by_id(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
) -> Result<Json<Case>, (StatusCode, Json<serde_json::Value>)> {
    let case_opt = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    match case_opt {
        Some(case) => Ok(Json(case)),
        None => Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"})))),
    }
}

pub async fn record_decision(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
    Json(payload): Json<DecisionRequest>,
) -> Result<Json<Case>, (StatusCode, Json<serde_json::Value>)> {
    let case_exists = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    if case_exists.is_none() {
        return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"}))));
    }

    db::record_lender_decision(&state.db, &case_id, payload.decision, payload.reason.as_deref())
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let updated_case = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?
        .unwrap();

    let decision_payload = json!({
        "decision": payload.decision,
        "reason": payload.reason,
        "decision_timestamp": updated_case.decision_timestamp,
    }).to_string();
    let _ = db::append_ledger_entry(&state.db, &case_id, "LENDER_DECISION", "lender", &decision_payload).await;

    state.ws.broadcast(
        WebSocketEventType::LenderDecision,
        &case_id,
        json!({
            "decision": payload.decision,
            "reason": payload.reason,
            "decision_timestamp": updated_case.decision_timestamp,
        }),
    );

    // Dispatch webhook event
    webhooks::dispatch_event(
        state.db.clone(),
        state.http_client.clone(),
        "LENDER_DECISION".to_string(),
        Some(case_id.clone()),
        json!({
            "case_id": &case_id,
            "decision": payload.decision,
            "reason": payload.reason,
            "decision_timestamp": updated_case.decision_timestamp,
        }),
    );

    Ok(Json(updated_case))
}

pub async fn load_sample(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
    Query(query): Query<SampleQuery>,
    body_opt: Option<Json<LoadSampleRequest>>,
) -> Result<Json<LoadSampleResponse>, (StatusCode, Json<serde_json::Value>)> {
    let case_opt = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let existing_case = match case_opt {
        Some(c) => c,
        None => return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"})))),
    };

    let sample_type = if let Some(Json(body)) = body_opt {
        body.sample_type.to_lowercase()
    } else if let Some(m) = query.mode {
        m.to_lowercase()
    } else {
        "clean".to_string()
    };

    let filename = if sample_type.contains("tamper") {
        "tampered_statement.pdf"
    } else if sample_type.contains("circular") || sample_type.contains("cashflow") {
        "circular_cashflow_statement.pdf"
    } else {
        "clean_statement.pdf"
    };

    // Locate PDF file robustly
    let candidate_paths = [
        PathBuf::from(format!("services/forensics/fixtures/generated/{}", filename)),
        PathBuf::from(format!("../../services/forensics/fixtures/generated/{}", filename)),
        PathBuf::from(format!("../forensics/fixtures/generated/{}", filename)),
    ];

    let mut pdf_bytes = None;
    for p in &candidate_paths {
        if let Ok(bytes) = fs::read(p) {
            pdf_bytes = Some(bytes);
            break;
        }
    }

    let bytes = match pdf_bytes {
        Some(b) => b,
        None => {
            return Err((
                StatusCode::NOT_FOUND,
                Json(json!({"error": format!("Sample file {} not found in fixtures", filename)})),
            ));
        }
    };

    // Persist exact PDF artifact so /cases/:id/artifacts/bank-pdf serves it cleanly
    let _ = fs::create_dir_all(&state.upload_dir);
    let _ = fs::write(state.upload_dir.join(format!("bank_statement_{}.pdf", case_id)), &bytes);

    // Forward to Python worker
    let worker_url = format!("{}/internal/analyze/pdf", state.forensics_url);
    let part = Part::bytes(bytes.clone())
        .file_name(filename.to_string())
        .mime_str("application/pdf")
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let form = Form::new()
        .text("case_id", case_id.clone())
        .part("file", part);

    let res = state
        .http_client
        .post(&worker_url)
        .multipart(form)
        .send()
        .await
        .map_err(|e| (StatusCode::BAD_GATEWAY, Json(json!({"error": format!("Python forensics worker error: {}", e)}))))?;

    if !res.status().is_success() {
        let err_text = res.text().await.unwrap_or_default();
        return Err((StatusCode::BAD_GATEWAY, Json(json!({"error": format!("Worker returned error: {}", err_text)}))));
    }

    let mut report: ForensicPdfReport = res
        .json()
        .await
        .map_err(|e| (StatusCode::BAD_GATEWAY, Json(json!({"error": format!("Failed to parse report: {}", e)}))))?;

    // If annotated_pages has base64 data url, decode and write to disk
    if let Some(first_page) = report.annotated_pages.first() {
        if first_page.starts_with("data:image/png;base64,") {
            let base64_str = first_page.trim_start_matches("data:image/png;base64,");
            if let Ok(img_bytes) = base64::engine::general_purpose::STANDARD.decode(base64_str) {
                let img_filename = format!("annotated_{}_page_1.png", case_id);
                let img_path = state.upload_dir.join(&img_filename);
                let _ = fs::write(img_path, img_bytes);
                let static_url = format!("/static/{}", img_filename);
                report.annotated_pages.push(static_url);
            }
        }
    }

    // Cross-case duplicate hash check on loaded sample bank statement
    let matched_cases = db::find_duplicate_hash_cases(&state.db, &case_id, &report.sha256).await.unwrap_or_default();
    if !matched_cases.is_empty() {
        report.repeat_submission = Some(true);
        report.matched_case_ids = Some(matched_cases.clone());
        let reason_msg = format!("REPEAT DOCUMENT HASH DETECTED ACROSS PRIOR CASE {}", matched_cases.join(", "));
        if let Some(ref mut reasons) = report.reasons {
            reasons.push(reason_msg);
        } else {
            report.reasons = Some(vec![reason_msg]);
        }
    }

    // Cross-document identity check (comparing borrower name vs PDF account holder)
    if let Some(ref holder_name) = report.account_holder_name {
        let declared_name = if sample_type == "clean" {
            holder_name.as_str()
        } else {
            &existing_case.borrower_name
        };

        let cross_doc_url = format!("{}/internal/analyze/cross-doc", state.forensics_url);
        let cross_payload = json!({
            "declared_borrower_name": declared_name,
            "pdf_account_holder": holder_name,
            "id_holder_name": serde_json::Value::Null,
        });

        if let Ok(cross_res) = state.http_client.post(&cross_doc_url).json(&cross_payload).send().await {
            if cross_res.status().is_success() {
                if let Ok(cross_doc) = cross_res.json::<CrossDocConsistency>().await {
                    if cross_doc.status == "MISMATCH" {
                        let reason_msg = "ACCOUNT HOLDER NAME MISMATCH BETWEEN LOAN APPLICATION AND BANK STATEMENT".to_string();
                        if let Some(ref mut reasons) = report.reasons {
                            reasons.push(reason_msg);
                        } else {
                            report.reasons = Some(vec![reason_msg]);
                        }
                    }
                    report.cross_doc_consistency = Some(cross_doc);
                }
            }
        }
    }

    // Save PDF report to DB
    let report_val = serde_json::to_value(&report)
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::save_forensic_report(&state.db, &case_id, "PDF", &report_val)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let report_str = serde_json::to_string(&report_val).unwrap_or_default();
    let _ = db::append_ledger_entry(&state.db, &case_id, "PDF_ANALYZED", "lender", &report_str).await;

    // Compute composite verdict and sign trust token with active policy
    let active_policy = db::get_active_policy(&state.db).await.ok();
    let token_payload = match &active_policy {
        Some(pol) => verdict::create_trust_token_payload_with_policy(
            &pol.rules,
            Some(&pol.policy_id),
            &case_id,
            &existing_case.borrower_id,
            Some(&report),
            existing_case.liveness_report.as_ref(),
            existing_case.id_report.as_ref(),
        ),
        None => verdict::create_trust_token_payload(
            &case_id,
            &existing_case.borrower_id,
            Some(&report),
            existing_case.liveness_report.as_ref(),
            existing_case.id_report.as_ref(),
        ),
    };

    let token = state
        .crypto
        .sign_trust_token(token_payload.clone())
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": format!("Failed to sign token: {}", e)}))))?;

    db::save_trust_token(&state.db, &case_id, &token)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let token_str = serde_json::to_string(&token).unwrap_or_default();
    let _ = db::append_ledger_entry(&state.db, &case_id, "TRUST_TOKEN_ISSUED", "gateway", &token_str).await;

    db::update_case_verdict(
        &state.db,
        &case_id,
        CaseStatus::VerdictReady,
        token_payload.verdict,
        token_payload.composite_score,
    )
    .await
    .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    // Broadcast events
    state.ws.broadcast(
        WebSocketEventType::PdfAnalyzed,
        &case_id,
        report_val,
    );

    state.ws.broadcast(
        WebSocketEventType::VerdictIssued,
        &case_id,
        json!({
            "verdict": token.payload.verdict,
            "composite_score": token.payload.composite_score,
            "trust_token": &token,
        }),
    );

    // Dispatch webhook event
    webhooks::dispatch_event(
        state.db.clone(),
        state.http_client.clone(),
        "TRUST_TOKEN_ISSUED".to_string(),
        Some(case_id.clone()),
        json!({
            "case_id": &case_id,
            "token_id": &token.payload.token_id,
            "verdict": token.payload.verdict,
            "composite_score": token.payload.composite_score,
            "policy_id": token.payload.policy_id,
            "issued_at": token.payload.issued_at,
        }),
    );

    let updated_case = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?
        .unwrap();

    Ok(Json(LoadSampleResponse {
        message: "Sample loaded and analyzed successfully.".to_string(),
        case: updated_case,
    }))
}

fn build_no_store_response(bytes: Vec<u8>, content_type: &str, inline_filename: Option<&str>) -> Response {
    let mut builder = Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, content_type)
        .header(header::CACHE_CONTROL, "no-store, no-cache, must-revalidate, max-age=0")
        .header(header::PRAGMA, "no-cache");

    if let Some(fname) = inline_filename {
        builder = builder.header(
            header::CONTENT_DISPOSITION,
            format!("inline; filename=\"{}\"", fname),
        );
    }

    builder
        .body(Body::from(bytes))
        .unwrap_or_else(|_| Response::new(Body::empty()))
}

pub async fn get_case_bank_pdf_artifact(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
) -> Result<Response, (StatusCode, Json<serde_json::Value>)> {
    let pdf_path = state.upload_dir.join(format!("bank_statement_{}.pdf", case_id));
    match fs::read(&pdf_path) {
        Ok(bytes) => Ok(build_no_store_response(
            bytes,
            "application/pdf",
            Some(&format!("bank_statement_{}.pdf", case_id)),
        )),
        Err(_) => Err((
            StatusCode::NOT_FOUND,
            Json(json!({"error": "Uploaded bank statement PDF artifact not found for this case."})),
        )),
    }
}

pub async fn get_case_pdf_xray_artifact(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
) -> Result<Response, (StatusCode, Json<serde_json::Value>)> {
    let img_path = state.upload_dir.join(format!("annotated_{}_page_1.png", case_id));
    if let Ok(bytes) = fs::read(&img_path) {
        return Ok(build_no_store_response(bytes, "image/png", None));
    }

    if let Ok(Some(case)) = db::get_case(&state.db, &case_id).await {
        if let Some(pdf_rep) = case.pdf_report {
            if let Some(first_page) = pdf_rep.annotated_pages.first() {
                let raw_b64 = first_page.strip_prefix("data:image/png;base64,").unwrap_or(first_page);
                if let Ok(decoded) = base64::engine::general_purpose::STANDARD.decode(raw_b64) {
                    return Ok(build_no_store_response(decoded, "image/png", None));
                }
            }
        }
    }

    Err((
        StatusCode::NOT_FOUND,
        Json(json!({"error": "Annotated PDF X-Ray image not found for this case."})),
    ))
}

pub async fn get_case_id_card_artifact(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
) -> Result<Response, (StatusCode, Json<serde_json::Value>)> {
    let img_path = state.upload_dir.join(format!("{}_id_card.png", case_id));
    match fs::read(&img_path) {
        Ok(bytes) => Ok(build_no_store_response(bytes, "image/png", None)),
        Err(_) => Err((
            StatusCode::NOT_FOUND,
            Json(json!({"error": "Masked ID card image not found for this case."})),
        )),
    }
}

pub async fn get_case_id_ela_artifact(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
) -> Result<Response, (StatusCode, Json<serde_json::Value>)> {
    let img_path = state.upload_dir.join(format!("id_ela_{}.png", case_id));
    if let Ok(bytes) = fs::read(&img_path) {
        return Ok(build_no_store_response(bytes, "image/png", None));
    }

    if let Ok(Some(case)) = db::get_case(&state.db, &case_id).await {
        if let Some(id_rep) = case.id_report {
            if let Some(heatmap) = id_rep.ela_heatmap_base64 {
                let raw_b64 = heatmap.strip_prefix("data:image/png;base64,").unwrap_or(&heatmap);
                if let Ok(decoded) = base64::engine::general_purpose::STANDARD.decode(raw_b64) {
                    return Ok(build_no_store_response(decoded, "image/png", None));
                }
            }
        }
    }

    Err((
        StatusCode::NOT_FOUND,
        Json(json!({"error": "ID ELA heatmap artifact not found for this case."})),
    ))
}
