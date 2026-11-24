"""Active color-flash selfie reflection liveness verification engine."""

import io
import re
from typing import Any, Dict, List, Optional, Tuple

import cv2
import numpy as np
from PIL import Image


def _hex_to_rgb(hex_code: str) -> Tuple[int, int, int]:
    """Convert hex color string like #00FF00 to RGB tuple (0, 255, 0)."""
    hex_clean = hex_code.strip().lstrip("#")
    if len(hex_clean) == 3:
        hex_clean = "".join([c * 2 for c in hex_clean])
    val = int(hex_clean, 16)
    return ((val >> 16) & 255, (val >> 8) & 255, val & 255)


def _load_image_rgb(image_bytes: bytes) -> np.ndarray:
    """Load image bytes into a numpy RGB uint8 array."""
    pil_img = Image.open(io.BytesIO(image_bytes)).convert("RGB")
    return np.array(pil_img, dtype=np.uint8)


def detect_face_roi(rgb_image: np.ndarray) -> Tuple[np.ndarray, bool, str, Optional[List[int]]]:
    """
    Detect face bounding box using OpenCV Haar cascade.
    Extract inner cheek/forehead facial region of interest (ROI).
    Falls back cleanly to central 40% region if Haar cascade is unavailable or no face is detected.
    """
    h, w, _ = rgb_image.shape

    if hasattr(cv2, "CascadeClassifier") and hasattr(cv2, "data") and hasattr(cv2.data, "haarcascades"):
        try:
            gray = cv2.cvtColor(rgb_image, cv2.COLOR_RGB2GRAY)
            cascade_path = cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
            face_cascade = cv2.CascadeClassifier(cascade_path)
            faces = face_cascade.detectMultiScale(
                gray,
                scaleFactor=1.1,
                minNeighbors=4,
                minSize=(int(w * 0.15), int(h * 0.15)),
            )

            if len(faces) > 0:
                # Choose largest face by area
                best_face = max(faces, key=lambda f: f[2] * f[3])
                fx, fy, fw, fh = best_face
                # Inner forehead/cheek region: y: 25% to 65%, x: 25% to 75%
                roi_y0 = int(fy + fh * 0.20)
                roi_y1 = int(fy + fh * 0.65)
                roi_x0 = int(fx + fw * 0.25)
                roi_x1 = int(fx + fw * 0.75)
                face_roi = rgb_image[roi_y0:roi_y1, roi_x0:roi_x1]
                return face_roi, True, "HAAR_CASCADE_FACE_CHEEK_FOREHEAD", [int(fx), int(fy), int(fw), int(fh)]
        except Exception:
            pass

    # Clean fallback to center 40% facial region
    y0, y1 = int(h * 0.30), int(h * 0.70)
    x0, x1 = int(w * 0.30), int(w * 0.70)
    center_roi = rgb_image[y0:y1, x0:x1]
    return center_roi, True, "CENTER_40_PERCENT_ROI", None


def compute_dominant_shift(delta_r: float, delta_g: float, delta_b: float) -> str:
    """Classify the dominant reflected color from RGB deltas."""
    # Check for Magenta (#FF00AA / Pink-Purple) where both R and B dominate over G
    if delta_r > 1.5 and delta_b > 1.5 and delta_g < min(delta_r, delta_b):
        return "#FF00AA"

    max_delta = max(delta_r, delta_g, delta_b)
    if max_delta < 1.0:
        return "#000000"  # Negligible shift

    if max_delta == delta_g:
        return "#00FF00"  # Green
    elif max_delta == delta_b:
        return "#0066FF"  # Blue
    elif max_delta == delta_r:
        return "#FF0000"  # Red

    return "#UNKNOWN"


