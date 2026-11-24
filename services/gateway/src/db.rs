use std::fs;
use std::path::Path;
use sqlx::{sqlite::SqliteConnectOptions, sqlite::SqlitePoolOptions, Row, SqlitePool};
use std::str::FromStr;
use crate::ledger;
use crate::models::{
    AuditLedgerEntry, Case, CaseStatus, ChainVerificationResult, ForensicPdfReport,
    IdMaskingReport, LenderDecision, LivenessReport, QrPayload, RevocationRecord,
    RiskVerdict, TrustToken,
};
use crate::policy::{PolicyRules, UnderwritingPolicy};
use crate::webhooks::{WebhookDelivery, WebhookEndpoint};

pub async fn init_db<P: AsRef<Path>>(db_path: P) -> Result<SqlitePool, Box<dyn std::error::Error + Send + Sync>> {
    let path = db_path.as_ref();
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }

    let connection_string = format!("sqlite://{}?mode=rwc", path.to_string_lossy().replace('\\', "/"));
    let options = SqliteConnectOptions::from_str(&connection_string)?
        .create_if_missing(true);

    let pool = SqlitePoolOptions::new()
        .max_connections(10)
        .connect_with(options)
        .await?;

    let migration_sql_1 = include_str!("../migrations/001_init.sql");
    for query in migration_sql_1.split(';') {
        let q = query.trim();
        if !q.is_empty() {
            sqlx::query(q).execute(&pool).await?;
        }
    }

    let migration_sql_2 = include_str!("../migrations/002_ledger_and_revocation.sql");
    for query in migration_sql_2.split(';') {
        let q = query.trim();
        if !q.is_empty() {
            sqlx::query(q).execute(&pool).await?;
        }
    }

    let migration_sql_3 = include_str!("../migrations/003_policies_and_webhooks.sql");
    for query in migration_sql_3.split(';') {
        let q = query.trim();
        if !q.is_empty() {
            sqlx::query(q).execute(&pool).await?;
        }
    }

    Ok(pool)
}

pub async fn insert_case(pool: &SqlitePool, case: &Case) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let qr_json = serde_json::to_string(&case.qr_payload)?;
    let status_str = match case.status {
        CaseStatus::Pending => "PENDING",
        CaseStatus::InProgress => "IN_PROGRESS",
        CaseStatus::VerdictReady => "VERDICT_READY",
        CaseStatus::Approved => "APPROVED",
        CaseStatus::Rejected => "REJECTED",
    };
    let verdict_str = case.verdict.map(|v| match v {
        RiskVerdict::Allow => "ALLOW",
        RiskVerdict::Flag => "FLAG",
        RiskVerdict::Block => "BLOCK",
    });
    let decision_str = case.final_decision.map(|d| match d {
        LenderDecision::Approve => "APPROVE",
        LenderDecision::Reject => "REJECT",
    });

    sqlx::query(
        r#"
        INSERT INTO loan_cases (
            id, borrower_id, borrower_name, requested_amount, status, verdict,
            composite_score, final_decision, decision_reason, decision_timestamp,
            created_at, qr_payload, id_masked
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
        "#,
    )
    .bind(&case.id)
    .bind(&case.borrower_id)
    .bind(&case.borrower_name)
    .bind(case.requested_amount)
    .bind(status_str)
    .bind(verdict_str)
    .bind(case.composite_score)
    .bind(decision_str)
    .bind(&case.decision_reason)
    .bind(&case.decision_timestamp)
    .bind(&case.created_at)
    .bind(qr_json)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn list_cases(
    pool: &SqlitePool,
    status_filter: Option<&str>,
    limit: i64,
) -> Result<Vec<Case>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = if let Some(st) = status_filter {
        sqlx::query(
            "SELECT id, borrower_id, borrower_name, requested_amount, status, verdict, composite_score, final_decision, decision_reason, decision_timestamp, created_at, qr_payload, id_masked FROM loan_cases WHERE status = ? ORDER BY created_at DESC LIMIT ?"
        )
        .bind(st)
        .bind(limit)
        .fetch_all(pool)
        .await?
    } else {
        sqlx::query(
            "SELECT id, borrower_id, borrower_name, requested_amount, status, verdict, composite_score, final_decision, decision_reason, decision_timestamp, created_at, qr_payload, id_masked FROM loan_cases ORDER BY created_at DESC LIMIT ?"
        )
        .bind(limit)
        .fetch_all(pool)
        .await?
    };

    let mut cases = Vec::with_capacity(rows.len());
    for row in rows {
        let case_id: String = row.get("id");
        let case = build_full_case(pool, &case_id, &row).await?;
        cases.push(case);
    }

    Ok(cases)
}

