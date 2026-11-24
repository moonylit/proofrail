use sha2::Digest;
use crate::models::*;

pub fn compute_composite_verdict(
    pdf_report: Option<&ForensicPdfReport>,
    liveness_report: Option<&LivenessReport>,
    _id_report: Option<&IdMaskingReport>,
) -> (RiskVerdict, f64) {
    let mut is_block = false;
    let mut is_flag = false;
    let mut scores = Vec::new();

    if let Some(pdf) = pdf_report {
        scores.push(pdf.risk_score);
        if !pdf.math_audit_passed || pdf.risk_score >= 60.0 {
            is_block = true;
        } else if !pdf.font_outliers.is_empty() || !pdf.producer_check_passed || pdf.risk_score >= 20.0 {
            is_flag = true;
        }
    }

    if let Some(live) = liveness_report {
        scores.push(live.risk_score);
        if !live.passed || live.risk_score >= 50.0 || live.verdict.as_deref() == Some("SPOOF_SUSPECTED") {
            is_block = true;
        } else if live.risk_score >= 20.0 {
            is_flag = true;
        }
    }

    let composite_score = if is_block {
        let max_score = scores.into_iter().fold(0.0, f64::max);
        f64::max(max_score, 88.0)
    } else if is_flag {
        let max_score = scores.into_iter().fold(0.0, f64::max);
        f64::clamp(max_score, 30.0, 55.0)
    } else {
        let avg_score = if scores.is_empty() {
            0.0
        } else {
            scores.iter().sum::<f64>() / (scores.len() as f64)
        };
        f64::min(avg_score, 15.0)
    };

    let verdict = if is_block {
        RiskVerdict::Block
    } else if is_flag {
        RiskVerdict::Flag
    } else {
        RiskVerdict::Allow
    };

    (verdict, (composite_score * 10.0).round() / 10.0)
}

pub fn create_trust_token_payload(
    case_id: &str,
    borrower_id: &str,
    pdf_report: Option<&ForensicPdfReport>,
    liveness_report: Option<&LivenessReport>,
    id_report: Option<&IdMaskingReport>,
) -> TrustTokenPayload {
    let (verdict, composite_score) = compute_composite_verdict(pdf_report, liveness_report, id_report);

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
        };

        let (verdict, score) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Allow);
        assert!(score <= 15.0);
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
        };

        let (verdict, score) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Block);
        assert!(score >= 80.0);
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
        };

        let (verdict, score) = compute_composite_verdict(Some(&pdf), None, None);
        assert_eq!(verdict, RiskVerdict::Flag);
        assert!(score >= 30.0 && score <= 60.0);
    }
}
