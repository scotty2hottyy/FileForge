import fcntl
import os
import shutil
from pathlib import Path

STORAGE_ROOT = Path("/srv/data/fileforge/transfers")


class TransferBusy(Exception):
    pass


def get_transfer_directory(code: str) -> Path:
    return STORAGE_ROOT / code


def create_transfer_directory(code: str) -> Path:
    directory = get_transfer_directory(code)
    directory.mkdir(parents=True, exist_ok=False)
    return directory


def acquire_transfer_lock(code: str, *, blocking: bool = False) -> int:
    """Lock the directory inode, including across server and cleanup processes."""
    fd = os.open(get_transfer_directory(code), os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        operation = fcntl.LOCK_EX | (0 if blocking else fcntl.LOCK_NB)
        fcntl.flock(fd, operation)
    except BlockingIOError:
        os.close(fd)
        raise TransferBusy from None
    except BaseException:
        os.close(fd)
        raise
    return fd


def save_file(code: str, filename: str, data: bytes) -> Path:
    directory = get_transfer_directory(code)
    directory.mkdir(parents=True, exist_ok=True)

    safe_name = Path(filename).name
    if not safe_name:
        raise ValueError("Invalid filename")

    path = directory / safe_name
    path.write_bytes(data)

    return path


def list_transfer_files(code: str) -> list[Path]:
    directory = get_transfer_directory(code)

    if not directory.exists():
        return []

    return [path for path in directory.iterdir() if path.is_file()]


def delete_transfer_files(code: str) -> None:
    directory = get_transfer_directory(code)

    if directory.exists():
        shutil.rmtree(directory)
