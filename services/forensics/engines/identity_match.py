"""Cross-document identity consistency engine comparing non-PII account holder names."""

import difflib
import re
from typing import Any, Dict, List, Optional, Tuple

import fitz  # PyMuPDF

HONORIFICS = {
    "mr",
    "ms",
    "mrs",
    "dr",
    "prof",
    "shri",
    "shree",
    "smt",
    "kumar",
    "kumari",
    "md",
    "capt",
    "major",
}


def normalize_name(name: Optional[str]) -> str:
    """Normalize a person's name by lowercasing, stripping honorifics, and removing punctuation."""
    if not name:
        return ""
    s = str(name).strip().lower()
    # Remove punctuation
    s = re.sub(r"[^a-z0-9\s]", " ", s)
    tokens = s.split()
    # Filter out honorifics
    filtered = [t for t in tokens if t not in HONORIFICS]
    return " ".join(filtered)


def extract_account_holder_from_pdf(pdf_bytes: bytes) -> Optional[str]:
    """
    Extract account holder / customer name from PDF statement header or metadata.
    Does not log or store any sensitive government ID numbers.
    """
    try:
        doc = fitz.open(stream=pdf_bytes, filetype="pdf")
    except Exception:
        return None

    extracted_name: Optional[str] = None

    # 1. Search text on page 0
    if len(doc) > 0:
        page0_text = doc[0].get_text("text")

        patterns = [
            r"(?i)(?:account\s+holder|customer\s+name|account\s+name|holder\s+name)\s*[:\-]\s*([A-Za-z\s\.\,\'\-]+)",
            r"(?i)\bName\s*[:\-]\s*([A-Za-z\s\.\,\'\-]+)",
        ]

        for pat in patterns:
            match = re.search(pat, page0_text)
            if match:
                raw_name = match.group(1).strip()
                # Split off any following header fields on the same or next line
                cutoff = re.split(
                    r"(?i)\b(account\s+no|acct\s+no|account\s+number|address|currency|branch|ifsc|cif|micr|nominee|period|date)\b|\n",
                    raw_name,
                )[0].strip()
                cutoff = re.sub(r"[^a-zA-Z\s\.\'\-]", "", cutoff).strip()
                if len(cutoff.split()) >= 1 and len(cutoff) >= 3:
                    extracted_name = cutoff
                    break

    # 2. Fallback to PDF title metadata if page text didn't yield a clean name
    if not extracted_name and doc.metadata:
        title = doc.metadata.get("title") or ""
        title_match = re.search(r"(?i)(?:statement|account)\s*[\-\:]\s*([A-Za-z\s\.\'\-]+)", title)
        if title_match:
            candidate = title_match.group(1).strip()
            if len(candidate) >= 3:
                extracted_name = candidate

    doc.close()
    return extracted_name


