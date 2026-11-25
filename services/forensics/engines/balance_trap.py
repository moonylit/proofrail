"""Running-balance math auditing engine for bank statements."""

import io
import re
from datetime import datetime
from typing import Any, Dict, List, Optional, Tuple

import fitz  # PyMuPDF
import pdfplumber


def _parse_currency(val: Any) -> Optional[float]:
    """
    Parse a currency string into a clean float value.
    Supports standard and Indian comma grouping (e.g. 1,42,000.00 or 142,000.00),
    optional INR/Rs./$ prefixes, and trailing or leading Cr/Dr indicators.
    """
    if val is None:
        return None
    s = str(val).strip()
    if not s or s == "-" or s.lower() == "nil":
        return None

    # Check for Dr (debit) indicator
    is_dr = bool(re.search(r"\bdr\b", s, re.IGNORECASE))

    # Strip currency words and symbols
    s = re.sub(r"(?i)\b(inr|rs\.?|cr|dr)\b", "", s)
    s = s.replace("₹", "").replace("$", "").replace(",", "").strip()

    # Extract numeric portion
    match = re.search(r"[-+]?\d+(?:\.\d+)?", s)
    if not match:
        return None
    try:
        num = round(float(match.group()), 2)
        return -abs(num) if is_dr and num > 0 else num
    except ValueError:
        return None


def _clean_str(val: Any) -> str:
    """Normalize string text."""
    if val is None:
        return ""
    return re.sub(r"\s+", " ", str(val)).strip()


def _try_parse_date(val: str) -> Optional[datetime]:
    """Try parsing common statement date formats."""
    s = val.strip()
    formats = [
        "%d/%m/%Y", "%d-%m-%Y", "%d/%m/%y", "%d-%m-%y",
        "%Y-%m-%d", "%Y/%m/%d",
        "%d %b %Y", "%d-%b-%Y", "%d %B %Y", "%d-%B-%Y",
        "%b %d, %Y", "%b %d %Y",
    ]
    for fmt in formats:
        try:
            return datetime.strptime(s, fmt)
        except Exception:
            continue
    return None


def extract_table_rows_pdfplumber(pdf_bytes: bytes, password: Optional[str] = None) -> List[Dict[str, Any]]:
    """
    Extract tabular rows and cell bounding boxes using pdfplumber.
    Gracefully handles multi-line wrapped transaction descriptions.
    """
    extracted_rows: List[Dict[str, Any]] = []
    try:
        with pdfplumber.open(io.BytesIO(pdf_bytes), password=password) as pdf:
            for page_idx, page in enumerate(pdf.pages):
                tables = page.find_tables()
                for table in tables:
                    table_data = table.extract()
                    if not table_data or len(table_data) < 2:
                        continue

                    # Identify header indices
                    header = [_clean_str(c).lower() for c in table_data[0]]
                    date_col = next(
                        (i for i, h in enumerate(header) if any(k in h for k in ["txn date", "trans date", "value date", "posting date", "date"])),
                        None,
                    )
                    desc_col = next(
                        (i for i, h in enumerate(header) if any(k in h for k in ["particular", "narration", "desc", "detail", "remark"])),
                        None,
                    )
                    debit_col = next(
                        (i for i, h in enumerate(header) if "debit" in h or bool(re.search(r"\bdr\b", h)) or "withdrawal" in h),
                        None,
                    )
                    credit_col = next(
                        (i for i, h in enumerate(header) if "credit" in h or bool(re.search(r"\bcr\b", h)) or "deposit" in h),
                        None,
                    )
                    bal_col = next(
                        (i for i, h in enumerate(header) if any(k in h for k in ["balance", "bal", "closing"])),
                        None,
                    )

                    # Fallback if 5 standard columns: Date, Description, Debit, Credit, Balance
                    if len(header) == 5:
                        if date_col is None:
                            date_col = 0
                        if desc_col is None:
                            desc_col = 1
                        if debit_col is None:
                            debit_col = 2
                        if credit_col is None:
                            credit_col = 3
                        if bal_col is None:
                            bal_col = 4

                    if bal_col is None:
                        continue

                    # Table rows with bounding box computation
                    rows_cells = table.rows
                    for row_idx in range(1, len(table_data)):
                        row = table_data[row_idx]
                        if not row or len(row) <= bal_col:
                            continue

                        bal_val = _parse_currency(row[bal_col])
                        desc_val = _clean_str(row[desc_col]) if desc_col is not None and desc_col < len(row) else ""
                        date_val = _clean_str(row[date_col]) if date_col is not None and date_col < len(row) else ""

                        # Multi-line description continuation:
                        if bal_val is None and not date_val and desc_val and extracted_rows:
                            extracted_rows[-1]["description"] += " " + desc_val
                            continue

                        if bal_val is None:
                            continue

                        debit_val = _parse_currency(row[debit_col]) if debit_col is not None and debit_col < len(row) else None
                        credit_val = _parse_currency(row[credit_col]) if credit_col is not None and credit_col < len(row) else None

                        # Row bbox from cells
                        row_bbox = None
                        if row_idx < len(rows_cells):
                            cell_objs = rows_cells[row_idx].cells
                            valid_cells = [c for c in cell_objs if c is not None]
                            if valid_cells:
                                x0 = min(c[0] for c in valid_cells)
                                y0 = min(c[1] for c in valid_cells)
                                x1 = max(c[2] for c in valid_cells)
                                y1 = max(c[3] for c in valid_cells)
                                row_bbox = [round(x0, 2), round(y0, 2), round(x1, 2), round(y1, 2)]

                        extracted_rows.append({
                            "page": page_idx + 1,
                            "date": date_val,
                            "description": desc_val,
                            "debit": debit_val,
                            "credit": credit_val,
                            "balance": bal_val,
                            "bbox": row_bbox,
                        })
    except Exception:
        pass
    return extracted_rows


