use std::time::Duration;
use chrono::Utc;
use hmac::{Hmac, Mac};
use rand::RngCore;
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use sqlx::{Row, SqlitePool};
use tracing::{error, info};
use uuid::Uuid;

type HmacSha256 = Hmac<Sha256>;

/// Pure HMAC-SHA256 signer: format!("sha256={hex}")
pub fn sign_webhook_payload(secret: &str, timestamp: &str, body: &str) -> String {
    let mut mac = HmacSha256::new_from_slice(secret.as_bytes())
        .expect("HMAC can take key of any size");
    let payload = format!("{}.{}", timestamp, body);
    mac.update(payload.as_bytes());
    let result = mac.finalize();
    format!("sha256={}", hex::encode(result.into_bytes()))
}

/// Constant-time signature verification
#[allow(dead_code)]
pub fn verify_webhook_signature(secret: &str, timestamp: &str, body: &str, header_sig: &str) -> bool {
    let expected = sign_webhook_payload(secret, timestamp, body);
    if expected.len() != header_sig.len() {
        return false;
    }
    let mut diff = 0u8;
    for (a, b) in expected.bytes().zip(header_sig.bytes()) {
        diff |= a ^ b;
    }
    diff == 0
}

/// Generate secure random secret for webhooks: whsec_<32 hex chars>
pub fn generate_webhook_secret() -> String {
    let mut bytes = [0u8; 16];
    rand::thread_rng().fill_bytes(&mut bytes);
    format!("whsec_{}", hex::encode(bytes))
}

