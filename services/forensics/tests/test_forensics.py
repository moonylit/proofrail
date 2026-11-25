"""Unit and integration tests for ProofRail Forensics Worker."""

import base64
import io
import json
import zipfile
from pathlib import Path

import numpy as np
import pytest
from fastapi.testclient import TestClient
from PIL import Image, ImageDraw

from services.forensics.fixtures.generate_samples import generate_all_fixtures
from services.forensics.main import app

client = TestClient(app)


@pytest.fixture(scope="session")
def sample_files():
    """Ensure generated sample fixtures exist and return their paths."""
    clean_pdf, tampered_pdf, dummy_id, whiteout_pdf, tampered_id, circular_pdf = generate_all_fixtures()
    return {
        "clean_pdf": clean_pdf,
        "tampered_pdf": tampered_pdf,
        "dummy_id": dummy_id,
        "whiteout_pdf": whiteout_pdf,
        "tampered_id": tampered_id,
        "circular_pdf": circular_pdf,
    }


def _create_synthetic_face_frame(shift_rgb=(0, 0, 0), jitter=(0, 0)) -> bytes:
    """Create a synthetic RGB frame containing a face-like structure with color bias and micro-jitter."""
    img = Image.new("RGB", (320, 320), color=(220, 225, 230))
    draw = ImageDraw.Draw(img)

    # Base skin tone
    base_skin = [210, 175, 150]
    r = min(max(base_skin[0] + shift_rgb[0], 0), 255)
    g = min(max(base_skin[1] + shift_rgb[1], 0), 255)
    b = min(max(base_skin[2] + shift_rgb[2], 0), 255)

    jx, jy = jitter
    # Draw face oval in center with micro-jitter
    draw.ellipse([80 + jx, 50 + jy, 240 + jx, 260 + jy], fill=(r, g, b))
    # Eyes
    draw.ellipse([115 + jx, 120 + jy, 135 + jx, 140 + jy], fill=(40, 30, 25))
    draw.ellipse([185 + jx, 120 + jy, 205 + jx, 140 + jy], fill=(40, 30, 25))
    # Mouth
    draw.rectangle([135 + jx, 200 + jy, 185 + jx, 215 + jy], fill=(180, 70, 70))

    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def _create_frames_zip(frame_bytes_list) -> bytes:
    """Pack ordered image bytes into an in-memory zip archive."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for i, data in enumerate(frame_bytes_list):
            z.writestr(f"frame_{i:03d}.png", data)
    return buf.getvalue()


def test_health_check():
    """Verify /health endpoint returns 200 and expected service status."""
    response = client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "ok"
    assert data["service"] == "proofrail-forensics"


def test_clean_statement_pdf_forensics(sample_files):
    """Verify clean_statement.pdf passes all forensic checks with zero math errors."""
    clean_pdf_path = sample_files["clean_pdf"]
    with open(clean_pdf_path, "rb") as f:
        pdf_bytes = f.read()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-clean-case-001"},
        files={"file": ("clean_statement.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-clean-case-001"
    assert report["file_name"] == "clean_statement.pdf"
    assert len(report["sha256"]) == 64
    assert report["tampering_detected"] is False
    assert report["producer_check_passed"] is True
    assert report["math_audit_passed"] is True
    assert report["incremental_edits_detected"] is False
    assert report["whiteout_detected"] is False
    assert len(report["font_outliers"]) == 0
    assert report["risk_score"] < 20.0
    assert report["verdict"] == "ALLOW"
    assert len(report["balance_rows"]) == 13

    for row in report["balance_rows"]:
        assert row["is_math_valid"] is True
        assert row["discrepancy"] == 0.0

    assert len(report["annotated_pages"]) >= 1
    png_data_url = report["annotated_pages"][0]
    assert png_data_url.startswith("data:image/png;base64,")

    assert report["account_holder_name"] == "Rohan Mehta"
    assert "cashflow_analysis" in report
    assert report["cashflow_analysis"]["verdict"] == "CLEAN"
    assert len(report["cashflow_analysis"]["circular_transfers"]) == 0


def test_tampered_statement_pdf_forensics(sample_files):
    """Verify tampered_statement.pdf triggers producer flag, font outlier, and math break."""
    tampered_pdf_path = sample_files["tampered_pdf"]
    with open(tampered_pdf_path, "rb") as f:
        pdf_bytes = f.read()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-tampered-case-002"},
        files={"file": ("tampered_statement.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-tampered-case-002"
    assert report["tampering_detected"] is True
    assert report["math_audit_passed"] is False
    assert report["verdict"] == "BLOCK"
    assert report["risk_score"] >= 60.0
    assert report["producer_check_passed"] is False
    assert "iLovePDF" in report["pdf_producer"]
    assert len(report["font_outliers"]) >= 1


def test_whiteout_and_incremental_pdf_forensics(sample_files):
    """Verify whiteout_tampered_statement.pdf triggers whiteout layer and %%EOF revision checks."""
    whiteout_pdf_path = sample_files["whiteout_pdf"]
    with open(whiteout_pdf_path, "rb") as f:
        pdf_bytes = f.read()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-whiteout-case-003"},
        files={"file": ("whiteout_tampered_statement.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-whiteout-case-003"
    assert report["tampering_detected"] is True
    assert report["incremental_edits_detected"] is True
    assert report["eof_count"] >= 2
    assert report["whiteout_detected"] is True
    assert report["math_audit_passed"] is False
    assert report["failed_rows"] >= 1
    assert report["verdict"] == "BLOCK"
    assert report["risk_score"] >= 60.0
    assert any("Incremental revision detected" in r for r in report["reasons"])
    assert any("Whiteout / hidden text layer detected" in r for r in report["reasons"])
    assert len(report.get("annotations", [])) >= 2
    assert report["annotations"][0]["id"] == 1
    png_b64 = report["annotated_pages"][0].split(",", 1)[1]
    xray_img = Image.open(io.BytesIO(base64.b64decode(png_b64)))
    assert xray_img.width >= 1100


def test_id_forensics_clean_dpdp_card(sample_files):
    """Verify sample_dummy_id.png with DPDP black redaction blocks is AUTHENTIC with zero false positive splice flags."""
    dummy_id_path = sample_files["dummy_id"]
    with open(dummy_id_path, "rb") as f:
        img_bytes = f.read()

    # Apply intentional black DPDP redaction rectangle on the image
    img = Image.open(io.BytesIO(img_bytes)).convert("RGB")
    draw = ImageDraw.Draw(img)
    # Mask specimen ID
    draw.rectangle([415, 155, 620, 180], fill=(0, 0, 0))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    dpdp_masked_bytes = buf.getvalue()

    response = client.post(
        "/internal/analyze/id",
        data={"case_id": "test-id-case-004"},
        files={"file": ("sample_dummy_id.png", dpdp_masked_bytes, "image/png")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-id-case-004"
    assert len(report["sha256"]) == 64
    assert len(report["software_flags"]) == 0
    assert report["verdict"] == "AUTHENTIC"
    assert report["ela_score"] < 35.0
    assert report["suspicious_blocks_count"] == 0
    assert report["dpdp_masked_area_pct"] > 0.0
    assert report["ela_heatmap_base64"].startswith("data:image/png;base64,")


def test_id_forensics_tampered_splice_and_software(sample_files):
    """Verify tampered_dummy_id.png triggers Photoshop software flag and localized ELA splicing anomaly."""
    tampered_id_path = sample_files["tampered_id"]
    with open(tampered_id_path, "rb") as f:
        img_bytes = f.read()

    response = client.post(
        "/internal/analyze/id",
        data={"case_id": "test-id-case-005"},
        files={"file": ("tampered_dummy_id.png", img_bytes, "image/png")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-id-case-005"
    assert report["verdict"] == "TAMPERED"
    assert len(report["software_flags"]) >= 1
    assert any("Photoshop" in sw for sw in report["software_flags"])
    assert report["suspicious_blocks_count"] >= 1
    assert report["ela_score"] >= 60.0


def test_color_flash_liveness_live_human():
    """Verify active color flash matching expected sequence returns LIVE_HUMAN with v2 anti-spoof signals."""
    challenge = ["#00FF00", "#0066FF", "#FF00AA"]

    baseline = _create_synthetic_face_frame(shift_rgb=(0, 0, 0), jitter=(0, 0))
    flash1_green = _create_synthetic_face_frame(shift_rgb=(-3, 14, -3), jitter=(2, 1))
    flash2_blue = _create_synthetic_face_frame(shift_rgb=(-2, -2, 16), jitter=(-1, 2))
    flash3_magenta = _create_synthetic_face_frame(shift_rgb=(14, -4, 14), jitter=(1, -1))

    zip_bytes = _create_frames_zip([baseline, flash1_green, flash2_blue, flash3_magenta])

    response = client.post(
        "/internal/analyze/liveness",
        data={
            "case_id": "test-liveness-case-006",
            "challenge": json.dumps(challenge),
        },
        files={"frames": ("liveness_frames.zip", zip_bytes, "application/zip")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-liveness-case-006"
    assert report["passed"] is True
    assert report["verdict"] == "LIVE_HUMAN"
    assert report["reflection_confidence"] >= 0.75
    assert report["risk_score"] < 25.0
    assert report["expected_sequence"] == challenge
    assert report["detected_sequence"] == ["#00FF00", "#0066FF", "#FF00AA"]
    assert "moire_score" in report
    assert report["moire_score"] < 50.0
    assert report["motion_detected"] is True
    assert len(report["anti_spoof_notes"]) >= 1


def test_color_flash_liveness_static_spoof():
    """Verify identical/static frame attack without color shifts returns SPOOF_SUSPECTED and flags lack of motion."""
    challenge = ["#00FF00", "#0066FF", "#FF00AA"]

    baseline = _create_synthetic_face_frame(shift_rgb=(0, 0, 0))
    zip_bytes = _create_frames_zip([baseline, baseline, baseline, baseline])

    response = client.post(
        "/internal/analyze/liveness",
        data={
            "case_id": "test-spoof-case-007",
            "challenge": json.dumps(challenge),
        },
        files={"frames": ("static_replay.zip", zip_bytes, "application/zip")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-spoof-case-007"
    assert report["passed"] is False
    assert report["verdict"] == "SPOOF_SUSPECTED"
    assert report["reflection_confidence"] <= 0.20
    assert report["risk_score"] >= 70.0
    assert any("Static or replay attack suspected" in r for r in report["reasons"])
    assert report["motion_detected"] is False


def test_circular_cashflow_statement_forensics(sample_files):
    """Verify circular_cashflow_statement.pdf has 100% valid math but triggers CIRCULAR_FRAUD."""
    circular_pdf_path = sample_files["circular_pdf"]
    with open(circular_pdf_path, "rb") as f:
        pdf_bytes = f.read()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-circular-case-008"},
        files={"file": ("circular_cashflow_statement.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    # Crucial assertion: math audit is 100% clean
    assert report["math_audit_passed"] is True
    assert all(r["is_math_valid"] for r in report["balance_rows"])
    assert len(report["font_outliers"]) == 0
    assert report["producer_check_passed"] is True

    # Cashflow graph flags circular round-tripping
    cf = report["cashflow_analysis"]
    assert cf["verdict"] == "CIRCULAR_FRAUD"
    assert len(cf["circular_transfers"]) >= 2
    assert cf["round_trip_volume"] >= 200000.0
    assert cf["round_trip_ratio"] >= 0.35
    assert report["verdict"] == "BLOCK"
    assert report["tampering_detected"] is True


def test_cross_document_identity_endpoint():
    """Verify POST /internal/analyze/cross-doc accurately compares non-PII holder names."""
    # 1. Exact match
    res_exact = client.post(
        "/internal/analyze/cross-doc",
        json={"declared_borrower_name": "Rohan Mehta", "pdf_account_holder": "Rohan Mehta"},
    )
    assert res_exact.status_code == 200
    d_exact = res_exact.json()
    assert d_exact["status"] == "MATCH"
    assert d_exact["match_score"] == 100.0

    # 2. Middle initial / token subset match
    res_middle = client.post(
        "/internal/analyze/cross-doc",
        json={"declared_borrower_name": "Aarav Sharma", "pdf_account_holder": "Aarav K. Sharma"},
    )
    assert res_middle.status_code == 200
    d_middle = res_middle.json()
    assert d_middle["status"] == "MATCH"
    assert d_middle["match_score"] >= 90.0

    # 3. Distinct identities (Vikram Mehta vs Rohan Mehta)
    res_mismatch = client.post(
        "/internal/analyze/cross-doc",
        json={"declared_borrower_name": "Vikram Mehta", "pdf_account_holder": "Rohan Mehta"},
    )
    assert res_mismatch.status_code == 200
    d_mismatch = res_mismatch.json()
    assert d_mismatch["status"] == "MISMATCH"
    assert d_mismatch["match_score"] <= 35.0

    # 4. Insufficient data
    res_insuf = client.post(
        "/internal/analyze/cross-doc",
        json={"declared_borrower_name": "Rohan Mehta"},
    )
    assert res_insuf.status_code == 200
    assert res_insuf.json()["status"] == "INSUFFICIENT_DATA"


def test_password_protected_pdf_handling():
    """Verify password-protected PDF returns HTTP 400 without password, and 200 with correct password."""
    import fitz
    doc = fitz.open()
    page = doc.new_page()
    page.insert_text((50, 100), "HDFC BANK STATEMENT - CONFIDENTIAL")
    page.insert_text((50, 150), "Txn Date Particulars Debit Credit Balance")
    page.insert_text((50, 170), "2026-10-01 OPENING BALANCE 0.00 0.00 50000.00")
    page.insert_text((50, 190), "2026-10-05 SALARY CREDIT 0.00 25000.00 75000.00")

    perm = int(fitz.PDF_PERM_ACCESSIBILITY | fitz.PDF_PERM_PRINT)
    pw_bytes = doc.tobytes(
        encryption=int(fitz.PDF_ENCRYPT_AES_256),
        user_pw="securepass123",
        owner_pw="securepass123",
        permissions=perm,
    )
    doc.close()

    # 1. Missing password -> HTTP 400
    res_no_pw = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-pw-case-1"},
        files={"file": ("statement.pdf", pw_bytes, "application/pdf")},
    )
    assert res_no_pw.status_code == 400
    assert "password-protected" in res_no_pw.json()["detail"].lower()

    # 2. Wrong password -> HTTP 400
    res_wrong_pw = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-pw-case-2", "password": "wrongpassword"},
        files={"file": ("statement.pdf", pw_bytes, "application/pdf")},
    )
    assert res_wrong_pw.status_code == 400
    assert "password-protected" in res_wrong_pw.json()["detail"].lower()

    # 3. Correct password -> HTTP 200
    res_ok = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-pw-case-3", "password": "securepass123"},
        files={"file": ("statement.pdf", pw_bytes, "application/pdf")},
    )
    assert res_ok.status_code == 200
    report = res_ok.json()
    assert report["case_id"] == "test-pw-case-3"
    assert "raw_metadata" in report
    assert "fonts_detected" in report


def test_descending_bank_statement_order():
    """Verify bank statements in descending order (newest first) pass running-balance math check."""
    import fitz
    from services.forensics.engines.balance_trap import audit_running_balance

    doc = fitz.open()
    page = doc.new_page()
    # Table headers
    page.insert_text((50, 100), "Date Particulars Debit Credit Balance")
    # Newest to oldest (descending)
    page.insert_text((50, 130), "2026-10-15 UTILITY BILL 2000.00 0.00 58000.00")
    page.insert_text((50, 150), "2026-10-10 SALARY CREDIT 0.00 10000.00 60000.00")
    page.insert_text((50, 170), "2026-10-01 OPENING BALANCE 0.00 0.00 50000.00")

    pdf_bytes = doc.tobytes()
    doc.close()

    result = audit_running_balance(pdf_bytes)
    assert result["math_passed"] is True
    assert result["failed_rows"] == 0


def test_pdf_raw_metadata_and_font_counts(sample_files):
    """Verify PDF analysis includes raw_metadata, fonts_detected, page_count, and parsed_row_count."""
    clean_pdf_path = sample_files["clean_pdf"]
    with open(clean_pdf_path, "rb") as f:
        pdf_bytes = f.read()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-clean-case-meta"},
        files={"file": ("clean_statement.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    # Raw metadata verification
    assert "raw_metadata" in report
    meta = report["raw_metadata"]
    assert "creator" in meta
    assert "producer" in meta
    assert "creation_date" in meta

    # Fonts detected verification
    assert "fonts_detected" in report
    assert isinstance(report["fonts_detected"], list)
    assert len(report["fonts_detected"]) > 0
    first_font = report["fonts_detected"][0]
    assert "font" in first_font
    assert "count" in first_font
    assert first_font["count"] > 0

    # Counts
    assert report["page_count"] >= 1
    assert report["parsed_row_count"] >= 1
    assert report["is_valid_bank_statement"] is True
    assert report["document_type_issue"] is None
    assert report["pdf_signals"] == []
    assert report["risk_score"] == 0.0


def test_non_bank_document_blocked_with_aligned_points(sample_files):
    """Verify non-bank PDFs (e.g. lecture slides) fail validation gate cleanly with aligned signal points."""
    import fitz

    doc = fitz.open()
    page = doc.new_page()
    page.insert_text(
        fitz.Point(72, 100),
        "Java Iterators & List Iterators\n"
        "An Iterator allows forward traversal over Collection elements.\n"
        "ListIterator supports bidirectional traversal with previous() and next() methods.",
        fontsize=12,
    )
    pdf_bytes = doc.tobytes()
    doc.close()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-non-bank-doc"},
        files={"file": ("java_notes.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["is_valid_bank_statement"] is False
    assert report["document_type_issue"] == "NOT_A_BANK_STATEMENT"
    assert report["parsed_row_count"] == 0
    assert report["verdict"] == "BLOCK"
    assert report["risk_score"] >= 85.0
    signals = report["pdf_signals"]
    assert len(signals) >= 1
    assert signals[0]["code"] == "INVALID_DOCUMENT_TYPE"
    assert signals[0]["points"] == 85.0
    assert min(round(sum(s["points"] for s in signals), 1), 100.0) == report["risk_score"]


def test_scanned_image_only_pdf_flagged():
    """Verify image-only PDFs with no selectable text are flagged as SCANNED_IMAGE_ONLY."""
    import fitz

    img = Image.new("RGB", (400, 300), color=(245, 245, 245))
    buf = io.BytesIO()
    img.save(buf, format="PNG")

    doc = fitz.open()
    page = doc.new_page()
    page.insert_image(fitz.Rect(20, 20, 380, 280), stream=buf.getvalue())
    pdf_bytes = doc.tobytes()
    doc.close()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-scanned-only"},
        files={"file": ("scan.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["is_valid_bank_statement"] is False
    assert report["document_type_issue"] == "SCANNED_IMAGE_ONLY"
    assert report["verdict"] == "FLAG"
    assert report["risk_score"] == 45.0
    assert min(round(sum(s["points"] for s in report["pdf_signals"]), 1), 100.0) == report["risk_score"]


def test_ilovepdf_metadata_points_match_risk_score(sample_files):
    """Verify producer-only metadata flag assigns exact +20 pts matching risk_score 20.0."""
    import fitz

    doc = fitz.open(sample_files["clean_pdf"])
    doc.set_metadata({"producer": "iLovePDF PDF Editor", "creator": "Clean Generator"})
    pdf_bytes = doc.tobytes()
    doc.close()

    response = client.post(
        "/internal/analyze/pdf",
        data={"case_id": "test-meta-only"},
        files={"file": ("clean_ilovepdf.pdf", pdf_bytes, "application/pdf")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["is_valid_bank_statement"] is True
    assert report["verdict"] == "FLAG"
    assert report["risk_score"] == 20.0
    assert len(report["pdf_signals"]) == 1
    assert report["pdf_signals"][0]["points"] == 20.0


