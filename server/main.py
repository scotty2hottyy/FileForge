import hashlib
import html
import json
import logging
import os
import re
import secrets
import shutil
import stat
import sys
import tempfile
import uuid
import zipfile
from datetime import datetime, timezone
from pathlib import Path

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, StreamingResponse
from pydantic import BaseModel
from starlette.responses import Response

from file_storage import (
    TransferBusy,
    acquire_transfer_lock,
    create_transfer_directory,
    delete_transfer_files,
    get_transfer_directory,
    list_transfer_files,
)
from error_logging import log_failure
from transfer_codes import release_transfer_code, reserve_transfer_code
from transfer_store import (
    complete_received_transfer,
    create_transfer,
    create_download_attempt,
    delete_transfer,
    discard_download_attempt,
    get_job,
    get_transfer,
    mark_download_sent,
    receipt_state,
)
from rate_limiter import RateLimit, RateLimiter
from upload_limits import validate_file_size, validate_transfer_size

# The server is also run from server/; the existing mail module lives at the repo root.
sys.path.append(str(Path(__file__).resolve().parent.parent))
from email_service import send_transfer_email

app = FastAPI(title="FileForge API")
logger = logging.getLogger(__name__)

API_KEY = os.environ.get("FILEFORGE_API_KEY")
TRANSFER_CODE_PATTERN = re.compile(r"^[A-Za-z0-9]{8,64}$")
TRANSFER_PUBLIC_BASE_URL = "https://fileforge.sonniersolution.com"
UPLOAD_CHUNK_SIZE = 1024 * 1024


def _rate_limit_from_env(prefix: str, requests: int, window_seconds: int) -> RateLimit:
    try:
        configured_requests = int(os.environ.get(f"FILEFORGE_{prefix}_RATE_LIMIT", requests))
        configured_window = int(os.environ.get(f"FILEFORGE_{prefix}_RATE_WINDOW_SECONDS", window_seconds))
    except (TypeError, ValueError):
        configured_requests, configured_window = requests, window_seconds
    if configured_requests <= 0:
        configured_requests = requests
    if configured_window <= 0:
        configured_window = window_seconds
    return RateLimit(max(1, min(configured_requests, 1_000_000)), max(1, min(configured_window, 86_400)))


try:
    _rate_limit_max_entries = int(os.environ.get("FILEFORGE_RATE_LIMIT_MAX_ENTRIES", "10000"))
except ValueError:
    _rate_limit_max_entries = 10_000
if _rate_limit_max_entries <= 0:
    _rate_limit_max_entries = 10_000
RATE_LIMITER = RateLimiter(max_entries=max(1, min(_rate_limit_max_entries, 100_000)))
RATE_LIMITS = {
    "uploads": _rate_limit_from_env("UPLOAD", 10, 600),
    "transfers": _rate_limit_from_env("TRANSFER", 60, 60),
    "receipts": _rate_limit_from_env("RECEIPT", 30, 60),
    "jobs": _rate_limit_from_env("JOB", 120, 60),
}


class SafeErrorsMiddleware:
    def __init__(self, inner_app):
        self.inner_app = inner_app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.inner_app(scope, receive, send)

        response_started = False

        async def tracked_send(message):
            nonlocal response_started
            await send(message)
            if message["type"] == "http.response.start":
                response_started = True

        try:
            await self.inner_app(scope, receive, tracked_send)
        except Exception as exc:
            log_failure("Request", exc)
            if response_started:
                # HTTP status and headers have already been sent. Terminate the
                # stream without exposing the original exception to server logs.
                raise RuntimeError("Response streaming failed") from None
            if scope["path"].startswith("/transfer/"):
                response = HTMLResponse("<h1>Transfer temporarily unavailable</h1>", status_code=500)
            else:
                response = JSONResponse({"detail": "Internal server error"}, status_code=500)
            await response(scope, receive, send)


app.add_middleware(SafeErrorsMiddleware)


@app.get("/health")
def health():
    return {"status": "ok"}


def require_api_key(authorization: str | None = Header(default=None)) -> None:
    if not API_KEY:
        logger.error("Upload API key is not configured")
        raise HTTPException(status_code=500, detail="Internal server error")

    expected = f"Bearer {API_KEY}"

    if authorization != expected:
        raise HTTPException(status_code=401, detail="Unauthorized")


def _client_ip(request: Request) -> str:
    """Use the socket peer only; forwarding headers are untrusted in this app."""
    if request.client is None or not request.client.host:
        return "unknown"
    return request.client.host


def rate_limit(surface: str):
    def enforce(request: Request) -> None:
        key = f"{surface}:{_client_ip(request)}"
        retry_after = RATE_LIMITER.check(key, RATE_LIMITS[surface])
        if retry_after is not None:
            raise HTTPException(
                status_code=429,
                detail="Too many requests",
                headers={"Retry-After": str(retry_after)},
            )

    return enforce


limit_uploads = rate_limit("uploads")
limit_transfers = rate_limit("transfers")
limit_receipts = rate_limit("receipts")
limit_jobs = rate_limit("jobs")


