"""Deterministic sample generator for ProofRail demo and testing."""

import os
from pathlib import Path
from typing import Tuple

import fitz  # PyMuPDF
from PIL import Image, ImageDraw, ImageFont
from reportlab.lib import colors
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

OUTPUT_DIR = Path(__file__).resolve().parent / "generated"

TRANSACTIONS_DATA = [
    # Date, Description, Debit, Credit, Balance
    ("2026-10-01", "OPENING BALANCE", "", "", "15,200.50"),
    ("2026-10-02", "UPI / SWIGGY FOOD ORDER", "450.00", "", "14,750.50"),
    ("2026-10-03", "ATM CASH WITHDRAWAL KORAMANGALA", "2,000.00", "", "12,750.50"),
    ("2026-10-05", "SALARY CREDIT - ACME TECH LTD", "", "42,000.00", "54,750.50"),
    ("2026-10-07", "BESCOM ELECTRICITY BILL", "1,280.00", "", "53,470.50"),
    ("2026-10-10", "NEFT INWARD - FREELANCE CONSULTING", "", "8,500.00", "61,970.50"),
    ("2026-10-12", "NATURES BASKET GROCERIES", "3,420.00", "", "58,550.50"),
    ("2026-10-15", "AIRTEL POSTPAID BILL", "799.00", "", "57,751.50"),
    ("2026-10-18", "SOCIETY APARTMENT MAINTENANCE", "4,500.00", "", "53,251.50"),
    ("2026-10-22", "HDFC MUTUAL FUND SIP", "5,000.00", "", "48,251.50"),
    ("2026-10-25", "DINING - TOIT BREWPUB", "1,850.00", "", "46,401.50"),
    ("2026-10-28", "SHELL AUTO FUEL", "2,100.00", "", "44,301.50"),
    ("2026-10-31", "QUARTERLY SAVINGS INTEREST CREDIT", "", "320.00", "44,621.50"),
]


