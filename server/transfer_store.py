import sqlite3
from datetime import datetime, timezone
from pathlib import Path

DB_PATH = Path(__file__).parent / "fileforge.db"


def get_connection():
    connection = sqlite3.connect(DB_PATH)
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
                download_status TEXT NOT NULL DEFAULT 'pending'
            )
            """
        )


def create_transfer(
    code: str,
    recipient_email: str,
    expires_at: datetime,
    file_info: str,
):
    uploaded_at = datetime.now(timezone.utc)

    with get_connection() as db:
        db.execute(
            """
            INSERT INTO transfers (
                code,
                recipient_email,
                uploaded_at,
                expires_at,
                file_info,
                download_status
            )
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (
                code,
                recipient_email,
                uploaded_at.isoformat(),
                expires_at.astimezone(timezone.utc).isoformat(),
                file_info,
                "pending",
            ),
        )


def get_transfer(code: str):
    with get_connection() as db:
        row = db.execute(
            "SELECT * FROM transfers WHERE code = ?",
            (code,),
        ).fetchone()

    return dict(row) if row else None


def update_download_status(code: str, status: str):
    with get_connection() as db:
        db.execute(
            "UPDATE transfers SET download_status = ? WHERE code = ?",
            (status, code),
        )


def delete_transfer(code: str) -> None:
    with get_connection() as db:
        db.execute("DELETE FROM transfers WHERE code = ?", (code,))


initialize_database()
