import threading
import time

MAX_FAILURES = 10
WINDOW_SECONDS = 15 * 60


class LoginLimiter:
    """Counts wrong passwords per caller and username, in this process's memory.

    The caller's address is part of the key, so a stranger guessing passwords
    cannot lock the real user out.
    """

    def __init__(self) -> None:
        self._failures: dict[tuple[str, str], list[float]] = {}
        self._lock = threading.Lock()

    def is_blocked(self, address: str, username: str) -> bool:
        with self._lock:
            return len(self._recent((address, username))) >= MAX_FAILURES

    def record_failure(self, address: str, username: str) -> None:
        with self._lock:
            for key in list(self._failures):
                self._recent(key)
            self._failures.setdefault((address, username), []).append(time.monotonic())

    def clear(self, address: str, username: str) -> None:
        with self._lock:
            self._failures.pop((address, username), None)

    def reset(self) -> None:
        with self._lock:
            self._failures.clear()

    def _recent(self, key: tuple[str, str]) -> list[float]:
        cutoff = time.monotonic() - WINDOW_SECONDS
        recent = [moment for moment in self._failures.get(key, []) if moment > cutoff]
        if recent:
            self._failures[key] = recent
        else:
            self._failures.pop(key, None)
        return recent


login_limiter = LoginLimiter()
