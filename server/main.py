import html
import json
import os
import re
import shutil
import stat
import sys
import tempfile
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, StreamingResponse

from file_storage import (
    create_transfer_directory,
    delete_transfer_files,
    get_transfer_directory,
    list_transfer_files,
)
from transfer_codes import release_transfer_code, reserve_transfer_code
from transfer_store import (
    create_transfer,
    delete_transfer,
    get_transfer,
    update_download_status,
)
from upload_limits import validate_file_size, validate_transfer_size

# The server is also run from server/; the existing mail module lives at the repo root.
sys.path.append(str(Path(__file__).resolve().parent.parent))
from email_service import send_transfer_email

app = FastAPI(title="FileForge API")

API_KEY = os.environ.get("FILEFORGE_API_KEY")
TRANSFER_CODE_PATTERN = re.compile(r"^[A-Za-z0-9]{8,64}$")
TRANSFER_PUBLIC_BASE_URL = "https://fileforge.sonniersolution.com"
TRANSFER_LIFETIME = timedelta(hours=24)
UPLOAD_CHUNK_SIZE = 1024 * 1024


@app.get("/health")
def health():
    return {"status": "ok"}


def require_api_key(authorization: str | None = Header(default=None)) -> None:
    if not API_KEY:
        raise HTTPException(status_code=500, detail="Server API key not configured")

    expected = f"Bearer {API_KEY}"

    if authorization != expected:
        raise HTTPException(status_code=401, detail="Unauthorized")


@app.get("/protected-test")
def protected_test(authorization: str | None = Header(default=None)):
    require_api_key(authorization)
    return {"status": "authorized"}


@app.post("/upload")
async def upload_transfer(
    recipient_email: str = Form(...),
    files: list[UploadFile] = File(...),
    _authorized: None = Depends(require_api_key),
):
    recipient_email = recipient_email.strip()
    if not recipient_email:
        raise HTTPException(status_code=400, detail="Recipient email is required")
    if not files:
        raise HTTPException(status_code=400, detail="At least one file is required")

    # The in-memory reservation does not know about transfers from earlier processes.
    for _ in range(100):
        code = reserve_transfer_code()
        try:
            if get_transfer(code) is not None:
                release_transfer_code(code)
                continue
            create_transfer_directory(code)
            break
        except FileExistsError:
            release_transfer_code(code)
        except Exception:
            release_transfer_code(code)
            raise
    else:
        raise HTTPException(status_code=500, detail="Unable to create transfer")

    metadata_created = False
    try:
        file_info = []
        sizes = []
        names = set()
        for upload in files:
            filename = Path(upload.filename or "").name
            if filename in {"", ".", ".."} or "\\" in filename:
                raise HTTPException(status_code=400, detail="Invalid filename")
            if filename in names:
                raise HTTPException(status_code=400, detail="Duplicate filenames are not allowed")
            names.add(filename)

            size = 0
            with (get_transfer_directory(code) / filename).open("wb") as destination:
                while chunk := await upload.read(UPLOAD_CHUNK_SIZE):
                    size += len(chunk)
                    try:
                        validate_file_size(size)
                        validate_transfer_size(sizes + [size])
                    except ValueError as exc:
                        raise HTTPException(status_code=413, detail=str(exc)) from None
                    destination.write(chunk)

            sizes.append(size)
            file_info.append({"filename": filename, "size": size})

        expires_at = datetime.now(timezone.utc) + TRANSFER_LIFETIME
        create_transfer(code, recipient_email, expires_at, json.dumps(file_info))
        metadata_created = True
        try:
            send_transfer_email(recipient_email, code, base_url=TRANSFER_PUBLIC_BASE_URL)
        except Exception:
            raise HTTPException(status_code=502, detail="Unable to send transfer notification") from None

        return {
            "code": code,
            "recipient_email": recipient_email,
            "file_count": len(files),
            "transfer_url": f"{TRANSFER_PUBLIC_BASE_URL}/transfer/{code}",
        }
    except Exception:
        try:
            if metadata_created:
                delete_transfer(code)
        finally:
            try:
                delete_transfer_files(code)
            finally:
                release_transfer_code(code)
        raise
    finally:
        for upload in files:
            await upload.close()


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

    directory = get_transfer_directory(code)
    if directory.is_symlink() or any(
        path.is_symlink()
        or path.resolve().parent != directory.resolve()
        or path.name in {"", ".", ".."}
        or "\\" in path.name
        for path in files
    ):
        raise HTTPException(status_code=404, detail="Transfer files not found")

    return transfer, files


