import os
import re
from datetime import datetime, timezone

from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import FileResponse

from file_storage import list_transfer_files
from transfer_store import get_transfer

app = FastAPI(title="FileForge API")

API_KEY = os.environ.get("FILEFORGE_API_KEY")
TRANSFER_CODE_PATTERN = re.compile(r"^[A-Za-z0-9]{8,64}$")


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/protected-test")
def protected_test(authorization: str | None = Header(default=None)):
    if not API_KEY:
        raise HTTPException(status_code=500, detail="Server API key not configured")

    expected = f"Bearer {API_KEY}"

    if authorization != expected:
        raise HTTPException(status_code=401, detail="Unauthorized")

    return {"status": "authorized"}


@app.get("/download/{code}")
def download_transfer(code: str):
    if not TRANSFER_CODE_PATTERN.fullmatch(code):
        raise HTTPException(status_code=404, detail="Transfer not found")

    transfer = get_transfer(code)

    if transfer is None:
        raise HTTPException(status_code=404, detail="Transfer not found")

    if transfer["download_status"] != "pending":
        raise HTTPException(status_code=410, detail="Transfer is no longer available")

    expires_at = datetime.fromisoformat(transfer["expires_at"])

    if expires_at <= datetime.now(timezone.utc):
        raise HTTPException(status_code=410, detail="Transfer has expired")

    files = list_transfer_files(code)

    if not files:
        raise HTTPException(status_code=404, detail="Transfer files not found")

    if len(files) > 1:
        raise HTTPException(
            status_code=409,
            detail="Multiple-file download is not yet available",
        )

    file_path = files[0]

    return FileResponse(
        path=file_path,
        filename=file_path.name,
        media_type="application/octet-stream",
    )
