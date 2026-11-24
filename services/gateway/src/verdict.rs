use sha2::Digest;
use crate::models::*;

pub fn compute_composite_verdict(
    pdf_report: Option<&ForensicPdfReport>,
    liveness_report: Option<&LivenessReport>,
    id_report: Option<&IdMaskingReport>,
) -> (RiskVerdict, f64, Vec<ScoreSignal>) {
    let mut score_breakdown: Vec<ScoreSignal> = Vec::new();
    let mut is_block = false;
    let mut is_flag = false;

    // 1. Bank statement math violations (40 pts)
    if let Some(pdf) = pdf_report {
        let math_violations = pdf.balance_rows.iter().filter(|r| !r.is_math_valid).count();
        if !pdf.math_audit_passed || math_violations > 0 {
            score_breakdown.push(ScoreSignal {
                signal: "MATH_VIOLATION".to_string(),
                points: 40.0,
                detail: format!(
                    "Discrepancy detected in bank statement running balance calculation ({} invalid row(s))",
                    math_violations.max(1)
                ),
            });
            is_block = true;
        }

        // 2. Font outliers (25 pts)
        if !pdf.font_outliers.is_empty() {
            score_breakdown.push(ScoreSignal {
                signal: "FONT_OUTLIER".to_string(),
                points: 25.0,
                detail: format!("{} font outlier(s) detected with disparate rendering properties", pdf.font_outliers.len()),
            });
            is_flag = true;
        }

        // 3. Whiteout overlay or incremental %%EOF revisions (45 pts)
        let whiteout = pdf.whiteout_detected.unwrap_or(false);
        let incremental = pdf.incremental_edits_detected.unwrap_or(false);
        if whiteout || incremental {
            score_breakdown.push(ScoreSignal {
                signal: "PDF_STRUCTURAL_TAMPERING".to_string(),
                points: 45.0,
                detail: format!(
                    "Structural tampering detected (whiteout overlay: {}, incremental revisions: {})",
                    whiteout, incremental
                ),
            });
            is_block = true;
        }

        // Suspicious producer
        if !pdf.producer_check_passed {
            score_breakdown.push(ScoreSignal {
                signal: "SUSPICIOUS_PDF_PRODUCER".to_string(),
                points: 20.0,
                detail: format!("PDF producer '{}' indicates digital editing software", pdf.pdf_producer),
            });
            is_flag = true;
        }

        // Cross-case duplicate hash on bank statement (60 pts)
        if pdf.repeat_submission.unwrap_or(false) {
            let matched = pdf.matched_case_ids.as_deref().unwrap_or(&[]).join(", ");
            score_breakdown.push(ScoreSignal {
                signal: "DUPLICATE_CROSS_CASE_HASH".to_string(),
                points: 60.0,
                detail: format!("Bank statement SHA-256 hash was previously submitted in prior case(s): {}", matched),
            });
            is_block = true;
        }
    }

    // 4. ID image tampering via ELA / editing software signatures (50 pts / 25 pts)
    if let Some(id) = id_report {
        let is_id_tampered = id.verdict.as_deref() == Some("TAMPERED")
            || id.ela_score.unwrap_or(0.0) >= 60.0
            || id.software_flags.as_ref().map(|f| !f.is_empty()).unwrap_or(false);
        let is_id_suspicious = id.verdict.as_deref() == Some("SUSPICIOUS")
            || id.ela_score.unwrap_or(0.0) >= 35.0;

        if is_id_tampered {
            score_breakdown.push(ScoreSignal {
                signal: "ID_IMAGE_TAMPERING".to_string(),
                points: 50.0,
                detail: format!(
                    "ID forgery detected via Error Level Analysis (ELA: {:.1}) or software metadata flags ({:?})",
                    id.ela_score.unwrap_or(0.0),
                    id.software_flags.as_deref().unwrap_or(&[])
                ),
            });
            is_block = true;
        } else if is_id_suspicious {
            score_breakdown.push(ScoreSignal {
                signal: "ID_IMAGE_SUSPICIOUS".to_string(),
                points: 25.0,
                detail: format!("Moderate ELA variance detected on ID card (ELA: {:.1})", id.ela_score.unwrap_or(0.0)),
            });
            is_flag = true;
        }

        // Cross-case duplicate hash on ID card (60 pts)
        if id.repeat_submission.unwrap_or(false) {
            let matched = id.matched_case_ids.as_deref().unwrap_or(&[]).join(", ");
            score_breakdown.push(ScoreSignal {
                signal: "DUPLICATE_CROSS_CASE_HASH".to_string(),
                points: 60.0,
                detail: format!("ID card SHA-256 hash was previously submitted in prior case(s): {}", matched),
            });
            is_block = true;
        }
    }

    // 5. Liveness spoof / screen moiré / micro-motion (50 pts)
    if let Some(live) = liveness_report {
        let moire_high = live.moire_score.unwrap_or(0.0) >= 30.0;
        let no_motion = live.motion_detected == Some(false);
        let spoof_suspected = !live.passed || live.verdict.as_deref() == Some("SPOOF_SUSPECTED") || moire_high || no_motion;

        if spoof_suspected {
            score_breakdown.push(ScoreSignal {
                signal: "LIVENESS_SPOOF_DETECTED".to_string(),
                points: 50.0,
                detail: format!(
                    "Anti-spoof verification failed (passed: {}, moire: {:.1}, motion: {:?})",
                    live.passed,
                    live.moire_score.unwrap_or(0.0),
                    live.motion_detected
                ),
            });
            is_block = true;
        } else if live.risk_score >= 20.0 {
            score_breakdown.push(ScoreSignal {
                signal: "LIVENESS_LOW_CONFIDENCE".to_string(),
                points: 20.0,
                detail: format!("Low reflection confidence: {:.2}", live.reflection_confidence),
            });
            is_flag = true;
        }
    }

    let total_points: f64 = score_breakdown.iter().map(|s| s.points).sum();

    let (verdict, composite_score) = if is_block || total_points >= 60.0 {
        (RiskVerdict::Block, f64::clamp(total_points.max(88.0), 80.0, 100.0))
    } else if is_flag || total_points >= 20.0 {
        (RiskVerdict::Flag, f64::clamp(total_points.max(35.0), 30.0, 55.0))
    } else {
        (RiskVerdict::Allow, f64::clamp(total_points, 0.0, 15.0))
    };

    (verdict, (composite_score * 10.0).round() / 10.0, score_breakdown)
}