def extract_table_rows_fitz_tables(doc: fitz.Document) -> List[Dict[str, Any]]:
    """
    Extract structured table rows using PyMuPDF's built-in table detection.
    """
    extracted_rows: List[Dict[str, Any]] = []
    try:
        for page_idx, page in enumerate(doc):
            tabs = page.find_tables()
            if not tabs or not tabs.tables:
                continue
            for tab in tabs.tables:
                data = tab.extract()
                if not data or len(data) < 2:
                    continue

                header = [_clean_str(c).lower() for c in data[0]]
                date_col = next(
                    (i for i, h in enumerate(header) if any(k in h for k in ["txn date", "trans date", "value date", "posting date", "date"])),
                    None,
                )
                desc_col = next(
                    (i for i, h in enumerate(header) if any(k in h for k in ["particular", "narration", "desc", "detail", "remark"])),
                    None,
                )
                debit_col = next(
                    (i for i, h in enumerate(header) if "debit" in h or bool(re.search(r"\bdr\b", h)) or "withdrawal" in h),
                    None,
                )
                credit_col = next(
                    (i for i, h in enumerate(header) if "credit" in h or bool(re.search(r"\bcr\b", h)) or "deposit" in h),
                    None,
                )
                bal_col = next(
                    (i for i, h in enumerate(header) if any(k in h for k in ["balance", "bal", "closing"])),
                    None,
                )

                if bal_col is None:
                    continue

                for r_idx in range(1, len(data)):
                    row = data[r_idx]
                    if not row or len(row) <= bal_col:
                        continue

                    bal_val = _parse_currency(row[bal_col])
                    desc_val = _clean_str(row[desc_col]) if desc_col is not None and desc_col < len(row) else ""
                    date_val = _clean_str(row[date_col]) if date_col is not None and date_col < len(row) else ""

                    if bal_val is None and not date_val and desc_val and extracted_rows:
                        extracted_rows[-1]["description"] += " " + desc_val
                        continue

                    if bal_val is None:
                        continue

                    debit_val = _parse_currency(row[debit_col]) if debit_col is not None and debit_col < len(row) else None
                    credit_val = _parse_currency(row[credit_col]) if credit_col is not None and credit_col < len(row) else None

                    row_bbox = [round(c, 2) for c in tab.bbox] if tab.bbox else None
                    if hasattr(tab, "rows") and r_idx < len(tab.rows):
                        r_obj = tab.rows[r_idx]
                        if hasattr(r_obj, "bbox") and r_obj.bbox:
                            row_bbox = [round(c, 2) for c in r_obj.bbox]

                    extracted_rows.append({
                        "page": page_idx + 1,
                        "date": date_val,
                        "description": desc_val,
                        "debit": debit_val,
                        "credit": credit_val,
                        "balance": bal_val,
                        "bbox": row_bbox,
                    })
    except Exception:
        pass
    return extracted_rows


