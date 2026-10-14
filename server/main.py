import html
import os
import re
from datetime import datetime, timezone

from fastapi import FastAPI, Header, HTTPException
from fastapi.responses import FileResponse, HTMLResponse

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


def validate_transfer(code: str):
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

    return transfer, files


@app.get("/transfer/{code}", response_class=HTMLResponse)
def transfer_page(code: str):
    _, files = validate_transfer(code)

    if len(files) == 1:
        file_description = html.escape(files[0].name)
    else:
        file_description = f"{len(files)} files"

    safe_code = html.escape(code)

    return HTMLResponse(
        content=f"""<!doctype html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>FileForge Transfer</title>
    <style>
        body {{
            margin: 0;
            font-family: Arial, sans-serif;
            background: #f4f4f4;
            color: #222;
        }}

        .container {{
            max-width: 520px;
            margin: 80px auto;
            padding: 32px;
            background: white;
            border-radius: 12px;
            box-shadow: 0 4px 16px rgba(0, 0, 0, 0.12);
            text-align: center;
        }}

        h1 {{
            margin-top: 0;
        }}

        .file {{
            margin: 24px 0;
            font-size: 18px;
        }}

        .download {{
            display: inline-block;
            padding: 12px 24px;
            background: #222;
            color: white;
            text-decoration: none;
            border-radius: 6px;
            font-weight: bold;
        }}

        .note {{
            margin-top: 24px;
            color: #666;
            font-size: 14px;
        }}
    </style>
</head>
<body>
    <main class="container">
        <h1>FileForge</h1>
        <p>A file has been shared with you.</p>

        <div class="file">{file_description}</div>

        <a class="download" href="/download/{safe_code}">
            Download
        </a>

        <p class="note">
            This transfer is temporary and will stop working after
            it is downloaded or expires.
        </p>
    </main>
</body>
</html>
"""
    )


@app.get("/download/{code}")
def download_transfer(code: str):
    _, files = validate_transfer(code)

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