pub async fn get_case(
    pool: &SqlitePool,
    case_id: &str,
) -> Result<Option<Case>, Box<dyn std::error::Error + Send + Sync>> {
    let row = sqlx::query(
        "SELECT id, borrower_id, borrower_name, requested_amount, status, verdict, composite_score, final_decision, decision_reason, decision_timestamp, created_at, qr_payload, id_masked FROM loan_cases WHERE id = ?"
    )
    .bind(case_id)
    .fetch_optional(pool)
    .await?;

    match row {
        Some(r) => Ok(Some(build_full_case(pool, case_id, &r).await?)),
        None => Ok(None),
    }
}

async fn build_full_case(
    pool: &SqlitePool,
    case_id: &str,
    row: &sqlx::sqlite::SqliteRow,
) -> Result<Case, Box<dyn std::error::Error + Send + Sync>> {
    let id: String = row.get("id");
    let borrower_id: String = row.get("borrower_id");
    let borrower_name: String = row.get("borrower_name");
    let requested_amount: f64 = row.get("requested_amount");
    let status_str: String = row.get("status");
    let verdict_str: Option<String> = row.get("verdict");
    let composite_score: Option<f64> = row.get("composite_score");
    let final_decision_str: Option<String> = row.get("final_decision");
    let decision_reason: Option<String> = row.get("decision_reason");
    let decision_timestamp: Option<String> = row.get("decision_timestamp");
    let created_at: String = row.get("created_at");
    let qr_json: String = row.get("qr_payload");

    let status = match status_str.as_str() {
        "IN_PROGRESS" => CaseStatus::InProgress,
        "VERDICT_READY" => CaseStatus::VerdictReady,
        "APPROVED" => CaseStatus::Approved,
        "REJECTED" => CaseStatus::Rejected,
        _ => CaseStatus::Pending,
    };

    let verdict = verdict_str.and_then(|s| match s.as_str() {
        "ALLOW" => Some(RiskVerdict::Allow),
        "FLAG" => Some(RiskVerdict::Flag),
        "BLOCK" => Some(RiskVerdict::Block),
        _ => None,
    });

    let final_decision = final_decision_str.and_then(|s| match s.as_str() {
        "APPROVE" => Some(LenderDecision::Approve),
        "REJECT" => Some(LenderDecision::Reject),
        _ => None,
    });

    let qr_payload: QrPayload = serde_json::from_str(&qr_json)?;

    // Fetch reports
    let report_rows = sqlx::query(
        "SELECT report_type, data FROM forensic_reports WHERE case_id = ? ORDER BY id DESC"
    )
    .bind(case_id)
    .fetch_all(pool)
    .await?;

    let mut pdf_report: Option<ForensicPdfReport> = None;
    let mut liveness_report: Option<LivenessReport> = None;
    let mut id_report: Option<IdMaskingReport> = None;

    for r in report_rows {
        let r_type: String = r.get("report_type");
        let r_data: String = r.get("data");
        match r_type.as_str() {
            "PDF" if pdf_report.is_none() => {
                if let Ok(rep) = serde_json::from_str::<ForensicPdfReport>(&r_data) {
                    pdf_report = Some(rep);
                }
            }
            "LIVENESS" if liveness_report.is_none() => {
                if let Ok(rep) = serde_json::from_str::<LivenessReport>(&r_data) {
                    liveness_report = Some(rep);
                }
            }
            "ID" if id_report.is_none() => {
                if let Ok(rep) = serde_json::from_str::<IdMaskingReport>(&r_data) {
                    id_report = Some(rep);
                }
            }
            _ => {}
        }
    }

    // Fetch latest trust token
    let token_row = sqlx::query(
        "SELECT token_json FROM trust_tokens WHERE case_id = ? ORDER BY id DESC LIMIT 1"
    )
    .bind(case_id)
    .fetch_optional(pool)
    .await?;

    let trust_token = match token_row {
        Some(tr) => {
            let t_json: String = tr.get("token_json");
            serde_json::from_str::<TrustToken>(&t_json).ok()
        }
        None => None,
    };

    Ok(Case {
        id,
        borrower_id,
        borrower_name,
        requested_amount,
        created_at,
        status,
        verdict,
        composite_score,
        final_decision,
        decision_reason,
        decision_timestamp,
        lan_url: qr_payload.lan_url.clone(),
        qr_url: qr_payload.qr_url.clone(),
        qr_payload,
        cross_doc_consistency: pdf_report.as_ref().and_then(|p| p.cross_doc_consistency.clone()),
        pdf_report,
        liveness_report,
        id_report,
        trust_token: trust_token.clone(),
        policy_id: trust_token.as_ref().and_then(|t| t.payload.policy_id.clone()),
        policy_name: trust_token.as_ref().and_then(|t| t.payload.policy_id.clone()),
        score_breakdown: trust_token.as_ref().map(|t| t.payload.score_breakdown.clone()).unwrap_or_default(),
    })
}

