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
    clean_pdf, tampered_pdf, dummy_id = generate_all_fixtures()
    return {
        "clean_pdf": clean_pdf,
        "tampered_pdf": tampered_pdf,
        "dummy_id": dummy_id,
    }


def _create_synthetic_face_frame(shift_rgb=(0, 0, 0)) -> bytes:
    """Create a synthetic RGB frame containing a face-like structure with color bias."""
    img = Image.new("RGB", (320, 320), color=(220, 225, 230))
    draw = ImageDraw.Draw(img)

    # Base skin tone
    base_skin = [210, 175, 150]
    r = min(max(base_skin[0] + shift_rgb[0], 0), 255)
    g = min(max(base_skin[1] + shift_rgb[1], 0), 255)
    b = min(max(base_skin[2] + shift_rgb[2], 0), 255)

    # Draw face oval in center
    draw.ellipse([80, 50, 240, 260], fill=(r, g, b))
    # Eyes
    draw.ellipse([115, 120, 135, 140], fill=(40, 30, 25))
    draw.ellipse([185, 120, 205, 140], fill=(40, 30, 25))
    # Mouth
    draw.rectangle([135, 200, 185, 215], fill=(180, 70, 70))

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

    # Assertions according to docs/api-contract.json
    assert report["case_id"] == "test-clean-case-001"
    assert report["file_name"] == "clean_statement.pdf"
    assert len(report["sha256"]) == 64
    assert report["tampering_detected"] is False
    assert report["producer_check_passed"] is True
    assert report["math_audit_passed"] is True
    assert len(report["font_outliers"]) == 0
    assert report["risk_score"] < 20.0
    assert report["verdict"] == "ALLOW"
    assert len(report["balance_rows"]) == 13  # 1 opening + 12 txns

    # Validate all rows are math-valid
    for row in report["balance_rows"]:
        assert row["is_math_valid"] is True
        assert row["discrepancy"] == 0.0

    # Validate annotated image base64 decode
    assert len(report["annotated_pages"]) >= 1
    png_data_url = report["annotated_pages"][0]
    assert png_data_url.startswith("data:image/png;base64,")
    b64_content = png_data_url.split(",")[1]
    raw_png = base64.b64decode(b64_content)
    test_img = Image.open(io.BytesIO(raw_png))
    assert test_img.format == "PNG"


def test_tampered_statement_pdf_forensics(sample_files):
    """Verify tampered_statement.pdf triggers producer flag, font outlier, and 100,000 math break."""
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

    # Producer check must detect iLovePDF
    assert report["producer_check_passed"] is False
    assert "iLovePDF" in report["pdf_producer"]

    # Font outlier must capture Courier-Bold on 142,000.00
    assert len(report["font_outliers"]) >= 1
    outlier_texts = [fo["text"] for fo in report["font_outliers"]]
    assert any("142,000" in t for t in outlier_texts)

    # Balance math audit must detect 100,000 discrepancy
    failed_rows = [r for r in report["balance_rows"] if not r["is_math_valid"]]
    assert len(failed_rows) >= 1
    max_discrepancy = max(r["discrepancy"] for r in failed_rows)
    assert abs(max_discrepancy - 100000.0) <= 0.05

    # Annotated page must render red-boxed visual
    assert len(report["annotated_pages"]) >= 1
    png_data_url = report["annotated_pages"][0]
    assert png_data_url.startswith("data:image/png;base64,")


def test_color_flash_liveness_live_human():
    """Verify active color flash matching expected sequence returns LIVE_HUMAN."""
    challenge = ["#00FF00", "#0066FF", "#FF00AA"]

    baseline = _create_synthetic_face_frame(shift_rgb=(0, 0, 0))
    flash1_green = _create_synthetic_face_frame(shift_rgb=(-3, 14, -3))    # Green dominant
    flash2_blue = _create_synthetic_face_frame(shift_rgb=(-2, -2, 16))     # Blue dominant
    flash3_magenta = _create_synthetic_face_frame(shift_rgb=(14, -4, 14))  # Magenta (R+B) dominant

    zip_bytes = _create_frames_zip([baseline, flash1_green, flash2_blue, flash3_magenta])

    response = client.post(
        "/internal/analyze/liveness",
        data={
            "case_id": "test-liveness-case-003",
            "challenge": json.dumps(challenge),
        },
        files={"frames": ("liveness_frames.zip", zip_bytes, "application/zip")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-liveness-case-003"
    assert report["passed"] is True
    assert report["verdict"] == "LIVE_HUMAN"
    assert report["reflection_confidence"] >= 0.75
    assert report["risk_score"] < 25.0
    assert report["expected_sequence"] == challenge
    assert report["detected_sequence"] == ["#00FF00", "#0066FF", "#FF00AA"]


def test_color_flash_liveness_static_spoof():
    """Verify identical/static frame attack without color shifts returns SPOOF_SUSPECTED."""
    challenge = ["#00FF00", "#0066FF", "#FF00AA"]

    baseline = _create_synthetic_face_frame(shift_rgb=(0, 0, 0))
    # Exactly identical frames (static photo replay)
    zip_bytes = _create_frames_zip([baseline, baseline, baseline, baseline])

    response = client.post(
        "/internal/analyze/liveness",
        data={
            "case_id": "test-spoof-case-004",
            "challenge": json.dumps(challenge),
        },
        files={"frames": ("static_replay.zip", zip_bytes, "application/zip")},
    )
    assert response.status_code == 200
    report = response.json()

    assert report["case_id"] == "test-spoof-case-004"
    assert report["passed"] is False
    assert report["verdict"] == "SPOOF_SUSPECTED"
    assert report["reflection_confidence"] <= 0.20
    assert report["risk_score"] >= 70.0
    assert any("Static or replay attack suspected" in r for r in report["reasons"])
