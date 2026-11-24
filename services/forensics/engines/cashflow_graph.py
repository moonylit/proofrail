"""Pure-Python deterministic transaction graph and circular cashflow analysis engine."""

import re
from datetime import date, datetime
from typing import Any, Dict, List, Optional, Set, Tuple


def _parse_txn_date(date_str: Any) -> Optional[date]:
    """Parse common Indian bank statement date formats into a date object."""
    if not date_str:
        return None
    s = str(date_str).strip()
    formats = [
        "%Y-%m-%d",
        "%d-%m-%Y",
        "%d/%m/%Y",
        "%d-%b-%Y",
        "%d-%B-%Y",
        "%d %b %Y",
        "%d %B %Y",
        "%Y/%m/%d",
    ]
    for fmt in formats:
        try:
            return datetime.strptime(s, fmt).date()
        except ValueError:
            continue
    return None


def normalize_counterparty(description: str) -> str:
    """
    Extract a normalized counterparty identifier from transaction descriptions.
    Strips banking rail prefixes (UPI/IMPS/NEFT/RTGS), channel suffixes, and ref numbers.
    """
    if not description:
        return "UNKNOWN"

    desc = str(description).strip().upper()

    # Check for self-transfer markers
    self_markers = ["SELF", "OWN A/C", "OWN ACCOUNT", "SELF WALLET", "WALLET", "TRANSFER TO SELF", "OWN ACC"]
    for sm in self_markers:
        if sm in desc:
            return "SELF_TRANSFER"

    # Handle slash-delimited rail format (e.g. UPI/CR/ROHAN ENTERPRISES/88412)
    if "/" in desc:
        parts = [p.strip() for p in desc.split("/") if p.strip()]
        ignore_tokens = {
            "UPI", "IMPS", "NEFT", "RTGS", "ACH", "POS", "NACH", "ATM",
            "CR", "DR", "INW", "OUT", "INWARD", "OUTWARD", "SETTLE", "TRANSFER"
        }
        name_parts = []
        for p in parts:
            if p in ignore_tokens:
                continue
            if re.match(r"^(REF|UTR|TXN|NO|NUM)?\d+[\w\d]*$", p):
                continue
            name_parts.append(p)
        if name_parts:
            return " ".join(name_parts)

    # General cleanup for space-separated descriptions
    desc = re.sub(
        r"^(UPI|IMPS|NEFT|RTGS|ACH|POS|NACH|ATM|INWARD|OUTWARD|DEBIT|CREDIT|TRANSFER)[\s\/\-\:]*",
        "",
        desc,
        flags=re.IGNORECASE,
    )
    desc = re.sub(r"^(CR|DR|INW|OUT|TRANSFER)[\s\/\-\:]*", "", desc, flags=re.IGNORECASE)
    desc = re.sub(r"[\s\/\-\:]+(REF|UTR|TXN|NO|NUM)?\d{3,}[\w\d]*$", "", desc, flags=re.IGNORECASE)
    desc = re.sub(r"[\s\/\-\:]+(SETTLE|TRANSFER)$", "", desc, flags=re.IGNORECASE)
    desc = re.sub(r"[\/\-\:\,\.]+$", "", desc).strip()
    desc = re.sub(r"\s+", " ", desc)

    return desc if len(desc) >= 2 else "UNKNOWN"


