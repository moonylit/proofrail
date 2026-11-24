use axum::{
    extract::{Path as AxumPath, Query, State},
    http::StatusCode,
    Json,
};
use serde::Deserialize;
use serde_json::json;
use uuid::Uuid;

use crate::{
    db,
    models::WebSocketEventType,
    routes::lender::AppState,
    webhooks::{
        generate_webhook_secret, send_test_ping, CreateWebhookRequest, ListDeliveriesResponse,
        ListWebhooksResponse, WebhookDelivery, WebhookEndpoint, WebhookEndpointView,
    },
};

#[derive(Debug, Deserialize)]
pub struct ListDeliveriesQuery {
    pub webhook_id: Option<String>,
    pub limit: Option<i64>,
}

/// Register a new webhook endpoint with custom or auto-generated HMAC secret
pub async fn create_webhook_handler(
    State(state): State<AppState>,
    Json(payload): Json<CreateWebhookRequest>,
) -> Result<(StatusCode, Json<WebhookEndpoint>), (StatusCode, Json<serde_json::Value>)> {
    let url = payload.url.trim().to_string();
    if !url.starts_with("http://") && !url.starts_with("https://") {
        return Err((
            StatusCode::BAD_REQUEST,
            Json(json!({"error": "Webhook URL must start with http:// or https://"})),
        ));
    }

    let secret = match payload.secret {
        Some(s) if !s.trim().is_empty() => s.trim().to_string(),
        _ => generate_webhook_secret(),
    };

    let events = match payload.events {
        Some(evs) if !evs.is_empty() => evs,
        _ => vec!["*".to_string()],
    };

    let webhook_id = format!("whk_{}", Uuid::new_v4().simple());
    let now = chrono::Utc::now().to_rfc3339();

    let endpoint = WebhookEndpoint {
        webhook_id: webhook_id.clone(),
        url: url.clone(),
        secret: secret.clone(),
        events: events.clone(),
        active: true,
        created_at: now.clone(),
    };

    db::create_webhook(&state.db, &endpoint)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let event_payload = json!({
        "webhook_id": &webhook_id,
        "url": &url,
        "events": &events,
        "created_at": &now,
    });

    let _ = db::append_ledger_entry(
        &state.db,
        "SYSTEM",
        "WEBHOOK_REGISTERED",
        "lender",
        &event_payload.to_string(),
    )
    .await;

    state.ws.broadcast(
        WebSocketEventType::WebhookRegistered,
        &webhook_id,
        event_payload,
    );

    Ok((StatusCode::CREATED, Json(endpoint)))
}

/// List all registered webhook endpoints (with masked secrets)
pub async fn list_webhooks_handler(
    State(state): State<AppState>,
) -> Result<Json<ListWebhooksResponse>, (StatusCode, Json<serde_json::Value>)> {
    let endpoints = db::list_webhooks(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let views: Vec<WebhookEndpointView> = endpoints.into_iter().map(WebhookEndpointView::from).collect();
    let total = views.len();

    Ok(Json(ListWebhooksResponse {
        webhooks: views,
        total,
    }))
}

/// Delete a webhook endpoint
pub async fn delete_webhook_handler(
    State(state): State<AppState>,
    AxumPath(webhook_id): AxumPath<String>,
) -> Result<Json<serde_json::Value>, (StatusCode, Json<serde_json::Value>)> {
    let deleted = db::delete_webhook(&state.db, &webhook_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    if !deleted {
        return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Webhook endpoint not found"}))));
    }

    let _ = db::append_ledger_entry(
        &state.db,
        "SYSTEM",
        "WEBHOOK_DELETED",
        "lender",
        &json!({"webhook_id": &webhook_id}).to_string(),
    )
    .await;

    Ok(Json(json!({
        "deleted": true,
        "webhook_id": webhook_id,
    })))
}

/// List historical webhook deliveries with optional webhook_id filter and limit
pub async fn list_deliveries_handler(
    State(state): State<AppState>,
    Query(query): Query<ListDeliveriesQuery>,
) -> Result<Json<ListDeliveriesResponse>, (StatusCode, Json<serde_json::Value>)> {
    let limit = query.limit.unwrap_or(50).clamp(1, 200);
    let deliveries = db::list_deliveries(&state.db, query.webhook_id.as_deref(), limit)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let total = deliveries.len();
    Ok(Json(ListDeliveriesResponse {
        deliveries,
        total,
    }))
}

/// Send a synchronous test ping to verify endpoint connectivity and HMAC verification
pub async fn test_webhook_handler(
    State(state): State<AppState>,
    AxumPath(webhook_id): AxumPath<String>,
) -> Result<Json<WebhookDelivery>, (StatusCode, Json<serde_json::Value>)> {
    let endpoint_opt = db::get_webhook(&state.db, &webhook_id)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": e.to_string()}))))?;

    let endpoint = match endpoint_opt {
        Some(ep) => ep,
        None => return Err((StatusCode::NOT_FOUND, Json(json!({"error": "Webhook endpoint not found"})))),
    };

    let delivery = send_test_ping(&state.db, &state.http_client, &endpoint)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": format!("Test delivery failed: {}", e)}))))?;

    Ok(Json(delivery))
}
