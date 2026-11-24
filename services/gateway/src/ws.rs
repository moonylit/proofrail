use std::sync::Arc;
use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        Path, State,
    },
    response::IntoResponse,
};
use futures_util::{SinkExt, StreamExt};
use tokio::sync::broadcast;
use crate::models::{WebSocketEventType, WebSocketMessage};

#[derive(Clone)]
pub struct WsHub {
    sender: broadcast::Sender<WebSocketMessage>,
}

impl WsHub {
    pub fn new() -> Self {
        let (sender, _) = broadcast::channel(1024);
        Self { sender }
    }

    pub fn broadcast(&self, event: WebSocketEventType, case_id: &str, payload: serde_json::Value) {
        let msg = WebSocketMessage {
            event,
            case_id: case_id.to_string(),
            timestamp: chrono::Utc::now().to_rfc3339(),
            payload,
        };
        let _ = self.sender.send(msg);
    }

    pub fn subscribe(&self) -> broadcast::Receiver<WebSocketMessage> {
        self.sender.subscribe()
    }
}

pub async fn ws_feed_handler(
    ws: WebSocketUpgrade,
    State(hub): State<Arc<WsHub>>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_feed_socket(socket, hub))
}

pub async fn ws_case_handler(
    ws: WebSocketUpgrade,
    Path(case_id): Path<String>,
    State(hub): State<Arc<WsHub>>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_case_socket(socket, hub, case_id))
}

async fn handle_feed_socket(socket: WebSocket, hub: Arc<WsHub>) {
    let (mut sender, mut receiver) = socket.split();
    let mut rx = hub.subscribe();

    let mut send_task = tokio::spawn(async move {
        while let Ok(msg) = rx.recv().await {
            if let Ok(json_str) = serde_json::to_string(&msg) {
                if sender.send(Message::Text(json_str)).await.is_err() {
                    break;
                }
            }
        }
    });

    let mut recv_task = tokio::spawn(async move {
        while let Some(Ok(msg)) = receiver.next().await {
            if let Message::Close(_) = msg {
                break;
            }
        }
    });

    tokio::select! {
        _ = (&mut send_task) => recv_task.abort(),
        _ = (&mut recv_task) => send_task.abort(),
    };
}

async fn handle_case_socket(socket: WebSocket, hub: Arc<WsHub>, case_id: String) {
    let (mut sender, mut receiver) = socket.split();
    let mut rx = hub.subscribe();

    let case_id_clone = case_id.clone();
    let mut send_task = tokio::spawn(async move {
        while let Ok(msg) = rx.recv().await {
            if msg.case_id == case_id_clone {
                if let Ok(json_str) = serde_json::to_string(&msg) {
                    if sender.send(Message::Text(json_str)).await.is_err() {
                        break;
                    }
                }
            }
        }
    });

    let mut recv_task = tokio::spawn(async move {
        while let Some(Ok(msg)) = receiver.next().await {
            if let Message::Close(_) = msg {
                break;
            }
        }
    });

    tokio::select! {
        _ = (&mut send_task) => recv_task.abort(),
        _ = (&mut recv_task) => send_task.abort(),
    };
}