@app.get("/protected-test")
def protected_test(authorization: str | None = Header(default=None)):
    require_api_key(authorization)
    return {"status": "authorized"}


@app.get("/jobs/{job_id}")
def poll_job(
    job_id: str,
    _authorized: None = Depends(require_api_key),
    _rate_limited: None = Depends(limit_jobs),
):
    try:
        parsed = uuid.UUID(job_id)
    except ValueError:
        raise HTTPException(status_code=404, detail="Job not found") from None
    if parsed.version != 4 or str(parsed) != job_id:
        raise HTTPException(status_code=404, detail="Job not found")
    job = get_job(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="Job not found")
    return job


@app.post("/upload")
async def upload_transfer(
    recipient_email: str = Form(...),
    files: list[UploadFile] = File(...),
    _authorized: None = Depends(require_api_key),
    _rate_limited: None = Depends(limit_uploads),
):
    recipient_email = recipient_email.strip()
    if not recipient_email:
        raise HTTPException(status_code=400, detail="Recipient email is required")
    if not files:
        raise HTTPException(status_code=400, detail="At least one file is required")

    # Keep the metadata check as a safeguard before creating files for a code.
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

            if size == 0:
                raise HTTPException(status_code=400, detail="Empty files are not allowed")

            sizes.append(size)
            file_info.append({"filename": filename, "size": size})

        job_id = create_transfer(code, recipient_email, json.dumps(file_info))
        metadata_created = True
        try:
            send_transfer_email(recipient_email, code, base_url=TRANSFER_PUBLIC_BASE_URL)
        except Exception as exc:
            log_failure("Transfer notification", exc)
            raise HTTPException(status_code=502, detail="Unable to send transfer notification") from None

        return {
            "job_id": job_id,
            "status": "submitted",
            "code": code,
            "recipient_email": recipient_email,
            "file_count": len(files),
            "transfer_url": f"{TRANSFER_PUBLIC_BASE_URL}/transfer/{code}",
        }
    except Exception:
        files_removed = False
        try:
            delete_transfer_files(code)
            files_removed = True
        except Exception as exc:
            log_failure("Upload file rollback", exc)
        # A recorded transfer stays reserved if files remain so expiration can
        # retry cleanup. An unrecorded attempt releases its code independently
        # of file deletion; a leftover directory is caught on future uploads.
        if metadata_created and files_removed:
            try:
                delete_transfer(code)
            except Exception as exc:
                log_failure("Upload metadata rollback", exc)
        if not metadata_created or files_removed:
            try:
                release_transfer_code(code)
            except Exception as exc:
                log_failure("Upload reservation rollback", exc)
        raise
    finally:
        for upload in files:
            try:
                await upload.close()
            except Exception as exc:
                log_failure("Upload handle close", exc)


def validate_transfer(code: str):
    if not TRANSFER_CODE_PATTERN.fullmatch(code):
        raise HTTPException(status_code=404, detail="Transfer not found")

    transfer = get_transfer(code)

    if transfer is None:
        raise HTTPException(status_code=404, detail="Transfer not found")

    if transfer["download_status"] not in {"pending", "awaiting_receipt"}:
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


class DownloadResponse(Response):
    """Record a sent attempt only after its final ASGI body send succeeds."""

    def __init__(self, response: Response, code: str, token_hash: str, directory_fd: int, close=None):
        super().__init__(status_code=response.status_code)
        self.response = response
        self.code = code
        self.token_hash = token_hash
        self.directory_fd = directory_fd
        self.close = close
        self.raw_headers = response.raw_headers

    async def __call__(self, scope, receive, send):
        final_body_sent = False
        response_status = None
        expected_bytes = None
        sent_bytes = 0

        async def tracked_send(message):
            nonlocal final_body_sent, response_status, expected_bytes, sent_bytes
            await send(message)
            if message["type"] == "http.response.start":
                response_status = message["status"]
                expected_bytes = next(
                    (int(value) for name, value in message["headers"] if name.lower() == b"content-length"),
                    None,
                )
            elif message["type"] == "http.response.body":
                sent_bytes += len(message.get("body", b""))
                if not message.get("more_body", False):
                    final_body_sent = True

        # FileResponse may otherwise use pathsend, which bypasses body sends.
        response_scope = dict(scope)
        response_scope["extensions"] = dict(scope.get("extensions", {}))
        response_scope["extensions"].pop("http.response.pathsend", None)
        sent_recorded = False
        try:
            await self.response(response_scope, receive, tracked_send)
            if (
                scope["method"] == "GET"
                and response_status == 200
                and final_body_sent
                and (expected_bytes is None or sent_bytes == expected_bytes)
            ):
                mark_download_sent(self.code, self.token_hash)
                sent_recorded = True
        finally:
            try:
                if not sent_recorded:
                    discard_download_attempt(self.code, self.token_hash)
            finally:
                try:
                    if self.close is not None:
                        self.close()
                finally:
                    os.close(self.directory_fd)