def generate_clean_statement(output_path: Path) -> Path:
    """Generate clean realistic Indian bank statement with 100% accurate running balance."""
    output_path.parent.mkdir(parents=True, exist_ok=True)

    doc = SimpleDocTemplate(
        str(output_path),
        pagesize=letter,
        leftMargin=36,
        rightMargin=36,
        topMargin=36,
        bottomMargin=36,
    )
    styles = getSampleStyleSheet()

    title_style = ParagraphStyle(
        "BankTitle",
        parent=styles["Heading1"],
        fontName="Helvetica-Bold",
        fontSize=16,
        leading=20,
        textColor=colors.HexColor("#0F172A"),
    )
    subtitle_style = ParagraphStyle(
        "BankSubtitle",
        parent=styles["Normal"],
        fontName="Helvetica",
        fontSize=9,
        leading=12,
        textColor=colors.HexColor("#475569"),
    )
    cell_style = ParagraphStyle(
        "TableCell",
        parent=styles["Normal"],
        fontName="Helvetica",
        fontSize=8,
        leading=10,
        textColor=colors.HexColor("#0F172A"),
    )
    cell_bold = ParagraphStyle(
        "TableCellBold",
        parent=styles["Normal"],
        fontName="Helvetica-Bold",
        fontSize=8,
        leading=10,
        textColor=colors.HexColor("#0F172A"),
    )

    elements = []

    # Bank Header
    elements.append(Paragraph("APEX NATIONAL BANK", title_style))
    elements.append(Paragraph("Retail Banking Division - Bangalore Central Branch", subtitle_style))
    elements.append(Paragraph("Statement Period: 01-OCT-2026 to 31-OCT-2026 | IFSC: APEX0004921", subtitle_style))
    elements.append(Spacer(1, 10))

    # Account info summary table
    acct_data = [
        [
            Paragraph("<b>Account Holder:</b> Rohan Mehta", subtitle_style),
            Paragraph("<b>Account Number:</b> 0049210088412", subtitle_style),
        ],
        [
            Paragraph("<b>Address:</b> 402, Pinecrest Heights, Indiranagar, BLR", subtitle_style),
            Paragraph("<b>Currency:</b> INR (Indian Rupee)", subtitle_style),
        ],
    ]
    acct_table = Table(acct_data, colWidths=[270, 270])
    acct_table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#F8FAFC")),
        ("BOX", (0, 0), (-1, -1), 0.5, colors.HexColor("#E2E8F0")),
        ("PADDING", (0, 0), (-1, -1), 6),
    ]))
    elements.append(acct_table)
    elements.append(Spacer(1, 14))

    # Transactions Table
    header_row = [
        Paragraph("<b>Txn Date</b>", cell_bold),
        Paragraph("<b>Transaction Description</b>", cell_bold),
        Paragraph("<b>Debit (INR)</b>", cell_bold),
        Paragraph("<b>Credit (INR)</b>", cell_bold),
        Paragraph("<b>Running Balance (INR)</b>", cell_bold),
    ]

    table_rows = [header_row]
    for row in TRANSACTIONS_DATA:
        table_rows.append([
            Paragraph(row[0], cell_style),
            Paragraph(row[1], cell_style),
            Paragraph(row[2], cell_style),
            Paragraph(row[3], cell_style),
            Paragraph(row[4], cell_style),
        ])

    txn_table = Table(table_rows, colWidths=[70, 220, 75, 75, 100])
    txn_table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#F1F5F9")),
        ("LINEBELOW", (0, 0), (-1, 0), 1, colors.HexColor("#0F172A")),
        ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#E2E8F0")),
        ("PADDING", (0, 0), (-1, -1), 5),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("ALIGN", (2, 0), (-1, -1), "RIGHT"),
    ]))
    elements.append(txn_table)

    doc.build(elements)

    # Standardize metadata on clean statement
    pdf = fitz.open(output_path)
    pdf.set_metadata({
        "producer": "Apex Core Banking Statement Engine v4.2",
        "creator": "Apex Banking Core",
        "title": "Account Statement - Rohan Mehta",
        "creationDate": "D:20261101100000Z",
        "modDate": "D:20261101100000Z",
    })
    clean_bytes = pdf.tobytes()
    pdf.close()
    output_path.write_bytes(clean_bytes)

    return output_path


