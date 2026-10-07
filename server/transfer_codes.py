import secrets
import string
import threading

CODE_LENGTH = 12
ALPHABET = string.ascii_letters + string.digits
MAX_ATTEMPTS = 100

_active_codes: set[str] = set()
_lock = threading.Lock()


def reserve_transfer_code(length: int = CODE_LENGTH) -> str:
    """Generate and reserve a unique code for an active transfer."""
    if length < 8:
        raise ValueError("Transfer codes must be at least 8 characters")

    with _lock:
        for _ in range(MAX_ATTEMPTS):
            code = "".join(secrets.choice(ALPHABET) for _ in range(length))

            if code not in _active_codes:
                _active_codes.add(code)
                return code

    raise RuntimeError("Unable to generate a unique transfer code")


def release_transfer_code(code: str) -> None:
    """Release a code when its transfer completes or expires."""
    with _lock:
        _active_codes.discard(code)


def is_transfer_code_active(code: str) -> bool:
    """Return whether a code is currently reserved."""
    with _lock:
        return code in _active_codes
