"""Running-balance math auditing engine for bank statements."""

import io
import re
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


def extract_table_rows_pdfplumber(pdf_bytes: bytes) -> List[Dict[str, Any]]:
    """
    Extract tabular rows and cell bounding boxes using pdfplumber.
    Gracefully handles multi-line wrapped transaction descriptions.
    """
    extracted_rows: List[Dict[str, Any]] = []
    with pdfplumber.open(io.BytesIO(pdf_bytes)) as pdf:
        for page_idx, page in enumerate(pdf.pages):
            tables = page.find_tables()
            for table in tables:
                table_data = table.extract()
                if not table_data or len(table_data) < 2:
                    continue

                # Identify header indices
                header = [_clean_str(c).lower() for c in table_data[0]]
                date_col = next((i for i, h in enumerate(header) if "date" in h), None)
                desc_col = next(
                    (i for i, h in enumerate(header) if "desc" in h or "particular" in h or "detail" in h),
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
                bal_col = next((i for i, h in enumerate(header) if "bal" in h), None)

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
                    # If this line has no balance and no date, but has description text, append to prior row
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
    return extracted_rows


def extract_table_rows_fitz_fallback(pdf_bytes: bytes) -> List[Dict[str, Any]]:
    """Fallback row extractor using PyMuPDF text block parsing."""
    doc = fitz.open(stream=pdf_bytes, filetype="pdf")
    extracted_rows: List[Dict[str, Any]] = []

    # Regex matching rows like: 2026-10-01 Description ... 1000.00 5000.00
    date_regex = re.compile(r"^\d{4}-\d{2}-\d{2}|^\d{2}/\d{2}/\d{4}|^\d{2}-\w{3}-\d{4}")

    for page_idx, page in enumerate(doc):
        blocks = page.get_text("blocks")  # (x0, y0, x1, y1, text, block_no, block_type)
        for b in blocks:
            if len(b) < 5 or b[5] != 0:
                continue
            text = b[4].strip()
            lines = text.split("\n")
            for line in lines:
                parts = line.split()
                if not parts:
                    continue

                if len(parts) >= 4 and date_regex.match(parts[0]):
                    numbers = []
                    desc_parts = []
                    for p in parts[1:]:
                        parsed = _parse_currency(p)
                        if parsed is not None:
                            numbers.append(parsed)
                        else:
                            desc_parts.append(p)
                    if numbers:
                        bal_val = numbers[-1]
                        debit_val = None
                        credit_val = None
                        if len(numbers) >= 2:
                            amount_val = numbers[-2]
                            desc_lower = " ".join(desc_parts).lower()
                            if "cr" in desc_lower or "salary" in desc_lower or "deposit" in desc_lower:
                                credit_val = amount_val
                            else:
                                debit_val = amount_val

                        extracted_rows.append({
                            "page": page_idx + 1,
                            "date": parts[0],
                            "description": " ".join(desc_parts),
                            "debit": debit_val,
                            "credit": credit_val,
                            "balance": bal_val,
                            "bbox": [round(b[0], 2), round(b[1], 2), round(b[2], 2), round(b[3], 2)],
                        })
                elif extracted_rows and not date_regex.match(parts[0]):
                    # Multi-line wrapped description text
                    non_nums = [p for p in parts if _parse_currency(p) is None]
                    if non_nums:
                        extracted_rows[-1]["description"] += " " + " ".join(non_nums)

    return extracted_rows


def audit_running_balance(pdf_bytes: bytes) -> Dict[str, Any]:
    """
    Audit running balance math across bank statement rows.
    Returns audit summary and row-by-row items matching BalanceAuditRow schema.
    """
    rows = extract_table_rows_pdfplumber(pdf_bytes)
    if not rows:
        rows = extract_table_rows_fitz_fallback(pdf_bytes)

    if not rows:
        return {
            "total_rows": 0,
            "failed_rows": 0,
            "max_discrepancy": 0.0,
            "math_passed": True,
            "balance_rows": [],
            "flagged_bboxes": [],
        }

    audit_rows: List[Dict[str, Any]] = []
    failed_rows = 0
    max_discrepancy = 0.0
    flagged_bboxes: List[Dict[str, Any]] = []

    # First row is typically opening balance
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

        # Determine transaction type and amount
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
                flagged_bboxes.append({
                    "page": row["page"],
                    "bbox": row["bbox"],
                    "type": "MATH BREAK",
                    "label": f"MATH BREAK (Err: INR {discrepancy:,.2f})",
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

        # Update running balance for next row
        prev_balance = stated_balance

    return {
        "total_rows": len(audit_rows),
        "failed_rows": failed_rows,
        "max_discrepancy": round(max_discrepancy, 2),
        "math_passed": failed_rows == 0,
        "balance_rows": audit_rows,
        "flagged_bboxes": flagged_bboxes,
    }
