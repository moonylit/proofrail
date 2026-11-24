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

        // Circular Cashflow & Round-Tripping (45 pts for CIRCULAR_FRAUD / 25 pts for SUSPICIOUS)
        if let Some(cf) = &pdf.cashflow_analysis {
            if cf.verdict == "CIRCULAR_FRAUD" {
                score_breakdown.push(ScoreSignal {
                    signal: "CIRCULAR_CASHFLOW_FRAUD".to_string(),
                    points: 45.0,
                    detail: format!(
                        "Circular round-tripping fraud detected ({} circular transfer pairs, volume: INR {:.2}, ratio: {:.1}%)",
                        cf.circular_transfers.len(),
                        cf.round_trip_volume,
                        cf.round_trip_ratio * 100.0
                    ),
                });
                is_block = true;
            } else if cf.verdict == "SUSPICIOUS" {
                score_breakdown.push(ScoreSignal {
                    signal: "SUSPICIOUS_CASHFLOW_ANOMALY".to_string(),
                    points: 25.0,
                    detail: format!(
                        "Suspicious cashflow patterns detected (window dressing: {}, salary reversal: {})",
                        cf.window_dressing_detected,
                        cf.salary_reversal_detected
                    ),
                });
                is_flag = true;
            }
        }

        // Cross-Document Identity Consistency (55 pts for MISMATCH / 20 pts for PARTIAL_MISMATCH)
        if let Some(cross_doc) = &pdf.cross_doc_consistency {
            if cross_doc.status == "MISMATCH" {
                score_breakdown.push(ScoreSignal {
                    signal: "IDENTITY_MISMATCH".to_string(),
                    points: 55.0,
                    detail: "ACCOUNT HOLDER NAME MISMATCH BETWEEN LOAN APPLICATION AND BANK STATEMENT".to_string(),
                });
                is_block = true;
            } else if cross_doc.status == "PARTIAL_MISMATCH" {
                score_breakdown.push(ScoreSignal {
                    signal: "IDENTITY_PARTIAL_MISMATCH".to_string(),
                    points: 20.0,
                    detail: format!(
                        "Partial name overlap across application and bank statement (score: {:.1})",
                        cross_doc.match_score
                    ),
                });
                is_flag = true;
            }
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
        token_id: None,
        key_id: None,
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
            account_holder_name: None,
            cashflow_analysis: None,
            cross_doc_consistency: None,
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
            account_holder_name: None,
            cashflow_analysis: None,
            cross_doc_consistency: None,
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
            account_holder_name: None,
            cashflow_analysis: None,
            cross_doc_consistency: None,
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
            account_holder_name: None,
            cashflow_analysis: None,
            cross_doc_consistency: None,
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
            account_holder_name: None,
            cashflow_analysis: None,
            cross_doc_consistency: None,
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 80.0);
        assert!(breakdown.iter().any(|s| s.signal == "DUPLICATE_CROSS_CASE_HASH"));
    }

    #[test]
    fn test_verdict_block_on_circular_cashflow_fraud() {
        let cashflow = CashflowAnalysis {
            circular_transfers: vec![CircularTransfer {
                counterparty: "ROHAN ENTERPRISES".to_string(),
                credit_date: "2026-10-03".to_string(),
                debit_date: "2026-10-04".to_string(),
                credit_amount: 80000.0,
                debit_amount: 80000.0,
                gap_days: 1,
                note: "Circular transfer".to_string(),
            }],
            window_dressing_detected: true,
            salary_reversal_detected: false,
            total_inflow: 250000.0,
            total_outflow: 180000.0,
            round_trip_volume: 80000.0,
            round_trip_ratio: 0.32,
            cashflow_risk_score: 65.0,
            verdict: "CIRCULAR_FRAUD".to_string(),
            reasons: vec!["Circular round-tripping fraud detected".to_string()],
        };

        let pdf = ForensicPdfReport {
            case_id: "test-cf".to_string(),
            file_name: "circular.pdf".to_string(),
            sha256: "cf-hash".to_string(),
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
            incremental_edits_detected: None,
            eof_count: None,
            whiteout_detected: None,
            repeat_submission: None,
            matched_case_ids: None,
            account_holder_name: Some("Rohan Mehta".to_string()),
            cashflow_analysis: Some(cashflow),
            cross_doc_consistency: None,
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 80.0);
        let cf_signal = breakdown.iter().find(|s| s.signal == "CIRCULAR_CASHFLOW_FRAUD");
        assert!(cf_signal.is_some());
        assert_eq!(cf_signal.unwrap().points, 45.0);
    }

    #[test]
    fn test_verdict_block_on_cross_doc_identity_mismatch() {
        let cross_doc = CrossDocConsistency {
            match_score: 15.0,
            status: "MISMATCH".to_string(),
            compared_sources: vec!["loan_application".to_string(), "bank_statement".to_string()],
            reasons: vec!["Distinct first name ('vikram' vs 'rohan')".to_string()],
        };

        let pdf = ForensicPdfReport {
            case_id: "test-id-mismatch".to_string(),
            file_name: "clean_doc.pdf".to_string(),
            sha256: "id-hash".to_string(),
            tampering_detected: true,
            producer_check_passed: true,
            pdf_producer: "ReportLab".to_string(),
            font_outliers: vec![],
            math_audit_passed: true,
            balance_rows: vec![],
            annotated_pages: vec![],
            risk_score: 55.0,
            verdict: Some("BLOCK".to_string()),
            reasons: None,
            incremental_edits_detected: None,
            eof_count: None,
            whiteout_detected: None,
            repeat_submission: None,
            matched_case_ids: None,
            account_holder_name: Some("Rohan Mehta".to_string()),
            cashflow_analysis: None,
            cross_doc_consistency: Some(cross_doc),
        };

        let (verdict, score, breakdown) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 80.0);
        let id_signal = breakdown.iter().find(|s| s.signal == "IDENTITY_MISMATCH");
        assert!(id_signal.is_some());
        assert_eq!(id_signal.unwrap().points, 55.0);
        assert!(id_signal.unwrap().detail.contains("ACCOUNT HOLDER NAME MISMATCH"));
    }
}
