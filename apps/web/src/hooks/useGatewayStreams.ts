import { useEffect, useRef, useState } from 'react';
import { wsUrl } from '../lib/api';

export function useCaseStream(
  caseId: string | undefined,
  onUpdate: () => void,
  pollIntervalMs = 3000,
): { wsConnected: boolean } {
  const [wsConnected, setWsConnected] = useState(false);
  const onUpdateRef = useRef(onUpdate);

  useEffect(() => {
    onUpdateRef.current = onUpdate;
  }, [onUpdate]);

  useEffect(() => {
    if (!caseId) return;
    let active = true;
    let ws: WebSocket | null = null;
    let reconnectTimer: number | null = null;

    const connect = () => {
      if (!active) return;
      try {
        ws = new WebSocket(wsUrl(`/ws/cases/${encodeURIComponent(caseId)}`));
        ws.onopen = () => {
          if (active) setWsConnected(true);
        };
        ws.onmessage = () => {
          if (active) onUpdateRef.current();
        };
        ws.onerror = () => {
          if (active) setWsConnected(false);
        };
        ws.onclose = () => {
          if (!active) return;
          setWsConnected(false);
          reconnectTimer = window.setTimeout(connect, 4000);
        };
      } catch {
        setWsConnected(false);
      }
    };

    connect();
    const poll = window.setInterval(() => {
      if (active) onUpdateRef.current();
    }, pollIntervalMs);

    return () => {
      active = false;
      if (reconnectTimer !== null) window.clearTimeout(reconnectTimer);
      window.clearInterval(poll);
      if (ws) {
        try {
          ws.close();
        } catch {
          // Ignore close errors
        }
      }
    };
  }, [caseId, pollIntervalMs]);

  return { wsConnected };
}

export function useFeedStream(
  onUpdate: () => void,
  pollIntervalMs = 5000,
): { wsConnected: boolean } {
  const [wsConnected, setWsConnected] = useState(false);
  const onUpdateRef = useRef(onUpdate);

  useEffect(() => {
    onUpdateRef.current = onUpdate;
  }, [onUpdate]);

  useEffect(() => {
    let active = true;
    let ws: WebSocket | null = null;
    let reconnectTimer: number | null = null;

    const connect = () => {
      if (!active) return;
      try {
        ws = new WebSocket(wsUrl('/ws/feed'));
        ws.onopen = () => {
          if (active) setWsConnected(true);
        };
        ws.onmessage = () => {
          if (active) onUpdateRef.current();
        };
        ws.onerror = () => {
          if (active) setWsConnected(false);
        };
        ws.onclose = () => {
          if (!active) return;
          setWsConnected(false);
          reconnectTimer = window.setTimeout(connect, 4000);
        };
      } catch {
        setWsConnected(false);
      }
    };

    connect();
    const poll = window.setInterval(() => {
      if (active) onUpdateRef.current();
    }, pollIntervalMs);

    return () => {
      active = false;
      if (reconnectTimer !== null) window.clearTimeout(reconnectTimer);
      window.clearInterval(poll);
      if (ws) {
        try {
          ws.close();
        } catch {
          // Ignore close errors
        }
      }
    };
  }, [pollIntervalMs]);

  return { wsConnected };
}