def generate_tampered_statement(clean_pdf_path: Path, output_path: Path) -> Path:
    """
    Generate tampered bank statement with salary credit forged from 42,000.00 to 142,000.00
    in mismatched font (Courier-Bold), leaving running balance unchanged (INR 100,000.00 math error)
    and producer metadata set to iLovePDF PDF Editor.
    """
    output_path.parent.mkdir(parents=True, exist_ok=True)

    doc = SimpleDocTemplate(
        str(output_path),
        pagesize=letter,
        leftMargin=36,
        rightMargin=36,
        topMargin=36,
        bottomMargin=36,
    )
    styles = getSampleStyleSheet()

    title_style = ParagraphStyle(
        "BankTitle",
        parent=styles["Heading1"],
        fontName="Helvetica-Bold",
        fontSize=16,
        leading=20,
        textColor=colors.HexColor("#0F172A"),
    )
    subtitle_style = ParagraphStyle(
        "BankSubtitle",
        parent=styles["Normal"],
        fontName="Helvetica",
        fontSize=9,
        leading=12,
        textColor=colors.HexColor("#475569"),
    )
    cell_style = ParagraphStyle(
        "TableCell",
        parent=styles["Normal"],
        fontName="Helvetica",
        fontSize=8,
        leading=10,
        textColor=colors.HexColor("#0F172A"),
    )
    cell_bold = ParagraphStyle(
        "TableCellBold",
        parent=styles["Normal"],
        fontName="Helvetica-Bold",
        fontSize=8,
        leading=10,
        textColor=colors.HexColor("#0F172A"),
    )
    # Forged font outlier style
    cell_forged_courier = ParagraphStyle(
        "TableCellForged",
        parent=styles["Normal"],
        fontName="Courier-Bold",
        fontSize=8.5,
        leading=10,
        textColor=colors.HexColor("#0F172A"),
    )

    elements = []

    # Bank Header
    elements.append(Paragraph("APEX NATIONAL BANK", title_style))
    elements.append(Paragraph("Retail Banking Division - Bangalore Central Branch", subtitle_style))
    elements.append(Paragraph("Statement Period: 01-OCT-2026 to 31-OCT-2026 | IFSC: APEX0004921", subtitle_style))
    elements.append(Spacer(1, 10))

    # Account info summary table
    acct_data = [
        [
            Paragraph("<b>Account Holder:</b> Rohan Mehta", subtitle_style),
            Paragraph("<b>Account Number:</b> 0049210088412", subtitle_style),
        ],
        [
            Paragraph("<b>Address:</b> 402, Pinecrest Heights, Indiranagar, BLR", subtitle_style),
            Paragraph("<b>Currency:</b> INR (Indian Rupee)", subtitle_style),
        ],
    ]
    acct_table = Table(acct_data, colWidths=[270, 270])
    acct_table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#F8FAFC")),
        ("BOX", (0, 0), (-1, -1), 0.5, colors.HexColor("#E2E8F0")),
        ("PADDING", (0, 0), (-1, -1), 6),
    ]))
    elements.append(acct_table)
    elements.append(Spacer(1, 14))

    # Transactions Table
    header_row = [
        Paragraph("<b>Txn Date</b>", cell_bold),
        Paragraph("<b>Transaction Description</b>", cell_bold),
        Paragraph("<b>Debit (INR)</b>", cell_bold),
        Paragraph("<b>Credit (INR)</b>", cell_bold),
        Paragraph("<b>Running Balance (INR)</b>", cell_bold),
    ]

    table_rows = [header_row]
    for row in TRANSACTIONS_DATA:
        if "SALARY CREDIT" in row[1]:
            # Forged salary credit: 142,000.00 in Courier-Bold font, running balance left at 54,750.50
            table_rows.append([
                Paragraph(row[0], cell_style),
                Paragraph(row[1], cell_style),
                Paragraph(row[2], cell_style),
                Paragraph("142,000.00", cell_forged_courier),
                Paragraph(row[4], cell_style),
            ])
        else:
            table_rows.append([
                Paragraph(row[0], cell_style),
                Paragraph(row[1], cell_style),
                Paragraph(row[2], cell_style),
                Paragraph(row[3], cell_style),
                Paragraph(row[4], cell_style),
            ])

    txn_table = Table(table_rows, colWidths=[70, 220, 75, 75, 100])
    txn_table.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#F1F5F9")),
        ("LINEBELOW", (0, 0), (-1, 0), 1, colors.HexColor("#0F172A")),
        ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#E2E8F0")),
        ("PADDING", (0, 0), (-1, -1), 5),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("ALIGN", (2, 0), (-1, -1), "RIGHT"),
    ]))
    elements.append(txn_table)

    doc.build(elements)

    # Set metadata to suspicious editor with diverged timestamp
    pdf = fitz.open(output_path)
    pdf.set_metadata({
        "producer": "iLovePDF PDF Editor v2.4",
        "creator": "Adobe Acrobat / Web Editor",
        "title": "Account Statement - Rohan Mehta",
        "creationDate": "D:20261101100000Z",
        "modDate": "D:20261104164500Z",
    })
    tampered_bytes = pdf.tobytes()
    pdf.close()
    output_path.write_bytes(tampered_bytes)

    return output_path


