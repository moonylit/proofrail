#!/usr/bin/env python3
"""ProofRail End-to-End (E2E) System Verification Suite.

Validates the complete polyglot pipeline across Python Forensics,
Rust Axum Gateway, Ed25519 Cryptographic Trust Attestation,
and WebSocket real-time event broadcasting.
"""

import argparse
import copy
import hashlib
import hmac
import io
import json
import os
import subprocess
import sys
import threading
import time
import zipfile
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional

import httpx
from PIL import Image, ImageDraw

ROOT_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT_DIR))
FIXTURES_DIR = ROOT_DIR / "services" / "forensics" / "fixtures" / "generated"


class Colors:
    GREEN = "\033[92m"
    RED = "\033[91m"
    YELLOW = "\033[93m"
    BLUE = "\033[94m"
    CYAN = "\033[96m"
    BOLD = "\033[1m"
    DIM = "\033[2m"
    RESET = "\033[0m"


def log_header(title: str):
    print(f"\n{Colors.BOLD}{Colors.CYAN}{'=' * 78}{Colors.RESET}")
    print(f"{Colors.BOLD}{Colors.CYAN}  {title}{Colors.RESET}")
    print(f"{Colors.BOLD}{Colors.CYAN}{'=' * 78}{Colors.RESET}")


def log_substep(step_num: str, desc: str):
    print(f"\n{Colors.BOLD}{Colors.BLUE}[{step_num}] {desc}{Colors.RESET}")


def log_success(msg: str):
    print(f"  {Colors.GREEN}✔ {msg}{Colors.RESET}")


def log_fail(msg: str):
    print(f"  {Colors.RED}✘ {msg}{Colors.RESET}")


def log_info(msg: str):
    print(f"  {Colors.DIM}ℹ {msg}{Colors.RESET}")


def ensure_fixtures_exist():
    """Ensure clean, tampered PDFs, whiteout PDFs, and dummy ID images exist and are fresh."""
    FIXTURES_DIR.mkdir(parents=True, exist_ok=True)
    from services.forensics.fixtures.generate_samples import generate_all_fixtures
    clean_pdf, tampered_pdf, dummy_id, whiteout_pdf, tampered_id, circular_pdf = generate_all_fixtures()
    log_info(f"Verified sample fixtures at {FIXTURES_DIR}")


