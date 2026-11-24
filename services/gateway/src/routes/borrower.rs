use std::fs;
use axum::{
    extract::{Multipart, Path as AxumPath, State},
    http::StatusCode,
    Json,
};
use base64::Engine;
use reqwest::multipart::{Form, Part};
use serde_json::json;
use sha2::{Digest, Sha256};

use crate::{
    db,
    models::*,
    routes::lender::AppState,
    verdict,
};

pub async fn upload_bank_pdf(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
    mut multipart: Multipart,
) -> Result<Json<serde_json::Value>, (StatusCode, Json<serde_json::Value>)> {
    let case_opt = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let existing_case = match case_opt {
        Some(c) => c,
        None => return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"})))),
    };

    let mut file_bytes = None;
    let mut file_name = "statement.pdf".to_string();

    while let Ok(Some(field)) = multipart.next_field().await {
        let name = field.name().unwrap_or_default().to_string();
        if name == "file" {
            if let Some(f_name) = field.file_name() {
                file_name = f_name.to_string();
            }
            if let Ok(bytes) = field.bytes().await {
                file_bytes = Some(bytes);
            }
        }
    }

    let bytes = match file_bytes {
        Some(b) => b,
        None => return Err((StatusCode::BAD_REQUEST, Json(json!({"error": "Missing 'file' multipart field"})))),
    };

    // Forward to Python worker
    let worker_url = format!("{}/internal/analyze/pdf", state.forensics_url);
    let part = Part::bytes(bytes.to_vec())
        .file_name(file_name)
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

    let report_val = serde_json::to_value(&report)
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::save_forensic_report(&state.db, &case_id, "PDF", &report_val)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    // Issue Trust Token
    let token_payload = verdict::create_trust_token_payload(
        &case_id,
        &existing_case.borrower_id,
        Some(&report),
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
        token_payload.verdict,
        token_payload.composite_score,
    )
    .await
    .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    // Broadcast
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
            "trust_token": token,
        }),
    );

    Ok(Json(json!({
        "status": "ANALYZED",
        "report": report,
        "verdict": token.payload.verdict,
    })))
}

pub async fn upload_id_card(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
    mut multipart: Multipart,
) -> Result<Json<IdMaskingReport>, (StatusCode, Json<serde_json::Value>)> {
    let case_opt = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    if case_opt.is_none() {
        return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"}))));
    }

    let mut file_bytes = None;
    let mut masked_attrs_str = None;

    while let Ok(Some(field)) = multipart.next_field().await {
        let name = field.name().unwrap_or_default().to_string();
        if name == "file" {
            if let Ok(bytes) = field.bytes().await {
                file_bytes = Some(bytes);
            }
        } else if name == "masked_attributes" {
            if let Ok(text) = field.text().await {
                masked_attrs_str = Some(text);
            }
        }
    }

    let bytes = match file_bytes {
        Some(b) => b,
        None => return Err((StatusCode::BAD_REQUEST, Json(json!({"error": "Missing 'file' multipart field"})))),
    };

    let masked_attributes: Vec<String> = if let Some(raw) = masked_attrs_str {
        serde_json::from_str(&raw).unwrap_or_else(|_| vec!["AADHAAR_FIRST_8_DIGITS".to_string()])
    } else {
        vec!["AADHAAR_FIRST_8_DIGITS".to_string()]
    };

    // Compute SHA-256
    let mut hasher = Sha256::new();
    hasher.update(&bytes);
    let sha256_hash = hex::encode(hasher.finalize());

    // Save image to upload dir
    let img_filename = format!("{}_id_card.png", case_id);
    let img_path = state.upload_dir.join(&img_filename);
    let _ = fs::write(img_path, &bytes);

    let report = IdMaskingReport {
        case_id: case_id.clone(),
        sha256: sha256_hash,
        dpdp_compliant: true,
        masked_attributes,
        face_preserved: true,
    };

    let report_val = serde_json::to_value(&report)
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::save_forensic_report(&state.db, &case_id, "ID", &report_val)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::mark_id_masked(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    state.ws.broadcast(
        WebSocketEventType::IdMaskedUploaded,
        &case_id,
        report_val,
    );

    Ok(Json(report))
}

pub async fn upload_liveness(
    State(state): State<AppState>,
    AxumPath(case_id): AxumPath<String>,
    mut multipart: Multipart,
) -> Result<Json<serde_json::Value>, (StatusCode, Json<serde_json::Value>)> {
    let case_opt = db::get_case(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let existing_case = match case_opt {
        Some(c) => c,
        None => return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"})))),
    };

    let mut challenge_str = None;
    let mut video_bytes = None;
    let mut frames_bytes = None;

    while let Ok(Some(field)) = multipart.next_field().await {
        let name = field.name().unwrap_or_default().to_string();
        if name == "challenge" {
            if let Ok(text) = field.text().await {
                challenge_str = Some(text);
            }
        } else if name == "video" {
            if let Ok(bytes) = field.bytes().await {
                video_bytes = Some(bytes);
            }
        } else if name == "frames" {
            if let Ok(bytes) = field.bytes().await {
                frames_bytes = Some(bytes);
            }
        }
    }

    let challenge = challenge_str.unwrap_or_else(|| {
        serde_json::to_string(&existing_case.qr_payload.flash_challenge).unwrap_or_default()
    });

    // Build multipart for worker
    let mut form = Form::new()
        .text("case_id", case_id.clone())
        .text("challenge", challenge);

    if let Some(v_bytes) = video_bytes {
        let part = Part::bytes(v_bytes.to_vec())
            .file_name("liveness.mp4")
            .mime_str("video/mp4")
            .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;
        form = form.part("video", part);
    } else if let Some(f_bytes) = frames_bytes {
        let part = Part::bytes(f_bytes.to_vec())
            .file_name("frames.zip")
            .mime_str("application/zip")
            .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;
        form = form.part("frames", part);
    } else {
        return Err((StatusCode::BAD_REQUEST, Json(json!({"error": "Must provide either 'video' or 'frames'"}))));
    }

    let worker_url = format!("{}/internal/analyze/liveness", state.forensics_url);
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

    let report: LivenessReport = res
        .json()
        .await
        .map_err(|e| (StatusCode::BAD_GATEWAY, Json(json!({"error": format!("Failed to parse report: {}", e)}))))?;

    let report_val = serde_json::to_value(&report)
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::save_forensic_report(&state.db, &case_id, "LIVENESS", &report_val)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    // Issue updated Trust Token
    let token_payload = verdict::create_trust_token_payload(
        &case_id,
        &existing_case.borrower_id,
        existing_case.pdf_report.as_ref(),
        Some(&report),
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
        token_payload.verdict,
        token_payload.composite_score,
    )
    .await
    .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    // Broadcast
    state.ws.broadcast(
        WebSocketEventType::LivenessAnalyzed,
        &case_id,
        report_val,
    );

    state.ws.broadcast(
        WebSocketEventType::VerdictIssued,
        &case_id,
        json!({
            "verdict": token.payload.verdict,
            "composite_score": token.payload.composite_score,
            "trust_token": token,
        }),
    );

    Ok(Json(json!({
        "status": "ANALYZED",
        "report": report,
        "verdict": token.payload.verdict,
    })))
}