def generate_sample_dummy_id(output_path: Path) -> Path:
    """Generate high-contrast synthetic demo ID card for test & demo onboarding."""
    output_path.parent.mkdir(parents=True, exist_ok=True)

    w, h = 800, 500
    image = Image.new("RGB", (w, h), color=(255, 255, 255))
    draw = ImageDraw.Draw(image)

    # 1px crisp outer border & header bar
    slate_dark = (15, 23, 42)    # #0F172A
    slate_muted = (100, 116, 139) # #64748B
    border_color = (226, 232, 240) # #E2E8F0
    emerald_badge = (16, 185, 129)

    draw.rectangle([0, 0, w - 1, h - 1], outline=slate_dark, width=2)
    draw.rectangle([2, 2, w - 3, 75], fill=slate_dark)

    font_default = ImageFont.load_default()

    draw.text((25, 20), "PROOFRAIL DEMO IDENTITY CARD", fill=(255, 255, 255), font=font_default)
    draw.text((25, 42), "SYNTHETIC TEST SPECIMEN - ZERO REAL PII - DPDP REDACTION TARGET", fill=(148, 163, 184), font=font_default)
    draw.rectangle([w - 140, 22, w - 25, 52], fill=emerald_badge)
    draw.text((w - 128, 30), "OFFICIAL DEMO", fill=(255, 255, 255), font=font_default)

    # Photo Box on left
    photo_box = [40, 110, 230, 360]
    draw.rectangle(photo_box, fill=(241, 245, 249), outline=border_color, width=2)
    # Draw simple facial silhouette inside photo box
    draw.ellipse([95, 160, 175, 240], fill=(148, 163, 184))
    draw.ellipse([65, 250, 205, 360], fill=(148, 163, 184))
    draw.text((85, 330), "BORROWER FACE", fill=(255, 255, 255), font=font_default)

    # Personal info on right
    x_text = 270
    draw.text((x_text, 120), "DOCUMENT TYPE:", fill=slate_muted, font=font_default)
    draw.text((x_text + 150, 120), "NATIONAL RESIDENT CARD", fill=slate_dark, font=font_default)

    draw.text((x_text, 160), "SPECIMEN ID NO:", fill=slate_muted, font=font_default)
    draw.text((x_text + 150, 160), "PR-IND-8841-9023", fill=slate_dark, font=font_default)

    draw.text((x_text, 200), "FULL NAME:", fill=slate_muted, font=font_default)
    draw.text((x_text + 150, 200), "ROHAN MEHTA", fill=slate_dark, font=font_default)

    draw.text((x_text, 240), "DATE OF BIRTH:", fill=slate_muted, font=font_default)
    draw.text((x_text + 150, 240), "1994-08-14", fill=slate_dark, font=font_default)

    draw.text((x_text, 280), "GENDER:", fill=slate_muted, font=font_default)
    draw.text((x_text + 150, 280), "MALE", fill=slate_dark, font=font_default)

    draw.text((x_text, 320), "ISSUE DATE:", fill=slate_muted, font=font_default)
    draw.text((x_text + 150, 320), "2024-01-10", fill=slate_dark, font=font_default)

    # Mock QR Code area on bottom right
    qr_x0, qr_y0, qr_x1, qr_y1 = w - 180, 220, w - 40, 360
    draw.rectangle([qr_x0, qr_y0, qr_x1, qr_y1], fill=(248, 250, 252), outline=border_color, width=1)
    # Simulated QR pixel patterns
    for r in range(qr_x0 + 10, qr_x1 - 10, 12):
        for c in range(qr_y0 + 10, qr_y1 - 10, 12):
            if (r + c) % 2 == 0:
                draw.rectangle([r, c, r + 8, c + 8], fill=slate_dark)

    # Footer note
    draw.rectangle([2, h - 45, w - 3, h - 2], fill=(248, 250, 252))
    draw.text((30, h - 30), "ISSUED FOR PROOFRAIL SANDBOX LOAN UNDERWRITING EVALUATIONS ONLY", fill=slate_muted, font=font_default)

    image.save(output_path, "PNG")
    return output_path


def generate_all_fixtures() -> Tuple[Path, Path, Path]:
    """Generate all three fixtures in the generated directory."""
    clean_pdf = generate_clean_statement(OUTPUT_DIR / "clean_statement.pdf")
    tampered_pdf = generate_tampered_statement(clean_pdf, OUTPUT_DIR / "tampered_statement.pdf")
    dummy_id = generate_sample_dummy_id(OUTPUT_DIR / "sample_dummy_id.png")
    return clean_pdf, tampered_pdf, dummy_id


if __name__ == "__main__":
    c, t, i = generate_all_fixtures()
    print(f"Generated fixtures:\nClean: {c}\nTampered: {t}\nID: {i}")