def create_synthetic_face_frame(shift_rgb=(0, 0, 0), jitter=(0, 0)) -> bytes:
    """Create synthetic face image for active color-flash verification with natural micro-motion."""
    img = Image.new("RGB", (320, 320), color=(220, 225, 230))
    draw = ImageDraw.Draw(img)
    base_skin = [210, 175, 150]
    r = min(max(base_skin[0] + shift_rgb[0], 0), 255)
    g = min(max(base_skin[1] + shift_rgb[1], 0), 255)
    b = min(max(base_skin[2] + shift_rgb[2], 0), 255)

    jx, jy = jitter
    draw.ellipse([80 + jx, 50 + jy, 240 + jx, 260 + jy], fill=(r, g, b))
    draw.ellipse([115 + jx, 120 + jy, 135 + jx, 140 + jy], fill=(40, 30, 25))
    draw.ellipse([185 + jx, 120 + jy, 205 + jx, 140 + jy], fill=(40, 30, 25))
    draw.rectangle([135 + jx, 200 + jy, 185 + jx, 215 + jy], fill=(180, 70, 70))

    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def create_frames_zip(frame_bytes_list: List[bytes]) -> bytes:
    """Pack ordered image frames into an in-memory zip archive."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for i, data in enumerate(frame_bytes_list):
            z.writestr(f"frame_{i:03d}.png", data)
    return buf.getvalue()


class EphemeralWebhookHandler(BaseHTTPRequestHandler):
    """Ephemeral HTTP handler to receive and verify ProofRail signed webhooks."""

    events: List[Dict[str, Any]] = []

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length).decode("utf-8")
        headers_lower = {k.lower(): v for k, v in self.headers.items()}
        EphemeralWebhookHandler.events.append({
            "path": self.path,
            "headers": headers_lower,
            "body": body,
            "event_type": headers_lower.get("x-proofrail-event", ""),
            "delivery_id": headers_lower.get("x-proofrail-delivery", ""),
            "timestamp": headers_lower.get("x-proofrail-timestamp", ""),
            "signature": headers_lower.get("x-proofrail-signature", ""),
        })
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"status":"ok"}')

    def log_message(self, format, *args):
        pass  # Suppress default noisy console logs


class WebSocketRecorder:
    """Records real-time WebSocket events for a specific case."""

    def __init__(self, ws_url: str):
        self.ws_url = ws_url
        self.events: List[Dict[str, Any]] = []
        self._stop_event = threading.Event()
        self._thread: Optional[threading.Thread] = None

    def start(self):
        self._thread = threading.Thread(target=self._run, daemon=True)
        self._thread.start()

    def _run(self):
        try:
            from websockets.sync.client import connect
            with connect(self.ws_url, close_timeout=2) as ws:
                while not self._stop_event.is_set():
                    try:
                        msg = ws.recv(timeout=0.5)
                        data = json.loads(msg)
                        self.events.append(data)
                    except TimeoutError:
                        continue
                    except Exception:
                        break
        except Exception:
            pass

    def stop(self) -> List[Dict[str, Any]]:
        self._stop_event.set()
        if self._thread:
            self._thread.join(timeout=1.5)
        return self.events


class E2EVerifier:
    def __init__(self, gateway_url: str, forensics_url: str):
        self.gateway_url = gateway_url.rstrip("/")
        self.forensics_url = forensics_url.rstrip("/")
        self.client = httpx.Client(timeout=15.0)
        self.passed_tests = 0
        self.failed_tests = 0

    def assert_true(self, condition: bool, description: str):
        if condition:
            log_success(description)
            self.passed_tests += 1
        else:
            log_fail(description)
            self.failed_tests += 1
            raise AssertionError(f"Check failed: {description}")

    # =========================================================================
    # Phase A: Health & Connectivity Checks
    # =========================================================================
    def check_health(self):
        log_header("Stage 1: Microservice Health & Connectivity")

        # Check Python Forensics
        resp_f = self.client.get(f"{self.forensics_url}/health")
        self.assert_true(resp_f.status_code == 200, f"Python Forensics /health HTTP 200 (port 8000)")
        data_f = resp_f.json()
        self.assert_true(data_f.get("status") == "ok", "Python Forensics status: 'ok'")
        self.assert_true(data_f.get("service") == "proofrail-forensics", "Service id: 'proofrail-forensics'")

        # Check Rust Gateway
        resp_g = self.client.get(f"{self.gateway_url}/health")
        self.assert_true(resp_g.status_code == 200, f"Rust Gateway /health HTTP 200 (port 4000)")
        data_g = resp_g.json()
        self.assert_true(data_g.get("status") == "ok", "Rust Gateway status: 'ok'")
        self.assert_true(data_g.get("service") == "proofrail-gateway", "Service id: 'proofrail-gateway'")

    # =========================================================================
    # Phase B: Complete Pristine Borrower Loan Flow
    # =========================================================================
    def test_pristine_borrower_journey(self) -> Dict[str, Any]:
        log_header("Stage 2: Pristine Borrower Journey (Clean PDF + DPDP ID + Liveness)")

        # 1. Create Case
        log_substep("2.1", "Lender creates new loan KYC case")
        case_payload = {
            "borrower_id": "BOR-84920",
            "borrower_name": "Rohan Mehta",
            "requested_amount": 250000.0,
        }
        res_create = self.client.post(f"{self.gateway_url}/cases", json=case_payload)
        self.assert_true(res_create.status_code == 201, "POST /cases returned HTTP 201 Created")
        case = res_create.json()
        case_id = case["id"]
        self.assert_true(case["status"] == "PENDING", "Initial case status is PENDING")
        self.assert_true("qr_payload" in case, "Case contains valid qr_payload")
        qr = case["qr_payload"]
        self.assert_true(len(qr["flash_challenge"]) >= 3, f"QR challenge has {len(qr['flash_challenge'])} colors")
        log_info(f"Case ID: {case_id} | Challenge: {qr['flash_challenge']}")

        # 2. Subscribe WebSocket for real-time underwriter feed
        ws_url = f"{self.gateway_url.replace('http', 'ws')}/ws/cases/{case_id}"
        recorder = WebSocketRecorder(ws_url)
        recorder.start()
        time.sleep(0.3)  # Allow WS handshake

        # 3. Borrower uploads clean bank PDF
        log_substep("2.2", "Borrower uploads authentic bank statement PDF")
        clean_pdf_path = FIXTURES_DIR / "clean_statement.pdf"
        with open(clean_pdf_path, "rb") as f:
            pdf_bytes = f.read()

        res_pdf = self.client.post(
            f"{self.gateway_url}/cases/{case_id}/bank-pdf",
            files={"file": ("clean_statement.pdf", pdf_bytes, "application/pdf")},
        )
        self.assert_true(res_pdf.status_code == 200, "POST /cases/:id/bank-pdf HTTP 200")
        pdf_res = res_pdf.json()
        self.assert_true(pdf_res["status"] == "ANALYZED", "PDF status is ANALYZED")
        report = pdf_res["report"]
        self.assert_true(report["tampering_detected"] is False, "PDF report: zero tampering detected")
        self.assert_true(report["math_audit_passed"] is True, "Running balance debit/credit math audit PASSED")
        self.assert_true(len(report["font_outliers"]) == 0, "Zero font outliers detected")
        self.assert_true(pdf_res["verdict"] == "ALLOW", "PDF verdict is ALLOW")

        # 4. Borrower uploads on-device DPDP-masked ID
        log_substep("2.3", "Borrower uploads on-device DPDP-redacted ID card")
        dummy_id_path = FIXTURES_DIR / "sample_dummy_id.png"
        with open(dummy_id_path, "rb") as f:
            id_bytes = f.read()

        masked_attrs = json.dumps(["AADHAAR_FIRST_8_DIGITS", "QR_CODE_DATA"])
        res_id = self.client.post(
            f"{self.gateway_url}/cases/{case_id}/id-card",
            data={"masked_attributes": masked_attrs},
            files={"file": ("redacted_id.png", id_bytes, "image/png")},
        )
        self.assert_true(res_id.status_code == 200, "POST /cases/:id/id-card HTTP 200")
        id_rep = res_id.json()
        self.assert_true(id_rep["dpdp_compliant"] is True, "DPDP compliance verified: sensitive PII masked")
        self.assert_true(id_rep["face_preserved"] is True, "Face area preserved for biometric audit")

        # 5. Borrower submits active color-flash liveness sequence
        log_substep("2.4", "Borrower submits active color-flash selfie frames")
        challenge = qr["flash_challenge"]
        baseline = create_synthetic_face_frame((0, 0, 0), jitter=(0, 0))
        flash1 = create_synthetic_face_frame((-3, 14, -3), jitter=(2, 1))
        flash2 = create_synthetic_face_frame((-2, -2, 16), jitter=(-1, 2))
        flash3 = create_synthetic_face_frame((14, -4, 14), jitter=(1, -1))
        frames_zip = create_frames_zip([baseline, flash1, flash2, flash3])

        res_live = self.client.post(
            f"{self.gateway_url}/cases/{case_id}/liveness",
            data={"challenge": json.dumps(challenge)},
            files={"frames": ("liveness_frames.zip", frames_zip, "application/zip")},
        )
        self.assert_true(res_live.status_code == 200, "POST /cases/:id/liveness HTTP 200")
        live_res = res_live.json()
        self.assert_true(live_res["status"] == "ANALYZED", "Liveness analysis status is ANALYZED")
        l_rep = live_res["report"]
        self.assert_true(l_rep["passed"] is True, "Liveness challenge PASSED")
        self.assert_true(l_rep["verdict"] == "LIVE_HUMAN", "Liveness verdict is LIVE_HUMAN")
        self.assert_true(l_rep["reflection_confidence"] >= 0.75, f"Confidence: {l_rep['reflection_confidence']:.2f} (>= 0.75)")

        # 6. Retrieve full case dossier
        log_substep("2.5", "Retrieve full case dossier and inspect Ed25519 Trust Attestation")
        res_case = self.client.get(f"{self.gateway_url}/cases/{case_id}")
        self.assert_true(res_case.status_code == 200, "GET /cases/:id HTTP 200")
        dossier = res_case.json()
        self.assert_true(dossier["status"] == "VERDICT_READY", "Dossier status transitioned to VERDICT_READY")
        self.assert_true(dossier["verdict"] == "ALLOW", "Composite case verdict is ALLOW")
        self.assert_true("trust_token" in dossier and dossier["trust_token"] is not None, "Ed25519 trust token issued")
        token = dossier["trust_token"]
        self.assert_true(token["header"]["alg"] == "Ed25519", "Trust token algorithm: Ed25519")
        self.assert_true(token["header"]["typ"] == "PROOFRAIL-ATT", "Trust token type: PROOFRAIL-ATT")
        self.assert_true(len(token["signature"]) == 128, f"Signature length: 128 hex chars (64 bytes)")
        self.assert_true(len(token["public_key"]) == 64, f"Public key length: 64 hex chars (32 bytes)")

        # 7. Cryptographic Ed25519 verification via trust endpoint
        log_substep("2.6", "Verify Ed25519 Trust Token via public trust endpoint")
        res_verify = self.client.post(
            f"{self.gateway_url}/api/v1/trust/verify",
            json={"trust_token": token},
        )
        self.assert_true(res_verify.status_code == 200, "POST /api/v1/trust/verify HTTP 200")
        v_res = res_verify.json()
        self.assert_true(v_res["is_valid"] is True, "Cryptographic signature is 100% authentic and verified")
        self.assert_true(v_res["verdict"] == "ALLOW", "Verified verdict matches ALLOW")

        # 8. Cryptographic tamper resistance test
        log_substep("2.7", "Verify tamper-evidence: forged payload fails signature verification")
        forged_token = copy.deepcopy(token)
        forged_token["payload"]["borrower_id"] = "BOR-IMPOSTOR-999"  # Tampered field
        res_tamper = self.client.post(
            f"{self.gateway_url}/api/v1/trust/verify",
            json={"trust_token": forged_token},
        )
        self.assert_true(res_tamper.status_code == 200, "POST /api/v1/trust/verify HTTP 200")
        t_res = res_tamper.json()
        self.assert_true(t_res["is_valid"] is False, "Forged payload signature verification FAILED as expected")

        # 9. Underwriter records final approval decision
        log_substep("2.8", "Underwriter approves pristine loan case")
        dec_payload = {
            "decision": "APPROVE",
            "reason": "Authentic bank statement math and verified live human biometrics.",
        }
        res_dec = self.client.post(f"{self.gateway_url}/cases/{case_id}/decision", json=dec_payload)
        self.assert_true(res_dec.status_code == 200, "POST /cases/:id/decision HTTP 200")
        updated_case = res_dec.json()
        self.assert_true(updated_case["status"] == "APPROVED", "Case state is APPROVED")
        self.assert_true(updated_case["final_decision"] == "APPROVE", "Lender decision is APPROVE")

        # 10. Verify WebSocket events received
        time.sleep(0.5)
        ws_events = recorder.stop()
        event_types = [e.get("event") for e in ws_events]
        log_info(f"WebSocket events captured ({len(ws_events)}): {event_types}")
        self.assert_true("PDF_ANALYZED" in event_types, "WebSocket event PDF_ANALYZED received")
        self.assert_true("ID_MASKED_UPLOADED" in event_types, "WebSocket event ID_MASKED_UPLOADED received")
        self.assert_true("LIVENESS_ANALYZED" in event_types, "WebSocket event LIVENESS_ANALYZED received")
        self.assert_true("VERDICT_ISSUED" in event_types, "WebSocket event VERDICT_ISSUED received")
        self.assert_true("LENDER_DECISION" in event_types, "WebSocket event LENDER_DECISION received")

        return updated_case

    # =========================================================================
    # Phase C: Hard Forgery & Balance Discrepancy Detection (Tampered Statement)
    # =========================================================================
    def test_forgery_detection_flow(self):
        log_header("Stage 3: Hard Forgery Detection (Font Outlier + Balance Trap)")

        # 1. Create fraud case
        log_substep("3.1", "Lender creates case for suspicious applicant")
        case_payload = {
            "borrower_id": "BOR-FORGER-404",
            "borrower_name": "Vikram Forger",
            "requested_amount": 500000.0,
        }
        res_create = self.client.post(f"{self.gateway_url}/cases", json=case_payload)
        self.assert_true(res_create.status_code == 201, "POST /cases HTTP 201 Created")
        case = res_create.json()
        case_id = case["id"]

        # 2. Trigger demo acceleration / load tampered sample
        log_substep("3.2", "Execute demo acceleration loading tampered statement")
        res_sample = self.client.post(
            f"{self.gateway_url}/cases/{case_id}/load-sample",
            json={"sample_type": "tampered"},
        )
        if res_sample.status_code != 200:
            log_fail(f"POST /cases/{case_id}/load-sample failed: HTTP {res_sample.status_code} - {res_sample.text}")
        self.assert_true(res_sample.status_code == 200, f"POST /cases/:id/load-sample HTTP 200 (status: {res_sample.status_code})")
        sample_data = res_sample.json()
        case_obj = sample_data["case"]

        # 3. Verify forensic detections
        log_substep("3.3", "Verify forensic PDF X-Ray and row-by-row math discrepancy")
        pdf_rep = case_obj["pdf_report"]
        self.assert_true(pdf_rep["tampering_detected"] is True, "PDF tampering detected: TRUE")
        self.assert_true(pdf_rep["producer_check_passed"] is False, "Producer check FAILED (iLovePDF detected)")
        self.assert_true("iLovePDF" in pdf_rep["pdf_producer"], f"Producer: '{pdf_rep['pdf_producer']}'")
        self.assert_true(pdf_rep["math_audit_passed"] is False, "Running balance math audit FAILED")

        # Validate font outlier
        outliers = pdf_rep["font_outliers"]
        self.assert_true(len(outliers) >= 1, f"Found {len(outliers)} font outlier(s)")
        courier_outliers = [fo for fo in outliers if "Courier" in fo.get("font_name", "")]
        self.assert_true(len(courier_outliers) >= 1, "Detected forged Courier-Bold font on forged salary credit")
        log_info(f"Detected outlier: '{courier_outliers[0]['text']}' in {courier_outliers[0]['font_name']}")

        # Validate balance violation
        failed_rows = [r for r in pdf_rep["balance_rows"] if not r["is_math_valid"]]
        self.assert_true(len(failed_rows) >= 1, f"Found {len(failed_rows)} invalid balance row(s)")
        discrepancy = max(r["discrepancy"] for r in failed_rows)
        self.assert_true(abs(discrepancy - 100000.0) <= 0.05, f"Caught exact ₹100,000.00 balance discrepancy")

        # Validate composite BLOCK verdict
        self.assert_true(case_obj["verdict"] == "BLOCK", "Composite fraud firewall verdict is hard BLOCK")
        self.assert_true(case_obj["composite_score"] >= 60.0, f"Risk score: {case_obj['composite_score']} (>= 60)")

        # 4. Underwriter Rejection
        log_substep("3.4", "Underwriter records REJECT decision based on fraud block")
        dec_payload = {
            "decision": "REJECT",
            "reason": "Hard forgery detected: font outlier Courier-Bold and ₹100,000.00 running balance discrepancy.",
        }
        res_dec = self.client.post(f"{self.gateway_url}/cases/{case_id}/decision", json=dec_payload)
        self.assert_true(res_dec.status_code == 200, "POST /cases/:id/decision HTTP 200")
        rej_case = res_dec.json()
        self.assert_true(rej_case["status"] == "REJECTED", "Case state transitioned to REJECTED")
        self.assert_true(rej_case["final_decision"] == "REJECT", "Final lender decision: REJECT")

    # =========================================================================
    # Phase D: Biometric Anti-Spoofing & Replay Attack Detection
    # =========================================================================
    def test_liveness_spoof_detection(self):
        log_header("Stage 4: Active Color-Flash Anti-Spoofing (Replay Attack Detection)")

        # 1. Create case
        res_create = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-SPOOF-01", "borrower_name": "Static Replayer", "requested_amount": 100000.0},
        )
        self.assert_true(res_create.status_code == 201, "POST /cases HTTP 201 Created")
        case_id = res_create.json()["id"]

        # 2. Upload identical/static frames (simulating photo replay attack)
        log_substep("4.1", "Submit identical static frames without screen reflection color shifts")
        baseline = create_synthetic_face_frame((0, 0, 0))
        replay_zip = create_frames_zip([baseline, baseline, baseline, baseline])

        res_live = self.client.post(
            f"{self.gateway_url}/cases/{case_id}/liveness",
            files={"frames": ("replay.zip", replay_zip, "application/zip")},
        )
        self.assert_true(res_live.status_code == 200, "POST /cases/:id/liveness HTTP 200")
        live_res = res_live.json()
        l_rep = live_res["report"]
        self.assert_true(l_rep["passed"] is False, "Anti-spoofing firewall PASSED check: FALSE")
        self.assert_true(l_rep["verdict"] == "SPOOF_SUSPECTED", "Verdict is SPOOF_SUSPECTED")
        self.assert_true(l_rep["reflection_confidence"] <= 0.25, f"Low reflection confidence: {l_rep['reflection_confidence']:.2f}")
        self.assert_true(l_rep["risk_score"] >= 70.0, f"High spoof risk score: {l_rep['risk_score']}")

    # =========================================================================
    # Phase E: Forensics v2 Byte-Level, ELA ID Forgery & Fraud Memory
    # =========================================================================
    def test_v2_forensics_and_fraud_memory_flow(self):
        log_header("Stage 5: Forensics v2 (Whiteout, ELA Splice, Fraud Memory Duplicate Detection)")

        # 1. Create case for v2 forensics
        log_substep("5.1", "Create case for whiteout and spliced ID inspection")
        res_create = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-V2-001", "borrower_name": "Kavita Nair", "requested_amount": 350000.0},
        )
        self.assert_true(res_create.status_code == 201, "POST /cases HTTP 201 Created")
        case_a_id = res_create.json()["id"]

        # 2. Upload whiteout statement with incremental revisions
        log_substep("5.2", "Upload PDF with opaque whiteout overlay and incremental %%EOF trailer")
        whiteout_path = FIXTURES_DIR / "whiteout_tampered_statement.pdf"
        with open(whiteout_path, "rb") as f:
            whiteout_bytes = f.read()

        res_pdf = self.client.post(
            f"{self.gateway_url}/cases/{case_a_id}/bank-pdf",
            files={"file": ("whiteout_tampered_statement.pdf", whiteout_bytes, "application/pdf")},
        )
        self.assert_true(res_pdf.status_code == 200, "POST /cases/:id/bank-pdf HTTP 200")
        pdf_rep = res_pdf.json()["report"]
        self.assert_true(pdf_rep["whiteout_detected"] is True, "Whiteout vector overlay detected covering monetary text")
        self.assert_true(pdf_rep["incremental_edits_detected"] is True, "Incremental revisions / %%EOF multiple updates detected")
        self.assert_true(pdf_rep["eof_count"] >= 2, f"EOF marker count: {pdf_rep['eof_count']} (>= 2)")
        self.assert_true(res_pdf.json()["verdict"] == "BLOCK", "Verdict on whiteout statement is BLOCK")

        # 3. Upload spliced ID card with Photoshop metadata
        log_substep("5.3", "Upload forged ID card with spliced portrait photo and Photoshop tags")
        tampered_id_path = FIXTURES_DIR / "tampered_dummy_id.png"
        with open(tampered_id_path, "rb") as f:
            tampered_id_bytes = f.read()

        res_id = self.client.post(
            f"{self.gateway_url}/cases/{case_a_id}/id-card",
            files={"file": ("tampered_dummy_id.png", tampered_id_bytes, "image/png")},
        )
        self.assert_true(res_id.status_code == 200, "POST /cases/:id/id-card HTTP 200")
        id_rep = res_id.json()
        self.assert_true(id_rep.get("verdict") == "TAMPERED", "ID verification verdict: TAMPERED")
        self.assert_true(
            len(id_rep.get("software_flags", [])) >= 1,
            f"Photoshop software signatures detected: {id_rep.get('software_flags')}",
        )
        self.assert_true(
            any("Photoshop" in sw for sw in id_rep.get("software_flags", [])),
            "Adobe Photoshop tag identified in image metadata",
        )
        self.assert_true(
            id_rep.get("suspicious_blocks_count", 0) >= 1,
            f"Localized ELA grid splicing anomaly blocks detected: {id_rep.get('suspicious_blocks_count')}",
        )
        self.assert_true(
            id_rep.get("ela_score", 0.0) >= 60.0,
            f"High ELA variance score: {id_rep.get('ela_score')}",
        )

        # 4. Verify case A score breakdown contains transparent explainable signals
        log_substep("5.4", "Verify explainable weighted risk score breakdown in case dossier")
        res_case_a = self.client.get(f"{self.gateway_url}/cases/{case_a_id}")
        self.assert_true(res_case_a.status_code == 200, "GET /cases/:id HTTP 200")
        dossier_a = res_case_a.json()
        breakdown = dossier_a.get("score_breakdown", [])
        signals = [s.get("signal") for s in breakdown]
        log_info(f"Case A Risk Signals: {signals}")
        self.assert_true(
            "PDF_STRUCTURAL_TAMPERING" in signals,
            "Score breakdown includes PDF_STRUCTURAL_TAMPERING (45 pts)",
        )
        self.assert_true(
            "ID_IMAGE_TAMPERING" in signals,
            "Score breakdown includes ID_IMAGE_TAMPERING (50 pts)",
        )

        # 5. Cross-Case Duplicate Hash Detection (Fraud Memory)
        log_substep("5.5", "Cross-case duplicate hash detection: applicant B submits identical document")
        res_create_b = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-SYNDICATE-002", "borrower_name": "Suresh Syndicate", "requested_amount": 400000.0},
        )
        self.assert_true(res_create_b.status_code == 201, "POST /cases HTTP 201 Created")
        case_b_id = res_create_b.json()["id"]

        # Upload identical PDF to case B
        res_pdf_b = self.client.post(
            f"{self.gateway_url}/cases/{case_b_id}/bank-pdf",
            files={"file": ("reused_statement.pdf", whiteout_bytes, "application/pdf")},
        )
        self.assert_true(res_pdf_b.status_code == 200, "POST /cases/:id/bank-pdf HTTP 200")
        pdf_rep_b = res_pdf_b.json()["report"]
        self.assert_true(
            pdf_rep_b.get("repeat_submission") is True,
            "Fraud memory flagged cross-case repeat document submission: TRUE",
        )
        matched_cases = pdf_rep_b.get("matched_case_ids", [])
        self.assert_true(
            case_a_id in matched_cases,
            f"Fraud memory matched prior Case A ID '{case_a_id}' in matched list: {matched_cases}",
        )
        reasons = pdf_rep_b.get("reasons", [])
        self.assert_true(
            any("REPEAT DOCUMENT HASH DETECTED" in r for r in reasons),
            "Report reasons detail cross-case repeat document hash match",
        )

        # Verify case B score breakdown contains DUPLICATE_CROSS_CASE_HASH
        res_case_b = self.client.get(f"{self.gateway_url}/cases/{case_b_id}")
        dossier_b = res_case_b.json()
        breakdown_b = dossier_b.get("score_breakdown", [])
        signals_b = [s.get("signal") for s in breakdown_b]
        log_info(f"Case B Risk Signals: {signals_b}")
        self.assert_true(
            "DUPLICATE_CROSS_CASE_HASH" in signals_b,
            "Score breakdown includes DUPLICATE_CROSS_CASE_HASH (60 pts)",
        )

    # =========================================================================
    # Phase F: Cross-Document Identity & Circular Cashflow Engine
    # =========================================================================
    def test_cross_doc_and_cashflow_engine(self):
        log_header("Stage 6: Cross-Document Identity Consistency & Circular Cashflow Engine")

        # 1. Test Circular Cashflow Detection via load-sample?mode=circular
        log_substep("6.1", "Load circular cashflow sample with valid arithmetic balance math")
        res_create_c = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-CIRCULAR-01", "borrower_name": "Rohan Mehta", "requested_amount": 300000.0},
        )
        self.assert_true(res_create_c.status_code == 201, "POST /cases HTTP 201 Created")
        case_c_id = res_create_c.json()["id"]

        res_sample_c = self.client.post(f"{self.gateway_url}/cases/{case_c_id}/load-sample?mode=circular")
        self.assert_true(res_sample_c.status_code == 200, "POST /cases/:id/load-sample?mode=circular HTTP 200")
        case_c = res_sample_c.json()["case"]
        pdf_rep_c = case_c["pdf_report"]

        # Math is 100% valid
        self.assert_true(pdf_rep_c["math_audit_passed"] is True, "Running balance math audit is 100% VALID (0 math errors)")
        self.assert_true(len(pdf_rep_c["font_outliers"]) == 0, "Zero font outliers detected")

        # Circular Cashflow Engine catches round-tripping
        cf_analysis = pdf_rep_c.get("cashflow_analysis", {})
        self.assert_true(cf_analysis.get("verdict") == "CIRCULAR_FRAUD", "Cashflow Engine flags verdict: CIRCULAR_FRAUD")
        circular_txns = cf_analysis.get("circular_transfers", [])
        self.assert_true(len(circular_txns) >= 2, f"Detected {len(circular_txns)} circular transfer pairs (>= 2)")
        self.assert_true(cf_analysis.get("window_dressing_detected") is True, "Closing window-dressing spike detected")
        self.assert_true(case_c["verdict"] == "BLOCK", "Gateway composite verdict is BLOCK due to circular cashflow fraud")

        signals_c = [s.get("signal") for s in case_c.get("score_breakdown", [])]
        self.assert_true("CIRCULAR_CASHFLOW_FRAUD" in signals_c, "Score breakdown includes CIRCULAR_CASHFLOW_FRAUD (+45 pts)")
        log_info(f"Circular cashflow detected: {len(circular_txns)} pairs, volume: INR {cf_analysis.get('round_trip_volume', 0):,.2f}")

        # 2. Test Cross-Document Identity Mismatch via direct PDF upload
        log_substep("6.2", "Applicant 'Vikram Mehta' uploads statement belonging to 'Rohan Mehta'")
        res_create_m = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-MISMATCH-02", "borrower_name": "Vikram Mehta", "requested_amount": 200000.0},
        )
        self.assert_true(res_create_m.status_code == 201, "POST /cases HTTP 201 Created")
        case_m_id = res_create_m.json()["id"]

        clean_pdf_path = FIXTURES_DIR / "clean_statement.pdf"
        with open(clean_pdf_path, "rb") as f:
            pdf_bytes = f.read()

        res_pdf_m = self.client.post(
            f"{self.gateway_url}/cases/{case_m_id}/bank-pdf",
            files={"file": ("clean_statement.pdf", pdf_bytes, "application/pdf")},
        )
        self.assert_true(res_pdf_m.status_code == 200, "POST /cases/:id/bank-pdf HTTP 200")
        pdf_res_m = res_pdf_m.json()
        rep_m = pdf_res_m["report"]

        # Check cross-doc consistency output
        cross_doc = rep_m.get("cross_doc_consistency", {})
        self.assert_true(cross_doc.get("status") == "MISMATCH", "Cross-document identity status is MISMATCH")
        self.assert_true(pdf_res_m["verdict"] == "BLOCK", "Gateway composite verdict is BLOCK due to Identity Mismatch")
        reasons_m = rep_m.get("reasons", [])
        self.assert_true(
            any("ACCOUNT HOLDER NAME MISMATCH" in r for r in reasons_m),
            "Report reasons detail: ACCOUNT HOLDER NAME MISMATCH",
        )
        log_info(f"Cross-document identity match rejected: 'Vikram Mehta' vs '{rep_m.get('account_holder_name')}'")

    # =========================================================================
    # Phase H: Hash-Chained Audit Ledger, JWKS Discovery & Revocation Registry
    # =========================================================================
    def test_ledger_jwks_and_revocation_flow(self):
        log_header("Stage 8: Hash-Chained Audit Ledger, JWKS Discovery & Revocation Registry")

        # 1. Standard RFC 8037 JWKS Public Key Discovery
        log_substep("8.1", "Discover active Ed25519 public key via standard JWKS endpoint")
        res_jwks = self.client.get(f"{self.gateway_url}/.well-known/jwks.json")
        self.assert_true(res_jwks.status_code == 200, "GET /.well-known/jwks.json HTTP 200")
        jwks_data = res_jwks.json()
        self.assert_true("keys" in jwks_data and len(jwks_data["keys"]) >= 1, "JWKS contains keys array with active key")
        key = jwks_data["keys"][0]
        self.assert_true(key.get("kty") == "OKP", "JWK Key Type: OKP (Octet Key Pair)")
        self.assert_true(key.get("crv") == "Ed25519", "JWK Curve: Ed25519")
        self.assert_true(key.get("use") == "sig", "JWK Use: sig")
        self.assert_true(key.get("alg") == "EdDSA", "JWK Algorithm: EdDSA")
        self.assert_true(key.get("kid", "").startswith("proofrail-ed25519-"), f"JWK Key ID format: {key.get('kid')}")
        self.assert_true(len(key.get("x", "")) >= 40, "JWK contains base64url-encoded public key coordinate 'x'")
        log_info(f"Discovered active verification key ID: {key.get('kid')}")

        # 2. Audit Ledger Hash Chain Verification
        log_substep("8.2", "Verify continuous cryptographic integrity of full hash-chained audit ledger")
        res_audit = self.client.get(f"{self.gateway_url}/api/v1/audit/verify-chain")
        self.assert_true(res_audit.status_code == 200, "GET /api/v1/audit/verify-chain HTTP 200")
        audit_data = res_audit.json()
        self.assert_true(audit_data.get("valid") is True, "Audit ledger chain validity: TRUE")
        self.assert_true(audit_data.get("total_entries", 0) >= 5, f"Audit ledger total entries: {audit_data.get('total_entries')}")
        self.assert_true(audit_data.get("broken_at_seq") is None, "Broken sequence pointer: None (0 chain breaks)")
        self.assert_true(len(audit_data.get("head_hash", "")) == 64, f"Head hash SHA-256: {audit_data.get('head_hash')}")
        log_info(f"Ledger integrity verified across {audit_data.get('total_entries')} entries. Head: {audit_data.get('head_hash')[:16]}...")

        # 3. Case-Specific Audit Trail
        log_substep("8.3", "Inspect case-specific audit ledger trail with ordered lifecycle events")
        res_create = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-AUDIT-01", "borrower_name": "Rohan Mehta", "requested_amount": 100000.0},
        )
        self.assert_true(res_create.status_code == 201, "POST /cases HTTP 201 Created")
        audit_case_id = res_create.json()["id"]

        # Load clean sample to trigger PDF_ANALYZED, TRUST_TOKEN_ISSUED
        res_sample = self.client.post(f"{self.gateway_url}/cases/{audit_case_id}/load-sample?mode=clean")
        self.assert_true(res_sample.status_code == 200, "POST /cases/:id/load-sample HTTP 200")

        # Record decision to trigger LENDER_DECISION
        res_dec = self.client.post(
            f"{self.gateway_url}/cases/{audit_case_id}/decision",
            json={"decision": "APPROVE", "reason": "Verified pristine borrower"},
        )
        self.assert_true(res_dec.status_code == 200, "POST /cases/:id/decision HTTP 200")

        res_trail = self.client.get(f"{self.gateway_url}/api/v1/audit/cases/{audit_case_id}")
        self.assert_true(res_trail.status_code == 200, "GET /api/v1/audit/cases/:id HTTP 200")
        trail_data = res_trail.json()
        self.assert_true(trail_data.get("chain_valid") is True, "Case audit chain validity: TRUE")
        entries = trail_data.get("entries", [])
        self.assert_true(len(entries) >= 3, f"Case audit entries recorded: {len(entries)}")
        event_types = [e.get("event_type") for e in entries]
        log_info(f"Recorded Case Audit Events: {event_types}")
        self.assert_true("CASE_CREATED" in event_types, "Lifecycle event CASE_CREATED present in ledger")
        self.assert_true("PDF_ANALYZED" in event_types, "Lifecycle event PDF_ANALYZED present in ledger")
        self.assert_true("TRUST_TOKEN_ISSUED" in event_types, "Lifecycle event TRUST_TOKEN_ISSUED present in ledger")
        self.assert_true("LENDER_DECISION" in event_types, "Lifecycle event LENDER_DECISION present in ledger")

        # 4. Trust Token Revocation & Re-Verification
        log_substep("8.4", "Revoke Ed25519 trust token and verify immediate rejection at verification gateway")
        case_obj = res_sample.json()["case"]
        token_obj = case_obj["trust_token"]
        token_id = token_obj.get("token_id")
        self.assert_true(token_id is not None, f"Trust token contains unique token_id: {token_id}")

        # Initial verify before revocation: should pass
        res_verify_pre = self.client.post(
            f"{self.gateway_url}/api/v1/trust/verify",
            json={"trust_token": token_obj},
        )
        self.assert_true(res_verify_pre.status_code == 200, "POST /api/v1/trust/verify HTTP 200")
        self.assert_true(res_verify_pre.json().get("valid") is True, "Pre-revocation verification status: VALID")
        self.assert_true(res_verify_pre.json().get("revoked") is False, "Pre-revocation revoked flag: FALSE")

        # Revoke the token
        res_revoke = self.client.post(
            f"{self.gateway_url}/api/v1/trust/revoke",
            json={
                "case_id": audit_case_id,
                "token_id": token_id,
                "reason": "Post-disbursal synthetic identity syndicate investigation",
                "actor": "senior_risk_officer",
            },
        )
        self.assert_true(res_revoke.status_code == 200, "POST /api/v1/trust/revoke HTTP 200")
        rev_data = res_revoke.json()
        self.assert_true(rev_data.get("success") is True, "Revocation registry response success: TRUE")
        self.assert_true(rev_data.get("token_id") == token_id, "Revocation record matches target token_id")

        # Post-revocation verify: signature is mathematically intact, but token is REVOKED
        res_verify_post = self.client.post(
            f"{self.gateway_url}/api/v1/trust/verify",
            json={"trust_token": token_obj},
        )
        self.assert_true(res_verify_post.status_code == 200, "POST /api/v1/trust/verify HTTP 200")
        post_data = res_verify_post.json()
        self.assert_true(post_data.get("valid") is False, "Post-revocation verification status: INVALID (REJECTED)")
        self.assert_true(post_data.get("revoked") is True, "Post-revocation revoked flag: TRUE")
        self.assert_true(
            "Post-disbursal synthetic identity" in post_data.get("revocation_reason", ""),
            f"Revocation reason detailed in response: {post_data.get('revocation_reason')}",
        )
        self.assert_true(
            post_data.get("verification_notes", "").startswith("REVOKED:"),
            f"Verification notes clarify revocation: {post_data.get('verification_notes')}",
        )
        log_info(f"Trust Token {token_id} rejected after revocation: {post_data.get('verification_notes')}")

        # Verify revocation appended to audit chain
        res_chain_post = self.client.get(f"{self.gateway_url}/api/v1/audit/verify-chain")
        self.assert_true(res_chain_post.status_code == 200, "GET /api/v1/audit/verify-chain HTTP 200")
        self.assert_true(res_chain_post.json().get("valid") is True, "Audit chain remains cryptographically sound after revocation: TRUE")

    # =========================================================================
    # Phase I: Configurable Policy Engine & Signed Webhooks
    # =========================================================================
    def test_policy_engine_and_signed_webhooks(self):
        log_header("Stage 9: Configurable Underwriting Policy Engine & HMAC-SHA256 Signed Webhooks")

        # 1. Ephemeral Webhook Server Setup
        log_substep("9.1", "Launch local HTTP server to receive signed webhooks")
        EphemeralWebhookHandler.events = []
        server = HTTPServer(("127.0.0.1", 0), EphemeralWebhookHandler)
        server_port = server.server_address[1]
        server_thread = threading.Thread(target=server.serve_forever, daemon=True)
        server_thread.start()
        webhook_target_url = f"http://127.0.0.1:{server_port}/webhook/proofrail"
        log_info(f"Ephemeral webhook receiver listening at {webhook_target_url}")

        # 2. Register Webhook with secret
        log_substep("9.2", "Register signed webhook endpoint with custom secret")
        wh_secret = "whsec_e2e_integration_secret_test_key_12345"
        res_create_wh = self.client.post(
            f"{self.gateway_url}/api/v1/webhooks",
            json={
                "url": webhook_target_url,
                "secret": wh_secret,
                "events": ["*"],
            },
        )
        self.assert_true(res_create_wh.status_code == 201, "POST /api/v1/webhooks HTTP 201 Created")
        wh_data = res_create_wh.json()
        webhook_id = wh_data.get("webhook_id")
        self.assert_true(webhook_id is not None and webhook_id.startswith("whk_"), f"Webhook ID returned: {webhook_id}")
        self.assert_true(wh_data.get("secret") == wh_secret, "Plaintext secret returned upon registration")

        # Verify masked secret in listing
        res_list_wh = self.client.get(f"{self.gateway_url}/api/v1/webhooks")
        self.assert_true(res_list_wh.status_code == 200, "GET /api/v1/webhooks HTTP 200")
        list_wh_data = res_list_wh.json()
        matched_wh = next((w for w in list_wh_data.get("webhooks", []) if w.get("webhook_id") == webhook_id), None)
        self.assert_true(matched_wh is not None, "Registered webhook present in listing")
        self.assert_true(matched_wh.get("secret_preview", "").startswith("whsec_****"), f"Secret is masked: {matched_wh.get('secret_preview')}")

        # 3. Synchronous Webhook Ping & Cryptographic HMAC-SHA256 Signature Verification
        log_substep("9.3", "Dispatch synchronous test ping and verify HMAC-SHA256 signature in Python")
        res_ping = self.client.post(f"{self.gateway_url}/api/v1/webhooks/{webhook_id}/test")
        self.assert_true(res_ping.status_code == 200, "POST /api/v1/webhooks/:id/test HTTP 200")
        ping_deliv = res_ping.json()
        self.assert_true(ping_deliv.get("status") == "DELIVERED", "Webhook ping delivery status: DELIVERED")
        self.assert_true(ping_deliv.get("http_status") == 200, "Webhook ping response HTTP 200")

        # Wait for receiver to register the request
        timeout = 3.0
        start = time.time()
        while len(EphemeralWebhookHandler.events) < 1 and (time.time() - start) < timeout:
            time.sleep(0.05)

        self.assert_true(len(EphemeralWebhookHandler.events) >= 1, f"Received {len(EphemeralWebhookHandler.events)} webhook event(s)")
        ping_event = EphemeralWebhookHandler.events[0]
        self.assert_true(ping_event["event_type"] == "WEBHOOK_TEST", f"Event header: {ping_event['event_type']}")
        self.assert_true(ping_event["delivery_id"] != "", f"Delivery header present: {ping_event['delivery_id']}")
        self.assert_true(ping_event["timestamp"] != "", f"Timestamp header present: {ping_event['timestamp']}")

        # Validate authentic HMAC signature
        ts = ping_event["timestamp"]
        body_raw = ping_event["body"]
        sig_header = ping_event["signature"]
        expected_sig = "sha256=" + hmac.new(
            wh_secret.encode("utf-8"),
            f"{ts}.{body_raw}".encode("utf-8"),
            hashlib.sha256,
        ).hexdigest()
        self.assert_true(sig_header == expected_sig, f"HMAC-SHA256 signature authentic: {sig_header}")
        log_info(f"Verified webhook signature against payload ({len(body_raw)} bytes)")

        # 4. Underwriting Policy Discovery & Custom Policy Creation
        log_substep("9.4", "Verify policy registry, active standard profile, and register custom policy")
        res_pol = self.client.get(f"{self.gateway_url}/api/v1/policies")
        self.assert_true(res_pol.status_code == 200, "GET /api/v1/policies HTTP 200")
        pol_data = res_pol.json()
        self.assert_true(pol_data.get("active_policy_id") == "balanced_standard", "Active policy is balanced_standard by default")
        policies = pol_data.get("policies", [])
        policy_ids = [p.get("policy_id") for p in policies]
        self.assert_true("balanced_standard" in policy_ids, "Policy balanced_standard present")
        self.assert_true("strict_nbfc" in policy_ids, "Policy strict_nbfc present")
        self.assert_true("instant_micro_loan" in policy_ids, "Policy instant_micro_loan present")

        # Register custom policy
        res_create_pol = self.client.post(
            f"{self.gateway_url}/api/v1/policies",
            json={
                "policy_id": "fintech_pilot_v1",
                "name": "FinTech Pilot V1",
                "description": "High velocity retail loan profile",
                "rules": {
                    "flag_threshold": 30.0,
                    "block_threshold": 75.0,
                    "weight_math_failure": 40.0,
                    "weight_font_outlier": 20.0,
                    "weight_metadata_tamper": 15.0,
                    "weight_whiteout_or_incremental": 40.0,
                    "weight_id_ela_tamper": 45.0,
                    "weight_id_ela_suspicious": 20.0,
                    "weight_liveness_spoof": 50.0,
                    "weight_duplicate_hash": 55.0,
                    "weight_circular_fraud": 40.0,
                    "weight_circular_suspicious": 20.0,
                    "weight_identity_mismatch": 50.0,
                    "weight_identity_partial_mismatch": 15.0,
                    "hard_block_on_math_failure": True,
                    "hard_block_on_spoof": True,
                    "hard_block_on_identity_mismatch": True,
                },
            },
        )
        self.assert_true(res_create_pol.status_code == 200, "POST /api/v1/policies HTTP 200")
        self.assert_true(res_create_pol.json().get("policy_id") == "fintech_pilot_v1", "Custom policy created")

        # 5. Live Case Re-scoring Flow
        log_substep("9.5", "Execute live case re-scoring with policy parameterization and verify webhook event")
        # Create a test case with unique clean PDF to prevent repeat hash trigger
        res_create_case = self.client.post(
            f"{self.gateway_url}/cases",
            json={"borrower_id": "BOR-POLICY-E2E", "borrower_name": "Rohan Mehta", "requested_amount": 150000.0},
        )
        self.assert_true(res_create_case.status_code == 201, "POST /cases HTTP 201 Created")
        policy_case_id = res_create_case.json()["id"]

        import fitz
        import uuid
        clean_pdf_path = FIXTURES_DIR / "clean_statement.pdf"
        pdf_doc = fitz.open(clean_pdf_path)
        pdf_doc.set_metadata({
            "producer": "ReportLab PDF Library - Corporate Statement Core v3.1",
            "creator": "ReportLab Core Statement Generator",
            "title": f"Account Statement - {uuid.uuid4()}",
            "creationDate": "D:20261101100000Z",
            "modDate": "D:20261101100000Z",
        })
        unique_pdf_bytes = pdf_doc.tobytes()
        pdf_doc.close()

        res_upload = self.client.post(
            f"{self.gateway_url}/cases/{policy_case_id}/bank-pdf",
            files={"file": ("statement.pdf", unique_pdf_bytes, "application/pdf")},
        )
        self.assert_true(res_upload.status_code == 200, "POST /cases/:id/bank-pdf HTTP 200")
        case_initial = self.client.get(f"{self.gateway_url}/cases/{policy_case_id}").json()
        self.assert_true(case_initial["verdict"] == "ALLOW", f"Pristine unique case verdict: ALLOW (got {case_initial['verdict']})")

        # Re-score with strict_nbfc
        events_count_before = len(EphemeralWebhookHandler.events)
        res_rescore = self.client.post(
            f"{self.gateway_url}/api/v1/cases/{policy_case_id}/rescore",
            json={"policy_id": "strict_nbfc"},
        )
        self.assert_true(res_rescore.status_code == 200, "POST /api/v1/cases/:id/rescore HTTP 200")
        rescore_data = res_rescore.json()
        self.assert_true(rescore_data.get("policy_id") == "strict_nbfc", "Case re-scored with policy strict_nbfc")
        self.assert_true(rescore_data.get("new_verdict") == "ALLOW", "Pristine case remains ALLOW under strict_nbfc")
        self.assert_true(rescore_data["case"]["trust_token"]["payload"].get("policy_id") == "strict_nbfc", "Re-scored trust token carries policy_id strict_nbfc")

        # Now re-score back with balanced_standard
        res_rescore_back = self.client.post(
            f"{self.gateway_url}/api/v1/cases/{policy_case_id}/rescore",
            json={"policy_id": "balanced_standard"},
        )
        self.assert_true(res_rescore_back.status_code == 200, "POST /api/v1/cases/:id/rescore back to balanced_standard HTTP 200")
        rescore_back_data = res_rescore_back.json()
        self.assert_true(rescore_back_data.get("new_verdict") == "ALLOW", "Verdict remains ALLOW under balanced_standard")
        self.assert_true(rescore_back_data["case"]["trust_token"]["payload"].get("policy_id") == "balanced_standard", "Re-scored trust token carries policy_id balanced_standard")

        # Wait for asynchronous CASE_RESCORED webhook delivery
        timeout = 3.0
        start = time.time()
        while len(EphemeralWebhookHandler.events) <= events_count_before and (time.time() - start) < timeout:
            time.sleep(0.05)

        self.assert_true(len(EphemeralWebhookHandler.events) > events_count_before, "Asynchronous webhook delivery received for CASE_RESCORED")
        rescore_event = next((e for e in EphemeralWebhookHandler.events if e["event_type"] == "CASE_RESCORED"), None)
        self.assert_true(rescore_event is not None, "Received webhook event: CASE_RESCORED")
        log_info(f"CASE_RESCORED webhook received with delivery ID: {rescore_event.get('delivery_id')}")

        # 6. Policy Activation and Restoration
        log_substep("9.6", "Atomically switch active policy and verify audit trail entry")
        res_act = self.client.post(f"{self.gateway_url}/api/v1/policies/strict_nbfc/activate")
        self.assert_true(res_act.status_code == 200, "POST /api/v1/policies/strict_nbfc/activate HTTP 200")
        self.assert_true(res_act.json().get("is_active") is True, "strict_nbfc is active: TRUE")

        res_check_act = self.client.get(f"{self.gateway_url}/api/v1/policies")
        self.assert_true(res_check_act.json().get("active_policy_id") == "strict_nbfc", "active_policy_id is now strict_nbfc")

        # Switch back to balanced_standard
        res_act_back = self.client.post(f"{self.gateway_url}/api/v1/policies/balanced_standard/activate")
        self.assert_true(res_act_back.status_code == 200, "POST /api/v1/policies/balanced_standard/activate HTTP 200")
        self.assert_true(res_act_back.json().get("is_active") is True, "balanced_standard restored as active policy")

        # 7. Delivery Registry & Webhook Cleanup
        log_substep("9.7", "Inspect delivery log registry and delete webhook endpoint")
        res_delivs = self.client.get(f"{self.gateway_url}/api/v1/webhooks/deliveries?webhook_id={webhook_id}")
        self.assert_true(res_delivs.status_code == 200, "GET /api/v1/webhooks/deliveries HTTP 200")
        delivs_data = res_delivs.json()
        self.assert_true(delivs_data.get("total", 0) >= 1, f"Recorded deliveries: {delivs_data.get('total')}")
        for d in delivs_data.get("deliveries", []):
            self.assert_true(d.get("status") == "DELIVERED", f"Delivery {d.get('delivery_id')} status: DELIVERED")

        # Delete webhook
        res_del_wh = self.client.delete(f"{self.gateway_url}/api/v1/webhooks/{webhook_id}")
        self.assert_true(res_del_wh.status_code == 200, "DELETE /api/v1/webhooks/:id HTTP 200")
        self.assert_true(res_del_wh.json().get("deleted") is True, "Webhook deleted: TRUE")

        res_list_after = self.client.get(f"{self.gateway_url}/api/v1/webhooks")
        wh_ids_after = [w.get("webhook_id") for w in res_list_after.json().get("webhooks", [])]
        self.assert_true(webhook_id not in wh_ids_after, "Deleted webhook removed from active registry")

        # 8. Cryptographic Audit Chain Verification
        res_chain = self.client.get(f"{self.gateway_url}/api/v1/audit/verify-chain")
        self.assert_true(res_chain.status_code == 200, "GET /api/v1/audit/verify-chain HTTP 200")
        chain_data = res_chain.json()
        self.assert_true(chain_data.get("valid") is True, "Audit ledger chain remains 100% valid after policy & webhook operations")
        log_info(f"Audit ledger intact with {chain_data.get('total_entries')} hash-chained entries.")

        # 9. Clean up temporary E2E test policy from local DB
        cleanup_test_policy()

        server.shutdown()

    # =========================================================================
    # Phase G: Queue Listing & Filtering Verification
    # =========================================================================
    def test_cases_queue(self):
        log_header("Stage 7: Lender Dashboard Queue Listing & Filtering")
        res = self.client.get(f"{self.gateway_url}/cases?limit=20")
        self.assert_true(res.status_code == 200, "GET /cases HTTP 200")
        data = res.json()
        self.assert_true("cases" in data and "total" in data, "Response contains cases array and total count")
        self.assert_true(data["total"] >= 5, f"Total cases recorded: {data['total']} (>= 5)")
        log_info(f"Queue count: {data['total']} cases successfully tracked across lifecycle.")


def start_local_service(cmd: List[str], cwd: Path, name: str) -> subprocess.Popen:
    log_info(f"Starting {name} in background: {' '.join(cmd)}")
    return subprocess.Popen(
        cmd,
        cwd=str(cwd),
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        shell=False,
    )


def cleanup_test_policy():
    """Remove temporary E2E test policy from local SQLite DB so only built-in policies remain."""
    import sqlite3
    db_file = ROOT_DIR / "services" / "gateway" / "data" / "proofrail.db"
    if not db_file.exists():
        return
    try:
        conn = sqlite3.connect(str(db_file), timeout=5.0)
        conn.execute("DELETE FROM underwriting_policies WHERE policy_id = ?", ("fintech_pilot_v1",))
        conn.commit()
        conn.close()
    except Exception:
        pass


def wait_for_url(url: str, timeout_seconds: int = 25) -> bool:
    start_time = time.time()
    while time.time() - start_time < timeout_seconds:
        try:
            r = httpx.get(url, timeout=1.0)
            if r.status_code == 200:
                return True
        except Exception:
            pass
        time.sleep(0.5)
    return False


def main():
    parser = argparse.ArgumentParser(description="ProofRail E2E Verification Suite")
    parser.add_argument("--gateway-url", default="http://127.0.0.1:4000", help="ProofRail Gateway URL")
    parser.add_argument("--forensics-url", default="http://127.0.0.1:8000", help="Python Forensics Worker URL")
    parser.add_argument("--spawn-services", action="store_true", help="Auto-spawn services if not already running")
    args = parser.parse_args()

    ensure_fixtures_exist()

    spawned_procs: List[subprocess.Popen] = []

    # Check if services are already running; if not and spawn requested or needed, start them
    forensics_up = wait_for_url(f"{args.forensics_url}/health", timeout_seconds=1)
    gateway_up = wait_for_url(f"{args.gateway_url}/health", timeout_seconds=1)

    python_exe = str(ROOT_DIR / "services" / "forensics" / ".venv" / "Scripts" / "python.exe")
    if not os.path.exists(python_exe):
        python_exe = sys.executable

    cargo_exe = os.path.expanduser("~/.cargo/bin/cargo.exe")
    if not os.path.exists(cargo_exe):
        cargo_exe = "cargo"

    if not forensics_up:
        log_info("Python Forensics Worker not detected on :8000. Launching worker...")
        proc_f = start_local_service(
            [python_exe, "-m", "uvicorn", "services.forensics.main:app", "--port", "8000", "--host", "127.0.0.1"],
            cwd=ROOT_DIR,
            name="Python Forensics",
        )
        spawned_procs.append(proc_f)
        if not wait_for_url(f"{args.forensics_url}/health", timeout_seconds=15):
            print(f"{Colors.RED}Failed to reach Python Forensics at {args.forensics_url}/health{Colors.RESET}")
            sys.exit(1)
        log_success("Python Forensics online at port 8000.")

    if not gateway_up:
        log_info("Rust Gateway not detected on :4000. Launching gateway...")
        # Clean stale test DB for isolated deterministic run
        db_file = ROOT_DIR / "services" / "gateway" / "data" / "proofrail.db"
        if db_file.exists():
            try:
                db_file.unlink()
            except Exception:
                pass

        # Check if pre-built target exists for instant start
        built_target = ROOT_DIR / "services" / "gateway" / "target" / "debug" / "proofrail-gateway.exe"
        if built_target.exists():
            cmd_g = [str(built_target)]
        else:
            cmd_g = [cargo_exe, "run", "--manifest-path", "services/gateway/Cargo.toml"]

        proc_g = start_local_service(cmd_g, cwd=ROOT_DIR, name="Rust Gateway")
        spawned_procs.append(proc_g)
        if not wait_for_url(f"{args.gateway_url}/health", timeout_seconds=25):
            print(f"{Colors.RED}Failed to reach Rust Gateway at {args.gateway_url}/health{Colors.RESET}")
            sys.exit(1)
        log_success("Rust Gateway online at port 4000.")

    verifier = E2EVerifier(gateway_url=args.gateway_url, forensics_url=args.forensics_url)
    start_total_time = time.time()

    try:
        verifier.check_health()
        verifier.test_pristine_borrower_journey()
        verifier.test_forgery_detection_flow()
        verifier.test_liveness_spoof_detection()
        verifier.test_v2_forensics_and_fraud_memory_flow()
        verifier.test_cross_doc_and_cashflow_engine()
        verifier.test_ledger_jwks_and_revocation_flow()
        verifier.test_policy_engine_and_signed_webhooks()
        verifier.test_cases_queue()

        total_elapsed = time.time() - start_total_time
        log_header("Verification Results Summary")
        print(f"  {Colors.BOLD}Total Checks Executed : {verifier.passed_tests + verifier.failed_tests}{Colors.RESET}")
        print(f"  {Colors.GREEN}{Colors.BOLD}Passed Checks          : {verifier.passed_tests}{Colors.RESET}")
        print(f"  {Colors.RED}{Colors.BOLD}Failed Checks          : {verifier.failed_tests}{Colors.RESET}")
        print(f"  {Colors.CYAN}{Colors.BOLD}Total Duration         : {total_elapsed:.2f}s{Colors.RESET}")

        if verifier.failed_tests == 0:
            print(f"\n{Colors.BOLD}{Colors.GREEN}========================================================================{Colors.RESET}")
            print(f"{Colors.BOLD}{Colors.GREEN}  PROMISES KEPT: ALL PROOFRAIL E2E PIPELINE LAYERS VERIFIED (100% PASS) {Colors.RESET}")
            print(f"{Colors.BOLD}{Colors.GREEN}========================================================================{Colors.RESET}\n")
            exit_code = 0
        else:
            print(f"\n{Colors.BOLD}{Colors.RED}E2E Verification Failed with {verifier.failed_tests} failure(s).{Colors.RESET}\n")
            exit_code = 1

    except Exception as e:
        print(f"\n{Colors.BOLD}{Colors.RED}Unexpected E2E Execution Error: {e}{Colors.RESET}")
        import traceback
        traceback.print_exc()
        exit_code = 1

    finally:
        cleanup_test_policy()
        for p in spawned_procs:
            try:
                p.terminate()
                p.wait(timeout=2)
            except Exception:
                try:
                    p.kill()
                except Exception:
                    pass

    sys.exit(exit_code)


if __name__ == "__main__":
    main()