def complete_transfer_download(code: str) -> None:
    delete_transfer_files(code)
    update_download_status(code, "completed")


@app.get("/transfer/{code}", response_class=HTMLResponse)
def transfer_page(code: str):
    _, files = validate_transfer(code)

    if len(files) == 1:
        file_description = html.escape(files[0].name)
        download_filename = files[0].name
    else:
        file_description = f"{len(files)} files (ZIP archive)"
        download_filename = f"fileforge-{code}.zip"

    safe_code = html.escape(code)
    safe_download_filename = html.escape(download_filename, quote=True)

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

        .download[hidden] {{
            display: none;
        }}

        button.download {{
            border: 0;
            cursor: pointer;
            font: inherit;
            font-weight: bold;
        }}

        button.download:disabled {{
            cursor: wait;
            opacity: 0.65;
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

        <button class="download" id="download" type="button"
            data-filename="{safe_download_filename}">Save download</button>
        <a class="download" id="fallback-download" href="/download/{safe_code}" hidden>
            Download
        </a>

        <p class="note" id="download-status" aria-live="polite">
            This transfer is temporary and will stop working after it expires.
        </p>
    </main>
    <script>
        const downloadButton = document.getElementById("download");
        const fallbackDownload = document.getElementById("fallback-download");
        const downloadStatus = document.getElementById("download-status");

        if (typeof window.showSaveFilePicker !== "function") {{
            downloadButton.hidden = true;
            downloadStatus.textContent =
                "This browser cannot confirm a saved file. The transfer remains available until it expires.";
        }} else {{
            fallbackDownload.hidden = true;
        }}

        downloadButton.addEventListener("click", async () => {{
            downloadButton.disabled = true;
            try {{
                const fileHandle = await window.showSaveFilePicker({{
                    suggestedName: downloadButton.dataset.filename
                }});
                const response = await fetch("/download/{safe_code}");
                if (!response.ok || !response.body) {{
                    throw new Error("Download response was incomplete");
                }}

                const destination = await fileHandle.createWritable();
                await response.body.pipeTo(destination);

                const confirmation = await fetch("/download/{safe_code}/complete", {{
                    method: "POST"
                }});
                if (!confirmation.ok) {{
                    throw new Error("Download completion was not recorded");
                }}
                downloadStatus.textContent = "Download complete. The transfer has been removed.";
            }} catch (error) {{
                downloadStatus.textContent = error.name === "AbortError"
                    ? "Save cancelled. The transfer remains available."
                    : "The download could not be confirmed. The transfer remains available.";
                downloadButton.disabled = false;
            }}
        }});
    </script>
</body>
</html>
"""
    )


@app.post("/download/{code}/complete")
def acknowledge_download(code: str):
    validate_transfer(code)
    complete_transfer_download(code)
    return {"status": "completed"}


@app.get("/download/{code}")
def download_transfer(code: str):
    _, files = validate_transfer(code)

    if len(files) > 1:
        # SpooledTemporaryFile stays in memory for small archives and uses an
        # unnamed temporary file for large ones; closing it removes the copy.
        archive = tempfile.SpooledTemporaryFile(max_size=8 * 1024 * 1024, mode="w+b")
        try:
            with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
                directory_fd = os.open(
                    get_transfer_directory(code),
                    os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW,
                )
                try:
                    for path in files:
                        fd = os.open(
                            path.name,
                            os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK,
                            dir_fd=directory_fd,
                        )
                        if not stat.S_ISREG(os.fstat(fd).st_mode):
                            os.close(fd)
                            raise HTTPException(status_code=404, detail="Transfer files not found")
                        with os.fdopen(fd, "rb") as source, bundle.open(
                            path.name, "w", force_zip64=True
                        ) as destination:
                            shutil.copyfileobj(source, destination, UPLOAD_CHUNK_SIZE)
                finally:
                    os.close(directory_fd)
            archive_size = archive.tell()
            archive.seek(0)
        except Exception:
            archive.close()
            raise

        def stream_archive():
            try:
                while chunk := archive.read(UPLOAD_CHUNK_SIZE):
                    yield chunk
            finally:
                archive.close()

        return StreamingResponse(
            stream_archive(),
            media_type="application/zip",
            headers={
                "Content-Disposition": f'attachment; filename="fileforge-{code}.zip"',
                "Content-Length": str(archive_size),
            },
        )

    file_path = files[0]

    return FileResponse(
        path=file_path,
        filename=file_path.name,
        media_type="application/octet-stream",
    )
