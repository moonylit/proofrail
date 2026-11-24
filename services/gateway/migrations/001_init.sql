CREATE TABLE IF NOT EXISTS loan_cases (
    id TEXT PRIMARY KEY,
    borrower_id TEXT NOT NULL,
    borrower_name TEXT NOT NULL,
    requested_amount REAL NOT NULL,
    status TEXT NOT NULL DEFAULT 'PENDING',
    verdict TEXT,
    composite_score REAL,
    final_decision TEXT,
    decision_reason TEXT,
    decision_timestamp TEXT,
    created_at TEXT NOT NULL,
    qr_payload TEXT NOT NULL,
    id_masked INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS forensic_reports (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    case_id TEXT NOT NULL,
    report_type TEXT NOT NULL,
    data TEXT NOT NULL,
    created_at TEXT NOT NULL,
    FOREIGN KEY(case_id) REFERENCES loan_cases(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS trust_tokens (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    case_id TEXT NOT NULL,
    token_json TEXT NOT NULL,
    signature TEXT NOT NULL,
    public_key TEXT NOT NULL,
    created_at TEXT NOT NULL,
    FOREIGN KEY(case_id) REFERENCES loan_cases(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS audit_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    case_id TEXT NOT NULL,
    action TEXT NOT NULL,
    details TEXT,
    timestamp TEXT NOT NULL,
    FOREIGN KEY(case_id) REFERENCES loan_cases(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_loan_cases_created_at ON loan_cases(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_forensic_reports_case_id ON forensic_reports(case_id);
CREATE INDEX IF NOT EXISTS idx_trust_tokens_case_id ON trust_tokens(case_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_case_id ON audit_logs(case_id);
