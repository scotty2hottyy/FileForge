import asyncio
import io
import json
import sqlite3
import sys
import tempfile
import unittest
import uuid
import zipfile
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

import anyio.to_thread

SERVER_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVER_DIR))

import file_storage
import main
import email_service
import cleanup_expired
import transfer_codes
import transfer_store
import upload_limits
from rate_limiter import RateLimit, RateLimiter


async def run_sync_inline(func, *args, **kwargs):
    return func(*args)


def multipart(fields=(), files=()):
    boundary = "fileforge-test-boundary"
    parts = []
    for name, value in fields:
        parts.append(
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n".encode()
        )
    for filename, data in files:
        parts.append(
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"files\"; filename=\"{filename}\"\r\n"
            "Content-Type: application/octet-stream\r\n\r\n".encode()
            + data + b"\r\n"
        )
    parts.append(f"--{boundary}--\r\n".encode())
    return b"".join(parts), boundary


async def request_upload(fields=(), files=(), authorization="Bearer test-key", suppress_server_exception=False,
                         client_ip="test", extra_headers=()):
    body, boundary = multipart(fields, files)
    headers = [(b"content-type", f"multipart/form-data; boundary={boundary}".encode())]
    if authorization is not None:
        headers.append((b"authorization", authorization.encode()))
    headers.extend(extra_headers)
    scope = {
        "type": "http", "asgi": {"version": "3.0"}, "http_version": "1.1",
        "method": "POST", "scheme": "https", "path": "/upload",
        "raw_path": b"/upload", "query_string": b"", "root_path": "",
        "headers": headers, "client": (client_ip, 1234), "server": ("test", 443),
    }
    messages = []
    received = False

    async def receive():
        nonlocal received
        if not received:
            received = True
            return {"type": "http.request", "body": body, "more_body": False}
        return {"type": "http.disconnect"}

    async def send(message):
        messages.append(message)

    try:
        await main.app(scope, receive, send)
    except Exception:
        if not suppress_server_exception or not any(message["type"] == "http.response.start" for message in messages):
            raise
    status = next(message["status"] for message in messages if message["type"] == "http.response.start")
    payload = b"".join(message.get("body", b"") for message in messages if message["type"] == "http.response.body")
    return status, json.loads(payload)


async def request_public_get(path, method="GET", send_hook=None, headers=(), extensions=None, body=b"",
                             suppress_server_exception=False, client_ip="test"):
    scope = {
        "type": "http", "asgi": {"version": "3.0", "spec_version": "2.4"},
        "http_version": "1.1", "method": method, "scheme": "https",
        "path": path, "raw_path": path.encode(), "query_string": b"",
        "root_path": "", "headers": list(headers), "client": (client_ip, 1234),
        "server": ("test", 443),
    }
    if extensions is not None:
        scope["extensions"] = extensions
    messages = []

    async def receive():
        return {"type": "http.request", "body": body, "more_body": False}

    async def send(message):
        if send_hook is not None:
            await send_hook(message)
        messages.append(message)

    try:
        await main.app(scope, receive, send)
    except Exception:
        if not suppress_server_exception or not any(message["type"] == "http.response.start" for message in messages):
            raise
    start = next(message for message in messages if message["type"] == "http.response.start")
    headers = {name.decode().lower(): value.decode() for name, value in start["headers"]}
    body = b"".join(message.get("body", b"") for message in messages if message["type"] == "http.response.body")
    return start["status"], headers, body


async def acknowledge(code, token, suppress_server_exception=False):
    return await request_public_get(
        f"/download/{code}/receipt",
        method="POST",
        headers=[(b"content-type", b"application/json")],
        body=json.dumps({"token": token}).encode(),
        suppress_server_exception=suppress_server_exception,
    )


async def poll_job(job_id, authorization="Bearer test-key", client_ip="test"):
    headers = [] if authorization is None else [(b"authorization", authorization.encode())]
    status, _, body = await request_public_get(f"/jobs/{job_id}", headers=headers, client_ip=client_ip)
    return status, json.loads(body)


class UploadTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.enterContext(patch.object(file_storage, "STORAGE_ROOT", root / "transfers"))
        self.enterContext(patch.object(transfer_store, "DB_PATH", root / "fileforge.db"))
        self.enterContext(patch.object(main, "API_KEY", "test-key"))
        main.RATE_LIMITER.clear()
        self.email = self.enterContext(patch.object(main, "send_transfer_email"))
        # The local Python 3.14 AnyIO worker stalls even for GET /health.
        self.enterContext(patch.object(anyio.to_thread, "run_sync", run_sync_inline))
        transfer_store.initialize_database()

    async def test_upload_multiple_files_persists_and_emails(self):
        status, result = await request_upload(
            [("recipient_email", "person@example.com")],
            [("one.txt", b"first"), ("two.pdf", b"second")],
        )
        self.assertEqual(status, 200)
        self.assertEqual(result["status"], "submitted")
        self.assertEqual(uuid.UUID(result["job_id"]).version, 4)
        self.assertEqual(result["recipient_email"], "person@example.com")
        self.assertEqual(result["file_count"], 2)
        self.assertEqual(result["transfer_url"], f"{main.TRANSFER_PUBLIC_BASE_URL}/transfer/{result['code']}")
        self.assertEqual((file_storage.get_transfer_directory(result["code"]) / "one.txt").read_bytes(), b"first")
        self.assertEqual((file_storage.get_transfer_directory(result["code"]) / "two.pdf").read_bytes(), b"second")
        record = transfer_store.get_transfer(result["code"])
        self.assertEqual(record["job_id"], result["job_id"])
        self.assertEqual(record["recipient_email"], "person@example.com")
        self.assertEqual([item["size"] for item in json.loads(record["file_info"])], [5, 6])
        lifetime = datetime.fromisoformat(record["expires_at"]) - datetime.fromisoformat(record["uploaded_at"])
        self.assertEqual(lifetime, transfer_store.TRANSFER_LIFETIME)
        self.email.assert_called_once_with(
            "person@example.com", result["code"], base_url=main.TRANSFER_PUBLIC_BASE_URL
        )

        page_status, _, page = await request_public_get(f"/transfer/{result['code']}")
        self.assertEqual(page_status, 200)
        self.assertIn(b"2 files (ZIP archive)", page)
        self.assertIn(f'/download/{result["code"]}'.encode(), page)
        self.assertIn(f'<a class="download" href="/download/{result["code"]}">'.encode(), page)
        self.assertIn(b"showSaveFilePicker", page)
        self.assertIn(b"/receipt", page)

        spooled_files = []
        original_spooled_file = tempfile.SpooledTemporaryFile

        def track_archive(*args, **kwargs):
            archive = original_spooled_file(*args, **kwargs)
            spooled_files.append(archive)
            return archive

        with patch.object(main.tempfile, "SpooledTemporaryFile", side_effect=track_archive):
            download_status, headers, body = await request_public_get(f"/download/{result['code']}")
        self.assertEqual(download_status, 200)
        self.assertEqual(len(spooled_files), 1)
        self.assertTrue(spooled_files[0].closed)
        self.assertEqual(headers["content-type"], "application/zip")
        self.assertIn(f'fileforge-{result["code"]}.zip', headers["content-disposition"])
        with zipfile.ZipFile(io.BytesIO(body)) as bundle:
            self.assertCountEqual(bundle.namelist(), ["one.txt", "two.pdf"])
            self.assertEqual(bundle.read("one.txt"), b"first")
            self.assertEqual(bundle.read("two.pdf"), b"second")
        self.assertTrue(file_storage.get_transfer_directory(result["code"]).exists())
        self.assertEqual(transfer_store.get_transfer(result["code"])["download_status"], "awaiting_receipt")
        self.assertIsNotNone(transfer_store.get_transfer(result["code"])["last_sent_at"])
        self.assertTrue(transfer_codes.is_transfer_code_active(result["code"]))
        self.assertEqual((await acknowledge(result["code"], headers["x-fileforge-receipt-token"]))[0], 200)
        self.assertFalse(file_storage.get_transfer_directory(result["code"]).exists())
        self.assertEqual(transfer_store.get_transfer(result["code"])["download_status"], "completed")
        self.assertFalse(transfer_codes.is_transfer_code_active(result["code"]))
        self.assertEqual((await request_public_get(f"/download/{result['code']}"))[0], 410)
        self.assertEqual((await request_public_get(f"/transfer/{result['code']}"))[0], 410)

    async def test_job_polling_auth_status_and_persistence(self):
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        job_id, code = uploaded["job_id"], uploaded["code"]
        self.assertEqual(await poll_job(job_id, None), (401, {"detail": "Unauthorized"}))
        self.assertEqual(await poll_job(job_id, "Bearer wrong"), (401, {"detail": "Unauthorized"}))
        with patch.object(main, "API_KEY", None):
            self.assertEqual(await poll_job(job_id), (500, {"detail": "Internal server error"}))
        self.assertEqual(await poll_job(job_id), (200, {"job_id": job_id, "status": "submitted"}))
        self.assertEqual(await poll_job(str(uuid.uuid4())), (404, {"detail": "Job not found"}))
        self.assertEqual(await poll_job("bad-id"), (404, {"detail": "Job not found"}))

        _, headers, body = await request_public_get(f"/download/{code}")
        self.assertEqual(body, b"first")
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertEqual(await poll_job(job_id), (200, {"job_id": job_id, "status": "submitted"}))

        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 200)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(await poll_job(job_id), (200, {"job_id": job_id, "status": "downloaded"}))
        transfer_store.initialize_database()  # Service-style database reopen.
        self.assertEqual(transfer_store.get_transfer(code)["job_id"], job_id)
        self.assertEqual(await poll_job(job_id), (200, {"job_id": job_id, "status": "downloaded"}))

    async def test_uploads_get_distinct_persistent_job_ids(self):
        first = (await request_upload(
            [("recipient_email", "person@example.com")], [("same.txt", b"one")]
        ))[1]
        second = (await request_upload(
            [("recipient_email", "person@example.com")], [("same.txt", b"two")]
        ))[1]
        self.assertNotEqual(first["job_id"], second["job_id"])
        self.assertNotEqual(first["code"], second["code"])
        with transfer_store.get_connection() as db:
            rows = db.execute("SELECT code, job_id FROM transfers").fetchall()
        self.assertEqual({row["job_id"] for row in rows}, {first["job_id"], second["job_id"]})

    async def test_expired_job_remains_pollable_after_cleanup_and_reopen(self):
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        job_id, code = uploaded["job_id"], uploaded["code"]
        old = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
        with transfer_store.get_connection() as db:
            db.execute(
                "UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                (old.isoformat(), datetime.now(timezone.utc).isoformat(), code),
            )
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 1)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(await poll_job(job_id), (200, {"job_id": job_id, "status": "expired"}))
        transfer_store.initialize_database()
        self.assertEqual(transfer_store.get_transfer(code)["job_id"], job_id)
        self.assertEqual(await poll_job(job_id), (200, {"job_id": job_id, "status": "expired"}))

    async def test_existing_routes_work_with_uploaded_file(self):
        self.assertEqual(main.health(), {"status": "ok"})
        self.assertEqual(main.protected_test("Bearer test-key"), {"status": "authorized"})
        paths = {route.path for route in main.app.routes}
        self.assertTrue({"/health", "/protected-test", "/transfer/{code}", "/download/{code}"}.issubset(paths))

        status, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        self.assertEqual(status, 200)
        code = result["code"]
        page_status, _, page = await request_public_get(f"/transfer/{code}")
        self.assertEqual(page_status, 200)
        self.assertIn(b"one.txt", page)
        self.assertNotIn(b"ZIP archive", page)
        download_status, headers, body = await request_public_get(f"/download/{code}")
        self.assertEqual(download_status, 200)
        self.assertEqual(body, b"first")
        self.assertIn("one.txt", headers["content-disposition"])
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertTrue(transfer_codes.is_transfer_code_active(code))
        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 200)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "completed")
        self.assertFalse(transfer_codes.is_transfer_code_active(code))
        self.assertEqual((await request_public_get(f"/transfer/{code}"))[0], 410)
        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 410)

    async def test_completion_requires_a_successful_download(self):
        status, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        self.assertEqual(status, 200)
        code = result["code"]
        self.assertEqual((await request_public_get(f"/download/{code}/complete", method="POST"))[0], 404)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertEqual((await acknowledge(code, "wrong"))[0], 404)

        observed = {}

        async def fail_send(message):
            if message["type"] == "http.response.start":
                observed["token"] = dict(message["headers"])[b"x-fileforge-receipt-token"].decode()
            if message["type"] == "http.response.body":
                raise OSError("client disconnected")

        with self.assertRaisesRegex(RuntimeError, "Response streaming failed"):
            await request_public_get(f"/download/{code}", send_hook=fail_send)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertEqual((await acknowledge(code, observed["token"]))[0], 404)

        status, headers, _ = await request_public_get(f"/download/{code}")
        self.assertEqual(status, 200)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertEqual((await acknowledge(code, "x" * 43))[0], 404)
        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 200)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 410)

    async def test_zip_send_failure_closes_temp_and_keeps_originals(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")],
            [("one.txt", b"first"), ("two.txt", b"second")],
        )
        code = result["code"]
        archives = []
        original_spooled_file = tempfile.SpooledTemporaryFile

        def track_archive(*args, **kwargs):
            archive = original_spooled_file(*args, **kwargs)
            archives.append(archive)
            return archive

        async def fail_send(message):
            if message["type"] == "http.response.body":
                raise OSError("client disconnected")

        with patch.object(main.tempfile, "SpooledTemporaryFile", side_effect=track_archive):
            with self.assertRaisesRegex(RuntimeError, "Response streaming failed"):
                await request_public_get(f"/download/{code}", send_hook=fail_send)
        self.assertEqual(len(archives), 1)
        self.assertTrue(archives[0].closed)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())

    async def test_concurrent_download_is_rejected_until_first_finishes(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        sending = asyncio.Event()
        finish = asyncio.Event()

        async def pause_body(message):
            if message["type"] == "http.response.body":
                sending.set()
                await finish.wait()

        first = asyncio.create_task(request_public_get(f"/download/{code}", send_hook=pause_body))
        try:
            await asyncio.wait_for(sending.wait(), timeout=2)
            self.assertEqual((await request_public_get(f"/download/{code}"))[0], 409)
            self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
            self.assertTrue(file_storage.get_transfer_directory(code).exists())
        finally:
            finish.set()
            self.assertEqual((await first)[0], 200)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        status, headers, _ = await request_public_get(f"/download/{code}")
        self.assertEqual(status, 200)
        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 200)
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 410)

    async def test_partial_range_does_not_complete_transfer(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        status, _, body = await request_public_get(
            f"/download/{code}", headers=[(b"range", b"bytes=0-1")]
        )
        self.assertEqual(status, 206)
        self.assertEqual(body, b"fi")
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())

    async def test_status_write_failure_preserves_files(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        with patch.object(main, "mark_download_sent", side_effect=RuntimeError("database unavailable")):
            with self.assertRaises(RuntimeError):
                await request_public_get(f"/download/{code}")
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertTrue(transfer_codes.is_transfer_code_active(code))
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 200)

    async def test_pathsend_extension_still_streams_and_completes(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        status, _, body = await request_public_get(
            f"/download/{code}", extensions={"http.response.pathsend": {}}
        )
        self.assertEqual(status, 200)
        self.assertEqual(body, b"first")
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertTrue(transfer_codes.is_transfer_code_active(code))

    async def test_receipt_before_send_and_old_attempt_are_rejected(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        sending = asyncio.Event()
        finish = asyncio.Event()
        observed = {}

        async def pause_body(message):
            if message["type"] == "http.response.start":
                observed["token"] = dict(message["headers"])[b"x-fileforge-receipt-token"].decode()
            if message["type"] == "http.response.body":
                sending.set()
                await finish.wait()

        first = asyncio.create_task(request_public_get(f"/download/{code}", send_hook=pause_body))
        try:
            await asyncio.wait_for(sending.wait(), timeout=2)
            self.assertEqual((await acknowledge(code, observed["token"]))[0], 409)
            self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        finally:
            finish.set()
            await first
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")

        _, newer_headers, _ = await request_public_get(f"/download/{code}")
        self.assertEqual((await acknowledge(code, observed["token"]))[0], 404)
        _, unrelated = await request_upload(
            [("recipient_email", "other@example.com")], [("other.txt", b"other")]
        )
        self.assertEqual((await acknowledge(unrelated["code"], newer_headers["x-fileforge-receipt-token"]))[0], 404)
        self.assertEqual((await acknowledge(code, newer_headers["x-fileforge-receipt-token"]))[0], 200)

    async def test_completed_file_cleanup_is_retried(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        _, headers, _ = await request_public_get(f"/download/{code}")
        with patch.object(main, "delete_transfer_files", side_effect=OSError("storage unavailable")):
            status, _, body = await acknowledge(
                code, headers["x-fileforge-receipt-token"], suppress_server_exception=True
            )
        self.assertEqual((status, json.loads(body)), (500, {"detail": "Internal server error"}))
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "completed")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(), 0)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertFalse(transfer_codes.is_transfer_code_active(code))

    async def test_direct_get_without_receipt_retains_files(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 200)
        self.assertEqual((await request_public_get(f"/transfer/{code}"))[0], 200)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertTrue(transfer_codes.is_transfer_code_active(code))

    async def test_expiration_uses_upload_time_and_is_idempotent(self):
        _, old = await request_upload(
            [("recipient_email", "person@example.com")], [("old.txt", b"old")]
        )
        _, fresh = await request_upload(
            [("recipient_email", "person@example.com")], [("new.txt", b"new")]
        )
        old_code, fresh_code = old["code"], fresh["code"]
        uploaded_at = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
        with transfer_store.get_connection() as db:
            db.execute(
                "UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                (uploaded_at.isoformat(), (uploaded_at + transfer_store.TRANSFER_LIFETIME).isoformat(), old_code),
            )
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 1)
        self.assertEqual(transfer_store.get_transfer(old_code)["download_status"], "expired")
        self.assertFalse(file_storage.get_transfer_directory(old_code).exists())
        self.assertFalse(transfer_codes.is_transfer_code_active(old_code))
        self.assertEqual((await request_public_get(f"/download/{old_code}"))[0], 410)
        self.assertEqual((await request_public_get(f"/transfer/{old_code}"))[0], 410)
        self.assertEqual(transfer_store.get_transfer(fresh_code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(fresh_code).exists())
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 0)

    async def test_expiration_removes_unacknowledged_sent_attempt(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        _, headers, _ = await request_public_get(f"/download/{code}")
        uploaded_at = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
        with transfer_store.get_connection() as db:
            db.execute(
                "UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                (uploaded_at.isoformat(), (uploaded_at + transfer_store.TRANSFER_LIFETIME).isoformat(), code),
            )
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 1)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "expired")
        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 410)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())

    async def test_legacy_metadata_migrates_to_seven_days(self):
        legacy_db = Path(self.temp.name) / "legacy.db"
        uploaded_at = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME / 2
        with closing(sqlite3.connect(legacy_db)) as db, db:
            db.execute(
                "CREATE TABLE transfers (code TEXT PRIMARY KEY, recipient_email TEXT NOT NULL, "
                "uploaded_at TEXT NOT NULL, expires_at TEXT NOT NULL, file_info TEXT NOT NULL, "
                "download_status TEXT NOT NULL DEFAULT 'pending')"
            )
            db.execute(
                "INSERT INTO transfers VALUES (?, ?, ?, ?, ?, ?)",
                ("Legacy123456", "old@example.com", uploaded_at.isoformat(),
                 (uploaded_at + transfer_store.TRANSFER_LIFETIME / 7).isoformat(), "[]", "pending"),
            )
        with patch.object(transfer_store, "DB_PATH", legacy_db):
            transfer_store.initialize_database()
            record = transfer_store.get_transfer("Legacy123456")
            self.assertEqual(
                datetime.fromisoformat(record["expires_at"]), uploaded_at + transfer_store.TRANSFER_LIFETIME
            )
            self.assertIn("last_sent_at", record)
            self.assertEqual(uuid.UUID(record["job_id"]).version, 4)
            transfer_store.initialize_database()
            self.assertEqual(transfer_store.get_transfer("Legacy123456")["job_id"], record["job_id"])
            self.assertTrue(transfer_codes.is_transfer_code_active("Legacy123456"))

    async def test_expiration_skips_active_download(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        sending = asyncio.Event()
        finish = asyncio.Event()

        async def pause_body(message):
            if message["type"] == "http.response.body":
                sending.set()
                await finish.wait()

        first = asyncio.create_task(request_public_get(f"/download/{code}", send_hook=pause_body))
        try:
            await asyncio.wait_for(sending.wait(), timeout=2)
            uploaded_at = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
            with transfer_store.get_connection() as db:
                db.execute(
                    "UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                    (uploaded_at.isoformat(), (uploaded_at + transfer_store.TRANSFER_LIFETIME).isoformat(), code),
                )
            self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 0)
            self.assertTrue(file_storage.get_transfer_directory(code).exists())
        finally:
            finish.set()
            await first
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 1)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "expired")

    async def test_invalid_or_missing_public_transfer(self):
        for path in ("/download/invalid!", "/download/Missing1234", "/transfer/Missing1234"):
            status, _, body = await request_public_get(path)
            self.assertEqual(status, 404)
            self.assertEqual(json.loads(body)["detail"], "Transfer not found")

    async def test_external_symlink_is_not_packaged(self):
        status, result = await request_upload(
            [("recipient_email", "person@example.com")],
            [("one.txt", b"first"), ("two.txt", b"second")],
        )
        self.assertEqual(status, 200)
        outside = Path(self.temp.name) / "outside.txt"
        outside.write_bytes(b"private")
        directory = file_storage.get_transfer_directory(result["code"])
        (directory / "two.txt").unlink()
        (directory / "two.txt").symlink_to(outside)
        download_status, _, _ = await request_public_get(f"/download/{result['code']}")
        self.assertEqual(download_status, 404)

    async def test_existing_code_is_not_reused(self):
        transfer_store.create_transfer("Existing1234", "old@example.com", "[]")
        with patch.object(main, "reserve_transfer_code", side_effect=["Existing1234", "Fresh123456"]), patch.object(main, "release_transfer_code") as release:
            status, result = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")]
            )
        self.assertEqual(status, 200)
        self.assertEqual(result["code"], "Fresh123456")
        self.assertEqual(transfer_store.get_transfer("Existing1234")["recipient_email"], "old@example.com")
        release.assert_called_once_with("Existing1234")

    async def test_completed_code_is_never_reserved_after_release_and_restart(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        _, headers, _ = await request_public_get(f"/download/{code}")
        self.assertEqual((await acknowledge(code, headers["x-fileforge-receipt-token"]))[0], 200)
        self.assertFalse(transfer_codes.is_transfer_code_active(code))
        transfer_store.initialize_database()  # Reopen the persistent database as on service startup.
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "completed")

        replacement = "FreshCode123"
        with patch.object(transfer_codes.secrets, "choice", side_effect=list(code + replacement)):
            reserved = transfer_codes.reserve_transfer_code()
        self.assertEqual(reserved, replacement)
        self.assertFalse(transfer_codes.is_transfer_code_active(code))
        transfer_codes.release_transfer_code(reserved)
        self.assertEqual((await request_public_get(f"/transfer/{code}"))[0], 410)
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 410)

    async def test_expired_code_is_never_reserved_after_cleanup_and_restart(self):
        _, result = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = result["code"]
        uploaded_at = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
        with transfer_store.get_connection() as db:
            db.execute(
                "UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                (uploaded_at.isoformat(), (uploaded_at + transfer_store.TRANSFER_LIFETIME).isoformat(), code),
            )
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 1)
        self.assertFalse(transfer_codes.is_transfer_code_active(code))
        transfer_store.initialize_database()
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "expired")

        replacement = "FreshCode123"
        with patch.object(transfer_codes.secrets, "choice", side_effect=list(code + replacement)):
            reserved = transfer_codes.reserve_transfer_code()
        self.assertEqual(reserved, replacement)
        self.assertFalse(transfer_codes.is_transfer_code_active(code))
        transfer_codes.release_transfer_code(reserved)
        self.assertEqual((await request_public_get(f"/transfer/{code}"))[0], 410)
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 410)

    async def test_active_code_collision_retries_and_exhaustion_is_bounded(self):
        code = transfer_codes.reserve_transfer_code()
        replacement = "FreshCode123"
        with patch.object(transfer_codes.secrets, "choice", side_effect=list(code + replacement)):
            reserved = transfer_codes.reserve_transfer_code()
        self.assertEqual(reserved, replacement)
        self.assertTrue(transfer_codes.is_transfer_code_active(code))
        with patch.object(transfer_codes, "MAX_ATTEMPTS", 2), patch.object(
            transfer_codes.secrets, "choice", side_effect=list(code * 2)
        ):
            with self.assertRaisesRegex(RuntimeError, "Unable to generate a unique transfer code"):
                transfer_codes.reserve_transfer_code()

    async def test_notification_uses_public_transfer_url(self):
        with patch.object(email_service, "SMTP_HOST", "smtp.test"), patch.object(email_service, "SMTP_USERNAME", "user"), patch.object(email_service, "SMTP_PASSWORD", "password"), patch.object(email_service, "FROM_EMAIL", "sender@example.com"), patch.object(email_service.smtplib, "SMTP") as smtp:
            email_service.send_transfer_email(
                "person@example.com", "AbCd1234EfGh", base_url=main.TRANSFER_PUBLIC_BASE_URL
            )
        message = smtp.return_value.__enter__.return_value.send_message.call_args.args[0]
        self.assertIn(
            "https://fileforge.sonniersolution.com/transfer/AbCd1234EfGh",
            message.get_content(),
        )

    async def test_auth_and_required_fields(self):
        fields = [("recipient_email", "person@example.com")]
        files = [("one.txt", b"first")]
        for authorization in (None, "Bearer wrong"):
            status, _ = await request_upload(fields, files, authorization)
            self.assertEqual(status, 401)
        self.assertEqual((await request_upload([], files))[0], 422)
        self.assertEqual((await request_upload(fields, []))[0], 422)
        self.assertEqual((await request_upload([("recipient_email", " ")], files))[0], 400)
        self.email.assert_not_called()

    async def test_size_limit_rolls_back(self):
        with patch.object(upload_limits, "MAX_FILE_SIZE", 3):
            status, _ = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"four")]
            )
        self.assertEqual(status, 413)
        self.assertEqual(list(file_storage.STORAGE_ROOT.iterdir()), [])
        with transfer_store.get_connection() as db:
            self.assertEqual(db.execute("SELECT count(*) FROM transfers").fetchone()[0], 0)
        with patch.object(upload_limits, "MAX_TRANSFER_SIZE", 5):
            status, _ = await request_upload(
                [("recipient_email", "person@example.com")],
                [("one.txt", b"abc"), ("two.txt", b"def")],
            )
        self.assertEqual(status, 413)
        self.assertEqual(list(file_storage.STORAGE_ROOT.iterdir()), [])
        self.email.assert_not_called()

    async def test_email_failure_rolls_back_metadata_files_and_reservation(self):
        self.email.side_effect = RuntimeError("SMTP unavailable")
        with patch.object(main, "reserve_transfer_code", return_value="TestCode1234"), patch.object(main, "release_transfer_code") as release:
            status, result = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")]
            )
        self.assertEqual(status, 502)
        self.assertEqual(result["detail"], "Unable to send transfer notification")
        self.assertIsNone(transfer_store.get_transfer("TestCode1234"))
        self.assertFalse(file_storage.get_transfer_directory("TestCode1234").exists())
        release.assert_called_once_with("TestCode1234")

    async def test_duplicate_filenames_roll_back(self):
        status, result = await request_upload(
            [("recipient_email", "person@example.com")],
            [("same.txt", b"a"), ("same.txt", b"b")],
        )
        self.assertEqual(status, 400)
        self.assertEqual(result["detail"], "Duplicate filenames are not allowed")
        self.assertEqual(list(file_storage.STORAGE_ROOT.iterdir()), [])
        self.email.assert_not_called()

    async def test_empty_file_and_missing_receipt_token_are_client_errors(self):
        status, result = await request_upload(
            [("recipient_email", "person@example.com")], [("empty.txt", b"")]
        )
        self.assertEqual((status, result), (400, {"detail": "Empty files are not allowed"}))
        self.assertEqual(list(file_storage.STORAGE_ROOT.iterdir()), [])
        with transfer_store.get_connection() as db:
            self.assertEqual(db.execute("SELECT count(*) FROM transfers").fetchone()[0], 0)
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        status, _, body = await request_public_get(
            f"/download/{uploaded['code']}/receipt", method="POST",
            headers=[(b"content-type", b"application/json")], body=b"{}",
        )
        self.assertEqual(status, 422)
        self.assertIn("detail", json.loads(body))

    async def test_missing_api_key_has_safe_response(self):
        with patch.object(main, "API_KEY", None):
            status, result = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")]
            )
        self.assertEqual((status, result), (500, {"detail": "Internal server error"}))

    async def test_upload_rate_limit_is_per_peer_and_keeps_api_auth(self):
        self.enterContext(patch.dict(main.RATE_LIMITS, {"uploads": RateLimit(1, 60)}))
        fields = [("recipient_email", "person@example.com")]
        files = [("one.txt", b"first")]
        self.assertEqual((await request_upload(fields, files, client_ip="192.0.2.1"))[0], 200)
        status, result = await request_upload(fields, files, client_ip="192.0.2.1")
        self.assertEqual((status, result), (429, {"detail": "Too many requests"}))
        self.assertEqual((await request_upload(
            fields, files, authorization="Bearer wrong", client_ip="192.0.2.1"
        ))[0], 401)
        self.assertEqual((await request_upload(fields, files, client_ip="192.0.2.2"))[0], 200)

    async def test_transfer_rate_limit_covers_page_and_download_and_ignores_forwarding_headers(self):
        self.enterContext(patch.dict(main.RATE_LIMITS, {"transfers": RateLimit(2, 60)}))
        status, _, _ = await request_public_get("/transfer/NotARealCode", client_ip="192.0.2.10")
        self.assertEqual(status, 404)
        status, _, _ = await request_public_get(
            "/download/NotARealCode", client_ip="192.0.2.10",
            headers=[(b"x-forwarded-for", b"198.51.100.9"), (b"cf-connecting-ip", b"198.51.100.9")],
        )
        self.assertEqual(status, 404)
        status, headers, body = await request_public_get("/transfer/NotARealCode", client_ip="192.0.2.10")
        self.assertEqual(status, 429)
        self.assertEqual(json.loads(body), {"detail": "Too many requests"})
        self.assertEqual(headers["retry-after"], "60")
        self.assertEqual(
            (await request_public_get("/transfer/NotARealCode", client_ip="192.0.2.11"))[0], 404
        )

    async def test_receipt_and_authenticated_job_polling_are_rate_limited(self):
        self.enterContext(patch.dict(main.RATE_LIMITS, {
            "receipts": RateLimit(1, 60), "jobs": RateLimit(1, 60),
        }))
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        receipt_path = f"/download/{uploaded['code']}/receipt"
        receipt_headers = [(b"content-type", b"application/json")]
        invalid_receipt = json.dumps({"token": "x" * 43}).encode()
        self.assertEqual((await request_public_get(
            receipt_path, method="POST", headers=receipt_headers, body=invalid_receipt,
            client_ip="192.0.2.20",
        ))[0], 404)
        self.assertEqual((await request_public_get(
            receipt_path, method="POST", headers=receipt_headers, body=invalid_receipt,
            client_ip="192.0.2.20",
        ))[0], 429)
        self.assertEqual((await poll_job(uploaded["job_id"], client_ip="192.0.2.21"))[0], 200)
        status, result = await poll_job(uploaded["job_id"], client_ip="192.0.2.21")
        self.assertEqual((status, result), (429, {"detail": "Too many requests"}))
        self.assertEqual((await poll_job(uploaded["job_id"], client_ip="192.0.2.22"))[0], 200)

    def test_rate_limiter_expires_entries_and_stays_bounded(self):
        now = [0.0]
        limiter = RateLimiter(max_entries=2, clock=lambda: now[0])
        limit = RateLimit(1, 10)
        self.assertIsNone(limiter.check("one", limit))
        self.assertIsNotNone(limiter.check("one", limit))
        self.assertIsNone(limiter.check("two", limit))
        self.assertIsNone(limiter.check("three", limit))
        self.assertEqual(limiter.entry_count, 2)
        now[0] = 11.0
        self.assertIsNone(limiter.check("four", limit))
        self.assertEqual(limiter.entry_count, 1)

    async def test_storage_write_and_database_insert_failures_roll_back(self):
        real_open = Path.open

        class FailingWriter:
            def __init__(self, path):
                self.file = real_open(path, "wb")
                self.writes = 0

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return self.file.__exit__(*args)

            def write(self, data):
                self.writes += 1
                if self.writes == 2:
                    raise OSError("PRIVATE_STORAGE_PATH")
                return self.file.write(data)

        def open_with_failure(path, mode="r", *args, **kwargs):
            if path.name == "one.txt" and mode == "wb":
                return FailingWriter(path)
            return real_open(path, mode, *args, **kwargs)

        with patch.object(main, "UPLOAD_CHUNK_SIZE", 2), patch.object(Path, "open", open_with_failure):
            with self.assertLogs("fileforge.errors") as logged:
                status, result = await request_upload(
                    [("recipient_email", "person@example.com")], [("one.txt", b"first")],
                    suppress_server_exception=True,
                )
        self.assertEqual((status, result), (500, {"detail": "Internal server error"}))
        self.assertNotIn("PRIVATE_STORAGE_PATH", str(logged.output))
        self.assertEqual(list(file_storage.STORAGE_ROOT.iterdir()), [])

        with patch.object(main, "create_transfer", side_effect=OSError("PRIVATE_DATABASE_URL")):
            status, result = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")],
                suppress_server_exception=True,
            )
        self.assertEqual((status, result), (500, {"detail": "Internal server error"}))
        self.assertEqual(list(file_storage.STORAGE_ROOT.iterdir()), [])
        with transfer_store.get_connection() as db:
            self.assertEqual(db.execute("SELECT count(*) FROM transfers").fetchone()[0], 0)

    async def test_rollback_failure_is_safe_and_other_cleanup_still_runs(self):
        self.email.side_effect = RuntimeError("PRIVATE_SMTP_PASSWORD")
        with patch.object(main, "delete_transfer", side_effect=OSError("PRIVATE_DATABASE_URL")):
            with self.assertLogs("fileforge.errors") as logged:
                status, result = await request_upload(
                    [("recipient_email", "person@example.com")], [("one.txt", b"first")],
                    suppress_server_exception=True,
                )
        self.assertEqual((status, result), (502, {"detail": "Unable to send transfer notification"}))
        self.assertNotIn("PRIVATE_SMTP_PASSWORD", str(logged.output))
        self.assertNotIn("PRIVATE_DATABASE_URL", str(logged.output))
        with transfer_store.get_connection() as db:
            code = db.execute("SELECT code FROM transfers").fetchone()[0]
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertFalse(transfer_codes.is_transfer_code_active(code))

    async def test_file_rollback_failure_is_recovered_by_expiration_cleanup(self):
        self.email.side_effect = RuntimeError("PRIVATE_SMTP_PASSWORD")
        with patch.object(main, "delete_transfer_files", side_effect=OSError("PRIVATE_STORAGE_PATH")):
            status, result = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")],
                suppress_server_exception=True,
            )
        self.assertEqual((status, result), (502, {"detail": "Unable to send transfer notification"}))
        with transfer_store.get_connection() as db:
            code = db.execute("SELECT code FROM transfers").fetchone()[0]
            old = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
            db.execute("UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                       (old.isoformat(), datetime.now(timezone.utc).isoformat(), code))
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertTrue(transfer_codes.is_transfer_code_active(code))
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(datetime.now(timezone.utc)), 1)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "expired")
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertFalse(transfer_codes.is_transfer_code_active(code))

    async def test_unrecorded_upload_releases_code_when_file_cleanup_fails(self):
        with patch.object(main, "delete_transfer_files", side_effect=OSError("PRIVATE_STORAGE_PATH")):
            with self.assertLogs("fileforge.errors") as logged:
                status, result = await request_upload(
                    [("recipient_email", "person@example.com")], [("empty.txt", b"")]
                )
        self.assertEqual((status, result), (400, {"detail": "Empty files are not allowed"}))
        self.assertNotIn("PRIVATE_STORAGE_PATH", str(logged.output))
        leftovers = list(file_storage.STORAGE_ROOT.iterdir())
        self.assertEqual(len(leftovers), 1)
        old_code = leftovers[0].name
        self.assertIsNone(transfer_store.get_transfer(old_code))
        self.assertFalse(transfer_codes.is_transfer_code_active(old_code))

        # The abandoned directory causes a retry without holding its code.
        replacement = "FreshCode123"
        with patch.object(transfer_codes.secrets, "choice", side_effect=list(old_code + replacement)):
            status, uploaded = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")]
            )
        self.assertEqual(status, 200)
        self.assertEqual(uploaded["code"], replacement)
        self.assertFalse(transfer_codes.is_transfer_code_active(old_code))

    async def test_release_failure_is_logged_without_masking_upload_error(self):
        with patch.object(main, "delete_transfer_files", side_effect=OSError("PRIVATE_STORAGE_PATH")), \
             patch.object(main, "release_transfer_code", side_effect=OSError("PRIVATE_DATABASE_URL")):
            with self.assertLogs("fileforge.errors") as logged:
                status, result = await request_upload(
                    [("recipient_email", "person@example.com")], [("empty.txt", b"")]
                )
        self.assertEqual((status, result), (400, {"detail": "Empty files are not allowed"}))
        self.assertIn("Upload file rollback failed", str(logged.output))
        self.assertIn("Upload reservation rollback failed", str(logged.output))
        self.assertNotIn("PRIVATE_STORAGE_PATH", str(logged.output))
        self.assertNotIn("PRIVATE_DATABASE_URL", str(logged.output))
        with transfer_store.get_connection() as db:
            code = db.execute("SELECT code FROM code_reservations").fetchone()[0]
            self.assertEqual(db.execute("SELECT count(*) FROM transfers").fetchone()[0], 0)
        transfer_codes.release_transfer_code(code)

    async def test_reservation_and_directory_creation_failures_are_safe(self):
        fields = [("recipient_email", "person@example.com")]
        files = [("one.txt", b"first")]
        with patch.object(main, "reserve_transfer_code", side_effect=RuntimeError("PRIVATE_CODE_STATE")):
            status, result = await request_upload(fields, files, suppress_server_exception=True)
        self.assertEqual((status, result), (500, {"detail": "Internal server error"}))
        with patch.object(main, "create_transfer_directory", side_effect=OSError("PRIVATE_STORAGE_PATH")):
            status, result = await request_upload(fields, files, suppress_server_exception=True)
        self.assertEqual((status, result), (500, {"detail": "Internal server error"}))
        with transfer_store.get_connection() as db:
            self.assertEqual(db.execute("SELECT count(*) FROM code_reservations").fetchone()[0], 0)
            self.assertEqual(db.execute("SELECT count(*) FROM transfers").fetchone()[0], 0)

    async def test_missing_file_and_storage_read_failure(self):
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = uploaded["code"]
        (file_storage.get_transfer_directory(code) / "one.txt").unlink()
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 404)
        with patch.object(main, "list_transfer_files", side_effect=OSError("PRIVATE_STORAGE_PATH")):
            status, _, body = await request_public_get(
                f"/download/{code}", suppress_server_exception=True
            )
            page_status, _, page = await request_public_get(
                f"/transfer/{code}", suppress_server_exception=True
            )
        self.assertEqual((status, json.loads(body)), (500, {"detail": "Internal server error"}))
        self.assertEqual(page_status, 500)
        self.assertIn(b"Transfer temporarily unavailable", page)
        self.assertNotIn(b"PRIVATE_STORAGE_PATH", page)

    async def test_zip_failure_keeps_transfer_available(self):
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")],
            [("one.txt", b"first"), ("two.txt", b"second")],
        )
        code = uploaded["code"]
        with patch.object(main.zipfile, "ZipFile", side_effect=OSError("PRIVATE_ZIP_PATH")):
            status, _, body = await request_public_get(
                f"/download/{code}", suppress_server_exception=True
            )
        self.assertEqual((status, json.loads(body)), (500, {"detail": "Internal server error"}))
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertEqual((await request_public_get(f"/download/{code}"))[0], 200)

    async def test_receipt_database_failure_can_retry(self):
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = uploaded["code"]
        _, headers, _ = await request_public_get(f"/download/{code}")
        token = headers["x-fileforge-receipt-token"]
        with patch.object(main, "complete_received_transfer", side_effect=OSError("PRIVATE_DATABASE_URL")):
            status, _, body = await acknowledge(code, token, suppress_server_exception=True)
        self.assertEqual((status, json.loads(body)), (500, {"detail": "Internal server error"}))
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "awaiting_receipt")
        self.assertEqual((await acknowledge(code, token))[0], 200)

    async def test_cleanup_database_failure_is_logged_without_secrets(self):
        with patch.object(cleanup_expired, "list_cleanup_candidates", side_effect=OSError("PRIVATE_DATABASE_URL")):
            with self.assertLogs("fileforge.errors") as logged:
                with self.assertRaisesRegex(RuntimeError, "Unable to read expiration candidates"):
                    cleanup_expired.cleanup_expired_transfers()
        self.assertNotIn("PRIVATE_DATABASE_URL", str(logged.output))

    async def test_expiration_update_and_delete_failures_can_retry(self):
        _, uploaded = await request_upload(
            [("recipient_email", "person@example.com")], [("one.txt", b"first")]
        )
        code = uploaded["code"]
        old = datetime.now(timezone.utc) - transfer_store.TRANSFER_LIFETIME
        with transfer_store.get_connection() as db:
            db.execute("UPDATE transfers SET uploaded_at = ?, expires_at = ? WHERE code = ?",
                       (old.isoformat(), datetime.now(timezone.utc).isoformat(), code))
        now = datetime.now(timezone.utc)
        with patch.object(cleanup_expired, "mark_transfer_expired", side_effect=OSError("PRIVATE_DATABASE_URL")):
            with self.assertRaisesRegex(RuntimeError, "Failed to clean 1 transfers"):
                cleanup_expired.cleanup_expired_transfers(now)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        with patch.object(cleanup_expired, "delete_transfer_files", side_effect=OSError("PRIVATE_STORAGE_PATH")):
            with self.assertRaisesRegex(RuntimeError, "Failed to clean 1 transfers"):
                cleanup_expired.cleanup_expired_transfers(now)
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "expired")
        self.assertTrue(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(cleanup_expired.cleanup_expired_transfers(now), 0)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())


if __name__ == "__main__":
    unittest.main()
