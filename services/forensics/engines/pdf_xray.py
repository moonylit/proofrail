"""PDF metadata, font consistency, and visual anomaly forensic engine."""

import base64
import hashlib
import io
import re
from typing import Any, Dict, List, Optional, Tuple

import fitz  # PyMuPDF
from PIL import Image, ImageDraw, ImageFont

from services.forensics.engines.balance_trap import audit_running_balance
from services.forensics.engines.cashflow_graph import analyze_cashflow_graph
from services.forensics.engines.identity_match import extract_account_holder_from_pdf

SUSPICIOUS_PRODUCERS = [
    "photoshop",
    "canva",
    "ilovepdf",
    "smallpdf",
    "sejda",
    "foxit",
    "acrobat",
    "modified",
    "tampered",
    "pdfedit",
    "nitro",
    "inkscape",
    "gimp",
]


def compute_sha256(data: bytes) -> str:
    """Compute hex SHA-256 digest of input bytes."""
    return hashlib.sha256(data).hexdigest()


def inspect_metadata(doc: fitz.Document) -> Dict[str, Any]:
    """Inspect PDF metadata for producer/creator anomalies and tool tampering."""
    meta = doc.metadata or {}
    producer = str(meta.get("producer") or "").strip()
    creator = str(meta.get("creator") or "").strip()
    creation_date = str(meta.get("creationDate") or "").strip()
    mod_date = str(meta.get("modDate") or "").strip()

    combined_text = f"{producer} {creator}".lower()
    flags: List[str] = []
    suspicious_tool = None

    for tool in SUSPICIOUS_PRODUCERS:
        if tool in combined_text:
            flags.append(f"Suspicious editing tool detected in metadata: {tool}")
            suspicious_tool = tool

    # Check for modification date diverging from creation date significantly
    date_diverged = False
    if creation_date and mod_date and creation_date != mod_date:
        date_diverged = True
        flags.append(f"Modification timestamp diverges from creation timestamp ({creation_date} vs {mod_date})")

    passed = len(flags) == 0
    return {
        "passed": passed,
        "producer": producer or "Unknown Producer",
        "creator": creator or "Unknown Creator",
        "creation_date": creation_date,
        "mod_date": mod_date,
        "date_diverged": date_diverged,
        "flags": flags,
        "suspicious_tool": suspicious_tool,
    }


def scan_incremental_revisions(pdf_bytes: bytes) -> Dict[str, Any]:
    """
    Inspect raw PDF bytes for total %%EOF markers and /Prev xref table pointers.
    Detects post-creation appended edits even when metadata was erased.
    """
    eof_matches = list(re.finditer(rb"%%EOF", pdf_bytes))
    eof_count = len(eof_matches)

    prev_matches = list(re.finditer(rb"/Prev\s+(\d+)", pdf_bytes))
    has_prev = len(prev_matches) > 0

    incremental_edits_detected = eof_count > 1 or has_prev
    flags: List[str] = []
    if incremental_edits_detected:
        flags.append(
            f"Incremental revision detected: PDF contains {eof_count} %%EOF markers and {len(prev_matches)} /Prev pointer(s) (indicates post-creation edits)"
        )

    return {
        "incremental_edits_detected": incremental_edits_detected,
        "eof_count": eof_count,
        "prev_pointers_count": len(prev_matches),
        "flags": flags,
    }


