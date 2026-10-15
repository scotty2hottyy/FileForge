import io
import json
import sys
import tempfile
import unittest
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

import anyio.to_thread

SERVER_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVER_DIR))

import file_storage
import main
import email_service
import transfer_store
import upload_limits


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


async def request_upload(fields=(), files=(), authorization="Bearer test-key"):
    body, boundary = multipart(fields, files)
    headers = [(b"content-type", f"multipart/form-data; boundary={boundary}".encode())]
    if authorization is not None:
        headers.append((b"authorization", authorization.encode()))
    scope = {
        "type": "http", "asgi": {"version": "3.0"}, "http_version": "1.1",
        "method": "POST", "scheme": "https", "path": "/upload",
        "raw_path": b"/upload", "query_string": b"", "root_path": "",
        "headers": headers, "client": ("test", 1234), "server": ("test", 443),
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

    await main.app(scope, receive, send)
    status = next(message["status"] for message in messages if message["type"] == "http.response.start")
    payload = b"".join(message.get("body", b"") for message in messages if message["type"] == "http.response.body")
    return status, json.loads(payload)


async def request_public_get(path, method="GET"):
    scope = {
        "type": "http", "asgi": {"version": "3.0", "spec_version": "2.4"},
        "http_version": "1.1", "method": method, "scheme": "https",
        "path": path, "raw_path": path.encode(), "query_string": b"",
        "root_path": "", "headers": [], "client": ("test", 1234),
        "server": ("test", 443),
    }
    messages = []

    async def receive():
        return {"type": "http.request", "body": b"", "more_body": False}

    async def send(message):
        messages.append(message)

    await main.app(scope, receive, send)
    start = next(message for message in messages if message["type"] == "http.response.start")
    headers = {name.decode().lower(): value.decode() for name, value in start["headers"]}
    body = b"".join(message.get("body", b"") for message in messages if message["type"] == "http.response.body")
    return start["status"], headers, body


class UploadTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.enterContext(patch.object(file_storage, "STORAGE_ROOT", root / "transfers"))
        self.enterContext(patch.object(transfer_store, "DB_PATH", root / "fileforge.db"))
        self.enterContext(patch.object(main, "API_KEY", "test-key"))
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
        self.assertEqual(result["recipient_email"], "person@example.com")
        self.assertEqual(result["file_count"], 2)
        self.assertEqual(result["transfer_url"], f"{main.TRANSFER_PUBLIC_BASE_URL}/transfer/{result['code']}")
        self.assertEqual((file_storage.get_transfer_directory(result["code"]) / "one.txt").read_bytes(), b"first")
        self.assertEqual((file_storage.get_transfer_directory(result["code"]) / "two.pdf").read_bytes(), b"second")
        record = transfer_store.get_transfer(result["code"])
        self.assertEqual(record["recipient_email"], "person@example.com")
        self.assertEqual([item["size"] for item in json.loads(record["file_info"])], [5, 6])
        hours = (datetime.fromisoformat(record["expires_at"]) - datetime.fromisoformat(record["uploaded_at"])).total_seconds() / 3600
        self.assertAlmostEqual(hours, 24, places=2)
        self.email.assert_called_once_with(
            "person@example.com", result["code"], base_url=main.TRANSFER_PUBLIC_BASE_URL
        )

        page_status, _, page = await request_public_get(f"/transfer/{result['code']}")
        self.assertEqual(page_status, 200)
        self.assertIn(b"2 files (ZIP archive)", page)
        self.assertIn(f'/download/{result["code"]}'.encode(), page)
        self.assertIn(b"showSaveFilePicker", page)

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
        self.assertEqual(transfer_store.get_transfer(result["code"])["download_status"], "pending")
        completion_status, _, completion_body = await request_public_get(
            f"/download/{result['code']}/complete", method="POST"
        )
        self.assertEqual(completion_status, 200)
        self.assertEqual(json.loads(completion_body), {"status": "completed"})
        self.assertFalse(file_storage.get_transfer_directory(result["code"]).exists())
        self.assertEqual(transfer_store.get_transfer(result["code"])["download_status"], "completed")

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
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "pending")
        completion_status, _, _ = await request_public_get(
            f"/download/{code}/complete", method="POST"
        )
        self.assertEqual(completion_status, 200)
        self.assertFalse(file_storage.get_transfer_directory(code).exists())
        self.assertEqual(transfer_store.get_transfer(code)["download_status"], "completed")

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
        transfer_store.create_transfer(
            "Existing1234", "old@example.com", datetime.now(timezone.utc), "[]"
        )
        with patch.object(main, "reserve_transfer_code", side_effect=["Existing1234", "Fresh123456"]), patch.object(main, "release_transfer_code") as release:
            status, result = await request_upload(
                [("recipient_email", "person@example.com")], [("one.txt", b"first")]
            )
        self.assertEqual(status, 200)
        self.assertEqual(result["code"], "Fresh123456")
        self.assertEqual(transfer_store.get_transfer("Existing1234")["recipient_email"], "old@example.com")
        release.assert_called_once_with("Existing1234")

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
        self.assertEqual(transfer_store.get_connection().execute("SELECT count(*) FROM transfers").fetchone()[0], 0)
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


if __name__ == "__main__":
    unittest.main()
