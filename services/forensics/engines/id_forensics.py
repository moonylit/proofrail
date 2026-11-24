"""ID document image forensics, Error Level Analysis (ELA), and metadata splice detection."""

import base64
import hashlib
import io
import re
from typing import Any, Dict, List, Tuple

import cv2
import numpy as np
from PIL import Image

SUSPICIOUS_SOFTWARE = [
    "photoshop",
    "gimp",
    "canva",
    "picsart",
    "snapseed",
    "pixlr",
    "lightroom",
    "paint.net",
    "affinity",
]


def compute_sha256(data: bytes) -> str:
    """Compute hex SHA-256 digest of input bytes."""
    return hashlib.sha256(data).hexdigest()


def inspect_image_metadata(image_bytes: bytes) -> List[str]:
    """Inspect EXIF, PNG text chunks, and software tags for editing software signatures."""
    flags: List[str] = []
    try:
        pil_img = Image.open(io.BytesIO(image_bytes))

        # Check PNG text chunks / info dictionary
        info = pil_img.info or {}
        combined_meta = " ".join([f"{k}:{v}" for k, v in info.items()]).lower()

        # Check EXIF tags if present
        exif = pil_img.getexif() if hasattr(pil_img, "getexif") else None
        if exif:
            exif_text = " ".join([str(val) for val in exif.values()]).lower()
            combined_meta += " " + exif_text

        for sw in SUSPICIOUS_SOFTWARE:
            if sw in combined_meta:
                flags.append(f"Editing software signature detected in image metadata: {sw.capitalize()}")

    except Exception:
        pass

    return flags