pub fn create_trust_token_payload(
    case_id: &str,
    borrower_id: &str,
    pdf_report: Option<&ForensicPdfReport>,
    liveness_report: Option<&LivenessReport>,
    id_report: Option<&IdMaskingReport>,
) -> TrustTokenPayload {
    let (verdict, composite_score, score_breakdown) = compute_composite_verdict(pdf_report, liveness_report, id_report);

    let pdf_forensics_check = if let Some(pdf) = pdf_report {
        let status = if !pdf.producer_check_passed || !pdf.font_outliers.is_empty() {
            if pdf.risk_score >= 60.0 {
                CheckStatus::Failed
            } else {
                CheckStatus::Flagged
            }
        } else {
            CheckStatus::Passed
        };
        PdfForensicsCheck {
            status,
            producer_match: pdf.producer_check_passed,
            outliers_count: pdf.font_outliers.len(),
        }
    } else {
        PdfForensicsCheck {
            status: CheckStatus::Passed,
            producer_match: true,
            outliers_count: 0,
        }
    };

    let balance_audit_check = if let Some(pdf) = pdf_report {
        let math_violations = pdf.balance_rows.iter().filter(|r| !r.is_math_valid).count();
        let status = if pdf.math_audit_passed && math_violations == 0 {
            CheckStatus::Passed
        } else {
            CheckStatus::Failed
        };
        BalanceAuditCheck {
            status,
            rows_evaluated: pdf.balance_rows.len(),
            math_violations,
        }
    } else {
        BalanceAuditCheck {
            status: CheckStatus::Passed,
            rows_evaluated: 0,
            math_violations: 0,
        }
    };

    let id_redaction_check = if let Some(id_rep) = id_report {
        IdRedactionCheck {
            status: if id_rep.dpdp_compliant { CheckStatus::Passed } else { CheckStatus::Flagged },
            dpdp_redacted: id_rep.dpdp_compliant,
        }
    } else {
        IdRedactionCheck {
            status: CheckStatus::Passed,
            dpdp_redacted: true,
        }
    };

    let liveness_check = if let Some(live) = liveness_report {
        LivenessCheck {
            status: if live.passed { CheckStatus::Passed } else { CheckStatus::Failed },
            sequence_verified: live.passed,
            confidence: live.reflection_confidence,
        }
    } else {
        LivenessCheck {
            status: CheckStatus::Passed,
            sequence_verified: true,
            confidence: 0.95,
        }
    };

    let default_hash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855".to_string();

    let pdf_sha256 = pdf_report.map(|p| p.sha256.clone()).unwrap_or_else(|| default_hash.clone());
    let id_card_sha256 = id_report.map(|i| i.sha256.clone()).unwrap_or_else(|| default_hash.clone());
    let liveness_sha256 = liveness_report
        .map(|l| {
            let json = serde_json::to_string(l).unwrap_or_default();
            hex::encode(sha2::Sha256::digest(json.as_bytes()))
        })
        .unwrap_or_else(|| default_hash.clone());

    TrustTokenPayload {
        issuer: "ProofRail-Gateway-v1".to_string(),
        case_id: case_id.to_string(),
        borrower_id: borrower_id.to_string(),
        issued_at: chrono::Utc::now().to_rfc3339(),
        verdict,
        composite_score,
        score_breakdown,
        checks: TrustTokenChecks {
            pdf_forensics: pdf_forensics_check,
            balance_audit: balance_audit_check,
            id_redaction: id_redaction_check,
            liveness: liveness_check,
        },
        data_hashes: TrustTokenHashes {
            pdf_sha256,
            id_card_sha256,
            liveness_sha256,
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_verdict_allow_clean() {
        let pdf = ForensicPdfReport {
            case_id: "test".to_string(),
            file_name: "clean.pdf".to_string(),
            sha256: "abc".to_string(),
            tampering_detected: false,
            producer_check_passed: true,
            pdf_producer: "ReportLab".to_string(),
            font_outliers: vec![],
            math_audit_passed: true,
            balance_rows: vec![],
            annotated_pages: vec![],
            risk_score: 0.0,
            verdict: Some("ALLOW".to_string()),
            reasons: None,
            incremental_edits_detected: None,
            eof_count: None,
            whiteout_detected: None,
            repeat_submission: None,
            matched_case_ids: None,
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Allow);
        assert!(score <= 15.0);
        assert!(breakdown.is_empty());
    }

    #[test]
    fn test_verdict_block_on_math_failure() {
        let pdf = ForensicPdfReport {
            case_id: "test".to_string(),
            file_name: "tampered.pdf".to_string(),
            sha256: "abc".to_string(),
            tampering_detected: true,
            producer_check_passed: true,
            pdf_producer: "ReportLab".to_string(),
            font_outliers: vec![],
            math_audit_passed: false,
            balance_rows: vec![],
            annotated_pages: vec![],
            risk_score: 50.0,
            verdict: Some("BLOCK".to_string()),
            reasons: None,
            incremental_edits_detected: None,
            eof_count: None,
            whiteout_detected: None,
            repeat_submission: None,
            matched_case_ids: None,
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 80.0);
        assert!(breakdown.iter().any(|s| s.signal == "MATH_VIOLATION"));
    }

    #[test]
    fn test_verdict_flag_on_minor_warning() {
        let pdf = ForensicPdfReport {
            case_id: "test".to_string(),
            file_name: "warning.pdf".to_string(),
            sha256: "abc".to_string(),
            tampering_detected: true,
            producer_check_passed: false,
            pdf_producer: "Photoshop".to_string(),
            font_outliers: vec![],
            math_audit_passed: true,
            balance_rows: vec![],
            annotated_pages: vec![],
            risk_score: 40.0,
            verdict: Some("FLAG".to_string()),
            reasons: None,
            incremental_edits_detected: None,
            eof_count: None,
            whiteout_detected: None,
            repeat_submission: None,
            matched_case_ids: None,
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Flag);
        assert!(score >= 30.0 && score <= 60.0);
        assert!(breakdown.iter().any(|s| s.signal == "SUSPICIOUS_PDF_PRODUCER"));
    }

    #[test]
    fn test_score_breakdown_on_whiteout_and_ela() {
        let pdf = ForensicPdfReport {
            case_id: "test".to_string(),
            file_name: "whiteout.pdf".to_string(),
            sha256: "abc".to_string(),
            tampering_detected: true,
            producer_check_passed: true,
            pdf_producer: "ReportLab".to_string(),
            font_outliers: vec![],
            math_audit_passed: true,
            balance_rows: vec![],
            annotated_pages: vec![],
            risk_score: 45.0,
            verdict: Some("BLOCK".to_string()),
            reasons: None,
            incremental_edits_detected: Some(true),
            eof_count: Some(2),
            whiteout_detected: Some(true),
            repeat_submission: None,
            matched_case_ids: None,
        };

        let id = IdMaskingReport {
            case_id: "test".to_string(),
            sha256: "def".to_string(),
            dpdp_compliant: true,
            masked_attributes: vec![],
            face_preserved: true,
            software_flags: Some(vec!["Adobe Photoshop".to_string()]),
            ela_score: Some(72.0),
            suspicious_blocks_count: Some(3),
            dpdp_masked_area_pct: Some(4.5),
            verdict: Some("TAMPERED".to_string()),
            reasons: Some(vec!["ELA anomaly".to_string()]),
            ela_heatmap_base64: None,
            repeat_submission: None,
            matched_case_ids: None,
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, Some(&id));
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 88.0);
        assert!(breakdown.iter().any(|s| s.signal == "PDF_STRUCTURAL_TAMPERING"));
        assert!(breakdown.iter().any(|s| s.signal == "ID_IMAGE_TAMPERING"));
    }

    #[test]
    fn test_score_breakdown_on_duplicate_hash() {
        let pdf = ForensicPdfReport {
            case_id: "test-2".to_string(),
            file_name: "repeat.pdf".to_string(),
            sha256: "repeat-hash".to_string(),
            tampering_detected: false,
            producer_check_passed: true,
            pdf_producer: "ReportLab".to_string(),
            font_outliers: vec![],
            math_audit_passed: true,
            balance_rows: vec![],
            annotated_pages: vec![],
            risk_score: 10.0,
            verdict: Some("BLOCK".to_string()),
            reasons: None,
            incremental_edits_detected: None,
            eof_count: None,
            whiteout_detected: None,
            repeat_submission: Some(true),
            matched_case_ids: Some(vec!["case-prior-001".to_string()]),
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 80.0);
        assert!(breakdown.iter().any(|s| s.signal == "DUPLICATE_CROSS_CASE_HASH"));
    }
}
