# ProofRail

**Instant Loan & KYC Fraud Firewall for Build 2036 Digital Infrastructure**

ProofRail is a polyglot, multi-tiered fraud prevention firewall designed for instant digital lending and KYC onboarding. It provides:
1. **Income-Proof PDF Forensics**: Font outlier detection, metadata producer consistency, and red-box artifact generation.
2. **Running-Balance Math Auditing**: Row-by-row debit/credit state machine that catches forged transactions and balance discrepancies.
3. **Active Color-Flash Selfie Liveness**: Cryptographic multi-spectral screen reflection verification resisting 2D/3D replay attacks.
4. **On-Device DPDP Privacy Redaction**: Edge-based redaction of sensitive identifiers (such as Aadhaar first 8 digits and QR payload) before transit.
5. **Ed25519 Cryptographic Trust Attestation**: Verifiable tamper-evident signed attestation tokens portable across lenders.

Zero handwritten HTML, CSS, or JavaScript is used in this repository. Each language serves a dedicated, non-overlapping architectural role.

---

## 1. System Architecture

```text
               +---------------------------------------------+
               |        Borrower Mobile Application          |
               |       (Kotlin + Jetpack Compose + ML)       |
               +----------------------+----------------------+
                                      |
                      1. Scan QR & Receive Color Challenge
                      2. On-Device DPDP Redaction of ID
                      3. Upload PDF + Redacted ID + Flash Video
                                      |
                                      v
+-------------------------------------------------------------------------+
|                  ProofRail Core Gateway & State Engine                  |
|               (Rust + Axum + SQLite + Tokio + Ed25519)                  |
|                              Port :4000                                 |
+---------------------+-------------------------------+-------------------+
                      |                               |
        Internal RPC  |                               | Real-time Updates
         HTTP/Multipart                               | WebSocket (/ws/cases/:id)
                      v                               v
+------------------------------------+  +---------------------------------+
|      Python Forensics Worker       |  |     Flutter Lender Dashboard    |
|   (FastAPI + PyMuPDF + OpenCV)     |  |   (Dart / Windows + Web Wasm)   |
|            Port :8000              |  |                                 |
|                                    |  | - Monochrome Underwriter UI     |
| - PDF Metadata & Font X-Ray        |  | - PDF Red-Box Anomaly Viewer    |
| - Row-by-Row Balance Math Audit    |  | - Live Balance Audit Table      |
| - Screen Color Reflection Detector |  | - Ed25519 Attestation Inspector|
+------------------------------------+  +---------------------------------+
```

---

## 2. Polyglot Technology Stack

| Layer | Language / Framework | Core Libraries | Responsibility |
| :--- | :--- | :--- | :--- |
| **Forensics Worker** | Python 3.13+ / FastAPI | PyMuPDF (fitz), pdfplumber, OpenCV, NumPy | Stateless forensics compute: PDF X-Ray, balance table math audit, color reflection liveness. |
| **Core Gateway** | Rust / Axum | Tokio, SQLx (SQLite), Ed25519-dalek, Reqwest, Tower-HTTP | State management, orchestration, WebSocket broadcasting, and Ed25519 attestation signing. |
| **Lender Dashboard** | Dart / Flutter | flutter_bloc/provider, web_socket_channel, http | Institutional underwriter dashboard (Windows Desktop / Web Wasm) with monospace tabular metrics. |
| **Borrower App** | Kotlin / Jetpack Compose | CameraX, ML Kit Vision, OkHttp, Retrofit | On-device DPDP privacy masking, camera capture, screen color-flash challenge playback. |

---

## 3. Network & Port Map

| Component | Host / Port | Protocol | Purpose |
| :--- | :--- | :--- | :--- |
| **Python Forensics** | `127.0.0.1:8000` | HTTP REST | Internal worker consumed solely by Rust Gateway (`/internal/analyze/*`) |
| **Rust Gateway** | `0.0.0.0:4000` | HTTP / WebSocket | Public API for mobile app, lender dashboard, and attestation verification |
| **Flutter Dashboard**| Desktop Native / `:3000` | HTTP / WS | Underwriter portal connecting to `http://localhost:4000` |
| **Android Borrower** | Mobile Device / LAN | HTTP Multipart | Connects to `http://<HOST_LAN_IP>:4000` via QR code handshake |

---

## 4. Live Demo Script (Phone + Laptop)

### Step 1: Lender Creates Case
1. Lender launches Flutter Dashboard on the laptop (`.\scripts\dev.ps1 -Dashboard`).
2. Clicks **New Application Case** (e.g. Borrower: *Aditya Verma*, Amount: *₹250,000*).
3. The dashboard displays an active QR code containing `{ "gateway_url": "http://192.168.1.X:4000", "case_id": "...", "flash_challenge": ["#00FF00", "#0066FF", "#FF00AA"] }`.