def detect_whiteouts_and_overlaps(doc: fitz.Document) -> Tuple[List[Dict[str, Any]], bool]:
    """
    Detect opaque white/light-filled rectangles placed over/behind monetary text spans,
    as well as stacked/overlapping text spans sharing the same coordinates.
    """
    whiteout_bboxes: List[Dict[str, Any]] = []

    for page_idx, page in enumerate(doc):
        # 1. Collect all numeric text spans on this page
        text_spans: List[Dict[str, Any]] = []
        page_dict = page.get_text("dict")
        for block in page_dict.get("blocks", []):
            if block.get("type") != 0:
                continue
            for line in block.get("lines", []):
                for span in line.get("spans", []):
                    text = span.get("text", "").strip()
                    if not text:
                        continue
                    clean_text = text.replace(",", "").replace("INR", "").replace("₹", "").replace("$", "").strip()
                    # Check if numeric
                    if re.search(r"\d{2,}", clean_text):
                        bbox = span.get("bbox", [0, 0, 0, 0])
                        text_spans.append({
                            "text": text,
                            "bbox": bbox,
                            "rect": fitz.Rect(bbox),
                        })

        # 2. Check vector drawings for white/near-white fill rectangles overlapping numeric text
        drawings = page.get_drawings()
        for dwg in drawings:
            fill = dwg.get("fill")
            if fill is not None and len(fill) >= 3:
                # White or near pure white fill (e.g. >= 0.98), localized patch (not a full-width table banner)
                is_white = all(c >= 0.98 for c in fill[:3])
                if is_white:
                    orig_dwg_rect = dwg.get("rect")
                    if orig_dwg_rect and 10 <= orig_dwg_rect.width <= 250 and 5 <= orig_dwg_rect.height <= 60:
                        for ts in text_spans:
                            intersect = fitz.Rect(orig_dwg_rect) & fitz.Rect(ts["rect"])
                            if not intersect.is_empty and intersect.get_area() > 0.3 * ts["rect"].get_area():
                                whiteout_bboxes.append({
                                    "page": page_idx + 1,
                                    "bbox": [round(float(c), 2) for c in orig_dwg_rect],
                                    "type": "WHITEOUT LAYER",
                                    "label": "WHITEOUT LAYER",
                                })
                                break

        # 3. Detect stacked / overlapping duplicate text spans
        for i in range(len(text_spans)):
            for j in range(i + 1, len(text_spans)):
                r1 = fitz.Rect(text_spans[i]["rect"])
                r2 = fitz.Rect(text_spans[j]["rect"])
                inter = fitz.Rect(r1) & fitz.Rect(r2)
                if not inter.is_empty:
                    iou = inter.get_area() / max(r1.get_area() + r2.get_area() - inter.get_area(), 1e-5)
                    if iou > 0.6 and text_spans[i]["text"] != text_spans[j]["text"]:
                        union_rect = r1 | r2
                        whiteout_bboxes.append({
                            "page": page_idx + 1,
                            "bbox": [round(float(c), 2) for c in union_rect],
                            "type": "WHITEOUT LAYER",
                            "label": "WHITEOUT LAYER",
                        })

    detected = len(whiteout_bboxes) > 0
    return whiteout_bboxes, detected


def find_font_outliers(doc: fitz.Document) -> Tuple[List[Dict[str, Any]], str, List[Dict[str, Any]]]:
    """
    Scan text spans for font name and size distribution.
    Identify predominant font, detected font counts, and flag font outliers on numeric/amount spans.
    """
    font_counter: Dict[str, int] = {}
    spans_record: List[Dict[str, Any]] = []

    # Amount regex pattern: numbers with commas/decimals
    amount_pattern = re.compile(r"^\d{1,3}(,\d{3})*(\.\d{2})?$|^\d+(\.\d{2})?$")

    for page_idx, page in enumerate(doc):
        text_dict = page.get_text("dict")
        blocks = text_dict.get("blocks", [])
        for block in blocks:
            if block.get("type") != 0:
                continue
            for line in block.get("lines", []):
                for span in line.get("spans", []):
                    text = span.get("text", "").strip()
                    if not text:
                        continue
                    font = span.get("font", "Unknown")
                    size = round(float(span.get("size", 10.0)), 1)
                    bbox = [round(float(c), 2) for c in span.get("bbox", [0, 0, 0, 0])]

                    font_counter[font] = font_counter.get(font, 0) + len(text)
                    spans_record.append({
                        "page": page_idx + 1,
                        "font_name": font,
                        "font_size": size,
                        "bbox": bbox,
                        "text": text,
                    })

    if not font_counter:
        return [], "Unknown", []

    dominant_font = max(font_counter.items(), key=lambda x: x[1])[0]
    fonts_detected = [
        {"font": k, "count": v}
        for k, v in sorted(font_counter.items(), key=lambda x: x[1], reverse=True)
    ]
    outliers: List[Dict[str, Any]] = []

    for span in spans_record:
        text = span["text"]
        cleaned_num = text.replace(",", "").replace("INR", "").replace("₹", "").replace("$", "").strip()
        if amount_pattern.match(cleaned_num) and len(cleaned_num) >= 3:
            font_name = span["font_name"]
            dom_prefix = dominant_font.split("-")[0].split("+")[-1].lower()
            span_prefix = font_name.split("-")[0].split("+")[-1].lower()
            if dom_prefix not in span_prefix and span_prefix not in dom_prefix:
                outliers.append(span)

    return outliers, dominant_font, fonts_detected


