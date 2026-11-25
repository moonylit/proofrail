use std::fs;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;
use axum::{
    extract::Request,
    http::{header, HeaderValue},
    middleware::{self, Next},
    response::Response,
    routing::{delete, get, post},
    Json, Router,
};
use serde_json::json;
use tower_http::cors::{Any, CorsLayer};
use tower_http::services::{ServeDir, ServeFile};
use tracing::info;

mod crypto;
mod db;
mod ledger;
mod models;
mod policy;
mod routes;
mod verdict;
mod webhooks;
mod ws;

use crypto::CryptoService;
use routes::borrower::*;
use routes::lender::*;
use routes::policy::*;
use routes::trust::*;
use routes::webhooks::*;
use ws::{ws_case_handler, ws_feed_handler, WsHub};

pub fn detect_lan_ip() -> String {
    if let Ok(socket) = std::net::UdpSocket::bind("0.0.0.0:0") {
        if socket.connect("8.8.8.8:80").is_ok() {
            if let Ok(addr) = socket.local_addr() {
                let ip = addr.ip();
                if !ip.is_loopback() && ip.is_ipv4() {
                    return ip.to_string();
                }
            }
        }
    }
    "127.0.0.1".to_string()
}

async fn health_check(axum::extract::State(state): axum::extract::State<AppState>) -> Json<serde_json::Value> {
    Json(json!({
        "status": "ok",
        "service": "proofrail-gateway",
        "lan_ip": state.lan_ip,
        "lan_url": state.lan_url,
        "gateway_url": state.gateway_url
    }))
}

async fn download_borrower_apk() -> Result<axum::response::Response, (axum::http::StatusCode, Json<serde_json::Value>)> {
    let apk_candidates = [
        PathBuf::from("apps/borrower_android/app/build/outputs/apk/debug/app-debug.apk"),
        PathBuf::from("../apps/borrower_android/app/build/outputs/apk/debug/app-debug.apk"),
        PathBuf::from("../../apps/borrower_android/app/build/outputs/apk/debug/app-debug.apk"),
        PathBuf::from("apps/borrower_android/app/build/outputs/apk/release/app-release-unsigned.apk"),
        PathBuf::from("../../apps/borrower_android/app/build/outputs/apk/release/app-release-unsigned.apk"),
    ];
    let found = apk_candidates.into_iter().find(|p| p.exists());
    match found {
        Some(path) => {
            let bytes = tokio::fs::read(&path).await.map_err(|e| {
                (axum::http::StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()})))
            })?;
            let body = axum::body::Body::from(bytes);
            let response = axum::response::Response::builder()
                .status(axum::http::StatusCode::OK)
                .header(axum::http::header::CONTENT_TYPE, "application/vnd.android.package-archive")
                .header(
                    axum::http::header::CONTENT_DISPOSITION,
                    "attachment; filename=\"proofrail-borrower.apk\"",
                )
                .body(body)
                .map_err(|e| {
                    (axum::http::StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()})))
                })?;
            Ok(response)
        }
        None => Err((
            axum::http::StatusCode::NOT_FOUND,
            Json(json!({
                "error": "Android APK not found. Build it with './gradlew.bat assembleDebug' in apps/borrower_android."
            })),
        )),
    }
}

async fn no_store_headers(req: Request, next: Next) -> Response {
    let mut res = next.run(req).await;
    res.headers_mut().insert(
        header::CACHE_CONTROL,
        HeaderValue::from_static("no-store, no-cache, must-revalidate, max-age=0"),
    );
    res.headers_mut().insert(header::PRAGMA, HeaderValue::from_static("no-cache"));
    res
}

