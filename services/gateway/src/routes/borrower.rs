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
    webhooks,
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
    let mut password = None;

    while let Ok(Some(field)) = multipart.next_field().await {
        let name = field.name().unwrap_or_default().to_string();
        if name == "file" {
            if let Some(f_name) = field.file_name() {
                file_name = f_name.to_string();
            }
            if let Ok(bytes) = field.bytes().await {
                file_bytes = Some(bytes);
            }
        } else if name == "password" {
            if let Ok(text) = field.text().await {
                let trimmed = text.trim().to_string();
                if !trimmed.is_empty() {
                    password = Some(trimmed);
                }
            }
        }
    }

    let bytes = match file_bytes {
        Some(b) => b,
        None => return Err((StatusCode::BAD_REQUEST, Json(json!({"error": "Missing 'file' multipart field"})))),
    };

    // Always persist the exact uploaded PDF bytes (overwriting any previous upload for this case)
    let _ = fs::create_dir_all(&state.upload_dir);
    let pdf_path = state.upload_dir.join(format!("bank_statement_{}.pdf", case_id));
    let _ = fs::write(&pdf_path, &bytes);

    // Forward to Python worker
    let worker_url = format!("{}/internal/analyze/pdf", state.forensics_url);
    let part = Part::bytes(bytes.to_vec())
        .file_name(file_name)
        .mime_str("application/pdf")
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let mut form = Form::new()
        .text("case_id", case_id.clone())
        .part("file", part);

    if let Some(pwd) = password {
        form = form.text("password", pwd);
    }

    let res = state
        .http_client
        .post(&worker_url)
        .multipart(form)
        .send()
        .await
        .map_err(|e| (StatusCode::BAD_GATEWAY, Json(json!({"error": format!("Python forensics worker error: {}", e)}))))?;

    let status_code = res.status();
    if !status_code.is_success() {
        let err_text = res.text().await.unwrap_or_default();
        let client_status = if status_code == reqwest::StatusCode::BAD_REQUEST {
            StatusCode::BAD_REQUEST
        } else {
            StatusCode::BAD_GATEWAY
        };
        let err_msg = if let Ok(val) = serde_json::from_str::<serde_json::Value>(&err_text) {
            val.get("detail").and_then(|v| v.as_str()).unwrap_or(&err_text).to_string()
        } else {
            err_text
        };
        return Err((client_status, Json(json!({"error": err_msg}))));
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

    // Cross-case duplicate hash check on uploaded bank statement
    let matched_cases = db::find_duplicate_hash_cases(&state.db, &case_id, &report.sha256).await.unwrap_or_default();
    if !matched_cases.is_empty() {
        report.repeat_submission = Some(true);
        report.matched_case_ids = Some(matched_cases.clone());
        let reason_msg = format!("REPEAT DOCUMENT HASH DETECTED ACROSS PRIOR CASE {}", matched_cases.join(", "));
        if let Some(ref mut reasons) = report.reasons {
            reasons.push(reason_msg.clone());
        } else {
            report.reasons = Some(vec![reason_msg.clone()]);
        }
        let dup_signal = PdfSignal {
            code: "DUPLICATE_CROSS_CASE_HASH".to_string(),
            title: "Duplicate Document Hash Detected".to_string(),
            detail: reason_msg,
            points: 60.0,
            severity: "block".to_string(),
        };
        if let Some(ref mut sigs) = report.pdf_signals {
            sigs.push(dup_signal);
            let sum: f64 = sigs.iter().map(|s| s.points).sum();
            report.risk_score = (sum.min(100.0) * 10.0).round() / 10.0;
        }
    }

    // Cross-document identity check (comparing loan application borrower name vs PDF account holder)
    if let Some(ref holder_name) = report.account_holder_name {
        let cross_doc_url = format!("{}/internal/analyze/cross-doc", state.forensics_url);
        let cross_payload = json!({
            "declared_borrower_name": existing_case.borrower_name,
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

    let report_val = serde_json::to_value(&report)
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::save_forensic_report(&state.db, &case_id, "PDF", &report_val)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let report_str = serde_json::to_string(&report_val).unwrap_or_default();
    let _ = db::append_ledger_entry(&state.db, &case_id, "PDF_ANALYZED", "borrower", &report_str).await;

    // Issue Trust Token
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

    let existing_case = match case_opt {
        Some(c) => c,
        None => return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Case not found"})))),
    };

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

    // Save image to upload dir
    let img_filename = format!("{}_id_card.png", case_id);
    let img_path = state.upload_dir.join(&img_filename);
    let _ = fs::write(img_path, &bytes);

    // Forward to Python worker for ID tampering / ELA / metadata analysis
    let worker_url = format!("{}/internal/analyze/id", state.forensics_url);
    let part = Part::bytes(bytes.to_vec())
        .file_name(img_filename)
        .mime_str("image/png")
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let form = Form::new()
        .text("case_id", case_id.clone())
        .part("file", part);

    let worker_res = state.http_client.post(&worker_url).multipart(form).send().await;

    let (sha256_hash, software_flags, ela_score, suspicious_blocks_count, dpdp_masked_area_pct, id_verdict, reasons, heatmap) =
        match worker_res {
            Ok(res) if res.status().is_success() => {
                if let Ok(id_json) = res.json::<serde_json::Value>().await {
                    let sha = id_json["sha256"].as_str().map(|s| s.to_string()).unwrap_or_else(|| {
                        let mut hasher = Sha256::new();
                        hasher.update(&bytes);
                        hex::encode(hasher.finalize())
                    });
                    let sw_flags: Vec<String> = id_json["software_flags"]
                        .as_array()
                        .map(|arr| arr.iter().filter_map(|v| v.as_str().map(String::from)).collect())
                        .unwrap_or_default();
                    let ela = id_json["ela_score"].as_f64();
                    let blocks = id_json["suspicious_blocks_count"].as_i64();
                    let pct = id_json["dpdp_masked_area_pct"].as_f64();
                    let verd = id_json["verdict"].as_str().map(String::from);
                    let r_list: Vec<String> = id_json["reasons"]
                        .as_array()
                        .map(|arr| arr.iter().filter_map(|v| v.as_str().map(String::from)).collect())
                        .unwrap_or_default();
                    let hmap = id_json["ela_heatmap_base64"].as_str().map(String::from);
                    if let Some(ref b64_uri) = hmap {
                        let raw_b64 = b64_uri.strip_prefix("data:image/png;base64,").unwrap_or(b64_uri);
                        if let Ok(ela_bytes) = base64::engine::general_purpose::STANDARD.decode(raw_b64) {
                            let _ = fs::write(state.upload_dir.join(format!("id_ela_{}.png", case_id)), ela_bytes);
                        }
                    }
                    (sha, Some(sw_flags), ela, blocks, pct, verd, Some(r_list), hmap)
                } else {
                    let mut hasher = Sha256::new();
                    hasher.update(&bytes);
                    (hex::encode(hasher.finalize()), None, None, None, None, None, None, None)
                }
            }
            _ => {
                let mut hasher = Sha256::new();
                hasher.update(&bytes);
                (hex::encode(hasher.finalize()), None, None, None, None, None, None, None)
            }
        };

    // Check duplicate hash across cases
    let matched_cases = db::find_duplicate_hash_cases(&state.db, &case_id, &sha256_hash).await.unwrap_or_default();
    let (repeat_submission, matched_case_ids, final_reasons) = if !matched_cases.is_empty() {
        let reason_msg = format!("REPEAT DOCUMENT HASH DETECTED ACROSS PRIOR CASE {}", matched_cases.join(", "));
        let mut r = reasons.unwrap_or_default();
        r.push(reason_msg);
        (Some(true), Some(matched_cases), Some(r))
    } else {
        (None, None, reasons)
    };

    let report = IdMaskingReport {
        case_id: case_id.clone(),
        sha256: sha256_hash,
        dpdp_compliant: true,
        masked_attributes,
        face_preserved: true,
        software_flags,
        ela_score,
        suspicious_blocks_count,
        dpdp_masked_area_pct,
        verdict: id_verdict,
        reasons: final_reasons,
        ela_heatmap_base64: heatmap,
        repeat_submission,
        matched_case_ids,
    };

    let report_val = serde_json::to_value(&report)
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    db::save_forensic_report(&state.db, &case_id, "ID", &report_val)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let report_str = serde_json::to_string(&report_val).unwrap_or_default();
    let _ = db::append_ledger_entry(&state.db, &case_id, "ID_ANALYZED", "borrower", &report_str).await;

    db::mark_id_masked(&state.db, &case_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    // Issue updated Trust Token reflecting ID verification findings
    let active_policy = db::get_active_policy(&state.db).await.ok();
    let token_payload = match &active_policy {
        Some(pol) => verdict::create_trust_token_payload_with_policy(
            &pol.rules,
            Some(&pol.policy_id),
            &case_id,
            &existing_case.borrower_id,
            existing_case.pdf_report.as_ref(),
            existing_case.liveness_report.as_ref(),
            Some(&report),
        ),
        None => verdict::create_trust_token_payload(
            &case_id,
            &existing_case.borrower_id,
            existing_case.pdf_report.as_ref(),
            existing_case.liveness_report.as_ref(),
            Some(&report),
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

    state.ws.broadcast(
        WebSocketEventType::IdMaskedUploaded,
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

    let report_str = serde_json::to_string(&report_val).unwrap_or_default();
    let _ = db::append_ledger_entry(&state.db, &case_id, "LIVENESS_ANALYZED", "borrower", &report_str).await;

    // Issue updated Trust Token
    let active_policy = db::get_active_policy(&state.db).await.ok();
    let token_payload = match &active_policy {
        Some(pol) => verdict::create_trust_token_payload_with_policy(
            &pol.rules,
            Some(&pol.policy_id),
            &case_id,
            &existing_case.borrower_id,
            existing_case.pdf_report.as_ref(),
            Some(&report),
            existing_case.id_report.as_ref(),
        ),
        None => verdict::create_trust_token_payload(
            &case_id,
            &existing_case.borrower_id,
            existing_case.pdf_report.as_ref(),
            Some(&report),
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

    Ok(Json(json!({
        "status": "ANALYZED",
        "report": report,
        "verdict": token.payload.verdict,
    })))
}