def extract_table_rows_fitz_fallback(doc: fitz.Document) -> List[Dict[str, Any]]:
    """
    Advanced fallback row extractor for borderless bank statements using Y-coordinate line clustering.
    Identifies date-anchored rows across standard Indian and international banks (SBI, HDFC, ICICI, etc.).
    """
    extracted_rows: List[Dict[str, Any]] = []

    date_pattern = re.compile(
        r"\b(?:"
        r"\d{1,2}[/-]\d{1,2}[/-]\d{2,4}|"
        r"\d{4}[/-]\d{1,2}[/-]\d{1,2}|"
        r"\d{1,2}\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{2,4}|"
        r"\d{1,2}-(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)-\d{2,4}"
        r")\b",
        re.IGNORECASE,
    )

    for page_idx, page in enumerate(doc):
        # Extract word tuples: (x0, y0, x1, y1, word, block_no, line_no, word_no)
        words = page.get_text("words")
        if not words:
            continue

        # Sort words top-to-bottom, then left-to-right
        words_sorted = sorted(words, key=lambda w: (round(w[1] / 4.0), w[0]))

        # Cluster words into horizontal lines within 4.0 pts of vertical alignment
        lines: List[List[Tuple]] = []
        curr_line: List[Tuple] = []
        curr_y = None

        for w in words_sorted:
            y_mid = (w[1] + w[3]) / 2.0
            if curr_y is None or abs(y_mid - curr_y) <= 4.0:
                curr_line.append(w)
                curr_y = y_mid if curr_y is None else (curr_y + y_mid) / 2.0
            else:
                if curr_line:
                    lines.append(sorted(curr_line, key=lambda x: x[0]))
                curr_line = [w]
                curr_y = y_mid
        if curr_line:
            lines.append(sorted(curr_line, key=lambda x: x[0]))

        for line in lines:
            line_text = " ".join(w[4] for w in line).strip()
            date_match = date_pattern.search(line_text)

            if date_match:
                date_str = date_match.group()
                x0 = min(w[0] for w in line)
                y0 = min(w[1] for w in line)
                x1 = max(w[2] for w in line)
                y1 = max(w[3] for w in line)
                row_bbox = [round(x0, 2), round(y0, 2), round(x1, 2), round(y1, 2)]

                # Extract numeric amounts on this line
                numbers_with_pos: List[Tuple[float, float]] = []  # (amount, x_mid)
                desc_words: List[str] = []

                for w in line:
                    word_str = w[4]
                    if word_str in date_str:
                        continue
                    amt = _parse_currency(word_str)
                    if amt is not None:
                        numbers_with_pos.append((amt, (w[0] + w[2]) / 2.0))
                    else:
                        desc_words.append(word_str)

                if numbers_with_pos:
                    # Right-most number is the closing balance
                    bal_val = numbers_with_pos[-1][0]
                    debit_val = None
                    credit_val = None

                    if len(numbers_with_pos) >= 2:
                        amt_val = numbers_with_pos[-2][0]
                        desc_lower = " ".join(desc_words).lower()
                        if "cr" in desc_lower or "deposit" in desc_lower or "salary" in desc_lower or "credit" in desc_lower:
                            credit_val = amt_val
                        else:
                            debit_val = amt_val

                    extracted_rows.append({
                        "page": page_idx + 1,
                        "date": date_str,
                        "description": " ".join(desc_words),
                        "debit": debit_val,
                        "credit": credit_val,
                        "balance": bal_val,
                        "bbox": row_bbox,
                    })
            elif extracted_rows:
                # Narration continuation line
                non_num_words = [w[4] for w in line if _parse_currency(w[4]) is None]
                if non_num_words:
                    extracted_rows[-1]["description"] += " " + " ".join(non_num_words)

    return extracted_rows


