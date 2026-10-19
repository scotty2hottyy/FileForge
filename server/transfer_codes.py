import secrets
import sqlite3
import string

from transfer_store import get_connection

CODE_LENGTH = 12
ALPHABET = string.ascii_letters + string.digits
MAX_ATTEMPTS = 100


def reserve_transfer_code(length: int = CODE_LENGTH) -> str:
    """Reserve a code absent from both active reservations and transfer history."""
    if length < 8:
        raise ValueError("Transfer codes must be at least 8 characters")

    for _ in range(MAX_ATTEMPTS):
        code = "".join(secrets.choice(ALPHABET) for _ in range(length))
        try:
            with get_connection() as db:
                result = db.execute(
                    "INSERT INTO code_reservations (code) "
                    "SELECT ? WHERE NOT EXISTS (SELECT 1 FROM transfers WHERE code = ?)",
                    (code, code),
                )
        except sqlite3.IntegrityError:
            continue
        if result.rowcount == 1:
            return code

    raise RuntimeError("Unable to generate a unique transfer code")


def release_transfer_code(code: str) -> None:
    with get_connection() as db:
        db.execute("DELETE FROM code_reservations WHERE code = ?", (code,))


def is_transfer_code_active(code: str) -> bool:
    with get_connection() as db:
        return db.execute(
            "SELECT 1 FROM code_reservations WHERE code = ?", (code,)
        ).fetchone() is not None
