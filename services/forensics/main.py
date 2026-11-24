"""ProofRail Python Forensics Worker Service.

Stateless microservice exposing PDF X-Ray analysis, running-balance math auditing,
color-flash reflection liveness verification, and ID Error Level Analysis (ELA).
"""

import io
import json
import sys
import zipfile
from pathlib import Path
from typing import List, Optional

# Ensure repo root is on sys.path
repo_root = str(Path(__file__).resolve().parent.parent.parent)
if repo_root not in sys.path:
    sys.path.insert(0, repo_root)

import cv2
from fastapi import FastAPI, File, Form, HTTPException, UploadFile, status
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from services.forensics.engines.id_forensics import analyze_id_document
from services.forensics.engines.identity_match import analyze_cross_document_identity
from services.forensics.engines.liveness import verify_color_flash_liveness
from services.forensics.engines.pdf_xray import analyze_pdf_document

app = FastAPI(
    title="ProofRail Forensics Compute Worker",
    version="2.0.0",
    description="Stateless PDF X-Ray, running balance math auditing, color-flash liveness, and ID ELA forgery engine.",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class HealthResponse(BaseModel):
    status: str
    service: str


@app.get("/health", response_model=HealthResponse)
async def health_check():
    """Health check endpoint."""
    return {"status": "ok", "service": "proofrail-forensics"}


@app.post("/internal/analyze/pdf")
async def analyze_pdf_endpoint(
    case_id: str = Form(...),
    file: UploadFile = File(...),
    password: Optional[str] = Form(None),
):
    """
    Forensically analyze bank statement PDF.
    Extracts metadata anomalies, font outliers, byte-level incremental edits,
    whiteout vector layers, and audits running balance math.
    Supports password-protected bank statements.
    """
    if not file.filename:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="File upload must include a valid filename.",
        )

    if not file.filename.lower().endswith(".pdf"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file must be a PDF document.",
        )

    content = await file.read()
    if not content or len(content) < 32:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file content is empty or corrupt.",
        )

    if not content.startswith(b"%PDF-"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="File does not have a valid %PDF header.",
        )

    try:
        report = analyze_pdf_document(
            pdf_bytes=content,
            case_id=case_id,
            file_name=file.filename,
            password=password,
        )
        return report
    except ValueError as ve:
        err_msg = str(ve)
        if "password-protected" in err_msg.lower():
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=err_msg,
            )
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=err_msg,
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Failed to parse and audit PDF document: {str(e)}",
        )


@app.post("/internal/analyze/id")
async def analyze_id_endpoint(
    case_id: str = Form(...),
    file: UploadFile = File(...),
):
    """
    Forensically analyze ID card image for software editing signatures,
    splicing anomalies, and Error Level Analysis (ELA) while safely
    ignoring intentional on-device DPDP black redaction blocks.
    """
    content = await file.read()
    if not content or len(content) < 32:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded ID image content is empty or corrupt.",
        )

    try:
        report = analyze_id_document(
            image_bytes=content,
            case_id=case_id,
        )
        return report
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Failed to analyze ID image: {str(e)}",
        )


def _extract_frames_from_zip(zip_bytes: bytes) -> List[bytes]:
    """Extract ordered image frames from a zip archive."""
    frames: List[bytes] = []
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as z:
        image_names = sorted(
            [n for n in z.namelist() if n.lower().endswith((".png", ".jpg", ".jpeg")) and not n.startswith("__MACOSX")]
        )
        for name in image_names:
            frames.append(z.read(name))
    return frames


def _extract_frames_from_video(video_bytes: bytes, target_count: int = 4) -> List[bytes]:
    """Extract evenly spaced frames from an uploaded video file."""
    import tempfile

    with tempfile.NamedTemporaryFile(suffix=".mp4", delete=False) as tmp:
        tmp.write(video_bytes)
        tmp_path = tmp.name

    cap = cv2.VideoCapture(tmp_path)
    total_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    frames: List[bytes] = []

    if total_frames > 0:
        step = max(total_frames // target_count, 1)
        for i in range(0, min(total_frames, target_count * step), step):
            cap.set(cv2.CAP_PROP_POS_FRAMES, i)
            ret, frame = cap.read()
            if ret:
                success, encoded_img = cv2.imencode(".png", frame)
                if success:
                    frames.append(encoded_img.tobytes())
            if len(frames) >= target_count:
                break
    cap.release()
    try:
        import os
        os.remove(tmp_path)
    except OSError:
        pass
    return frames


@app.post("/internal/analyze/liveness")
async def analyze_liveness_endpoint(
    case_id: str = Form(...),
    challenge: str = Form(...),
    video: Optional[UploadFile] = File(None),
    frames: Optional[UploadFile] = File(None),
):
    """
    Verify active color flash reflection liveness against expected challenge hex sequence.
    Accepts either an image zip archive or mp4 video file.
    """
    try:
        challenge_colors = json.loads(challenge)
        if not isinstance(challenge_colors, list) or len(challenge_colors) == 0:
            raise ValueError("Challenge must be a non-empty list of hex color strings.")
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Invalid challenge format. Must be JSON array of hex color strings: {str(e)}",
        )

    extracted_frames: List[bytes] = []

    if frames is not None:
        frames_bytes = await frames.read()
        if zipfile.is_zipfile(io.BytesIO(frames_bytes)):
            extracted_frames = _extract_frames_from_zip(frames_bytes)
        else:
            extracted_frames = [frames_bytes]
    elif video is not None:
        video_bytes = await video.read()
        extracted_frames = _extract_frames_from_video(video_bytes, target_count=len(challenge_colors) + 1)
    else:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Must provide either 'frames' (zip archive) or 'video' file upload.",
        )

    if len(extracted_frames) < 2:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Insufficient frames extracted ({len(extracted_frames)}). Minimum 2 required (1 baseline + flash frames).",
        )

    baseline_frame = extracted_frames[0]
    flash_frames = extracted_frames[1:]

    try:
        report = verify_color_flash_liveness(
            baseline_bytes=baseline_frame,
            flash_frames_bytes=flash_frames,
            challenge_colors=challenge_colors,
            case_id=case_id,
        )
        return report
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Failed to process liveness verification: {str(e)}",
        )


class CrossDocRequest(BaseModel):
    declared_borrower_name: Optional[str] = None
    pdf_account_holder: Optional[str] = None
    id_holder_name: Optional[str] = None


@app.post("/internal/analyze/cross-doc")
async def analyze_cross_doc_endpoint(payload: CrossDocRequest):
    """
    Evaluate cross-document identity consistency between loan application,
    bank statement account holder, and identity card.
    """
    try:
        report = analyze_cross_document_identity(
            declared_borrower_name=payload.declared_borrower_name,
            pdf_account_holder=payload.pdf_account_holder,
            id_holder_name=payload.id_holder_name,
        )
        return report
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Failed to evaluate cross-document identity consistency: {str(e)}",
        )

