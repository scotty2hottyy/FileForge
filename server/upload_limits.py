import os

DEFAULT_MAX_FILE_SIZE = 500 * 1024 * 1024
DEFAULT_MAX_TRANSFER_SIZE = 2 * 1024 * 1024 * 1024


def _get_limit(name: str, default: int) -> int:
    value = os.environ.get(name)

    if value is None:
        return default

    limit = int(value)

    if limit <= 0:
        raise ValueError(f"{name} must be greater than zero")

    return limit


MAX_FILE_SIZE = _get_limit(
    "FILEFORGE_MAX_FILE_SIZE",
    DEFAULT_MAX_FILE_SIZE,
)

MAX_TRANSFER_SIZE = _get_limit(
    "FILEFORGE_MAX_TRANSFER_SIZE",
    DEFAULT_MAX_TRANSFER_SIZE,
)


def validate_file_size(size: int) -> None:
    if size > MAX_FILE_SIZE:
        raise ValueError(
            f"File exceeds maximum size of {MAX_FILE_SIZE} bytes"
        )


def validate_transfer_size(file_sizes: list[int]) -> None:
    for size in file_sizes:
        validate_file_size(size)

    total_size = sum(file_sizes)

    if total_size > MAX_TRANSFER_SIZE:
        raise ValueError(
            f"Transfer exceeds maximum size of {MAX_TRANSFER_SIZE} bytes"
        )
