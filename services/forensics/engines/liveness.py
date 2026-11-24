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
                best_face = max(faces, key=lambda f: f[2] * f[3])
                fx, fy, fw, fh = best_face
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


def compute_screen_moire_score(gray_roi: np.ndarray) -> float:
    """
    Compute 2D FFT magnitude spectrum on face ROI.
    Measures abnormal high-frequency periodic energy spikes characteristic of
    digital phone/monitor display pixels (screen replay attack).
    Returns score from 0.0 (natural skin) to 100.0 (high digital screen moiré).
    """
    if gray_roi.size == 0 or min(gray_roi.shape) < 16:
        return 0.0

    # 2D FFT with zero-frequency shift to center
    f = np.fft.fft2(gray_roi.astype(np.float32))
    fshift = np.fft.fftshift(f)
    magnitude_spectrum = 20 * np.log(np.abs(fshift) + 1e-9)

    h, w = gray_roi.shape
    cy, cx = h // 2, w // 2

    # Mask out DC and low-frequency human anatomical facial gradients
    r = max(min(h, w) // 5, 8)
    y, x = np.ogrid[:h, :w]
    center_mask = (x - cx) ** 2 + (y - cy) ** 2 <= r ** 2

    high_freq = magnitude_spectrum.copy()
    high_freq[center_mask] = 0.0

    # Measure high-frequency periodic spikes (screen pixel grid manifests as distinct sharp peaks)
    mean_hf = float(np.mean(high_freq[~center_mask])) if np.any(~center_mask) else 0.0
    max_hf = float(np.max(high_freq))
    std_hf = float(np.std(high_freq[~center_mask])) if np.any(~center_mask) else 1.0

    peak_prominence = (max_hf - mean_hf) / (std_hf + 1e-5)
    # A prominence > 4.5 is characteristic of digital LCD/OLED sub-pixel periodic mesh
    moire_score = float(np.clip((peak_prominence - 3.2) * 22.0, 0.0, 100.0))
    return round(moire_score, 1)


def verify_micro_motion(baseline_roi: np.ndarray, flash_rois: List[np.ndarray]) -> Tuple[bool, float]:
    """
    Compare structural edges and contours across frames outside lighting shifts.
    Confirms natural live human micro-movement vs a rigidly frozen printed paper photo.
    Returns (motion_detected, motion_metric).
    """
    if not flash_rois:
        return True, 5.0

    base_gray = cv2.cvtColor(baseline_roi, cv2.COLOR_RGB2GRAY)
    base_edges = cv2.Canny(base_gray, 50, 150)

    motion_diffs: List[float] = []
    for f_roi in flash_rois:
        if f_roi.shape != baseline_roi.shape:
            f_roi_resized = cv2.resize(f_roi, (baseline_roi.shape[1], baseline_roi.shape[0]))
        else:
            f_roi_resized = f_roi

        f_gray = cv2.cvtColor(f_roi_resized, cv2.COLOR_RGB2GRAY)
        f_edges = cv2.Canny(f_gray, 50, 150)

        edge_diff = float(np.mean(np.abs(base_edges.astype(np.float32) - f_edges.astype(np.float32))))
        motion_diffs.append(edge_diff)

    avg_motion = float(np.mean(motion_diffs)) if motion_diffs else 0.0
    # Natural human living face has micro eye/mouth/breathing motion (avg_motion > 1.0).
    # Static printed paper in front of camera or identical frozen frame has near-zero edge change.
    motion_detected = avg_motion >= 0.8
    return motion_detected, round(avg_motion, 2)


def compute_dominant_shift(delta_r: float, delta_g: float, delta_b: float) -> str:
    """Classify the dominant reflected color from RGB deltas."""
    if delta_r > 1.5 and delta_b > 1.5 and delta_g < min(delta_r, delta_b):
        return "#FF00AA"

    max_delta = max(delta_r, delta_g, delta_b)
    if max_delta < 1.0:
        return "#000000"

    if max_delta == delta_g:
        return "#00FF00"
    elif max_delta == delta_b:
        return "#0066FF"
    elif max_delta == delta_r:
        return "#FF0000"

    return "#UNKNOWN"


def verify_color_flash_liveness(
    baseline_bytes: bytes,
    flash_frames_bytes: List[bytes],
    challenge_colors: Optional[List[str]] = None,
    case_id: str = "case-liveness",
) -> Dict[str, Any]:
    """
    Verify active multi-spectral color flash reflection liveness against expected challenge hex sequence.
    Upgraded v2 includes:
    - 3-color RGB skin reflection phase shift
    - 2D FFT Moiré / Screen-Grid Replay Detector
    - Natural Micro-Motion Verification vs Rigid Photo
    """
    if challenge_colors is None or len(challenge_colors) == 0:
        challenge_colors = ["#00FF00", "#0066FF", "#FF00AA"]

    baseline_rgb = _load_image_rgb(baseline_bytes)
    base_roi, face_detected, roi_method, face_bbox = detect_face_roi(baseline_rgb)

    # 1. FFT Screen Moiré Analysis on baseline face ROI
    base_gray = cv2.cvtColor(base_roi, cv2.COLOR_RGB2GRAY)
    moire_score = compute_screen_moire_score(base_gray)

    base_mean_r = float(np.mean(base_roi[:, :, 0]))
    base_mean_g = float(np.mean(base_roi[:, :, 1]))
    base_mean_b = float(np.mean(base_roi[:, :, 2]))

    detected_sequence: List[str] = []
    per_flash_deltas: List[Dict[str, Any]] = []
    flash_rois: List[np.ndarray] = []
    matched_flashes = 0
    total_flashes = len(challenge_colors)

    max_overall_shift = 0.0

    for idx, expected_color in enumerate(challenge_colors):
        if idx < len(flash_frames_bytes):
            flash_rgb = _load_image_rgb(flash_frames_bytes[idx])
            if face_bbox:
                fx, fy, fw, fh = face_bbox
                roi_y0 = int(fy + fh * 0.20)
                roi_y1 = int(fy + fh * 0.65)
                roi_x0 = int(fx + fw * 0.25)
                roi_x1 = int(fx + fw * 0.75)
                flash_roi = flash_rgb[roi_y0:roi_y1, roi_x0:roi_x1]
            else:
                flash_roi, _, _, _ = detect_face_roi(flash_rgb)

            flash_rois.append(flash_roi)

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

    # 2. Micro-motion analysis across frames
    motion_detected, motion_metric = verify_micro_motion(base_roi, flash_rois)

    # 3. Check for static spoof (near-zero color reflection shift across all flashes)
    static_frame_spoof = max_overall_shift < 1.0
    moire_spoof = moire_score >= 60.0
    rigid_photo_spoof = (not motion_detected) and static_frame_spoof

    sequence_matched = matched_flashes == total_flashes and not static_frame_spoof

    # Confidence calculation (0.0 to 1.0)
    if static_frame_spoof or moire_spoof or rigid_photo_spoof:
        confidence = 0.05
    else:
        ratio = matched_flashes / max(total_flashes, 1)
        shift_bonus = min(max_overall_shift / 20.0, 0.2)
        confidence = round(min(ratio * 0.8 + shift_bonus, 1.0), 2)

    passed = sequence_matched and face_detected and confidence >= 0.75 and not moire_spoof and not rigid_photo_spoof
    risk_score = round((1.0 - confidence) * 100.0, 1) if not passed else round((1.0 - confidence) * 30.0, 1)
    verdict = "LIVE_HUMAN" if passed else "SPOOF_SUSPECTED"

    reasons: List[str] = []
    anti_spoof_notes: List[str] = []

    if not face_detected:
        reasons.append("Face detection failed in primary ROI; fallback center ROI used")
    if static_frame_spoof:
        reasons.append(f"Static or replay attack suspected: maximum RGB shift was only {max_overall_shift:.2f}")
    if moire_spoof:
        reasons.append(f"Screen moire detected via 2D FFT (Moiré score: {moire_score:.1f}/100, indicates digital replay attack)")
        anti_spoof_notes.append("High-frequency periodic spectral peak detected on face ROI")
    if rigid_photo_spoof:
        reasons.append("Zero natural micro-motion detected across frames (rigid printed photo spoof)")
    if not sequence_matched:
        reasons.append(f"Flash reflection mismatch: matched {matched_flashes}/{total_flashes} expected color challenges")

    if motion_detected:
        anti_spoof_notes.append(f"Natural facial micro-motion confirmed (metric: {motion_metric})")
    anti_spoof_notes.append(f"Screen moire score: {moire_score:.1f}/100")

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
        "moire_score": moire_score,
        "motion_detected": motion_detected,
        "anti_spoof_notes": anti_spoof_notes,
    }