pub fn create_router(state: AppState) -> Router {
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    let upload_dir = state.upload_dir.clone();

    let mut router = Router::new()
        .route("/health", get(health_check))
        .route("/download/borrower.apk", get(download_borrower_apk))
        // Lender routes
        .route("/cases", post(create_case).get(list_cases))
        .route("/cases/:id", get(get_case_by_id))
        .route("/cases/:id/decision", post(record_decision))
        .route("/cases/:id/load-sample", post(load_sample))
        // Case artifacts (Cache-Control: no-store)
        .route("/cases/:id/artifacts/bank-pdf", get(get_case_bank_pdf_artifact))
        .route("/cases/:id/artifacts/pdf-xray", get(get_case_pdf_xray_artifact))
        .route("/cases/:id/artifacts/id-card", get(get_case_id_card_artifact))
        .route("/cases/:id/artifacts/id-ela", get(get_case_id_ela_artifact))
        // Borrower routes
        .route("/cases/:id/bank-pdf", post(upload_bank_pdf))
        .route("/cases/:id/id-card", post(upload_id_card))
        .route("/cases/:id/liveness", post(upload_liveness))
        // JWKS discovery
        .route("/.well-known/jwks.json", get(get_jwks))
        .route("/api/v1/trust/jwks.json", get(get_jwks))
        // Trust verification & revocation
        .route("/api/v1/trust/verify", post(verify_trust_token))
        .route("/api/v1/trust/revoke", post(revoke_trust_token))
        .route("/api/v1/trust/revocations", get(list_revocations))
        .route("/api/v1/trust/revocations/:token_id", get(get_revocation_by_id))
        // Audit ledger verification & history
        .route("/api/v1/audit/verify-chain", get(verify_audit_chain))
        .route("/api/v1/audit/cases/:id", get(get_case_audit_trail))
        .route("/cases/:id/audit", get(get_case_audit_trail))
        // Underwriting Policy Engine
        .route("/api/v1/policies", get(list_policies_handler).post(create_policy_handler))
        .route("/api/v1/policies/:policy_id/activate", post(activate_policy_handler))
        .route("/api/v1/cases/:id/rescore", post(rescore_case_handler))
        // Signed Webhooks & Delivery Registry
        .route("/api/v1/webhooks", get(list_webhooks_handler).post(create_webhook_handler))
        .route("/api/v1/webhooks/:webhook_id", delete(delete_webhook_handler))
        .route("/api/v1/webhooks/:webhook_id/test", post(test_webhook_handler))
        .route("/api/v1/webhooks/deliveries", get(list_deliveries_handler))
        // WebSockets
        .route("/ws/cases/:id", get(ws_case_handler))
        .route("/ws/feed", get(ws_feed_handler))
        .route("/ws/lender", get(ws_feed_handler))
        // Static file serving for uploads and annotated images (no-store caching)
        .nest_service(
            "/static",
            axum::routing::get_service(ServeDir::new(&upload_dir)).layer(middleware::from_fn(no_store_headers)),
        )
        .nest_service(
            "/uploads",
            axum::routing::get_service(ServeDir::new(&upload_dir)).layer(middleware::from_fn(no_store_headers)),
        );

    let web_candidates = [
        PathBuf::from("apps/web/dist"),
        PathBuf::from("../apps/web/dist"),
        PathBuf::from("../../apps/web/dist"),
    ];
    if let Some(web_dir) = web_candidates.into_iter().find(|p| p.exists() && p.join("index.html").exists()) {
        info!("Serving React Web Console and Borrower Portal from {:?}", web_dir);
        let assets_dir = web_dir.join("assets");
        if assets_dir.exists() {
            router = router.nest_service("/assets", ServeDir::new(assets_dir));
        }
        let favicon_file = web_dir.join("favicon.svg");
        if favicon_file.exists() {
            router = router.route_service("/favicon.svg", ServeFile::new(favicon_file));
        }
        router = router.fallback_service(ServeFile::new(web_dir.join("index.html")));
    }

    router.layer(cors).with_state(state)
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "proofrail_gateway=info,tower_http=info".into()),
        )
        .init();

    let data_dir = if std::path::Path::new("services/gateway/data").exists()
        || std::path::Path::new("services/gateway").exists()
    {
        PathBuf::from("services/gateway/data")
    } else {
        PathBuf::from("data")
    };
    let upload_dir = data_dir.join("uploads");
    fs::create_dir_all(&upload_dir)?;

    let db_path = data_dir.join("proofrail.db");
    let key_path = data_dir.join("ed25519.key");

    info!("Initializing SQLite database at {:?}", db_path);
    let pool = db::init_db(&db_path).await?;

    info!("Initializing CryptoService with key at {:?}", key_path);
    let crypto = Arc::new(CryptoService::init_or_load(&key_path)?);
    info!("Gateway Ed25519 Public Key: {}", crypto.public_key_hex());
    info!("Gateway Key Fingerprint: {}", crypto.fingerprint_hex());

    let ws = Arc::new(WsHub::new());
    let http_client = reqwest::Client::builder().build()?;

    let forensics_url = std::env::var("FORENSICS_URL")
        .unwrap_or_else(|_| "http://127.0.0.1:8000".to_string());
    let gateway_url = std::env::var("GATEWAY_URL")
        .unwrap_or_else(|_| "http://127.0.0.1:4000".to_string());

    let lan_ip = detect_lan_ip();
    let lan_url = std::env::var("LAN_URL")
        .unwrap_or_else(|_| format!("http://{}:4000", lan_ip));
    info!("Detected host LAN IPv4: {} (LAN URL: {})", lan_ip, lan_url);

    let state = AppState {
        db: pool,
        crypto,
        ws,
        http_client,
        forensics_url,
        gateway_url,
        upload_dir,
        lan_ip,
        lan_url,
    };

    let app = create_router(state);

    let bind_addr: SocketAddr = "0.0.0.0:4000".parse()?;
    info!("ProofRail Gateway listening on http://{}", bind_addr);

    let listener = tokio::net::TcpListener::bind(bind_addr).await?;
    axum::serve(listener, app).await?;

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::*;

    #[tokio::test]
    async fn test_sqlite_case_crud() {
        let temp_dir = std::env::temp_dir().join(format!("test_db_{}", uuid::Uuid::new_v4()));
        let db_path = temp_dir.join("test.db");

        let pool = db::init_db(&db_path).await.expect("init_db failed");

        let case_id = uuid::Uuid::new_v4().to_string();
        let qr = QrPayload {
            gateway_url: "http://127.0.0.1:4000".to_string(),
            case_id: case_id.clone(),
            flash_challenge: vec!["#00FF00".to_string(), "#0066FF".to_string(), "#FF00AA".to_string()],
            expires_at: "2026-11-25T12:00:00Z".to_string(),
            qr_url: Some(format!("http://127.0.0.1:4000/#/verify/{}", case_id)),
            lan_url: Some("http://127.0.0.1:4000".to_string()),
        };

        let case = Case {
            id: case_id.clone(),
            borrower_id: "BOR-TEST-1".to_string(),
            borrower_name: "Rahul Sharma".to_string(),
            requested_amount: 150000.0,
            created_at: chrono::Utc::now().to_rfc3339(),
            status: CaseStatus::Pending,
            verdict: None,
            composite_score: None,
            policy_id: Some("balanced_standard".to_string()),
            policy_name: Some("Balanced Standard".to_string()),
            final_decision: None,
            decision_reason: None,
            decision_timestamp: None,
            qr_payload: qr,
            pdf_report: None,
            liveness_report: None,
            id_report: None,
            trust_token: None,
            cross_doc_consistency: None,
            score_breakdown: vec![],
            lan_url: Some("http://127.0.0.1:4000".to_string()),
            qr_url: Some(format!("http://127.0.0.1:4000/#/verify/{}", case_id)),
        };

        db::insert_case(&pool, &case).await.expect("insert_case failed");

        // Retrieve
        let fetched = db::get_case(&pool, &case_id).await.expect("get_case failed").expect("case not found");
        assert_eq!(fetched.borrower_name, "Rahul Sharma");
        assert_eq!(fetched.requested_amount, 150000.0);
        assert_eq!(fetched.status, CaseStatus::Pending);

        // Record decision
        db::record_lender_decision(&pool, &case_id, LenderDecision::Approve, Some("Good credit")).await.expect("record decision failed");
        let after_decision = db::get_case(&pool, &case_id).await.expect("get_case failed").expect("case not found");
        assert_eq!(after_decision.status, CaseStatus::Approved);
        assert_eq!(after_decision.final_decision, Some(LenderDecision::Approve));

        // Test cross-case duplicate hash detection
        let report_data = serde_json::json!({
            "sha256": "abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890",
            "tampering_detected": false,
        });
        db::save_forensic_report(&pool, &case_id, "PDF", &report_data).await.expect("save report failed");

        let dupes_for_other_case = db::find_duplicate_hash_cases(
            &pool,
            "other-case-999",
            "abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890",
        )
        .await
        .expect("find duplicate hash failed");
        assert_eq!(dupes_for_other_case, vec![case_id.clone()]);

        let dupes_for_same_case = db::find_duplicate_hash_cases(
            &pool,
            &case_id,
            "abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890",
        )
        .await
        .expect("find duplicate hash failed");
        assert!(dupes_for_same_case.is_empty());

        let _ = fs::remove_dir_all(temp_dir);
    }

    #[tokio::test]
    async fn test_db_audit_ledger_and_token_revocation() {
        let temp_dir = std::env::temp_dir().join(format!("test_ledger_db_{}", uuid::Uuid::new_v4()));
        let db_path = temp_dir.join("test.db");

        let pool = db::init_db(&db_path).await.expect("init_db failed");
        let case_id = uuid::Uuid::new_v4().to_string();

        // 1. Append valid sequential entries
        let e1 = db::append_ledger_entry(
            &pool,
            &case_id,
            "CASE_CREATED",
            "lender",
            r#"{"borrower_id":"BOR-1","requested_amount":50000}"#,
        )
        .await
        .expect("append e1 failed");
        assert_eq!(e1.seq_id, 1);
        assert_eq!(e1.prev_hash, "GENESIS");

        let e2 = db::append_ledger_entry(
            &pool,
            &case_id,
            "PDF_ANALYZED",
            "borrower",
            r#"{"tampering_detected":false}"#,
        )
        .await
        .expect("append e2 failed");
        assert_eq!(e2.seq_id, 2);
        assert_eq!(e2.prev_hash, e1.entry_hash);

        let e3 = db::append_ledger_entry(
            &pool,
            &case_id,
            "TRUST_TOKEN_ISSUED",
            "gateway",
            r#"{"verdict":"ALLOW"}"#,
        )
        .await
        .expect("append e3 failed");
        assert_eq!(e3.seq_id, 3);
        assert_eq!(e3.prev_hash, e2.entry_hash);

        // 2. Verify pristine chain
        let verify_res = db::verify_chain(&pool).await.expect("verify_chain failed");
        assert!(verify_res.valid);
        assert_eq!(verify_res.total_entries, 3);
        assert_eq!(verify_res.broken_at_seq, None);

        // 3. Verify case ledger retrieval
        let case_entries = db::get_case_ledger_entries(&pool, &case_id).await.expect("get_case_ledger_entries failed");
        assert_eq!(case_entries.len(), 3);

        // 4. Test Token Revocation
        let token_id = format!("tok-{}", uuid::Uuid::new_v4());
        let rev = db::revoke_token(
            &pool,
            &token_id,
            &case_id,
            "Post-disbursal synthetic identity discovery",
            "compliance_officer",
        )
        .await
        .expect("revoke_token failed");
        assert_eq!(rev.token_id, token_id);
        assert_eq!(rev.reason, "Post-disbursal synthetic identity discovery");

        let fetched_rev = db::get_token_revocation(&pool, &token_id).await.expect("get_token_revocation failed").expect("revocation record missing");
        assert_eq!(fetched_rev.revoked_by, "compliance_officer");

        let all_revs = db::list_revocations(&pool).await.expect("list_revocations failed");
        assert_eq!(all_revs.len(), 1);

        // 5. Tamper with DB row to verify tamper detection
        sqlx::query("UPDATE audit_ledger SET payload_json = '{\"tampered\":true}' WHERE seq_id = 2")
            .execute(&pool)
            .await
            .expect("tamper query failed");

        let tampered_verify = db::verify_chain(&pool).await.expect("verify_chain failed");
        assert!(!tampered_verify.valid);
        assert_eq!(tampered_verify.broken_at_seq, Some(2));

        let _ = fs::remove_dir_all(temp_dir);
    }
}
