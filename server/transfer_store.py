import sqlite3
from datetime import datetime, timedelta, timezone
from pathlib import Path

DB_PATH = Path(__file__).parent / "fileforge.db"
TRANSFER_LIFETIME = timedelta(days=7)


class ClosingConnection(sqlite3.Connection):
    def __exit__(self, *args):
        try:
            return super().__exit__(*args)
        finally:
            self.close()


def get_connection():
    connection = sqlite3.connect(DB_PATH, factory=ClosingConnection)
    connection.row_factory = sqlite3.Row
    return connection


def initialize_database():
    with get_connection() as db:
        db.execute(
            """
            CREATE TABLE IF NOT EXISTS transfers (
                code TEXT PRIMARY KEY,
                recipient_email TEXT NOT NULL,
                uploaded_at TEXT NOT NULL,
                expires_at TEXT NOT NULL,
                file_info TEXT NOT NULL,
                download_status TEXT NOT NULL DEFAULT 'pending',
                last_sent_at TEXT
            )
            """
        )
        columns = {row["name"] for row in db.execute("PRAGMA table_info(transfers)")}
        if "last_sent_at" not in columns:
            db.execute("ALTER TABLE transfers ADD COLUMN last_sent_at TEXT")
        db.execute(
            """
            CREATE TABLE IF NOT EXISTS download_attempts (
                token_hash TEXT PRIMARY KEY,
                code TEXT NOT NULL,
                state TEXT NOT NULL,
                created_at TEXT NOT NULL,
                sent_at TEXT
            )
            """
        )
        db.execute("CREATE INDEX IF NOT EXISTS download_attempts_code ON download_attempts(code)")
        db.execute("CREATE TABLE IF NOT EXISTS code_reservations (code TEXT PRIMARY KEY)")
        db.execute(
            "INSERT OR IGNORE INTO code_reservations(code) "
            "SELECT code FROM transfers WHERE download_status IN ('pending', 'awaiting_receipt')"
        )

        # Earlier releases stored a 24-hour expiration. Migrate once, using
        # uploaded_at as the source of truth for the seven-day lifetime.
        if db.execute("PRAGMA user_version").fetchone()[0] < 1:
            for row in db.execute("SELECT code, uploaded_at FROM transfers").fetchall():
                uploaded_at = datetime.fromisoformat(row["uploaded_at"])
                expires_at = uploaded_at + TRANSFER_LIFETIME
                db.execute(
                    "UPDATE transfers SET expires_at = ? WHERE code = ?",
                    (expires_at.isoformat(), row["code"]),
                )
            db.execute("PRAGMA user_version = 1")


def create_transfer(code: str, recipient_email: str, file_info: str):
    uploaded_at = datetime.now(timezone.utc)
    expires_at = uploaded_at + TRANSFER_LIFETIME
    with get_connection() as db:
        db.execute(
            """
            INSERT INTO transfers (
                code, recipient_email, uploaded_at, expires_at, file_info, download_status
            ) VALUES (?, ?, ?, ?, ?, 'pending')
            """,
            (code, recipient_email, uploaded_at.isoformat(), expires_at.isoformat(), file_info),
        )


def get_transfer(code: str):
    with get_connection() as db:
        row = db.execute("SELECT * FROM transfers WHERE code = ?", (code,)).fetchone()
    return dict(row) if row else None


def create_download_attempt(code: str, token_hash: str) -> None:
    with get_connection() as db:
        db.execute(
            "INSERT INTO download_attempts (token_hash, code, state, created_at) VALUES (?, ?, 'prepared', ?)",
            (token_hash, code, datetime.now(timezone.utc).isoformat()),
        )


def mark_download_sent(code: str, token_hash: str) -> None:
    sent_at = datetime.now(timezone.utc).isoformat()
    with get_connection() as db:
        result = db.execute(
            "UPDATE download_attempts SET state = 'sent', sent_at = ? "
            "WHERE code = ? AND token_hash = ? AND state = 'prepared'",
            (sent_at, code, token_hash),
        )
        if result.rowcount != 1:
            raise RuntimeError("Download attempt is unavailable")
        db.execute(
            "DELETE FROM download_attempts WHERE code = ? AND token_hash != ?",
            (code, token_hash),
        )
        result = db.execute(
            "UPDATE transfers SET download_status = 'awaiting_receipt', last_sent_at = ? "
            "WHERE code = ? AND download_status IN ('pending', 'awaiting_receipt')",
            (sent_at, code),
        )
        if result.rowcount != 1:
            raise RuntimeError("Transfer is unavailable")


def discard_download_attempt(code: str, token_hash: str) -> None:
    with get_connection() as db:
        db.execute(
            "DELETE FROM download_attempts WHERE code = ? AND token_hash = ? AND state = 'prepared'",
            (code, token_hash),
        )


def receipt_state(code: str, token_hash: str) -> str | None:
    with get_connection() as db:
        row = db.execute(
            "SELECT state FROM download_attempts WHERE code = ? AND token_hash = ?",
            (code, token_hash),
        ).fetchone()
    return row["state"] if row else None


def complete_received_transfer(code: str, token_hash: str) -> bool:
    with get_connection() as db:
        attempt = db.execute(
            "SELECT state FROM download_attempts WHERE code = ? AND token_hash = ?",
            (code, token_hash),
        ).fetchone()
        if attempt is None or attempt["state"] != "sent":
            return False
        result = db.execute(
            "UPDATE transfers SET download_status = 'completed' "
            "WHERE code = ? AND download_status = 'awaiting_receipt'",
            (code,),
        )
        if result.rowcount != 1:
            return False
        db.execute("DELETE FROM download_attempts WHERE code = ?", (code,))
    return True


def list_cleanup_candidates(now: datetime) -> list[dict]:
    cutoff = now.astimezone(timezone.utc) - TRANSFER_LIFETIME
    with get_connection() as db:
        rows = db.execute(
            "SELECT * FROM transfers WHERE "
            "(download_status IN ('pending', 'awaiting_receipt') AND uploaded_at <= ?) "
            "OR download_status IN ('expired', 'completed')",
            (cutoff.isoformat(),),
        ).fetchall()
    return [dict(row) for row in rows]


def mark_transfer_expired(code: str) -> bool:
    with get_connection() as db:
        result = db.execute(
            "UPDATE transfers SET download_status = 'expired' "
            "WHERE code = ? AND download_status IN ('pending', 'awaiting_receipt')",
            (code,),
        )
        db.execute("DELETE FROM download_attempts WHERE code = ?", (code,))
    return result.rowcount == 1


def delete_transfer(code: str) -> None:
    with get_connection() as db:
        db.execute("DELETE FROM download_attempts WHERE code = ?", (code,))
        db.execute("DELETE FROM transfers WHERE code = ?", (code,))


initialize_database()