pub async fn find_duplicate_hash_cases(
    pool: &SqlitePool,
    current_case_id: &str,
    sha256: &str,
) -> Result<Vec<String>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        r#"
        SELECT DISTINCT case_id FROM forensic_reports
        WHERE case_id != ? AND json_extract(data, '$.sha256') = ?
        ORDER BY id DESC
        "#,
    )
    .bind(current_case_id)
    .bind(sha256)
    .fetch_all(pool)
    .await?;

    let case_ids: Vec<String> = rows.into_iter().map(|r| r.get("case_id")).collect();
    Ok(case_ids)
}

pub async fn save_forensic_report(
    pool: &SqlitePool,
    case_id: &str,
    report_type: &str,
    data: &serde_json::Value,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let data_str = serde_json::to_string(data)?;
    let now = chrono::Utc::now().to_rfc3339();

    sqlx::query(
        "INSERT INTO forensic_reports (case_id, report_type, data, created_at) VALUES (?, ?, ?, ?)"
    )
    .bind(case_id)
    .bind(report_type)
    .bind(data_str)
    .bind(now)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn save_trust_token(
    pool: &SqlitePool,
    case_id: &str,
    token: &TrustToken,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let token_json = serde_json::to_string(token)?;
    let now = chrono::Utc::now().to_rfc3339();

    sqlx::query(
        "INSERT INTO trust_tokens (case_id, token_json, signature, public_key, created_at) VALUES (?, ?, ?, ?, ?)"
    )
    .bind(case_id)
    .bind(&token_json)
    .bind(&token.signature)
    .bind(&token.public_key)
    .bind(now)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn update_case_verdict(
    pool: &SqlitePool,
    case_id: &str,
    status: CaseStatus,
    verdict: RiskVerdict,
    composite_score: f64,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let status_str = match status {
        CaseStatus::Pending => "PENDING",
        CaseStatus::InProgress => "IN_PROGRESS",
        CaseStatus::VerdictReady => "VERDICT_READY",
        CaseStatus::Approved => "APPROVED",
        CaseStatus::Rejected => "REJECTED",
    };
    let verdict_str = match verdict {
        RiskVerdict::Allow => "ALLOW",
        RiskVerdict::Flag => "FLAG",
        RiskVerdict::Block => "BLOCK",
    };

    sqlx::query(
        "UPDATE loan_cases SET status = ?, verdict = ?, composite_score = ? WHERE id = ?"
    )
    .bind(status_str)
    .bind(verdict_str)
    .bind(composite_score)
    .bind(case_id)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn mark_id_masked(
    pool: &SqlitePool,
    case_id: &str,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    sqlx::query("UPDATE loan_cases SET id_masked = 1 WHERE id = ?")
        .bind(case_id)
        .execute(pool)
        .await?;
    Ok(())
}

pub async fn record_lender_decision(
    pool: &SqlitePool,
    case_id: &str,
    decision: LenderDecision,
    reason: Option<&str>,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let now = chrono::Utc::now().to_rfc3339();
    let (status_str, decision_str) = match decision {
        LenderDecision::Approve => ("APPROVED", "APPROVE"),
        LenderDecision::Reject => ("REJECTED", "REJECT"),
    };

    sqlx::query(
        "UPDATE loan_cases SET status = ?, final_decision = ?, decision_reason = ?, decision_timestamp = ? WHERE id = ?"
    )
    .bind(status_str)
    .bind(decision_str)
    .bind(reason)
    .bind(&now)
    .bind(case_id)
    .execute(pool)
    .await?;

    // Record audit log
    sqlx::query(
        "INSERT INTO audit_logs (case_id, action, details, timestamp) VALUES (?, ?, ?, ?)"
    )
    .bind(case_id)
    .bind("LENDER_DECISION")
    .bind(format!("Decision: {}, Reason: {:?}", decision_str, reason))
    .bind(&now)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn append_ledger_entry(
    pool: &SqlitePool,
    case_id: &str,
    event_type: &str,
    actor: &str,
    payload_json: &str,
) -> Result<AuditLedgerEntry, Box<dyn std::error::Error + Send + Sync>> {
    let now = chrono::Utc::now().to_rfc3339();
    let mut tx = pool.begin().await?;

    let latest_row = sqlx::query(
        "SELECT seq_id, entry_hash FROM audit_ledger ORDER BY seq_id DESC LIMIT 1"
    )
    .fetch_optional(&mut *tx)
    .await?;

    let (next_seq, prev_hash) = match latest_row {
        Some(r) => {
            let s: i64 = r.get("seq_id");
            let h: String = r.get("entry_hash");
            (s + 1, h)
        }
        None => (1i64, "GENESIS".to_string()),
    };

    let entry_hash = ledger::compute_entry_hash(
        next_seq,
        &prev_hash,
        case_id,
        event_type,
        actor,
        payload_json,
        &now,
    );

    sqlx::query(
        r#"
        INSERT INTO audit_ledger (
            seq_id, case_id, event_type, actor, payload_json, created_at, prev_hash, entry_hash
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        "#,
    )
    .bind(next_seq)
    .bind(case_id)
    .bind(event_type)
    .bind(actor)
    .bind(payload_json)
    .bind(&now)
    .bind(&prev_hash)
    .bind(&entry_hash)
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;

    Ok(AuditLedgerEntry {
        seq_id: next_seq,
        case_id: case_id.to_string(),
        event_type: event_type.to_string(),
        actor: actor.to_string(),
        payload_json: payload_json.to_string(),
        payload: serde_json::from_str(payload_json).unwrap_or(serde_json::Value::Null),
        created_at: now,
        prev_hash,
        entry_hash,
    })
}

pub async fn get_all_ledger_entries(
    pool: &SqlitePool,
) -> Result<Vec<AuditLedgerEntry>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        "SELECT seq_id, case_id, event_type, actor, payload_json, created_at, prev_hash, entry_hash FROM audit_ledger ORDER BY seq_id ASC"
    )
    .fetch_all(pool)
    .await?;

    let mut entries = Vec::with_capacity(rows.len());
    for r in rows {
        let p_json: String = r.get("payload_json");
        entries.push(AuditLedgerEntry {
            seq_id: r.get("seq_id"),
            case_id: r.get("case_id"),
            event_type: r.get("event_type"),
            actor: r.get("actor"),
            payload_json: p_json.clone(),
            payload: serde_json::from_str(&p_json).unwrap_or(serde_json::Value::Null),
            created_at: r.get("created_at"),
            prev_hash: r.get("prev_hash"),
            entry_hash: r.get("entry_hash"),
        });
    }

    Ok(entries)
}

pub async fn get_case_ledger_entries(
    pool: &SqlitePool,
    case_id: &str,
) -> Result<Vec<AuditLedgerEntry>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        "SELECT seq_id, case_id, event_type, actor, payload_json, created_at, prev_hash, entry_hash FROM audit_ledger WHERE case_id = ? ORDER BY seq_id ASC"
    )
    .bind(case_id)
    .fetch_all(pool)
    .await?;

    let mut entries = Vec::with_capacity(rows.len());
    for r in rows {
        let p_json: String = r.get("payload_json");
        entries.push(AuditLedgerEntry {
            seq_id: r.get("seq_id"),
            case_id: r.get("case_id"),
            event_type: r.get("event_type"),
            actor: r.get("actor"),
            payload_json: p_json.clone(),
            payload: serde_json::from_str(&p_json).unwrap_or(serde_json::Value::Null),
            created_at: r.get("created_at"),
            prev_hash: r.get("prev_hash"),
            entry_hash: r.get("entry_hash"),
        });
    }

    Ok(entries)
}

pub async fn verify_chain(
    pool: &SqlitePool,
) -> Result<ChainVerificationResult, Box<dyn std::error::Error + Send + Sync>> {
    let entries = get_all_ledger_entries(pool).await?;
    Ok(ledger::verify_ledger_chain(&entries))
}

pub async fn revoke_token(
    pool: &SqlitePool,
    token_id: &str,
    case_id: &str,
    reason: &str,
    revoked_by: &str,
) -> Result<RevocationRecord, Box<dyn std::error::Error + Send + Sync>> {
    let now = chrono::Utc::now().to_rfc3339();

    sqlx::query(
        r#"
        INSERT INTO revoked_tokens (token_id, case_id, reason, revoked_at, revoked_by)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(token_id) DO UPDATE SET
            reason = excluded.reason,
            revoked_at = excluded.revoked_at,
            revoked_by = excluded.revoked_by
        "#,
    )
    .bind(token_id)
    .bind(case_id)
    .bind(reason)
    .bind(&now)
    .bind(revoked_by)
    .execute(pool)
    .await?;

    Ok(RevocationRecord {
        token_id: token_id.to_string(),
        case_id: case_id.to_string(),
        reason: reason.to_string(),
        revoked_at: now,
        revoked_by: revoked_by.to_string(),
    })
}

pub async fn get_token_revocation(
    pool: &SqlitePool,
    token_id_or_case_id: &str,
) -> Result<Option<RevocationRecord>, Box<dyn std::error::Error + Send + Sync>> {
    let row = sqlx::query(
        "SELECT token_id, case_id, reason, revoked_at, revoked_by FROM revoked_tokens WHERE token_id = ? OR case_id = ? ORDER BY revoked_at DESC LIMIT 1"
    )
    .bind(token_id_or_case_id)
    .bind(token_id_or_case_id)
    .fetch_optional(pool)
    .await?;

    Ok(row.map(|r| RevocationRecord {
        token_id: r.get("token_id"),
        case_id: r.get("case_id"),
        reason: r.get("reason"),
        revoked_at: r.get("revoked_at"),
        revoked_by: r.get("revoked_by"),
    }))
}

pub async fn list_revocations(
    pool: &SqlitePool,
) -> Result<Vec<RevocationRecord>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        "SELECT token_id, case_id, reason, revoked_at, revoked_by FROM revoked_tokens ORDER BY revoked_at DESC"
    )
    .fetch_all(pool)
    .await?;

    Ok(rows.into_iter().map(|r| RevocationRecord {
        token_id: r.get("token_id"),
        case_id: r.get("case_id"),
        reason: r.get("reason"),
        revoked_at: r.get("revoked_at"),
        revoked_by: r.get("revoked_by"),
    }).collect())
}