/// Redact secret for safe API listing (e.g. whsec_****a1b2)
pub fn mask_secret(secret: &str) -> String {
    if secret.len() >= 10 {
        let last4 = &secret[secret.len() - 4..];
        format!("whsec_****{}", last4)
    } else {
        "whsec_****".to_string()
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WebhookEndpoint {
    pub webhook_id: String,
    pub url: String,
    pub secret: String,
    pub events: Vec<String>,
    pub active: bool,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WebhookEndpointView {
    pub webhook_id: String,
    pub url: String,
    pub secret_preview: String,
    pub events: Vec<String>,
    pub active: bool,
    pub created_at: String,
}

impl From<WebhookEndpoint> for WebhookEndpointView {
    fn from(ep: WebhookEndpoint) -> Self {
        Self {
            webhook_id: ep.webhook_id,
            url: ep.url,
            secret_preview: mask_secret(&ep.secret),
            events: ep.events,
            active: ep.active,
            created_at: ep.created_at,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WebhookDelivery {
    pub delivery_id: String,
    pub webhook_id: String,
    pub event_type: String,
    pub case_id: Option<String>,
    pub payload_json: String,
    pub signature: String,
    pub status: String, // "DELIVERED" or "FAILED"
    pub http_status: Option<u16>,
    pub attempts: i32,
    pub error_message: Option<String>,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateWebhookRequest {
    pub url: String,
    #[serde(default)]
    pub secret: Option<String>,
    #[serde(default)]
    pub events: Option<Vec<String>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListWebhooksResponse {
    pub webhooks: Vec<WebhookEndpointView>,
    pub total: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ListDeliveriesResponse {
    pub deliveries: Vec<WebhookDelivery>,
    pub total: usize,
}

/// Asynchronous non-blocking webhook dispatcher fired via tokio::spawn
pub fn dispatch_event(
    pool: SqlitePool,
    client: reqwest::Client,
    event_type: String,
    case_id: Option<String>,
    payload: serde_json::Value,
) {
    tokio::spawn(async move {
        let endpoints = match get_active_endpoints_for_event(&pool, &event_type).await {
            Ok(eps) => eps,
            Err(e) => {
                error!("Failed to fetch webhook endpoints for event {}: {}", event_type, e);
                return;
            }
        };

        if endpoints.is_empty() {
            return;
        }

        let body_str = serde_json::to_string(&payload).unwrap_or_default();

        for ep in endpoints {
            let pool_clone = pool.clone();
            let client_clone = client.clone();
            let ep_clone = ep.clone();
            let event_type_clone = event_type.clone();
            let case_id_clone = case_id.clone();
            let body_str_clone = body_str.clone();

            tokio::spawn(async move {
                deliver_webhook_with_retry(
                    pool_clone,
                    client_clone,
                    ep_clone,
                    event_type_clone,
                    case_id_clone,
                    body_str_clone,
                )
                .await;
            });
        }
    });
}

async fn get_active_endpoints_for_event(
    pool: &SqlitePool,
    event_type: &str,
) -> Result<Vec<WebhookEndpoint>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = sqlx::query(
        "SELECT webhook_id, url, secret, events_json, active, created_at FROM webhook_endpoints WHERE active = 1"
    )
    .fetch_all(pool)
    .await?;

    let mut matched = Vec::new();
    for r in rows {
        let events_json: String = r.get("events_json");
        let events: Vec<String> = serde_json::from_str(&events_json).unwrap_or_default();
        if events.contains(&"*".to_string()) || events.iter().any(|e| e.eq_ignore_ascii_case(event_type)) {
            matched.push(WebhookEndpoint {
                webhook_id: r.get("webhook_id"),
                url: r.get("url"),
                secret: r.get("secret"),
                events,
                active: r.get::<i64, _>("active") != 0,
                created_at: r.get("created_at"),
            });
        }
    }

    Ok(matched)
}

async fn deliver_webhook_with_retry(
    pool: SqlitePool,
    client: reqwest::Client,
    endpoint: WebhookEndpoint,
    event_type: String,
    case_id: Option<String>,
    body: String,
) {
    let delivery_id = Uuid::new_v4().to_string();
    let timestamp = Utc::now().timestamp().to_string();
    let signature = sign_webhook_payload(&endpoint.secret, &timestamp, &body);
    let now = Utc::now().to_rfc3339();

    let max_attempts = 2;
    let mut attempts = 0;
    let mut final_status = "FAILED".to_string();
    let mut final_http_status = None;
    let mut final_err = None;

    while attempts < max_attempts {
        attempts += 1;
        let req = client
            .post(&endpoint.url)
            .timeout(Duration::from_secs(3))
            .header("Content-Type", "application/json")
            .header("X-ProofRail-Event", &event_type)
            .header("X-ProofRail-Delivery", &delivery_id)
            .header("X-ProofRail-Timestamp", &timestamp)
            .header("X-ProofRail-Signature", &signature)
            .body(body.clone());

        match req.send().await {
            Ok(resp) => {
                let code = resp.status().as_u16();
                final_http_status = Some(code);
                if resp.status().is_success() {
                    final_status = "DELIVERED".to_string();
                    final_err = None;
                    break;
                } else {
                    final_err = Some(format!("HTTP status {}", code));
                }
            }
            Err(e) => {
                final_err = Some(e.to_string());
            }
        }

        if attempts < max_attempts {
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
    }

    let _ = sqlx::query(
        r#"
        INSERT INTO webhook_deliveries (
            delivery_id, webhook_id, event_type, case_id, payload_json, signature,
            status, http_status, attempts, error_message, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        "#,
    )
    .bind(&delivery_id)
    .bind(&endpoint.webhook_id)
    .bind(&event_type)
    .bind(&case_id)
    .bind(&body)
    .bind(&signature)
    .bind(&final_status)
    .bind(final_http_status.map(|s| s as i64))
    .bind(attempts as i64)
    .bind(&final_err)
    .bind(&now)
    .execute(&pool)
    .await;

    info!(
        "Webhook delivery {} for event {} to {}: {}",
        delivery_id, event_type, endpoint.url, final_status
    );
}

/// Synchronously test a webhook endpoint with a ping event
pub async fn send_test_ping(
    pool: &SqlitePool,
    client: &reqwest::Client,
    endpoint: &WebhookEndpoint,
) -> Result<WebhookDelivery, Box<dyn std::error::Error + Send + Sync>> {
    let delivery_id = Uuid::new_v4().to_string();
    let timestamp = Utc::now().timestamp().to_string();
    let test_payload = serde_json::json!({
        "event": "WEBHOOK_TEST",
        "webhook_id": endpoint.webhook_id,
        "timestamp": Utc::now().to_rfc3339(),
        "message": "ProofRail signed webhook integration ping test.",
    });
    let body = serde_json::to_string(&test_payload)?;
    let signature = sign_webhook_payload(&endpoint.secret, &timestamp, &body);
    let now = Utc::now().to_rfc3339();

    let attempts = 1;
    let mut status = "FAILED".to_string();
    let mut http_code = None;
    let mut err_msg = None;

    let res = client
        .post(&endpoint.url)
        .timeout(Duration::from_secs(3))
        .header("Content-Type", "application/json")
        .header("X-ProofRail-Event", "WEBHOOK_TEST")
        .header("X-ProofRail-Delivery", &delivery_id)
        .header("X-ProofRail-Timestamp", &timestamp)
        .header("X-ProofRail-Signature", &signature)
        .body(body.clone())
        .send()
        .await;

    match res {
        Ok(resp) => {
            let code = resp.status().as_u16();
            http_code = Some(code);
            if resp.status().is_success() {
                status = "DELIVERED".to_string();
            } else {
                err_msg = Some(format!("HTTP status {}", code));
            }
        }
        Err(e) => {
            err_msg = Some(e.to_string());
        }
    }

    sqlx::query(
        r#"
        INSERT INTO webhook_deliveries (
            delivery_id, webhook_id, event_type, case_id, payload_json, signature,
            status, http_status, attempts, error_message, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        "#,
    )
    .bind(&delivery_id)
    .bind(&endpoint.webhook_id)
    .bind("WEBHOOK_TEST")
    .bind(Option::<String>::None)
    .bind(&body)
    .bind(&signature)
    .bind(&status)
    .bind(http_code.map(|s| s as i64))
    .bind(attempts as i64)
    .bind(&err_msg)
    .bind(&now)
    .execute(pool)
    .await?;

    Ok(WebhookDelivery {
        delivery_id,
        webhook_id: endpoint.webhook_id.clone(),
        event_type: "WEBHOOK_TEST".to_string(),
        case_id: None,
        payload_json: body,
        signature,
        status,
        http_status: http_code,
        attempts,
        error_message: err_msg,
        created_at: now,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_webhook_signing_and_verification() {
        let secret = "whsec_supersecretkey123456789";
        let timestamp = "1764000000";
        let body = r#"{"event":"CASE_SCORED","verdict":"ALLOW","score":12.5}"#;

        let sig = sign_webhook_payload(secret, timestamp, body);
        assert!(sig.starts_with("sha256="));

        // Authentic signature verifies
        assert!(verify_webhook_signature(secret, timestamp, body, &sig));

        // Tamper 1 character in body
        let tampered_body = r#"{"event":"CASE_SCORED","verdict":"BLOCK","score":12.5}"#;
        assert!(!verify_webhook_signature(secret, timestamp, tampered_body, &sig));

        // Tamper timestamp
        assert!(!verify_webhook_signature(secret, "1764000001", body, &sig));

        // Wrong secret
        assert!(!verify_webhook_signature("whsec_wrongsecret", timestamp, body, &sig));
    }
}