def compare_names(name1: Optional[str], name2: Optional[str]) -> Tuple[float, str, str]:
    """
    Fuzzy comparison of two names handling middle initials, token subsets, and typos.
    Returns (match_score: 0-100, status: MATCH | PARTIAL_MISMATCH | MISMATCH | INSUFFICIENT_DATA, reason).
    """
    if not name1 or not name2:
        return 0.0, "INSUFFICIENT_DATA", "One or both names missing"

    norm1 = normalize_name(name1)
    norm2 = normalize_name(name2)

    if not norm1 or not norm2:
        return 0.0, "INSUFFICIENT_DATA", "Normalized name is empty"

    if norm1 == norm2:
        return 100.0, "MATCH", f"Exact name match ('{name1}' vs '{name2}')"

    tokens1 = norm1.split()
    tokens2 = norm2.split()

    # Check for middle initial / token subset matching
    # e.g. "Aarav Sharma" vs "Aarav K. Sharma"
    multi_tokens1 = {t for t in tokens1 if len(t) > 1}
    multi_tokens2 = {t for t in tokens2 if len(t) > 1}

    if multi_tokens1 and multi_tokens2:
        if multi_tokens1.issubset(multi_tokens2) or multi_tokens2.issubset(multi_tokens1):
            return 95.0, "MATCH", f"Name matches with middle initial / token subset ('{name1}' vs '{name2}')"

    # Separate first and last tokens for identity differentiation
    first1, last1 = tokens1[0], (tokens1[-1] if len(tokens1) > 1 else "")
    first2, last2 = tokens2[0], (tokens2[-1] if len(tokens2) > 1 else "")

    first_ratio = difflib.SequenceMatcher(None, first1, first2).ratio()
    overall_ratio = difflib.SequenceMatcher(None, norm1, norm2).ratio()

    # Distinct first name check (e.g. "Rohan Mehta" vs "Vikram Mehta")
    if first_ratio < 0.60 and len(first1) >= 3 and len(first2) >= 3:
        score = round(overall_ratio * 30.0, 1)
        return score, "MISMATCH", f"Distinct first name ('{first1}' vs '{first2}') despite shared attributes"

    # Overall fuzzy similarity evaluation
    if overall_ratio >= 0.86:
        return round(overall_ratio * 100.0, 1), "MATCH", f"Close name match with minor orthographic variation ({overall_ratio:.2f})"
    elif overall_ratio >= 0.58:
        return round(overall_ratio * 100.0, 1), "PARTIAL_MISMATCH", f"Partial name overlap ({overall_ratio:.2f}) between '{name1}' and '{name2}'"
    else:
        return round(overall_ratio * 100.0, 1), "MISMATCH", f"Name mismatch ({overall_ratio:.2f}) between '{name1}' and '{name2}'"


def analyze_cross_document_identity(
    declared_borrower_name: Optional[str],
    pdf_account_holder: Optional[str],
    id_holder_name: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Cross-document identity consistency evaluation across loan application,
    bank statement account holder, and identity card.
    """
    compared_sources: List[str] = []
    scores: List[float] = []
    statuses: List[str] = []
    reasons: List[str] = []

    # 1. Compare declared borrower name vs PDF account holder
    if declared_borrower_name and pdf_account_holder:
        compared_sources.extend(["loan_application", "bank_statement"])
        score, status, reason = compare_names(declared_borrower_name, pdf_account_holder)
        scores.append(score)
        statuses.append(status)
        reasons.append(f"Application vs Bank Statement: {reason}")

    # 2. Compare declared borrower name vs ID card holder name
    if declared_borrower_name and id_holder_name:
        if "loan_application" not in compared_sources:
            compared_sources.append("loan_application")
        compared_sources.append("id_document")
        score, status, reason = compare_names(declared_borrower_name, id_holder_name)
        scores.append(score)
        statuses.append(status)
        reasons.append(f"Application vs ID Card: {reason}")

    # 3. Compare PDF account holder vs ID card holder name
    if pdf_account_holder and id_holder_name:
        score, status, reason = compare_names(pdf_account_holder, id_holder_name)
        scores.append(score)
        statuses.append(status)
        reasons.append(f"Bank Statement vs ID Card: {reason}")

    if not statuses:
        return {
            "match_score": 0.0,
            "status": "INSUFFICIENT_DATA",
            "compared_sources": [],
            "reasons": ["Insufficient name sources provided for cross-document consistency check"],
        }

    # Aggregate verdict: Any MISMATCH results in MISMATCH; any PARTIAL results in PARTIAL_MISMATCH
    if "MISMATCH" in statuses:
        final_status = "MISMATCH"
        final_score = min(scores)
    elif "PARTIAL_MISMATCH" in statuses:
        final_status = "PARTIAL_MISMATCH"
        final_score = sum(scores) / len(scores)
    else:
        final_status = "MATCH"
        final_score = sum(scores) / len(scores)

    return {
        "match_score": round(final_score, 1),
        "status": final_status,
        "compared_sources": list(dict.fromkeys(compared_sources)),
        "reasons": reasons,
    }
