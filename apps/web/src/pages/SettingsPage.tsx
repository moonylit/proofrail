import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { Activity, CheckCircle2, RotateCcw, Server, XCircle } from 'lucide-react';
import { LenderLayout } from '../components/LenderLayout';
import {
  checkHealth,
  getEffectiveOrigin,
  getGatewayOverride,
  setGatewayOverride,
} from '../lib/api';
import type { HealthResponse } from '../types/proofrail';

export function SettingsPage() {
  const [urlInput, setUrlInput] = useState(() => getGatewayOverride());
  const [testing, setTesting] = useState(false);
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [latencyMs, setLatencyMs] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);

  const testConnection = useCallback(async () => {
    setTesting(true);
    setError(null);
    try {
      const res = await checkHealth();
      setHealth(res.health);
      setLatencyMs(res.latencyMs);
    } catch (err) {
      setHealth(null);
      setLatencyMs(null);
      setError(err instanceof Error ? err.message : 'Unable to reach Gateway /health.');
    } finally {
      setTesting(false);
    }
  }, []);

  useEffect(() => {
    void testConnection();
  }, [testConnection]);

  const handleSave = async (e: FormEvent) => {
    e.preventDefault();
    setGatewayOverride(urlInput);
    await testConnection();
  };

  const handleReset = async () => {
    setUrlInput('');
    setGatewayOverride('');
    await testConnection();
  };

  return (
    <LenderLayout>
      <div className="space-y-6">
        <header>
          <h1 className="text-2xl font-semibold tracking-tight text-zinc-950">Settings</h1>
          <p className="mt-1 text-sm text-slate-600">
            Configure Gateway API connectivity and verify live service health.
          </p>
        </header>

        <section className="rounded-xl border border-slate-200/80 bg-white/90 p-6 shadow-sm backdrop-blur-md">
          <form onSubmit={handleSave} className="space-y-4">
            <div>
              <label
                htmlFor="gateway-url-input"
                className="block text-xs font-semibold uppercase tracking-wide text-slate-600"
              >
                Gateway Base URL (optional override)
              </label>
              <p className="mt-1 text-xs text-slate-500">
                Leave blank to use the active browser origin (<span className="font-mono">{window.location.origin}</span>).
              </p>
              <input
                id="gateway-url-input"
                type="url"
                value={urlInput}
                onChange={(e) => setUrlInput(e.target.value)}
                placeholder="http://127.0.0.1:4000"
                className="mt-2 w-full max-w-xl rounded-lg border border-slate-300 bg-white px-3.5 py-2 font-mono text-sm text-zinc-950 outline-none focus:border-zinc-950 focus:ring-2 focus:ring-zinc-950/10"
              />
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <button
                type="submit"
                disabled={testing}
                className="inline-flex items-center gap-1.5 rounded-lg bg-zinc-950 px-4 py-2 text-sm font-medium text-white transition-colors hover:bg-zinc-800 disabled:opacity-50"
              >
                <Activity className="h-4 w-4" />
                <span>{testing ? 'Testing...' : 'Save & Test Connection'}</span>
              </button>
              <button
                type="button"
                disabled={testing}
                onClick={() => void handleReset()}
                className="inline-flex items-center gap-1.5 rounded-lg border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-zinc-800 transition-colors hover:bg-slate-50"
              >
                <RotateCcw className="h-4 w-4" />
                <span>Use Same Origin</span>
              </button>
            </div>
          </form>
        </section>

        <section className="rounded-xl border border-slate-200/80 bg-white/90 p-6 shadow-sm backdrop-blur-md">
          <div className="flex items-center gap-2 text-sm font-semibold text-zinc-950">
            <Server className="h-4 w-4" />
            <span>Gateway Connection Diagnostics</span>
          </div>

          {error ? (
            <div className="mt-4 flex items-center gap-2 rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700">
              <XCircle className="h-4 w-4 shrink-0" />
              <span>{error}</span>
            </div>
          ) : health ? (
            <div className="mt-4 space-y-3">
              <div className="flex items-center gap-2 rounded-lg border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm font-medium text-emerald-800">
                <CheckCircle2 className="h-4 w-4 shrink-0 text-emerald-600" />
                <span>Connected to {health.service}</span>
                {latencyMs !== null && (
                  <span className="ml-auto font-mono text-xs">{latencyMs} ms</span>
                )}
              </div>

              <div className="grid gap-3 rounded-lg border border-slate-200 bg-slate-50/70 p-4 font-mono text-xs sm:grid-cols-2">
                <div>
                  <span className="text-slate-500">Effective Target: </span>
                  <span className="text-zinc-950">{getEffectiveOrigin()}</span>
                </div>
                <div>
                  <span className="text-slate-500">Detected LAN URL: </span>
                  <span className="text-zinc-950">{health.lan_url || '--'}</span>
                </div>
                <div>
                  <span className="text-slate-500">LAN IPv4: </span>
                  <span className="text-zinc-950">{health.lan_ip || '--'}</span>
                </div>
                <div>
                  <span className="text-slate-500">Gateway URL: </span>
                  <span className="text-zinc-950">{health.gateway_url || '--'}</span>
                </div>
              </div>
            </div>
          ) : (
            <p className="mt-3 text-xs text-slate-500">Checking gateway status...</p>
          )}
        </section>
      </div>
    </LenderLayout>
  );
}
