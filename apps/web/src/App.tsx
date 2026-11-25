import { useEffect } from 'react';
import { BrowserRouter, Navigate, Route, Routes, useNavigate } from 'react-router-dom';
import { BorrowerPortalPage } from './pages/BorrowerPortalPage';
import { CaseDetailPage } from './pages/CaseDetailPage';
import { CasesPage } from './pages/CasesPage';
import { SettingsPage } from './pages/SettingsPage';
import { VerifyCertificatePage } from './pages/VerifyCertificatePage';

function LegacyHashRedirect() {
  const navigate = useNavigate();

  useEffect(() => {
    const hash = window.location.hash;
    if (hash.startsWith('#/')) {
      const target = hash.slice(1);
      window.history.replaceState(null, '', target);
      navigate(target, { replace: true });
    }
  }, [navigate]);

  return null;
}

export function App() {
  return (
    <BrowserRouter>
      <LegacyHashRedirect />
      <Routes>
        <Route path="/" element={<CasesPage />} />
        <Route path="/cases/:caseId" element={<CaseDetailPage />} />
        <Route path="/verify-certificate" element={<VerifyCertificatePage />} />
        <Route path="/settings" element={<SettingsPage />} />

        {/* Dedicated Borrower Website (Zero Lender UI) */}
        <Route path="/borrower" element={<BorrowerPortalPage />} />
        <Route path="/verify/:caseId" element={<BorrowerPortalPage />} />

        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </BrowserRouter>
  );
}

export default App;