### Step 2: Borrower Pairs via Android App
1. Borrower points their phone camera at the QR code on the laptop screen.
2. The phone instantly pairs to the session over the local Wi-Fi network.

### Step 3: Income & Identity Submission
1. **Bank Statement**: Borrower selects an income PDF (or taps **Load Clean Sample** / **Load Tampered Sample** for demo).
2. **DPDP ID Redaction**: Borrower scans Aadhaar/ID. On-device ML Kit masks the first 8 digits and QR code in RAM before transmission.
3. **Color-Flash Liveness**: Borrower faces the phone. The screen flashes the dynamic color sequence (`#00FF00` -> `#0066FF` -> `#FF00AA`) while recording facial reflection.

### Step 4: Real-time Forensics & Underwriter Verdict
1. The Rust Gateway dispatches jobs to the Python Forensics Worker.
2. The Flutter Dashboard updates instantly via WebSockets:
   - **Clean PDF**: Math audit checks out, no font outliers, status turns emerald `ALLOW`.
   - **Tampered PDF**: Discrepancy flagged (e.g. `₹142,000.00` edited in Courier-Bold instead of original font; running balance mismatch `₹54,750.50` vs calculated `₹154,750.50`), status turns crimson `BLOCK` with red-boxed PDF page previews.
3. An **Ed25519 Trust Attestation Token** is cryptographically signed and verified in real time.

---

## 5. Developer Orchestrator & E2E Verification

ProofRail includes a unified Windows PowerShell launcher `scripts/dev.ps1` and an end-to-end integration test suite `scripts/e2e_verify.py`.

### Common Commands

| Command | Description |
| :--- | :--- |
| `.\scripts\dev.ps1` | Start Python Forensics (:8000) and Rust Gateway (:4000) background services. |
| `.\scripts\dev.ps1 -Dashboard` | Start microservices and launch Flutter Lender Dashboard. |
| `.\scripts\dev.ps1 -Action status` | Inspect health checks and listening ports for all services. |
| `.\scripts\dev.ps1 -Action test` | Run unit tests across all 4 authored languages (Python, Rust, Flutter, Kotlin). |
| `.\scripts\dev.ps1 -Action verify` | Run the complete 69-point E2E verification suite. |
| `.\scripts\dev.ps1 -Action stop` | Gracefully terminate all running background services. |

### End-to-End Test Suite (`scripts/e2e_verify.py`)

Run independently using Python:
```powershell
.\services\forensics\.venv\Scripts\python.exe scripts\e2e_verify.py
```
This script exercises:
- Microservice health checks on ports 8000 and 4000
- Pristine borrower workflow (clean PDF, DPDP-redacted ID, active reflection liveness)
- Real-time WebSocket event feeds (`PDF_ANALYZED`, `ID_MASKED_UPLOADED`, `LIVENESS_ANALYZED`, `VERDICT_ISSUED`, `LENDER_DECISION`)
- Ed25519 cryptographic token signing and tamper-resistance verification
- Forgery detection flow (font outlier detection, row-by-row balance audit discrepancy)
- Biometric anti-spoofing and replay attack resistance

---

## 6. Development Roadmap

- [x] **Phase 1: Repository Foundation & Canonical Contracts** (`feat/repo-layout-and-contracts`)
  - Polyglot monorepo layout, strict `.gitignore`, architecture documentation, and canonical `docs/api-contract.json`.
- [x] **Phase 2: Python Forensics Compute Worker** (`feat/python-forensics-worker`)
  - PDF X-Ray engine, font outlier detector, balance trap math auditor, OpenCV liveness engine, and sample generation.
- [x] **Phase 3: Rust Axum Gateway & Ed25519 Engine** (`feat/rust-axum-gateway-and-ed25519`)
  - SQLite schema, Tokio async routes, WebSocket live hub, Ed25519 keypair signing & public verification.
- [x] **Phase 4: Flutter Lender Command Dashboard** (`feat/flutter-lender-dashboard`)
  - Minimalist Stripe/Linear styling, PDF X-Ray inspector, balance audit table, live WS updates.
- [x] **Phase 5: Kotlin Android Borrower App** (`feat/kotlin-borrower-android-app`)
  - Jetpack Compose, CameraX color-flash runner, ML Kit on-device DPDP privacy masker.
- [x] **Phase 6: Multi-Process Orchestrator & E2E Verification** (`feat/dev-runner-and-e2e-verification`)
  - Unified PowerShell launcher `scripts/dev.ps1`, end-to-end integration tests, and presentation-ready demo verification.

---

## 7. Security & Privacy Guarantees

- **Zero Unredacted PII In Transit**: Identification cards undergo edge-based semantic redaction on-device before hitting the network.
- **Stateless Forensics**: The Python compute worker is ephemeral and operates in-memory or on scoped temp files.
- **Cryptographic Attestations**: Verification results are sealed using Ed25519 signatures over canonical JSON, making audit trails tamper-evident and portable.