pub async fn get_active_policy(
    pool: &SqlitePool,
) -> Result<UnderwritingPolicy, Box<dyn std::error::Error + Send + Sync>> {
    let row = sqlx::query(
        "SELECT policy_id, name, description, is_active, rules_json, updated_at FROM underwriting_policies WHERE is_active = 1 LIMIT 1"
    )
    .fetch_optional(pool)
    .await?;

    match row {
        Some(r) => {
            let rules_json: String = r.get("rules_json");
            let rules: PolicyRules = serde_json::from_str(&rules_json)?;
            Ok(UnderwritingPolicy {
                policy_id: r.get("policy_id"),
                name: r.get("name"),
                description: r.get("description"),
                is_active: r.get::<i64, _>("is_active") != 0,
                rules,
                updated_at: r.get("updated_at"),
            })
        }
        None => {
            Ok(UnderwritingPolicy {
                policy_id: "balanced_standard".to_string(),
                name: "Balanced Standard".to_string(),
                description: "Default fallback policy".to_string(),
                is_active: true,
                rules: PolicyRules::balanced_standard(),
                updated_at: chrono::Utc::now().to_rfc3339(),
            })
        }
    }
}

pub async fn get_policy(
    pool: &SqlitePool,
    policy_id: &str,
) -> Result<Option<UnderwritingPolicy>, Box<dyn std::error::Error + Send + Sync>> {
    let row = sqlx::query(
        "SELECT policy_id, name, description, is_active, rules_json, updated_at FROM underwriting_policies WHERE policy_id = ?"
    )
    .bind(policy_id)
    .fetch_optional(pool)
    .await?;

    match row {
        Some(r) => {
            let rules_json: String = r.get("rules_json");
            let rules: PolicyRules = serde_json::from_str(&rules_json)?;
            Ok(Some(UnderwritingPolicy {
                policy_id: r.get("policy_id"),
                name: r.get("name"),
                description: r.get("description"),
                is_active: r.get::<i64, _>("is_active") != 0,
                rules,
                updated_at: r.get("updated_at"),
            }))
        }
        None => Ok(None),
    }
}