def _extract_whiteout_numeric_replacements(doc: fitz.Document) -> List[Dict[str, Any]]:
    """
    Detect numeric spans hidden behind whiteout rectangles or overlapped by a later
    numeric span in PDF drawing order, returning visible replacement values.
    """
    replacements: List[Dict[str, Any]] = []
    for page_idx, page in enumerate(doc):
        spans: List[Dict[str, Any]] = []
        order_idx = 0
        page_dict = page.get_text("dict")
        for block in page_dict.get("blocks", []):
            if block.get("type") != 0:
                continue
            for line in block.get("lines", []):
                for span in line.get("spans", []):
                    text = span.get("text", "").strip()
                    if not text:
                        continue
                    amt = _parse_currency(text)
                    if amt is not None and re.search(r"\d{2,}", text):
                        rect = fitz.Rect(span.get("bbox", [0, 0, 0, 0]))
                        spans.append({
                            "order": order_idx,
                            "text": text,
                            "amount": amt,
                            "rect": rect,
                        })
                    order_idx += 1

        white_rects: List[fitz.Rect] = []
        for dwg in page.get_drawings():
            fill = dwg.get("fill")
            if fill is not None and len(fill) >= 3 and all(c >= 0.98 for c in fill[:3]):
                r = dwg.get("rect")
                if r and 10 <= r.width <= 260 and 5 <= r.height <= 60:
                    white_rects.append(fitz.Rect(r))

        for i in range(len(spans)):
            for j in range(i + 1, len(spans)):
                r1 = spans[i]["rect"]
                r2 = spans[j]["rect"]
                inter = fitz.Rect(r1) & fitz.Rect(r2)
                if inter.is_empty:
                    # Also allow slightly shifted overlay sharing the same whiteout patch
                    shared_patch = any(
                        not (fitz.Rect(wr) & r1).is_empty and not (fitz.Rect(wr) & r2).is_empty
                        for wr in white_rects
                    )
                    if not shared_patch:
                        continue
                else:
                    iou = inter.get_area() / max(r1.get_area() + r2.get_area() - inter.get_area(), 1e-5)
                    if iou < 0.25:
                        continue

                if abs(spans[i]["amount"] - spans[j]["amount"]) > 0.01:
                    replacements.append({
                        "page": page_idx + 1,
                        "rect": fitz.Rect(r1 | r2),
                        "hidden_text": spans[i]["text"],
                        "hidden_val": spans[i]["amount"],
                        "visible_text": spans[j]["text"],
                        "visible_val": spans[j]["amount"],
                    })
    return replacements


