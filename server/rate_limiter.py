"""Small, bounded in-process fixed-window rate limiter."""

import math
import threading
import time
from collections import OrderedDict
from dataclasses import dataclass
from typing import Callable


@dataclass(frozen=True)
class RateLimit:
    requests: int
    window_seconds: int


class RateLimiter:
    """Track per-key windows while bounding retained keys and their lifetime."""

    def __init__(self, max_entries: int = 10_000, clock: Callable[[], float] = time.monotonic):
        if max_entries < 1:
            raise ValueError("max_entries must be positive")
        self.max_entries = max_entries
        self._clock = clock
        self._entries: OrderedDict[str, tuple[float, int]] = OrderedDict()
        self._lock = threading.Lock()

    def check(self, key: str, limit: RateLimit) -> int | None:
        """Return Retry-After seconds when blocked, otherwise record one request."""
        now = self._clock()
        window = max(1, limit.window_seconds)
        requests = max(1, limit.requests)
        with self._lock:
            self._remove_expired(now)
            entry = self._entries.get(key)
            if entry is not None:
                expires_at, count = entry
                if count >= requests:
                    return max(1, math.ceil(expires_at - now))
                self._entries[key] = (expires_at, count + 1)
                self._entries.move_to_end(key)
                return None

            while len(self._entries) >= self.max_entries:
                self._entries.popitem(last=False)
            self._entries[key] = (now + window, 1)
            return None

    def _remove_expired(self, now: float) -> None:
        # Expirations are not ordered by time after LRU updates, so scan the
        # bounded map and delete every stale record.
        for key, (expires_at, _) in list(self._entries.items()):
            if expires_at <= now:
                del self._entries[key]

    def clear(self) -> None:
        with self._lock:
            self._entries.clear()

    @property
    def entry_count(self) -> int:
        with self._lock:
            return len(self._entries)
