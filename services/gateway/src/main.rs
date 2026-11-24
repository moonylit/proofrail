use std::fs;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;
use axum::{
    routing::{get, post},
    Json, Router,
};
use serde_json::json;
use tower_http::cors::{Any, CorsLayer};
use tower_http::services::ServeDir;
use tracing::info;

mod crypto;
mod db;
mod models;
mod routes;
mod verdict;
mod ws;

use crypto::CryptoService;
use routes::borrower::*;
use routes::lender::*;
use routes::trust::*;
use ws::{ws_case_handler, ws_feed_handler, WsHub};

async fn health_check() -> Json<serde_json::Value> {
    Json(json!({
        "status": "ok",
        "service": "proofrail-gateway"
    }))
}

pub fn create_router(state: AppState) -> Router {
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    let upload_dir = state.upload_dir.clone();

    Router::new()
        .route("/health", get(health_check))
        // Lender routes
        .route("/cases", post(create_case).get(list_cases))
        .route("/cases/:id", get(get_case_by_id))
        .route("/cases/:id/decision", post(record_decision))
        .route("/cases/:id/load-sample", post(load_sample))
        // Borrower routes
        .route("/cases/:id/bank-pdf", post(upload_bank_pdf))
        .route("/cases/:id/id-card", post(upload_id_card))
        .route("/cases/:id/liveness", post(upload_liveness))
        // Trust verification
        .route("/api/v1/trust/verify", post(verify_trust_token))
        // WebSockets
        .route("/ws/cases/:id", get(ws_case_handler))
        .route("/ws/feed", get(ws_feed_handler))
        .route("/ws/lender", get(ws_feed_handler))
        // Static file serving for uploads and annotated images
        .nest_service("/static", ServeDir::new(&upload_dir))
        .nest_service("/uploads", ServeDir::new(&upload_dir))
        .layer(cors)
        .with_state(state)
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "proofrail_gateway=info,tower_http=info".into()),
        )
        .init();

    let data_dir = PathBuf::from("services/gateway/data");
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

    let state = AppState {
        db: pool,
        crypto,
        ws,
        http_client,
        forensics_url,
        gateway_url,
        upload_dir,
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
}
