CREATE TABLE IF NOT EXISTS underwriting_policies (
    policy_id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    description TEXT NOT NULL,
    is_active INTEGER NOT NULL DEFAULT 0,
    rules_json TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_underwriting_policies_is_active ON underwriting_policies(is_active);

CREATE TABLE IF NOT EXISTS webhook_endpoints (
    webhook_id TEXT PRIMARY KEY,
    url TEXT NOT NULL,
    secret TEXT NOT NULL,
    events_json TEXT NOT NULL,
    active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS webhook_deliveries (
    delivery_id TEXT PRIMARY KEY,
    webhook_id TEXT NOT NULL,
    event_type TEXT NOT NULL,
    case_id TEXT,
    payload_json TEXT NOT NULL,
    signature TEXT NOT NULL,
    status TEXT NOT NULL,
    http_status INTEGER,
    attempts INTEGER NOT NULL,
    error_message TEXT,
    created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_webhook_deliveries_webhook_id ON webhook_deliveries(webhook_id);
CREATE INDEX IF NOT EXISTS idx_webhook_deliveries_created_at ON webhook_deliveries(created_at DESC);

-- Seed 3 built-in institutional profiles
INSERT OR IGNORE INTO underwriting_policies (policy_id, name, description, is_active, rules_json, updated_at)
VALUES (
    'balanced_standard',
    'Balanced Standard',
    'Default multi-factor risk scorecard balancing fraud prevention with approval velocity.',
    1,
    '{"flag_threshold":25.0,"block_threshold":70.0,"weight_math_failure":40.0,"weight_font_outlier":25.0,"weight_metadata_tamper":20.0,"weight_whiteout_or_incremental":45.0,"weight_id_ela_tamper":50.0,"weight_id_ela_suspicious":25.0,"weight_liveness_spoof":50.0,"weight_duplicate_hash":60.0,"weight_circular_fraud":45.0,"weight_circular_suspicious":25.0,"weight_identity_mismatch":55.0,"weight_identity_partial_mismatch":20.0,"hard_block_on_math_failure":true,"hard_block_on_spoof":true,"hard_block_on_identity_mismatch":true}',
    '2026-11-24T12:00:00Z'
);

INSERT OR IGNORE INTO underwriting_policies (policy_id, name, description, is_active, rules_json, updated_at)
VALUES (
    'strict_nbfc',
    'Strict NBFC Institutional',
    'Zero-tolerance institutional credit policy with aggressive fraud cutoff thresholds.',
    0,
    '{"flag_threshold":15.0,"block_threshold":45.0,"weight_math_failure":50.0,"weight_font_outlier":35.0,"weight_metadata_tamper":35.0,"weight_whiteout_or_incremental":50.0,"weight_id_ela_tamper":55.0,"weight_id_ela_suspicious":35.0,"weight_liveness_spoof":55.0,"weight_duplicate_hash":65.0,"weight_circular_fraud":50.0,"weight_circular_suspicious":45.0,"weight_identity_mismatch":60.0,"weight_identity_partial_mismatch":40.0,"hard_block_on_math_failure":true,"hard_block_on_spoof":true,"hard_block_on_identity_mismatch":true}',
    '2026-11-24T12:00:00Z'
);

INSERT OR IGNORE INTO underwriting_policies (policy_id, name, description, is_active, rules_json, updated_at)
VALUES (
    'instant_micro_loan',
    'Instant Micro-Loan Velocity',
    'Low-friction underwriting optimized for small-ticket loans while preserving core fraud firewalls.',
    0,
    '{"flag_threshold":35.0,"block_threshold":80.0,"weight_math_failure":40.0,"weight_font_outlier":15.0,"weight_metadata_tamper":15.0,"weight_whiteout_or_incremental":35.0,"weight_id_ela_tamper":40.0,"weight_id_ela_suspicious":15.0,"weight_liveness_spoof":45.0,"weight_duplicate_hash":50.0,"weight_circular_fraud":35.0,"weight_circular_suspicious":15.0,"weight_identity_mismatch":50.0,"weight_identity_partial_mismatch":10.0,"hard_block_on_math_failure":true,"hard_block_on_spoof":true,"hard_block_on_identity_mismatch":true}',
    '2026-11-24T12:00:00Z'
);