pub async fn list_policies(
    pool: &SqlitePool,
) -> Result<Vec<UnderwritingPolicy>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        "SELECT policy_id, name, description, is_active, rules_json, updated_at FROM underwriting_policies ORDER BY is_active DESC, policy_id ASC"
    )
    .fetch_all(pool)
    .await?;

    let mut policies = Vec::with_capacity(rows.len());
    for r in rows {
        let rules_json: String = r.get("rules_json");
        let rules: PolicyRules = serde_json::from_str(&rules_json)?;
        policies.push(UnderwritingPolicy {
            policy_id: r.get("policy_id"),
            name: r.get("name"),
            description: r.get("description"),
            is_active: r.get::<i64, _>("is_active") != 0,
            rules,
            updated_at: r.get("updated_at"),
        });
    }

    Ok(policies)
}

pub async fn save_policy(
    pool: &SqlitePool,
    policy: &UnderwritingPolicy,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let rules_json = serde_json::to_string(&policy.rules)?;
    let now = chrono::Utc::now().to_rfc3339();

    sqlx::query(
        r#"
        INSERT INTO underwriting_policies (policy_id, name, description, is_active, rules_json, updated_at)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(policy_id) DO UPDATE SET
            name = excluded.name,
            description = excluded.description,
            rules_json = excluded.rules_json,
            updated_at = excluded.updated_at
        "#,
    )
    .bind(&policy.policy_id)
    .bind(&policy.name)
    .bind(&policy.description)
    .bind(if policy.is_active { 1i64 } else { 0i64 })
    .bind(&rules_json)
    .bind(&now)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn activate_policy(
    pool: &SqlitePool,
    policy_id: &str,
) -> Result<UnderwritingPolicy, Box<dyn std::error::Error + Send + Sync>> {
    let now = chrono::Utc::now().to_rfc3339();
    let mut tx = pool.begin().await?;

    let row = sqlx::query(
        "SELECT policy_id, name, description, rules_json FROM underwriting_policies WHERE policy_id = ?"
    )
    .bind(policy_id)
    .fetch_optional(&mut *tx)
    .await?;

    let (name, description, rules_json) = match row {
        Some(r) => (
            r.get::<String, _>("name"),
            r.get::<String, _>("description"),
            r.get::<String, _>("rules_json"),
        ),
        None => return Err(format!("Policy with ID '{}' not found", policy_id).into()),
    };

    let rules: PolicyRules = serde_json::from_str(&rules_json)?;

    // Deactivate all policies
    sqlx::query("UPDATE underwriting_policies SET is_active = 0, updated_at = ?")
        .bind(&now)
        .execute(&mut *tx)
        .await?;

    // Activate selected policy
    sqlx::query("UPDATE underwriting_policies SET is_active = 1, updated_at = ? WHERE policy_id = ?")
        .bind(&now)
        .bind(policy_id)
        .execute(&mut *tx)
        .await?;

    tx.commit().await?;

    Ok(UnderwritingPolicy {
        policy_id: policy_id.to_string(),
        name,
        description,
        is_active: true,
        rules,
        updated_at: now,
    })
}

pub async fn create_webhook(
    pool: &SqlitePool,
    webhook: &WebhookEndpoint,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let events_json = serde_json::to_string(&webhook.events)?;

    sqlx::query(
        r#"
        INSERT INTO webhook_endpoints (webhook_id, url, secret, events_json, active, created_at)
        VALUES (?, ?, ?, ?, ?, ?)
        "#,
    )
    .bind(&webhook.webhook_id)
    .bind(&webhook.url)
    .bind(&webhook.secret)
    .bind(&events_json)
    .bind(if webhook.active { 1i64 } else { 0i64 })
    .bind(&webhook.created_at)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn get_webhook(
    pool: &SqlitePool,
    webhook_id: &str,
) -> Result<Option<WebhookEndpoint>, Box<dyn std::error::Error + Send + Sync>> {
    let row = sqlx::query(
        "SELECT webhook_id, url, secret, events_json, active, created_at FROM webhook_endpoints WHERE webhook_id = ?"
    )
    .bind(webhook_id)
    .fetch_optional(pool)
    .await?;

    match row {
        Some(r) => {
            let events_json: String = r.get("events_json");
            let events: Vec<String> = serde_json::from_str(&events_json).unwrap_or_default();
            Ok(Some(WebhookEndpoint {
                webhook_id: r.get("webhook_id"),
                url: r.get("url"),
                secret: r.get("secret"),
                events,
                active: r.get::<i64, _>("active") != 0,
                created_at: r.get("created_at"),
            }))
        }
        None => Ok(None),
    }
}

pub async fn list_webhooks(
    pool: &SqlitePool,
) -> Result<Vec<WebhookEndpoint>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        "SELECT webhook_id, url, secret, events_json, active, created_at FROM webhook_endpoints ORDER BY created_at DESC"
    )
    .fetch_all(pool)
    .await?;

    let mut list = Vec::with_capacity(rows.len());
    for r in rows {
        let events_json: String = r.get("events_json");
        let events: Vec<String> = serde_json::from_str(&events_json).unwrap_or_default();
        list.push(WebhookEndpoint {
            webhook_id: r.get("webhook_id"),
            url: r.get("url"),
            secret: r.get("secret"),
            events,
            active: r.get::<i64, _>("active") != 0,
            created_at: r.get("created_at"),
        });
    }

    Ok(list)
}