@app.get("/transfer/{code}", response_class=HTMLResponse)
def transfer_page(code: str, _rate_limited: None = Depends(limit_transfers)):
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

        .download[hidden] {{ display: none; }}

        button.download {{ border: 0; cursor: pointer; font: inherit; font-weight: bold; }}

        button.download:disabled {{ opacity: 0.65; cursor: wait; }}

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

        <button class="download" id="save-download" type="button"
            data-filename="{safe_download_filename}" hidden>Save and confirm receipt</button>
        <a class="download" href="/download/{safe_code}">Download directly</a>

        <p class="note" id="download-status" aria-live="polite">
            Downloads are available for seven days after upload or until receipt is confirmed.
        </p>
    </main>
    <script>
        const saveButton = document.getElementById("save-download");
        const downloadStatus = document.getElementById("download-status");
        if (typeof window.showSaveFilePicker === "function") {{
            saveButton.hidden = false;
        }}
        saveButton.addEventListener("click", async () => {{
            saveButton.disabled = true;
            try {{
                const fileHandle = await window.showSaveFilePicker({{
                    suggestedName: saveButton.dataset.filename
                }});
                const response = await fetch("/download/{safe_code}", {{ cache: "no-store" }});
                const token = response.headers.get("X-FileForge-Receipt-Token");
                if (!response.ok || !response.body || !token) {{
                    throw new Error("Download response was unavailable");
                }}
                const destination = await fileHandle.createWritable();
                await response.body.pipeTo(destination);
                let receipt;
                for (let attempt = 0; attempt < 5; attempt++) {{
                    receipt = await fetch("/download/{safe_code}/receipt", {{
                        method: "POST",
                        headers: {{ "Content-Type": "application/json" }},
                        body: JSON.stringify({{ token }})
                    }});
                    if (receipt.status !== 409) break;
                    await new Promise(resolve => setTimeout(resolve, 100));
                }}
                if (!receipt.ok) {{
                    throw new Error("Receipt confirmation failed");
                }}
                downloadStatus.textContent = "Download received. The transfer has been removed.";
            }} catch (error) {{
                downloadStatus.textContent = error.name === "AbortError"
                    ? "Save cancelled. The transfer remains available."
                    : "Receipt was not confirmed. The transfer remains available for retry.";
                saveButton.disabled = false;
            }}
        }});
    </script>
</body>
</html>
"""
    )


@app.get("/download/{code}")
def download_transfer(code: str, _rate_limited: None = Depends(limit_transfers)):
    validate_transfer(code)
    try:
        directory_fd = acquire_transfer_lock(code)
    except TransferBusy:
        raise HTTPException(status_code=409, detail="Download already in progress") from None
    except (FileNotFoundError, NotADirectoryError):
        validate_transfer(code)
        raise HTTPException(status_code=404, detail="Transfer files not found") from None

    try:
        # A previous request may have completed between opening and locking.
        _, files = validate_transfer(code)
        token = secrets.token_urlsafe(32)
        token_hash = hashlib.sha256(token.encode()).hexdigest()
        create_download_attempt(code, token_hash)
        try:
            response, close = create_download_response(code, files, token)
        except Exception:
            discard_download_attempt(code, token_hash)
            raise
        return DownloadResponse(response, code, token_hash, directory_fd, close)
    except Exception:
        os.close(directory_fd)
        raise


class ReceiptAcknowledgment(BaseModel):
    token: str


@app.post("/download/{code}/receipt")
def acknowledge_receipt(
    code: str,
    acknowledgment: ReceiptAcknowledgment,
    _rate_limited: None = Depends(limit_receipts),
):
    validate_transfer(code)
    try:
        directory_fd = acquire_transfer_lock(code)
    except TransferBusy:
        raise HTTPException(status_code=409, detail="Download is still in progress") from None
    except (FileNotFoundError, NotADirectoryError):
        validate_transfer(code)
        raise HTTPException(status_code=404, detail="Transfer files not found") from None
    try:
        validate_transfer(code)
        token = acknowledgment.token
        if len(token) != 43:
            raise HTTPException(status_code=404, detail="Receipt token not found")
        token_hash = hashlib.sha256(token.encode()).hexdigest()
        state = receipt_state(code, token_hash)
        if state == "prepared":
            raise HTTPException(status_code=409, detail="Download has not finished sending")
        if state != "sent" or not complete_received_transfer(code, token_hash):
            raise HTTPException(status_code=404, detail="Receipt token not found")
        try:
            delete_transfer_files(code)
        finally:
            release_transfer_code(code)
        return {"status": "completed"}
    finally:
        os.close(directory_fd)


def create_download_response(code: str, files: list[Path], token: str):
    receipt_headers = {"X-FileForge-Receipt-Token": token, "Cache-Control": "no-store"}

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
            while chunk := archive.read(UPLOAD_CHUNK_SIZE):
                yield chunk

        return StreamingResponse(
            stream_archive(),
            media_type="application/zip",
            headers={
                "Content-Disposition": f'attachment; filename="fileforge-{code}.zip"',
                "Content-Length": str(archive_size),
                **receipt_headers,
            },
        ), archive.close

    file_path = files[0]

    return FileResponse(
        path=file_path,
        filename=file_path.name,
        media_type="application/octet-stream",
        headers=receipt_headers,
    ), None