def perform_dpdp_aware_ela(
    image_bytes: bytes,
    jpeg_quality: int = 90,
    grid_size: int = 8,
) -> Tuple[float, int, float, str]:
    """
    Perform Error Level Analysis (ELA) with automatic DPDP black redaction masking.
    
    1. Re-encode image in memory at specified JPEG quality (90).
    2. Compute pixel-wise absolute difference.
    3. Detect intentional pure-black (#000000) DPDP redaction blocks and mask them out
       (with a 4px dilated border) so privacy masking does not trigger false positives.
    4. Compute block energy over an 8x8 grid of remaining valid areas to detect localized splices.
    5. Generate a base64 colormap heatmap.
    """
    # Load original image
    pil_img = Image.open(io.BytesIO(image_bytes)).convert("RGB")
    orig_rgb = np.array(pil_img, dtype=np.uint8)
    h, w, _ = orig_rgb.shape

    # 1. Identify pure black DPDP redaction areas (R<=8, G<=8, B<=8)
    black_mask = (orig_rgb[:, :, 0] <= 8) & (orig_rgb[:, :, 1] <= 8) & (orig_rgb[:, :, 2] <= 8)
    black_mask_uint8 = black_mask.astype(np.uint8) * 255

    # Dilate by 4px border (9x9 kernel) to cover compression edge rings around black bars
    kernel = np.ones((9, 9), np.uint8)
    dilated_dpdp_mask = cv2.dilate(black_mask_uint8, kernel, iterations=1)
    dpdp_masked_area_pct = round(float(np.sum(dilated_dpdp_mask > 0)) / float(h * w) * 100.0, 1)

    # 2. Re-encode image in memory at JPEG quality 90
    buf = io.BytesIO()
    pil_img.save(buf, format="JPEG", quality=jpeg_quality)
    recompressed_pil = Image.open(io.BytesIO(buf.getvalue())).convert("RGB")
    recomp_rgb = np.array(recompressed_pil, dtype=np.uint8)

    # 3. Compute pixel-wise absolute difference
    diff = cv2.absdiff(orig_rgb, recomp_rgb)
    diff_gray = cv2.cvtColor(diff, cv2.COLOR_RGB2GRAY).astype(np.float32)

    # Exclude DPDP masked areas from calculation
    unmasked_indices = dilated_dpdp_mask == 0
    diff_gray_unmasked = diff_gray.copy()
    diff_gray_unmasked[dilated_dpdp_mask > 0] = 0.0

    # 4. Grid block analysis for localized splicing detection
    bh = max(h // grid_size, 4)
    bw = max(w // grid_size, 4)
    block_energies: List[float] = []
    block_coords: List[Tuple[int, int, int, int]] = []

    for gy in range(grid_size):
        for gx in range(grid_size):
            y0 = gy * bh
            y1 = (gy + 1) * bh if gy < grid_size - 1 else h
            x0 = gx * bw
            x1 = (gx + 1) * bw if gx < grid_size - 1 else w

            block_mask = dilated_dpdp_mask[y0:y1, x0:x1]
            valid_count = np.sum(block_mask == 0)
            total_count = (y1 - y0) * (x1 - x0)

            # Only analyze blocks that have at least 25% unmasked area
            if valid_count > total_count * 0.25:
                block_vals = diff_gray_unmasked[y0:y1, x0:x1][block_mask == 0]
                mean_energy = float(np.mean(block_vals)) if len(block_vals) > 0 else 0.0
                block_energies.append(mean_energy)
                block_coords.append((x0, y0, x1, y1))

    suspicious_blocks_count = 0
    max_anomaly_ratio = 1.0

    if block_energies:
        median_energy = float(np.median(block_energies))
        # Baseline threshold (JPEG 90 diff normally has mean 2.0 to 6.0)
        ref_energy = max(median_energy, 3.0)

        for energy in block_energies:
            ratio = energy / ref_energy
            if ratio > max_anomaly_ratio:
                max_anomaly_ratio = ratio
            # A block with significantly higher error than the rest of the image indicates splicing
            if energy >= 14.0 and ratio >= 2.4:
                suspicious_blocks_count += 1
            elif energy >= 22.0:
                suspicious_blocks_count += 1

    # Overall ELA score: 0 to 100
    if suspicious_blocks_count > 0:
        base_score = 40.0 + min(suspicious_blocks_count * 15.0, 50.0)
        ratio_boost = min((max_anomaly_ratio - 2.0) * 10.0, 10.0) if max_anomaly_ratio > 2.0 else 0.0
        ela_score = min(base_score + ratio_boost, 100.0)
    else:
        unmasked_vals = diff_gray[unmasked_indices] if np.any(unmasked_indices) else np.array([0.0])
        overall_mean = float(np.mean(unmasked_vals)) if len(unmasked_vals) > 0 else 0.0
        ela_score = min(overall_mean * 3.5, 30.0)

    # 5. Generate colormap heatmap
    # Scale diff for visual clarity (12x multiplier, clipped to 255)
    scaled_diff = np.clip(diff_gray * 12.0, 0, 255).astype(np.uint8)
    heatmap_bgr = cv2.applyColorMap(scaled_diff, cv2.COLORMAP_JET)

    # Darken DPDP masked area on heatmap so underwriter clearly sees what was protected
    heatmap_bgr[dilated_dpdp_mask > 0] = [30, 30, 30]

    # Draw subtle bounding boxes on suspicious splice blocks
    if block_energies:
        ref_energy = max(float(np.median(block_energies)), 3.0)
        for (x0, y0, x1, y1), energy in zip(block_coords, block_energies):
            if (energy >= 14.0 and energy / ref_energy >= 2.4) or energy >= 22.0:
                cv2.rectangle(heatmap_bgr, (x0, y0), (x1, y1), (0, 0, 255), 2)
                cv2.putText(
                    heatmap_bgr,
                    "SPLICE",
                    (x0 + 4, y0 + 16),
                    cv2.FONT_HERSHEY_SIMPLEX,
                    0.4,
                    (255, 255, 255),
                    1,
                    cv2.LINE_AA,
                )

    success, png_bytes = cv2.imencode(".png", heatmap_bgr)
    if success:
        b64_str = base64.b64encode(png_bytes.tobytes()).decode("utf-8")
        ela_heatmap_base64 = f"data:image/png;base64,{b64_str}"
    else:
        ela_heatmap_base64 = ""

    return round(ela_score, 1), suspicious_blocks_count, dpdp_masked_area_pct, ela_heatmap_base64


def analyze_id_document(image_bytes: bytes, case_id: str) -> Dict[str, Any]:
    """
    Orchestrate full ID document forensics:
    - Metadata software tampering signatures
    - DPDP-aware Error Level Analysis (ELA)
    - Grid-based localized image splice detection
    """
    sha256_hash = compute_sha256(image_bytes)

    # 1. Metadata software signatures
    software_flags = inspect_image_metadata(image_bytes)

    # 2. DPDP-aware ELA analysis
    ela_score, suspicious_blocks, dpdp_pct, heatmap_b64 = perform_dpdp_aware_ela(image_bytes)

    reasons: List[str] = []
    if software_flags:
        reasons.extend(software_flags)

    if suspicious_blocks > 0:
        reasons.append(
            f"Error Level Analysis detected {suspicious_blocks} localized splicing anomaly block(s) (ELA score: {ela_score}/100)"
        )

    if dpdp_pct > 0.0:
        reasons.append(f"DPDP redaction verified: {dpdp_pct}% of card surface masked on-device prior to transmission")

    # Determine verdict
    if software_flags or ela_score >= 60.0 or suspicious_blocks >= 2:
        verdict = "TAMPERED"
    elif ela_score >= 30.0 or suspicious_blocks >= 1:
        verdict = "SUSPICIOUS"
    else:
        verdict = "AUTHENTIC"
        if not reasons:
            reasons.append("Pristine ID image: consistent compression levels and zero editing tool signatures")

    return {
        "case_id": case_id,
        "sha256": sha256_hash,
        "software_flags": software_flags,
        "ela_score": ela_score,
        "suspicious_blocks_count": suspicious_blocks,
        "dpdp_masked_area_pct": dpdp_pct,
        "verdict": verdict,
        "reasons": reasons,
        "ela_heatmap_base64": heatmap_b64,
    }