def render_annotated_page_png(
    doc: fitz.Document,
    target_page_idx: int,
    flagged_bboxes: List[Dict[str, Any]],
    dpi: int = 150,
) -> str:
    """
    Render PDF page at specified DPI and draw crisp 2px red bounding boxes with labels.
    Returns base64 encoded PNG data URI.
    """
    page = doc[target_page_idx]
    pix = page.get_pixmap(dpi=dpi)
    img_data = pix.tobytes("png")
    image = Image.open(io.BytesIO(img_data)).convert("RGB")
    draw = ImageDraw.Draw(image)

    scale = dpi / 72.0
    red_color = (220, 38, 38)  # #DC2626
    white_color = (255, 255, 255)

    font = ImageFont.load_default()

    for item in flagged_bboxes:
        if item.get("page", 1) - 1 != target_page_idx:
            continue
        bbox = item["bbox"]
        x0 = int(bbox[0] * scale) - 2
        y0 = int(bbox[1] * scale) - 2
        x1 = int(bbox[2] * scale) + 2
        y1 = int(bbox[3] * scale) + 2

        # 2px red bounding box
        draw.rectangle([x0, y0, x1, y1], outline=red_color, width=2)

        # Label tag above box
        label = item.get("label", "ANOMALY")
        label_bbox = draw.textbbox((x0, y0 - 14), label, font=font)
        draw.rectangle([label_bbox[0] - 2, label_bbox[1] - 1, label_bbox[2] + 2, label_bbox[3] + 1], fill=red_color)
        draw.text((x0, y0 - 14), label, fill=white_color, font=font)

    buf = io.BytesIO()
    image.save(buf, format="PNG")
    b64_str = base64.b64encode(buf.getvalue()).decode("utf-8")
    return f"data:image/png;base64,{b64_str}"


