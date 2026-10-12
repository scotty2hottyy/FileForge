import shutil
from pathlib import Path

STORAGE_ROOT = Path("/srv/data/fileforge/transfers")


def get_transfer_directory(code: str) -> Path:
    return STORAGE_ROOT / code


def create_transfer_directory(code: str) -> Path:
    directory = get_transfer_directory(code)
    directory.mkdir(parents=True, exist_ok=False)
    return directory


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
