"""Expire transfers seven days after upload. Safe to run repeatedly."""

import os
import logging
from datetime import datetime, timezone

from file_storage import (
    TransferBusy,
    acquire_transfer_lock,
    delete_transfer_files,
    get_transfer_directory,
)
from transfer_codes import release_transfer_code
from transfer_store import (
    TRANSFER_LIFETIME,
    get_transfer,
    list_cleanup_candidates,
    mark_transfer_expired,
)

logger = logging.getLogger(__name__)


def cleanup_expired_transfers(now: datetime | None = None) -> int:
    now = now or datetime.now(timezone.utc)
    expired_count = 0
    failures = 0
    for candidate in list_cleanup_candidates(now):
        try:
            expired_count += cleanup_candidate(candidate["code"], now)
        except Exception:
            failures += 1
            logger.exception("Unable to clean transfer %s", candidate["code"])
    if failures:
        raise RuntimeError(f"Failed to clean {failures} transfers")
    return expired_count


def cleanup_candidate(code: str, now: datetime) -> int:
    try:
        directory_fd = acquire_transfer_lock(code)
    except TransferBusy:
        return 0
    except (FileNotFoundError, NotADirectoryError):
        directory_fd = None

    try:
        transfer = get_transfer(code)
        if transfer is None:
            return 0
        if transfer["download_status"] == "completed":
            try:
                delete_transfer_files(code)
            finally:
                release_transfer_code(code)
            return 0
        if transfer["download_status"] != "expired" and (
            datetime.fromisoformat(transfer["uploaded_at"]) + TRANSFER_LIFETIME
        ) > now:
            return 0
        if transfer["download_status"] == "expired" and not get_transfer_directory(code).exists():
            release_transfer_code(code)
            return 0
        newly_expired = mark_transfer_expired(code)
        try:
            delete_transfer_files(code)
        finally:
            release_transfer_code(code)
        return int(newly_expired)
    finally:
        if directory_fd is not None:
            os.close(directory_fd)


if __name__ == "__main__":
    print(f"Expired {cleanup_expired_transfers()} transfers")