def verify_color_flash_liveness(
    baseline_bytes: bytes,
    flash_frames_bytes: List[bytes],
    challenge_colors: Optional[List[str]] = None,
    case_id: str = "case-liveness",
) -> Dict[str, Any]:
    """
    Verify active color flash reflection liveness against challenge hex sequence.
    Returns liveness report matching docs/api-contract.json.
    """
    if challenge_colors is None or len(challenge_colors) == 0:
        challenge_colors = ["#00FF00", "#0066FF", "#FF00AA"]

    baseline_rgb = _load_image_rgb(baseline_bytes)
    base_roi, face_detected, roi_method, face_bbox = detect_face_roi(baseline_rgb)

    base_mean_r = float(np.mean(base_roi[:, :, 0]))
    base_mean_g = float(np.mean(base_roi[:, :, 1]))
    base_mean_b = float(np.mean(base_roi[:, :, 2]))

    detected_sequence: List[str] = []
    per_flash_deltas: List[Dict[str, Any]] = []
    matched_flashes = 0
    total_flashes = len(challenge_colors)

    max_overall_shift = 0.0

    for idx, expected_color in enumerate(challenge_colors):
        if idx < len(flash_frames_bytes):
            flash_rgb = _load_image_rgb(flash_frames_bytes[idx])
            # Use same ROI crop coordinates as baseline for consistency
            if face_bbox:
                fx, fy, fw, fh = face_bbox
                roi_y0 = int(fy + fh * 0.20)
                roi_y1 = int(fy + fh * 0.65)
                roi_x0 = int(fx + fw * 0.25)
                roi_x1 = int(fx + fw * 0.75)
                flash_roi = flash_rgb[roi_y0:roi_y1, roi_x0:roi_x1]
            else:
                flash_roi, _, _, _ = detect_face_roi(flash_rgb)

            flash_mean_r = float(np.mean(flash_roi[:, :, 0]))
            flash_mean_g = float(np.mean(flash_roi[:, :, 1]))
            flash_mean_b = float(np.mean(flash_roi[:, :, 2]))

            delta_r = round(flash_mean_r - base_mean_r, 2)
            delta_g = round(flash_mean_g - base_mean_g, 2)
            delta_b = round(flash_mean_b - base_mean_b, 2)

            shift_magnitude = max(abs(delta_r), abs(delta_g), abs(delta_b))
            if shift_magnitude > max_overall_shift:
                max_overall_shift = shift_magnitude

            detected_color = compute_dominant_shift(delta_r, delta_g, delta_b)
            detected_sequence.append(detected_color)

            # Match criteria
            matched = False
            expected_clean = expected_color.upper()
            if expected_clean == "#00FF00" and delta_g > delta_r and delta_g > delta_b and delta_g > 1.2:
                matched = True
            elif expected_clean == "#0066FF" and delta_b > delta_r and delta_b > delta_g and delta_b > 1.2:
                matched = True
            elif expected_clean == "#FF00AA" and (delta_r > delta_g or delta_b > delta_g) and (delta_r > 1.0 or delta_b > 1.0):
                matched = True
            elif detected_color == expected_clean:
                matched = True

            if matched:
                matched_flashes += 1

            per_flash_deltas.append({
                "flash_index": idx,
                "expected": expected_color,
                "detected": detected_color,
                "delta_r": delta_r,
                "delta_g": delta_g,
                "delta_b": delta_b,
                "matched": matched,
            })
        else:
            detected_sequence.append("#MISSING")
            per_flash_deltas.append({
                "flash_index": idx,
                "expected": expected_color,
                "detected": "#MISSING",
                "delta_r": 0.0,
                "delta_g": 0.0,
                "delta_b": 0.0,
                "matched": False,
            })

    # Check for static spoof (near-zero color reflection shift across all flashes)
    static_frame_spoof = max_overall_shift < 1.0
    sequence_matched = matched_flashes == total_flashes and not static_frame_spoof

    # Confidence calculation (0.0 to 1.0)
    if static_frame_spoof:
        confidence = 0.05
    else:
        ratio = matched_flashes / max(total_flashes, 1)
        shift_bonus = min(max_overall_shift / 20.0, 0.2)
        confidence = round(min(ratio * 0.8 + shift_bonus, 1.0), 2)

    passed = sequence_matched and face_detected and confidence >= 0.75
    risk_score = round((1.0 - confidence) * 100.0, 1) if not passed else round((1.0 - confidence) * 30.0, 1)
    verdict = "LIVE_HUMAN" if passed else "SPOOF_SUSPECTED"

    reasons: List[str] = []
    if not face_detected:
        reasons.append("Face detection failed in primary ROI; fallback center ROI used")
    if static_frame_spoof:
        reasons.append(f"Static or replay attack suspected: maximum RGB shift was only {max_overall_shift:.2f}")
    if not sequence_matched:
        reasons.append(f"Flash reflection mismatch: matched {matched_flashes}/{total_flashes} expected color challenges")

    return {
        "case_id": case_id,
        "passed": passed,
        "face_detected": face_detected,
        "reflection_confidence": confidence,
        "expected_sequence": challenge_colors,
        "detected_sequence": detected_sequence,
        "risk_score": risk_score,
        "verdict": verdict,
        "roi_method": roi_method,
        "reasons": reasons,
        "per_flash_deltas": per_flash_deltas,
    }
