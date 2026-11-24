use sha2::{Digest, Sha256};
use crate::models::{AuditLedgerEntry, ChainVerificationResult};

/// Compute deterministic entry hash for a hash-chained audit ledger entry:
/// SHA-256(seq_id:prev_hash:case_id:event_type:actor:payload_json:created_at)
pub fn compute_entry_hash(
    seq_id: i64,
    prev_hash: &str,
    case_id: &str,
    event_type: &str,
    actor: &str,
    payload_json: &str,
    created_at: &str,
) -> String {
    let mut hasher = Sha256::new();
    let canonical = format!(
        "{}:{}:{}:{}:{}:{}:{}",
        seq_id, prev_hash, case_id, event_type, actor, payload_json, created_at
    );
    hasher.update(canonical.as_bytes());
    hex::encode(hasher.finalize())
}

/// Verify an ordered list of audit ledger entries for continuous cryptographic linkage.
pub fn verify_ledger_chain(entries: &[AuditLedgerEntry]) -> ChainVerificationResult {
    if entries.is_empty() {
        return ChainVerificationResult {
            valid: true,
            total_entries: 0,
            head_hash: "GENESIS".to_string(),
            broken_at_seq: None,
            reason: Some("Ledger is empty".to_string()),
        };
    }

    for (i, entry) in entries.iter().enumerate() {
        if i == 0 {
            if entry.prev_hash != "GENESIS" {
                return ChainVerificationResult {
                    valid: false,
                    total_entries: entries.len(),
                    head_hash: entries.last().map(|e| e.entry_hash.clone()).unwrap_or_default(),
                    broken_at_seq: Some(entry.seq_id),
                    reason: Some(format!(
                        "Genesis entry at seq {} does not have prev_hash 'GENESIS' (found '{}')",
                        entry.seq_id, entry.prev_hash
                    )),
                };
            }
        } else {
            let prev = &entries[i - 1];
            if entry.prev_hash != prev.entry_hash {
                return ChainVerificationResult {
                    valid: false,
                    total_entries: entries.len(),
                    head_hash: entries.last().map(|e| e.entry_hash.clone()).unwrap_or_default(),
                    broken_at_seq: Some(entry.seq_id),
                    reason: Some(format!(
                        "Chain link broken at seq {}: prev_hash '{}' does not match seq {} entry_hash '{}'",
                        entry.seq_id, entry.prev_hash, prev.seq_id, prev.entry_hash
                    )),
                };
            }
            if entry.seq_id != prev.seq_id + 1 {
                return ChainVerificationResult {
                    valid: false,
                    total_entries: entries.len(),
                    head_hash: entries.last().map(|e| e.entry_hash.clone()).unwrap_or_default(),
                    broken_at_seq: Some(entry.seq_id),
                    reason: Some(format!(
                        "Sequence discontinuity at seq {}: expected {}",
                        entry.seq_id, prev.seq_id + 1
                    )),
                };
            }
        }

        // Verify cryptographic hash integrity
        let expected_hash = compute_entry_hash(
            entry.seq_id,
            &entry.prev_hash,
            &entry.case_id,
            &entry.event_type,
            &entry.actor,
            &entry.payload_json,
            &entry.created_at,
        );

        if entry.entry_hash != expected_hash {
            return ChainVerificationResult {
                valid: false,
                total_entries: entries.len(),
                head_hash: entries.last().map(|e| e.entry_hash.clone()).unwrap_or_default(),
                broken_at_seq: Some(entry.seq_id),
                reason: Some(format!(
                    "Tampered entry hash at seq {}: recorded '{}' != computed '{}'",
                    entry.seq_id, entry.entry_hash, expected_hash
                )),
            };
        }
    }

    let head_hash = entries
        .last()
        .map(|e| e.entry_hash.clone())
        .unwrap_or_else(|| "GENESIS".to_string());

    ChainVerificationResult {
        valid: true,
        total_entries: entries.len(),
        head_hash,
        broken_at_seq: None,
        reason: Some("Chain integrity verified".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn create_test_entry(
        seq_id: i64,
        prev_hash: &str,
        case_id: &str,
        event_type: &str,
        actor: &str,
        payload_json: &str,
        created_at: &str,
    ) -> AuditLedgerEntry {
        let entry_hash = compute_entry_hash(
            seq_id,
            prev_hash,
            case_id,
            event_type,
            actor,
            payload_json,
            created_at,
        );
        AuditLedgerEntry {
            seq_id,
            case_id: case_id.to_string(),
            event_type: event_type.to_string(),
            actor: actor.to_string(),
            payload_json: payload_json.to_string(),
            payload: serde_json::from_str(payload_json).unwrap_or(serde_json::Value::Null),
            created_at: created_at.to_string(),
            prev_hash: prev_hash.to_string(),
            entry_hash,
        }
    }

    #[test]
    fn test_valid_ledger_chain_verification() {
        let e1 = create_test_entry(
            1,
            "GENESIS",
            "case-1",
            "CASE_CREATED",
            "lender",
            r#"{"borrower_name":"Alice"}"#,
            "2026-11-24T10:00:00Z",
        );
        let e2 = create_test_entry(
            2,
            &e1.entry_hash,
            "case-1",
            "PDF_ANALYZED",
            "borrower",
            r#"{"tampering_detected":false}"#,
            "2026-11-24T10:01:00Z",
        );
        let e3 = create_test_entry(
            3,
            &e2.entry_hash,
            "case-1",
            "TRUST_TOKEN_ISSUED",
            "gateway",
            r#"{"verdict":"ALLOW"}"#,
            "2026-11-24T10:02:00Z",
        );

        let chain = vec![e1, e2, e3];
        let result = verify_ledger_chain(&chain);
        assert!(result.valid);
        assert_eq!(result.total_entries, 3);
        assert_eq!(result.broken_at_seq, None);
        assert_eq!(result.head_hash, chain[2].entry_hash);
    }

    #[test]
    fn test_tampered_payload_breaks_chain_verification() {
        let e1 = create_test_entry(
            1,
            "GENESIS",
            "case-1",
            "CASE_CREATED",
            "lender",
            r#"{"borrower_name":"Alice"}"#,
            "2026-11-24T10:00:00Z",
        );
        let mut e2 = create_test_entry(
            2,
            &e1.entry_hash,
            "case-1",
            "PDF_ANALYZED",
            "borrower",
            r#"{"tampering_detected":false}"#,
            "2026-11-24T10:01:00Z",
        );
        // Attacker tampers with payload in the database row
        e2.payload_json = r#"{"tampering_detected":true}"#.to_string();

        let chain = vec![e1, e2];
        let result = verify_ledger_chain(&chain);
        assert!(!result.valid);
        assert_eq!(result.broken_at_seq, Some(2));
        assert!(result.reason.unwrap().contains("Tampered entry hash at seq 2"));
    }

    #[test]
    fn test_broken_link_breaks_chain_verification() {
        let e1 = create_test_entry(
            1,
            "GENESIS",
            "case-1",
            "CASE_CREATED",
            "lender",
            r#"{"borrower_name":"Alice"}"#,
            "2026-11-24T10:00:00Z",
        );
        let mut e2 = create_test_entry(
            2,
            &e1.entry_hash,
            "case-1",
            "PDF_ANALYZED",
            "borrower",
            r#"{"tampering_detected":false}"#,
            "2026-11-24T10:01:00Z",
        );
        // Attacker alters prev_hash
        e2.prev_hash = "deadbeef12345678".to_string();

        let chain = vec![e1, e2];
        let result = verify_ledger_chain(&chain);
        assert!(!result.valid);
        assert_eq!(result.broken_at_seq, Some(2));
        assert!(result.reason.unwrap().contains("Chain link broken at seq 2"));
    }
}