def analyze_cashflow_graph(balance_rows: List[Dict[str, Any]]) -> Dict[str, Any]:
    """
    Analyze parsed bank statement rows for circular round-tripping,
    window-dressing near statement close, and salary reversal patterns.
    """
    if not balance_rows or len(balance_rows) < 2:
        return {
            "circular_transfers": [],
            "window_dressing_detected": False,
            "salary_reversal_detected": False,
            "total_inflow": 0.0,
            "total_outflow": 0.0,
            "round_trip_volume": 0.0,
            "round_trip_ratio": 0.0,
            "cashflow_risk_score": 0.0,
            "verdict": "CLEAN",
            "reasons": [],
        }

    # Extract transactions (skip opening balance row 0 if amount is 0)
    txns: List[Dict[str, Any]] = []
    total_inflow = 0.0
    total_outflow = 0.0
    running_balances: List[float] = []

    for idx, row in enumerate(balance_rows):
        amt = float(row.get("amount") or 0.0)
        tx_type = str(row.get("transaction_type") or "").upper()
        bal = float(row.get("reported_balance") or row.get("calculated_balance") or 0.0)
        running_balances.append(bal)

        if idx == 0 and amt == 0.0:
            continue
        if amt <= 0.0:
            continue

        raw_desc = str(row.get("description") or "")
        cp = normalize_counterparty(raw_desc)
        parsed_d = _parse_txn_date(row.get("date"))

        if tx_type == "CREDIT":
            total_inflow += amt
        elif tx_type == "DEBIT":
            total_outflow += amt

        txns.append({
            "row_index": idx,
            "date": parsed_d,
            "date_str": str(row.get("date") or ""),
            "raw_desc": raw_desc,
            "counterparty": cp,
            "amount": amt,
            "type": tx_type,
            "balance": bal,
        })

    # 1. Circular Round-Tripping Detection
    # Match credits and debits to same counterparty within <= 3 days and <= 2% amount tolerance
    circular_transfers: List[Dict[str, Any]] = []
    used_credit_indices: Set[int] = set()
    used_debit_indices: Set[int] = set()
    round_trip_volume = 0.0

    credits = [t for t in txns if t["type"] == "CREDIT"]
    debits = [t for t in txns if t["type"] == "DEBIT"]

    for c in credits:
        if c["row_index"] in used_credit_indices:
            continue
        c_amt = c["amount"]
        c_cp = c["counterparty"]
        c_date = c["date"]

        best_match: Optional[Dict[str, Any]] = None
        min_gap: Optional[int] = None

        for d in debits:
            if d["row_index"] in used_debit_indices:
                continue

            # Counterparty match check
            cp_match = (
                (c_cp == d["counterparty"] and c_cp != "UNKNOWN")
                or (c_cp == "SELF_TRANSFER" and d["counterparty"] == "SELF_TRANSFER")
            )
            if not cp_match:
                continue

            # Amount tolerance check (within 2%)
            d_amt = d["amount"]
            max_amt = max(c_amt, d_amt)
            if max_amt == 0.0:
                continue
            amt_diff_pct = abs(c_amt - d_amt) / max_amt
            if amt_diff_pct > 0.02:
                continue

            # Date gap check (within <= 3 days if dates valid, or within <= 4 rows)
            gap_days = 0
            if c_date and d["date"]:
                gap_days = abs((d["date"] - c_date).days)
                if gap_days > 3:
                    continue
            else:
                row_gap = abs(d["row_index"] - c["row_index"])
                if row_gap > 4:
                    continue
                gap_days = 1

            if min_gap is None or gap_days < min_gap:
                min_gap = gap_days
                best_match = d

        if best_match is not None and min_gap is not None:
            used_credit_indices.add(c["row_index"])
            used_debit_indices.add(best_match["row_index"])

            rt_val = c_amt
            round_trip_volume += rt_val

            circular_transfers.append({
                "counterparty": c_cp,
                "credit_date": c["date_str"],
                "debit_date": best_match["date_str"],
                "credit_amount": round(c_amt, 2),
                "debit_amount": round(best_match["amount"], 2),
                "gap_days": min_gap,
                "note": f"Inflow of INR {c_amt:,.2f} returned via INR {best_match['amount']:,.2f} to {c_cp} within {min_gap} day(s)",
            })

    # 2. Window-Dressing Detection
    # Detect large credits in final 3 days that artificially inflate closing balance >= 2.5x median balance
    window_dressing_detected = False
    reasons: List[str] = []

    valid_dates = [t["date"] for t in txns if t["date"] is not None]
    if valid_dates and running_balances:
        end_date = max(valid_dates)
        sorted_balances = sorted(running_balances)
        median_balance = sorted_balances[len(sorted_balances) // 2]

        for t in txns:
            if t["type"] == "CREDIT" and t["date"] is not None:
                days_to_end = (end_date - t["date"]).days
                if 0 <= days_to_end <= 3:
                    # Inflow creates >= 2.5x jump over median balance
                    if median_balance > 0 and (t["amount"] >= 2.5 * median_balance) and t["amount"] >= 30000.0:
                        window_dressing_detected = True
                        reasons.append(
                            f"Window-dressing inflow of INR {t['amount']:,.2f} on {t['date_str']} ({days_to_end} day(s) before statement close) "
                            f"causes {t['amount'] / median_balance:.1f}x jump over median balance (INR {median_balance:,.2f})"
                        )

    # 3. Salary Reversal Detection
    # Detect transactions with SALARY / PAYROLL that are debited out >= 85% to single counterparty within <= 1 day
    salary_reversal_detected = False
    for c in credits:
        desc_upper = c["raw_desc"].upper()
        if "SALARY" in desc_upper or "PAYROLL" in desc_upper:
            salary_amt = c["amount"]
            c_date = c["date"]

            for d in debits:
                d_amt = d["amount"]
                if d_amt >= 0.85 * salary_amt:
                    gap_days = None
                    if c_date and d["date"]:
                        gap_days = (d["date"] - c_date).days
                    elif abs(d["row_index"] - c["row_index"]) <= 2:
                        gap_days = 0

                    if gap_days is not None and 0 <= gap_days <= 1:
                        salary_reversal_detected = True
                        reasons.append(
                            f"Salary reversal anomaly: Salary credit of INR {salary_amt:,.2f} on {c['date_str']} "
                            f"was {d_amt / salary_amt * 100:.1f}% debited out (INR {d_amt:,.2f}) to {d['counterparty']} on {d['date_str']}"
                        )
                        break

    # Calculate Metrics
    total_inflow = round(total_inflow, 2)
    total_outflow = round(total_outflow, 2)
    round_trip_volume = round(round_trip_volume, 2)
    round_trip_ratio = round(round_trip_volume / max(total_inflow, 1.0), 3)

    for ct in circular_transfers:
        reasons.append(ct["note"])

    # Score and Verdict
    # CIRCULAR_FRAUD: 2+ circular transfer pairs or >= 35% round-trip ratio
    # SUSPICIOUS: 1 circular pair, window dressing, or salary reversal
    # CLEAN: zero circular pairs, clean natural distribution
    if len(circular_transfers) >= 2 or round_trip_ratio >= 0.35:
        verdict = "CIRCULAR_FRAUD"
        cashflow_risk_score = min(round(50.0 + len(circular_transfers) * 15.0 + round_trip_ratio * 30.0, 1), 100.0)
    elif len(circular_transfers) == 1 or window_dressing_detected or salary_reversal_detected:
        verdict = "SUSPICIOUS"
        cashflow_risk_score = 35.0
    else:
        verdict = "CLEAN"
        cashflow_risk_score = 0.0

    return {
        "circular_transfers": circular_transfers,
        "window_dressing_detected": window_dressing_detected,
        "salary_reversal_detected": salary_reversal_detected,
        "total_inflow": total_inflow,
        "total_outflow": total_outflow,
        "round_trip_volume": round_trip_volume,
        "round_trip_ratio": round_trip_ratio,
        "cashflow_risk_score": cashflow_risk_score,
        "verdict": verdict,
        "reasons": reasons,
    }