def audit_running_balance(pdf_bytes: bytes, password: Optional[str] = None) -> Dict[str, Any]:
    """
    Audit running balance math across bank statement rows.
    Supports both ascending (oldest-first) and descending (newest-first) statement order.
    Uses visible overlaid figures when whiteout cover-ups mask an original cell amount.
    Returns audit summary and row-by-row items matching BalanceAuditRow schema.
    """
    # 1. Try pdfplumber
    rows = extract_table_rows_pdfplumber(pdf_bytes, password=password)

    # 2. Try fitz tables and line clustering
    doc = None
    whiteout_replacements: List[Dict[str, Any]] = []
    try:
        doc = fitz.open(stream=pdf_bytes, filetype="pdf")
        if doc.needs_pass and password:
            doc.authenticate(password)
        whiteout_replacements = _extract_whiteout_numeric_replacements(doc)
        if not rows:
            rows = extract_table_rows_fitz_tables(doc)
        if not rows:
            rows = extract_table_rows_fitz_fallback(doc)
    except Exception:
        pass
    finally:
        if doc:
            doc.close()

    # Apply visible replacement values for any row with a whiteout/stacked number overlay
    if rows and whiteout_replacements:
        for row in rows:
            r_bbox = row.get("bbox")
            if not r_bbox:
                continue
            row_rect = fitz.Rect(r_bbox)
            for rep in whiteout_replacements:
                if rep["page"] != row.get("page"):
                    continue
                inter = fitz.Rect(row_rect) & rep["rect"]
                if inter.is_empty:
                    # Tolerate tiny Y-margin differences on same horizontal row
                    y_overlap = min(row_rect.y1, rep["rect"].y1) - max(row_rect.y0, rep["rect"].y0)
                    if y_overlap <= 1.0:
                        continue
                hidden_v = rep["hidden_val"]
                visible_v = rep["visible_val"]
                if row.get("credit") is not None and abs(row["credit"] - hidden_v) < 0.05:
                    row["credit"] = visible_v
                elif row.get("debit") is not None and abs(row["debit"] - hidden_v) < 0.05:
                    row["debit"] = visible_v
                elif row.get("balance") is not None and abs(row["balance"] - hidden_v) < 0.05:
                    row["balance"] = visible_v
                elif row.get("credit") is None and row.get("debit") is None:
                    desc_l = (row.get("description") or "").lower()
                    if any(k in desc_l for k in ["debit", "withdrawal", "dr", "atm", "paid"]):
                        row["debit"] = visible_v
                    else:
                        row["credit"] = visible_v

    if not rows:
        return {
            "total_rows": 0,
            "failed_rows": 0,
            "max_discrepancy": 0.0,
            "math_passed": True,
            "balance_rows": [],
            "flagged_bboxes": [],
        }

    # Auto-detect statement direction (ascending vs descending)
    is_descending = False
    if len(rows) >= 3:
        # Check date monotonicity
        d0 = _try_parse_date(rows[0].get("date", ""))
        d_last = _try_parse_date(rows[-1].get("date", ""))
        if d0 and d_last and d0 > d_last:
            is_descending = True
        else:
            # Check balance formula consistency in both directions on first 3 transactions
            asc_errors = 0
            desc_errors = 0
            for i in range(1, min(4, len(rows))):
                prev_b = rows[i - 1]["balance"]
                curr_b = rows[i]["balance"]
                cr = rows[i]["credit"] or 0.0
                dr = rows[i]["debit"] or 0.0

                # Ascending test: curr = prev + cr - dr
                expected_asc = round(prev_b + cr - dr, 2)
                if abs(expected_asc - curr_b) > 0.05:
                    asc_errors += 1

                # Descending test: prev = curr + cr_prev - dr_prev (curr was before prev in time)
                cr_prev = rows[i - 1]["credit"] or 0.0
                dr_prev = rows[i - 1]["debit"] or 0.0
                expected_desc = round(curr_b + cr_prev - dr_prev, 2)
                if abs(expected_desc - prev_b) > 0.05:
                    desc_errors += 1

            if desc_errors < asc_errors and desc_errors == 0:
                is_descending = True

    # Audit rows
    audit_rows: List[Dict[str, Any]] = []
    failed_rows = 0
    max_discrepancy = 0.0
    flagged_bboxes: List[Dict[str, Any]] = []

    if not is_descending:
        # Standard ascending order: row 0 is opening balance
        prev_balance = rows[0]["balance"]
        opening_row: Dict[str, Any] = {
            "row_index": 0,
            "date": rows[0]["date"],
            "description": rows[0]["description"] or "OPENING BALANCE",
            "amount": 0.0,
            "transaction_type": "CREDIT",
            "previous_balance": prev_balance,
            "calculated_balance": prev_balance,
            "reported_balance": prev_balance,
            "discrepancy": 0.0,
            "is_math_valid": True,
            "page": rows[0]["page"],
            "bbox": rows[0]["bbox"],
        }
        audit_rows.append(opening_row)

        for idx, row in enumerate(rows[1:], start=1):
            debit = row["debit"] or 0.0
            credit = row["credit"] or 0.0
            stated_balance = row["balance"]

            if credit > 0:
                tx_type = "CREDIT"
                amount = credit
                expected_balance = round(prev_balance + credit, 2)
            elif debit > 0:
                tx_type = "DEBIT"
                amount = debit
                expected_balance = round(prev_balance - debit, 2)
            else:
                delta = round(stated_balance - prev_balance, 2)
                if delta >= 0:
                    tx_type = "CREDIT"
                    amount = delta
                    expected_balance = round(prev_balance + delta, 2)
                else:
                    tx_type = "DEBIT"
                    amount = abs(delta)
                    expected_balance = round(prev_balance - abs(delta), 2)

            discrepancy = round(abs(expected_balance - stated_balance), 2)
            is_valid = discrepancy <= 0.05

            if not is_valid:
                failed_rows += 1
                if discrepancy > max_discrepancy:
                    max_discrepancy = discrepancy
                if row.get("bbox"):
                    op_word = "Credit" if tx_type == "CREDIT" else "Debit"
                    detail_msg = (
                        f"Row {idx + 1}: Opening {prev_balance:,.2f} + {op_word} {amount:,.2f} "
                        f"should equal {expected_balance:,.2f}, but statement shows {stated_balance:,.2f} "
                        f"(off by {discrepancy:,.2f})."
                    )
                    flagged_bboxes.append({
                        "page": row["page"],
                        "bbox": row["bbox"],
                        "type": "MATH ERROR",
                        "label": f"MATH ERROR (Off by INR {discrepancy:,.2f})",
                        "detail": detail_msg,
                    })

            audit_rows.append({
                "row_index": idx,
                "date": row["date"],
                "description": row["description"],
                "amount": amount,
                "transaction_type": tx_type,
                "previous_balance": prev_balance,
                "calculated_balance": expected_balance,
                "reported_balance": stated_balance,
                "discrepancy": discrepancy,
                "is_math_valid": is_valid,
                "page": row["page"],
                "bbox": row["bbox"],
            })

            prev_balance = stated_balance
    else:
        # Descending order (newest row 0 to oldest row N-1)
        # Chronologically, transaction at row i happened after transaction at row i+1
        n = len(rows)
        # Audit backwards from oldest row N-1 to row 0
        running_bal = rows[-1]["balance"]
        temp_audited: List[Dict[str, Any]] = [None] * n

        temp_audited[-1] = {
            "row_index": n - 1,
            "date": rows[-1]["date"],
            "description": rows[-1]["description"] or "OPENING BALANCE",
            "amount": 0.0,
            "transaction_type": "CREDIT",
            "previous_balance": running_bal,
            "calculated_balance": running_bal,
            "reported_balance": running_bal,
            "discrepancy": 0.0,
            "is_math_valid": True,
            "page": rows[-1]["page"],
            "bbox": rows[-1]["bbox"],
        }

        for idx in range(n - 2, -1, -1):
            row = rows[idx]
            debit = row["debit"] or 0.0
            credit = row["credit"] or 0.0
            stated_balance = row["balance"]

            if credit > 0:
                tx_type = "CREDIT"
                amount = credit
                expected_balance = round(running_bal + credit, 2)
            elif debit > 0:
                tx_type = "DEBIT"
                amount = debit
                expected_balance = round(running_bal - debit, 2)
            else:
                delta = round(stated_balance - running_bal, 2)
                if delta >= 0:
                    tx_type = "CREDIT"
                    amount = delta
                    expected_balance = round(running_bal + delta, 2)
                else:
                    tx_type = "DEBIT"
                    amount = abs(delta)
                    expected_balance = round(running_bal - abs(delta), 2)

            discrepancy = round(abs(expected_balance - stated_balance), 2)
            is_valid = discrepancy <= 0.05

            if not is_valid:
                failed_rows += 1
                if discrepancy > max_discrepancy:
                    max_discrepancy = discrepancy
                if row.get("bbox"):
                    op_word = "Credit" if tx_type == "CREDIT" else "Debit"
                    detail_msg = (
                        f"Row {idx + 1}: Opening {running_bal:,.2f} + {op_word} {amount:,.2f} "
                        f"should equal {expected_balance:,.2f}, but statement shows {stated_balance:,.2f} "
                        f"(off by {discrepancy:,.2f})."
                    )
                    flagged_bboxes.append({
                        "page": row["page"],
                        "bbox": row["bbox"],
                        "type": "MATH ERROR",
                        "label": f"MATH ERROR (Off by INR {discrepancy:,.2f})",
                        "detail": detail_msg,
                    })

            temp_audited[idx] = {
                "row_index": idx,
                "date": row["date"],
                "description": row["description"],
                "amount": amount,
                "transaction_type": tx_type,
                "previous_balance": running_bal,
                "calculated_balance": expected_balance,
                "reported_balance": stated_balance,
                "discrepancy": discrepancy,
                "is_math_valid": is_valid,
                "page": row["page"],
                "bbox": row["bbox"],
            }
            running_bal = stated_balance

        audit_rows = temp_audited

    return {
        "total_rows": len(audit_rows),
        "failed_rows": failed_rows,
        "max_discrepancy": round(max_discrepancy, 2),
        "math_passed": failed_rows == 0,
        "balance_rows": audit_rows,
        "flagged_bboxes": flagged_bboxes,
    }