def analyze_pdf_document(
    pdf_bytes: bytes,
    case_id: str,
    file_name: str = "statement.pdf",
    password: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Orchestrate full PDF forensics: metadata inspection, font anomaly detection,
    running balance math audit, byte-level incremental revision check, and whiteout detection.
    Supports password-protected bank statements.
    """
    doc = fitz.open(stream=pdf_bytes, filetype="pdf")
    if doc.needs_pass:
        if password:
            auth_res = doc.authenticate(password)
            if auth_res == 0:
                raise ValueError("PDF is password-protected. Incorrect password provided.")
        else:
            raise ValueError("PDF is password-protected. Provide the statement password and retry.")

    sha256_hash = compute_sha256(pdf_bytes)
    effective_bytes = doc.tobytes() if password else pdf_bytes

    # 1. Metadata check
    meta_result = inspect_metadata(doc)
    meta = doc.metadata or {}
    raw_metadata = {
        "creator": str(meta.get("creator") or "").strip() or "None",
        "producer": str(meta.get("producer") or "").strip() or "None",
        "creation_date": str(meta.get("creationDate") or "").strip() or "None",
        "mod_date": str(meta.get("modDate") or "").strip() or "None",
        "author": str(meta.get("author") or "").strip() or "None",
        "title": str(meta.get("title") or "").strip() or "None",
    }

    # 2. Font outliers
    font_outliers, dominant_font, fonts_detected = find_font_outliers(doc)

    # 3. Running balance math audit
    math_result = audit_running_balance(effective_bytes, password=password)

    # 4. Incremental revision / %%EOF scan (must run on raw original bytes)
    inc_result = scan_incremental_revisions(pdf_bytes)

    # 5. Whiteout & hidden overlap vector layer detection
    whiteout_bboxes, whiteout_detected = detect_whiteouts_and_overlaps(doc)

    # Consolidate all flagged boxes for annotation
    flagged_bboxes: List[Dict[str, Any]] = []
    for fo in font_outliers:
        flagged_bboxes.append({
            "page": fo["page"],
            "bbox": fo["bbox"],
            "type": "FONT OUTLIER",
            "label": f"FONT OUTLIER ({fo['font_name']})",
        })

    flagged_bboxes.extend(math_result.get("flagged_bboxes", []))
    flagged_bboxes.extend(whiteout_bboxes)

    # Determine which page to render (prefer page with anomalies, else page 0)
    target_page = 0
    if flagged_bboxes:
        target_page = flagged_bboxes[0].get("page", 1) - 1
        if target_page >= len(doc):
            target_page = 0

    annotated_png_data_url = render_annotated_page_png(doc, target_page, flagged_bboxes, dpi=150)

    # Cross-document identity & circular cashflow analysis
    account_holder_name = extract_account_holder_from_pdf(effective_bytes)
    cashflow_analysis = analyze_cashflow_graph(math_result.get("balance_rows", []))

    # Calculate risk score (0 - 100)
    risk_score = 0.0
    reasons: List[str] = []

    if not meta_result["passed"]:
        risk_score += 40.0
        reasons.extend(meta_result["flags"])

    if font_outliers:
        risk_score += min(len(font_outliers) * 25.0, 45.0)
        reasons.append(f"Detected {len(font_outliers)} numeric font outlier(s) differing from {dominant_font}")

    if not math_result["math_passed"]:
        risk_score += 50.0
        reasons.append(
            f"Balance math audit failed on {math_result['failed_rows']} row(s) (Max discrepancy: INR {math_result['max_discrepancy']:,.2f})"
        )

    if inc_result["incremental_edits_detected"]:
        risk_score += 35.0
        reasons.extend(inc_result["flags"])

    if whiteout_detected:
        risk_score += 45.0
        reasons.append(f"Whiteout / hidden text layer detected covering numeric values ({len(whiteout_bboxes)} layers)")

    if cashflow_analysis["verdict"] == "CIRCULAR_FRAUD":
        risk_score += 45.0
        reasons.extend(cashflow_analysis.get("reasons", []))
    elif cashflow_analysis["verdict"] == "SUSPICIOUS":
        risk_score += 25.0
        reasons.extend(cashflow_analysis.get("reasons", []))

    risk_score = min(round(risk_score, 1), 100.0)

    # Determine verdict
    has_tampering = (
        not math_result["math_passed"]
        or len(font_outliers) > 0
        or inc_result["incremental_edits_detected"]
        or whiteout_detected
        or cashflow_analysis["verdict"] == "CIRCULAR_FRAUD"
    )

    if risk_score >= 60.0 or has_tampering:
        verdict = "BLOCK"
        tampering_detected = True
    elif risk_score >= 20.0 or not meta_result["passed"] or cashflow_analysis["verdict"] == "SUSPICIOUS":
        verdict = "FLAG"
        tampering_detected = True
    else:
        verdict = "ALLOW"
        tampering_detected = False

    return {
        "case_id": case_id,
        "file_name": file_name,
        "sha256": sha256_hash,
        "tampering_detected": tampering_detected,
        "producer_check_passed": meta_result["passed"],
        "pdf_producer": meta_result["producer"],
        "font_outliers": font_outliers,
        "math_audit_passed": math_result["math_passed"],
        "balance_rows": math_result["balance_rows"],
        "annotated_pages": [annotated_png_data_url],
        "risk_score": risk_score,
        "verdict": verdict,
        "reasons": reasons,
        "dominant_font": dominant_font,
        "incremental_edits_detected": inc_result["incremental_edits_detected"],
        "eof_count": inc_result["eof_count"],
        "whiteout_detected": whiteout_detected,
        "account_holder_name": account_holder_name,
        "cashflow_analysis": cashflow_analysis,
        "raw_metadata": raw_metadata,
        "fonts_detected": fonts_detected,
        "page_count": len(doc),
        "parsed_row_count": len(math_result.get("balance_rows", [])),
    }