pub async fn delete_webhook(
    pool: &SqlitePool,
    webhook_id: &str,
) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
    let res = sqlx::query("DELETE FROM webhook_endpoints WHERE webhook_id = ?")
        .bind(webhook_id)
        .execute(pool)
        .await?;

    Ok(res.rows_affected() > 0)
}

pub async fn list_deliveries(
    pool: &SqlitePool,
    webhook_id: Option<&str>,
    limit: i64,
) -> Result<Vec<WebhookDelivery>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = if let Some(wid) = webhook_id {
        sqlx::query(
            "SELECT delivery_id, webhook_id, event_type, case_id, payload_json, signature, status, http_status, attempts, error_message, created_at FROM webhook_deliveries WHERE webhook_id = ? ORDER BY created_at DESC LIMIT ?"
        )
        .bind(wid)
        .bind(limit)
        .fetch_all(pool)
        .await?
    } else {
        sqlx::query(
            "SELECT delivery_id, webhook_id, event_type, case_id, payload_json, signature, status, http_status, attempts, error_message, created_at FROM webhook_deliveries ORDER BY created_at DESC LIMIT ?"
        )
        .bind(limit)
        .fetch_all(pool)
        .await?
    };

    let mut list = Vec::with_capacity(rows.len());
    for r in rows {
        let http_status: Option<i64> = r.get("http_status");
        list.push(WebhookDelivery {
            delivery_id: r.get("delivery_id"),
            webhook_id: r.get("webhook_id"),
            event_type: r.get("event_type"),
            case_id: r.get("case_id"),
            payload_json: r.get("payload_json"),
            signature: r.get("signature"),
            status: r.get("status"),
            http_status: http_status.map(|s| s as u16),
            attempts: r.get::<i64, _>("attempts") as i32,
            error_message: r.get("error_message"),
            created_at: r.get("created_at"),
        });
    }

    Ok(list)
}
