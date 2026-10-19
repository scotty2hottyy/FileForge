"""Log failure context without exception messages or request data."""

import logging
import traceback
from pathlib import Path

logger = logging.getLogger("fileforge.errors")


def log_failure(operation: str, exc: Exception) -> None:
    frames = traceback.extract_tb(exc.__traceback__)
    location = " > ".join(f"{Path(frame.filename).name}:{frame.lineno}" for frame in frames[-4:])
    logger.error("%s failed (%s) at %s", operation, type(exc).__name__, location)
