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


BANK_STATEMENT_KEYWORDS = [
    "opening balance",
    "closing balance",
    "account",
    "statement",
    "balance",
    "ifsc",
    "branch",
    "debit",
    "credit",
    "withdrawal",
    "deposit",
    "txn",
    "transaction",
    "bank",
    "upi",
    "neft",
    "rtgs",
    "imps",
    "cheque",
    "inr",
    "cr",
    "dr",
]


def validate_bank_statement_document(doc: fitz.Document, parsed_row_count: int) -> Dict[str, Any]:
    """
    Validate whether an uploaded PDF is an actual digital bank statement rather than
    unrelated slides/notes/resumes or an image-only scan with zero selectable text.
    """
    max_pages = min(len(doc), 5)
    text_chunks: List[str] = []
    for idx in range(max_pages):
        text_chunks.append(doc[idx].get_text("text") or "")

    full_text = "\n".join(text_chunks)
    total_text_chars = len(re.sub(r"\s+", "", full_text))
    lower_text = full_text.lower()

    matched_keywords: List[str] = []
    for kw in BANK_STATEMENT_KEYWORDS:
        pattern = r"\b" + re.escape(kw) + r"\b"
        if re.search(pattern, lower_text):
            matched_keywords.append(kw)

    bank_keyword_hits = len(matched_keywords)

    # 3-case document classification
    if parsed_row_count >= 1 or bank_keyword_hits >= 4:
        is_valid = True
        issue = None
    elif total_text_chars < 40 and parsed_row_count == 0:
        is_valid = False
        issue = "SCANNED_IMAGE_ONLY"
    else:
        is_valid = False
        issue = "NOT_A_BANK_STATEMENT"

    return {
        "is_valid_bank_statement": is_valid,
        "document_type_issue": issue,
        "total_text_chars": total_text_chars,
        "bank_keyword_hits": bank_keyword_hits,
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
        seen_boxes: set = set()
        for dwg in drawings:
            fill = dwg.get("fill")
            if fill is not None and len(fill) >= 3:
                # White or near pure white fill (e.g. >= 0.98), localized patch (not a full-width table banner)
                is_white = all(c >= 0.98 for c in fill[:3])
                if is_white:
                    orig_dwg_rect = dwg.get("rect")
                    if orig_dwg_rect and 10 <= orig_dwg_rect.width <= 250 and 5 <= orig_dwg_rect.height <= 60:
                        overlapping_spans = []
                        for ts in text_spans:
                            intersect = fitz.Rect(orig_dwg_rect) & fitz.Rect(ts["rect"])
                            if not intersect.is_empty and intersect.get_area() > 0.3 * ts["rect"].get_area():
                                overlapping_spans.append(ts)
                        if overlapping_spans:
                            key = (page_idx + 1, round(float(orig_dwg_rect.x0), 1), round(float(orig_dwg_rect.y0), 1))
                            seen_boxes.add(key)
                            hidden_txt = overlapping_spans[0]["text"]
                            visible_txt = overlapping_spans[-1]["text"] if len(overlapping_spans) > 1 else ""
                            detail_msg = (
                                f'New text "{visible_txt}" was pasted on top of an opaque white rectangle hiding original content "{hidden_txt}".'
                                if visible_txt and visible_txt != hidden_txt
                                else f'Opaque white rectangle covers numeric text "{hidden_txt}" on page {page_idx + 1}.'
                            )
                            whiteout_bboxes.append({
                                "page": page_idx + 1,
                                "bbox": [round(float(c), 2) for c in orig_dwg_rect],
                                "type": "WHITEOUT",
                                "label": f'Whiteout over "{hidden_txt}"' if not visible_txt or visible_txt == hidden_txt else f'Whiteout: "{visible_txt}" over "{hidden_txt}"',
                                "detail": detail_msg,
                                "hidden_text": hidden_txt,
                                "visible_text": visible_txt,
                            })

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
                        key = (page_idx + 1, round(float(union_rect.x0), 1), round(float(union_rect.y0), 1))
                        if any(abs(key[1] - k[1]) < 6 and abs(key[2] - k[2]) < 6 and k[0] == key[0] for k in seen_boxes):
                            continue
                        seen_boxes.add(key)
                        whiteout_bboxes.append({
                            "page": page_idx + 1,
                            "bbox": [round(float(c), 2) for c in union_rect],
                            "type": "WHITEOUT",
                            "label": f'Overlaid text: "{text_spans[j]["text"]}" over "{text_spans[i]["text"]}"',
                            "detail": f'New text "{text_spans[j]["text"]}" is stacked directly over "{text_spans[i]["text"]}" on page {page_idx + 1}.',
                            "hidden_text": text_spans[i]["text"],
                            "visible_text": text_spans[j]["text"],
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


def _load_badge_font(size: int = 16) -> ImageFont.ImageFont:
    """Load a crisp bold TrueType font for X-Ray callout badges, with Pillow fallback."""
    candidates = [
        "C:/Windows/Fonts/arialbd.ttf",
        "C:/Windows/Fonts/segoeuib.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    ]
    for path in candidates:
        try:
            return ImageFont.truetype(path, size=size)
        except Exception:
            continue
    try:
        return ImageFont.load_default(size=size)
    except Exception:
        return ImageFont.load_default()


def render_annotated_page_png(
    doc: fitz.Document,
    target_page_idx: int,
    annotations: List[Dict[str, Any]],
    matrix_scale: float = 2.2,
) -> str:
    """
    Render PDF page at high resolution (fitz.Matrix(2.2, 2.2)) and composite
    semi-transparent crimson highlight boxes with numbered callout badges (#1, #2, ...).
    Returns base64 encoded PNG data URI.
    """
    page = doc[target_page_idx]
    pix = page.get_pixmap(matrix=fitz.Matrix(matrix_scale, matrix_scale), alpha=False)
    img_data = pix.tobytes("png")
    base_image = Image.open(io.BytesIO(img_data)).convert("RGBA")
    overlay = Image.new("RGBA", base_image.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    img_w, img_h = base_image.size
    crimson_fill = (220, 38, 38, 42)     # semi-transparent highlight
    crimson_border = (220, 38, 38, 255)  # #DC2626 solid border
    white_color = (255, 255, 255, 255)
    font = _load_badge_font(size=15)

    placed_badges: List[Tuple[int, int, int, int]] = []

    for item in annotations:
        if item.get("page", 1) - 1 != target_page_idx:
            continue
        bbox = item["bbox"]
        x0 = max(2, int(bbox[0] * matrix_scale) - 4)
        y0 = max(2, int(bbox[1] * matrix_scale) - 4)
        x1 = min(img_w - 3, int(bbox[2] * matrix_scale) + 4)
        y1 = min(img_h - 3, int(bbox[3] * matrix_scale) + 4)

        # Semi-transparent fill + crisp 3px crimson border
        draw.rectangle([x0, y0, x1, y1], fill=crimson_fill, outline=crimson_border, width=3)

        ann_id = item.get("id", 1)
        short_tag = item.get("short_tag", item.get("type", "ALERT"))
        badge_text = f"#{ann_id} {short_tag}"

        tb = draw.textbbox((0, 0), badge_text, font=font)
        text_w = tb[2] - tb[0]
        text_h = tb[3] - tb[1]
        pad_x, pad_y = 7, 4
        badge_w = text_w + pad_x * 2
        badge_h = text_h + pad_y * 2

        bx0 = min(max(4, x0), max(4, img_w - badge_w - 4))
        by0 = y0 - badge_h - 4
        if by0 < 4:
            by0 = min(img_h - badge_h - 4, y1 + 4)

        # Avoid overlapping previously placed badge pills
        for _ in range(4):
            bx1 = bx0 + badge_w
            by1 = by0 + badge_h
            collides = any(
                not (bx1 < px0 or bx0 > px1 or by1 < py0 or by0 > py1)
                for (px0, py0, px1, py1) in placed_badges
            )
            if not collides:
                break
            by0 = max(4, by0 - badge_h - 4) if by0 - badge_h - 4 >= 4 else min(img_h - badge_h - 4, by1 + 4)

        bx1 = bx0 + badge_w
        by1 = by0 + badge_h
        placed_badges.append((bx0, by0, bx1, by1))

        draw.rounded_rectangle([bx0, by0, bx1, by1], radius=4, fill=crimson_border)
        draw.text((bx0 + pad_x, by0 + pad_y - 1), badge_text, fill=white_color, font=font)

    composited = Image.alpha_composite(base_image, overlay).convert("RGB")
    buf = io.BytesIO()
    composited.save(buf, format="PNG")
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

    # Consolidate all flagged boxes into numbered annotations for high-res X-Ray rendering
    raw_flags: List[Dict[str, Any]] = []
    for wb in whiteout_bboxes:
        raw_flags.append({
            "page": wb.get("page", 1),
            "bbox": wb["bbox"],
            "type": "WHITEOUT",
            "short_tag": "WHITEOUT",
            "label": wb.get("label", "Whiteout Cover-Up Detected"),
            "detail": wb.get("detail", "Opaque white rectangle covers underlying numeric text."),
        })

    for fo in font_outliers:
        raw_flags.append({
            "page": fo.get("page", 1),
            "bbox": fo["bbox"],
            "type": "FONT_TAMPER",
            "short_tag": "FONT TAMPER",
            "label": f'Font Outlier: "{fo["text"]}" ({fo["font_name"]})',
            "detail": f'Numeric amount "{fo["text"]}" rendered in {fo["font_name"]} ({fo["font_size"]}pt) instead of dominant font {dominant_font}.',
        })

    for mb in math_result.get("flagged_bboxes", []):
        raw_flags.append({
            "page": mb.get("page", 1),
            "bbox": mb["bbox"],
            "type": "MATH_ERROR",
            "short_tag": "MATH ERROR",
            "label": mb.get("label", "Balance Math Mismatch"),
            "detail": mb.get("detail", "Row running balance does not reconcile."),
        })

    annotations: List[Dict[str, Any]] = []
    for idx, item in enumerate(raw_flags, start=1):
        annotations.append({
            "id": idx,
            "type": item["type"],
            "short_tag": item["short_tag"],
            "label": item["label"],
            "detail": item["detail"],
            "page": item["page"],
            "bbox": item["bbox"],
        })

    # Determine which page to render (prefer page with anomalies, else page 0)
    target_page = 0
    if annotations:
        target_page = annotations[0].get("page", 1) - 1
        if target_page >= len(doc):
            target_page = 0

    annotated_png_data_url = render_annotated_page_png(doc, target_page, annotations, matrix_scale=2.2)

    # Cross-document identity, bank statement structure gate & circular cashflow
    account_holder_name = extract_account_holder_from_pdf(effective_bytes)
    balance_rows = math_result.get("balance_rows", [])
    parsed_row_count = len(balance_rows)
    doc_validation = validate_bank_statement_document(doc, parsed_row_count)
    cashflow_analysis = analyze_cashflow_graph(balance_rows)

    # Build authoritative risk signals where sum(points) (capped at 100) == risk_score
    pdf_signals: List[Dict[str, Any]] = []
    reasons: List[str] = []

    if not doc_validation["is_valid_bank_statement"]:
        issue = doc_validation["document_type_issue"]
        if issue == "NOT_A_BANK_STATEMENT":
            title = "Invalid Document Type — Not a Bank Statement"
            detail = (
                "No bank statement headers, account fields, or transaction ledger rows were detected "
                "in this PDF (0 transactions found)."
            )
            pdf_signals.append({
                "code": "INVALID_DOCUMENT_TYPE",
                "title": title,
                "detail": detail,
                "points": 85.0,
                "severity": "block",
            })
            reasons.append(f"{title}: {detail}")
        elif issue == "SCANNED_IMAGE_ONLY":
            title = "Unverifiable Scanned / Image-Only PDF"
            detail = (
                "This PDF contains no selectable text layer. Only original digital bank statements "
                "can be verified automatically."
            )
            pdf_signals.append({
                "code": "SCANNED_IMAGE_ONLY",
                "title": title,
                "detail": detail,
                "points": 45.0,
                "severity": "flag",
            })
            reasons.append(f"{title}: {detail}")

    if not meta_result["passed"]:
        creator = raw_metadata.get("creator", "None")
        producer = meta_result["producer"]
        tool_desc = f"{producer} ({creator})" if creator != "None" else producer
        pdf_signals.append({
            "code": "SUSPICIOUS_PDF_PRODUCER",
            "title": "Editing Software Fingerprint",
            "detail": f"Statement metadata indicates editing software: {tool_desc}.",
            "points": 20.0,
            "severity": "flag",
        })
        reasons.extend(meta_result["flags"])

    if font_outliers:
        font_pts = round(min(len(font_outliers) * 25.0, 45.0), 1)
        first = font_outliers[0]
        font_detail = (
            f'Text "{first["text"]}" on page {first["page"]} uses mismatched font '
            f'{first["font_name"]} ({first["font_size"]}pt) instead of dominant font {dominant_font}.'
        )
        pdf_signals.append({
            "code": "FONT_OUTLIER",
            "title": f"Font Substitution Detected ({len(font_outliers)} span(s))",
            "detail": font_detail,
            "points": font_pts,
            "severity": "flag",
        })
        reasons.append(f"Detected {len(font_outliers)} numeric font outlier(s) differing from {dominant_font}")

    if not math_result["math_passed"]:
        first_math_detail = next(
            (mb["detail"] for mb in math_result.get("flagged_bboxes", []) if mb.get("detail")),
            f"Running balance arithmetic failed on {math_result['failed_rows']} row(s).",
        )
        pdf_signals.append({
            "code": "MATH_VIOLATION",
            "title": f"Running Balance Math Failed ({math_result['failed_rows']} row(s))",
            "detail": first_math_detail,
            "points": 50.0,
            "severity": "block",
        })
        reasons.append(
            f"Balance math audit failed on {math_result['failed_rows']} row(s) (Max discrepancy: INR {math_result['max_discrepancy']:,.2f})"
        )
        for mb in math_result.get("flagged_bboxes", [])[:3]:
            if mb.get("detail"):
                reasons.append(mb["detail"])

    if inc_result["incremental_edits_detected"]:
        pdf_signals.append({
            "code": "INCREMENTAL_REVISION",
            "title": "Incremental PDF Edit Detected",
            "detail": f"File contains {inc_result['eof_count']} save revisions (%%EOF markers), typical of post-export tampering.",
            "points": 25.0,
            "severity": "block",
        })
        reasons.extend(inc_result["flags"])

    if whiteout_detected:
        first_detail = whiteout_bboxes[0].get("detail", "") if whiteout_bboxes else ""
        first_page = whiteout_bboxes[0].get("page", 1) if whiteout_bboxes else 1
        pdf_signals.append({
            "code": "WHITEOUT_DETECTED",
            "title": f"Whiteout Cover-Up Detected (Page {first_page})",
            "detail": first_detail or f"Opaque white rectangle covers underlying numeric text ({len(whiteout_bboxes)} layer(s)).",
            "points": 35.0,
            "severity": "block",
        })
        reasons.append(
            f"Whiteout / hidden text layer detected covering numeric values ({len(whiteout_bboxes)} layers). {first_detail}".strip()
        )

    if cashflow_analysis["verdict"] == "CIRCULAR_FRAUD":
        cf_reasons = cashflow_analysis.get("reasons", [])
        pdf_signals.append({
            "code": "CIRCULAR_CASHFLOW_FRAUD",
            "title": "Circular Round-Tripping Fraud Detected",
            "detail": cf_reasons[0] if cf_reasons else "Circular transfers artificially inflate account activity.",
            "points": 45.0,
            "severity": "block",
        })
        reasons.extend(cf_reasons)
    elif cashflow_analysis["verdict"] == "SUSPICIOUS":
        cf_reasons = cashflow_analysis.get("reasons", [])
        pdf_signals.append({
            "code": "SUSPICIOUS_CASHFLOW_ANOMALY",
            "title": "Suspicious Cashflow Pattern",
            "detail": cf_reasons[0] if cf_reasons else "Unusual round-number or end-of-month balance inflation.",
            "points": 25.0,
            "severity": "flag",
        })
        reasons.extend(cf_reasons)

    risk_score = min(round(sum(sig["points"] for sig in pdf_signals), 1), 100.0)

    # Determine verdict
    has_tampering = (
        not math_result["math_passed"]
        or len(font_outliers) > 0
        or inc_result["incremental_edits_detected"]
        or whiteout_detected
        or cashflow_analysis["verdict"] == "CIRCULAR_FRAUD"
        or doc_validation["document_type_issue"] == "NOT_A_BANK_STATEMENT"
    )

    if doc_validation["document_type_issue"] == "NOT_A_BANK_STATEMENT" or risk_score >= 60.0 or has_tampering:
        verdict = "BLOCK"
        tampering_detected = True
    elif (
        doc_validation["document_type_issue"] == "SCANNED_IMAGE_ONLY"
        or risk_score >= 20.0
        or not meta_result["passed"]
        or cashflow_analysis["verdict"] == "SUSPICIOUS"
    ):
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
        "is_valid_bank_statement": doc_validation["is_valid_bank_statement"],
        "document_type_issue": doc_validation["document_type_issue"],
        "total_text_chars": doc_validation["total_text_chars"],
        "bank_keyword_hits": doc_validation["bank_keyword_hits"],
        "pdf_signals": pdf_signals,
        "producer_check_passed": meta_result["passed"],
        "pdf_producer": meta_result["producer"],
        "font_outliers": font_outliers,
        "math_audit_passed": math_result["math_passed"],
        "failed_rows": math_result["failed_rows"],
        "balance_rows": balance_rows,
        "annotated_pages": [annotated_png_data_url],
        "annotations": annotations,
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
        "parsed_row_count": parsed_row_count,
    }
