import { useEffect, useState, type ReactNode } from 'react';
import { NavLink } from 'react-router-dom';
import { Briefcase, ExternalLink, Settings, ShieldCheck } from 'lucide-react';
import { checkHealth } from '../lib/api';

interface LenderLayoutProps {
  children: ReactNode;
  wsConnected?: boolean;
}

export function LenderLayout({ children, wsConnected }: LenderLayoutProps) {
  const [gatewayOnline, setGatewayOnline] = useState<boolean | null>(null);
  const [lanUrl, setLanUrl] = useState<string | null>(null);

  useEffect(() => {
    let mounted = true;
    const ping = async () => {
      try {
        const { health } = await checkHealth();
        if (mounted) {
          setGatewayOnline(true);
          setLanUrl(health.lan_url ?? health.gateway_url ?? null);
        }
      } catch {
        if (mounted) setGatewayOnline(false);
      }
    };
    void ping();
    const timer = window.setInterval(() => {
      void ping();
    }, 10000);
    return () => {
      mounted = false;
      window.clearInterval(timer);
    };
  }, []);

  const navLinkClass = ({ isActive }: { isActive: boolean }) =>
    [
      'flex items-center gap-2.5 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
      isActive
        ? 'bg-zinc-950 text-white shadow-sm'
        : 'text-slate-600 hover:bg-slate-100 hover:text-zinc-950',
    ].join(' ');

  return (
    <div className="min-h-screen bg-slate-50 text-zinc-950 lg:flex">
      <aside className="flex w-full flex-col justify-between border-b border-slate-200/80 bg-white/90 backdrop-blur-md lg:min-h-screen lg:w-64 lg:border-r lg:border-b-0">
        <div>
          <div className="flex items-center justify-between border-b border-slate-200/80 px-5 py-4">
            <div className="flex items-center gap-2.5">
              <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-zinc-950 text-white">
                <ShieldCheck className="h-4 w-4" />
              </div>
              <div>
                <div className="text-sm font-semibold tracking-tight text-zinc-950">ProofRail</div>
                <div className="text-[11px] font-medium text-slate-500">Lender Console</div>
              </div>
            </div>
          </div>

          <nav className="flex gap-1 overflow-x-auto p-3 lg:flex-col">
            <NavLink to="/" end className={navLinkClass}>
              <Briefcase className="h-4 w-4 shrink-0" />
              <span>Cases</span>
            </NavLink>
            <NavLink to="/verify-certificate" className={navLinkClass}>
              <ShieldCheck className="h-4 w-4 shrink-0" />
              <span>Verify Certificate</span>
            </NavLink>
            <NavLink to="/settings" className={navLinkClass}>
              <Settings className="h-4 w-4 shrink-0" />
              <span>Settings</span>
            </NavLink>
          </nav>
        </div>

        <div className="hidden space-y-3 border-t border-slate-200/80 p-4 lg:block">
          <div className="rounded-lg border border-slate-200/80 bg-slate-50/80 p-3">
            <div className="flex items-center justify-between text-xs">
              <span className="font-medium text-slate-600">Gateway</span>
              <span className="inline-flex items-center gap-1.5 font-mono text-[11px] text-zinc-800">
                <span
                  className={`h-2 w-2 rounded-full ${
                    gatewayOnline === true
                      ? 'bg-emerald-500'
                      : gatewayOnline === false
                        ? 'bg-red-500'
                        : 'bg-slate-300'
                  }`}
                />
                {gatewayOnline === true ? 'Online' : gatewayOnline === false ? 'Offline' : 'Checking'}
              </span>
            </div>
            {typeof wsConnected === 'boolean' && (
              <div className="mt-1.5 flex items-center justify-between text-xs">
                <span className="font-medium text-slate-600">Live Stream</span>
                <span className="inline-flex items-center gap-1.5 font-mono text-[11px] text-zinc-800">
                  <span
                    className={`h-2 w-2 rounded-full ${
                      wsConnected ? 'bg-emerald-500' : 'bg-amber-400'
                    }`}
                  />
                  {wsConnected ? 'Connected' : 'Polling'}
                </span>
              </div>
            )}
            {lanUrl && (
              <div className="mt-2 truncate border-t border-slate-200/70 pt-2 font-mono text-[11px] text-slate-500">
                {lanUrl}
              </div>
            )}
          </div>

          <a
            href="/borrower"
            target="_blank"
            rel="noreferrer"
            className="flex items-center justify-between rounded-lg border border-slate-200 bg-white px-3 py-2 text-xs font-medium text-slate-700 transition-colors hover:bg-slate-100 hover:text-zinc-950"
          >
            <span>Borrower Portal</span>
            <ExternalLink className="h-3.5 w-3.5 text-slate-400" />
          </a>
        </div>
      </aside>

      <main className="flex-1 overflow-x-hidden">
        <div className="mx-auto max-w-6xl px-4 py-6 sm:px-6 lg:px-8">{children}</div>
      </main>
    </div>
  );
}
