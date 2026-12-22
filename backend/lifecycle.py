"""Process lifecycle for the voice service when the game starts it.

* InstanceLock: one voice service per user data folder. The lock is an operating-system file
  lock, so it disappears with the process even after a crash.
* Registry: <data>/voice-service.json tells other game windows where the running service
  listens (port, process id, instance id, session key). It lives in the player's own data
  folder; the session key keeps web pages and other local programs that cannot read that
  folder from using the service.
* ClientWatcher: the service runs only while at least one game process uses it. The game
  that started it is the first client; a second game window attaches itself. When every
  client has detached or exited (also after a crash or a kill) the service shuts itself down.
"""

from __future__ import annotations

import json
import logging
import os
import sys
import threading
import time
from pathlib import Path
from typing import Callable

log = logging.getLogger("genie.lifecycle")

REGISTRY_NAME = "voice-service.json"
LOCK_NAME = "voice-service.lock"


class InstanceLock:
    def __init__(self, path: str | os.PathLike) -> None:
        self.path = Path(path)
        self._fh = None

    def acquire(self) -> bool:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fh = open(self.path, "a+b")
        try:
            if sys.platform == "win32":
                import msvcrt

                fh.seek(0)
                msvcrt.locking(fh.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl

                fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            fh.close()
            return False
        self._fh = fh
        return True

    def release(self) -> None:
        if self._fh is None:
            return
        try:
            if sys.platform == "win32":
                import msvcrt

                self._fh.seek(0)
                msvcrt.locking(self._fh.fileno(), msvcrt.LK_UNLCK, 1)
            else:
                import fcntl

                fcntl.flock(self._fh.fileno(), fcntl.LOCK_UN)
        except OSError:
            pass
        self._fh.close()
        self._fh = None


def write_registry(path: str | os.PathLike, data: dict) -> None:
    path = Path(path)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data), encoding="utf-8")
    os.replace(tmp, path)


def remove_registry(path: str | os.PathLike, instance: str) -> None:
    """Deletes the registry only when it still describes this instance."""
    path = Path(path)
    try:
        if json.loads(path.read_text(encoding="utf-8")).get("instance") == instance:
            path.unlink()
    except (OSError, ValueError):
        pass


# --- process liveness ------------------------------------------------------------------

if sys.platform == "win32":
    import ctypes
    from ctypes import wintypes

    _k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _k32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    _k32.OpenProcess.restype = wintypes.HANDLE
    _k32.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
    _k32.WaitForSingleObject.restype = wintypes.DWORD
    _k32.CloseHandle.argtypes = (wintypes.HANDLE,)
    _SYNCHRONIZE = 0x00100000
    _QUERY_LIMITED = 0x1000
    _WAIT_TIMEOUT = 0x102

    def _open(pid: int):
        # Holding a handle pins this exact process: a later process that reuses the id is
        # never mistaken for the game.
        h = _k32.OpenProcess(_SYNCHRONIZE | _QUERY_LIMITED, False, pid)
        return h or None

    def _alive(pid: int, handle) -> bool:
        return handle is not None and _k32.WaitForSingleObject(handle, 0) == _WAIT_TIMEOUT

    def _close(handle) -> None:
        if handle:
            _k32.CloseHandle(handle)
else:
    def _open(pid: int):
        try:
            os.kill(pid, 0)
        except OSError:
            return None
        return pid

    def _alive(pid: int, handle) -> bool:
        if handle is None:
            return False
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return False
        except PermissionError:
            return True
        return True

    def _close(handle) -> None:
        pass


class ClientWatcher:
    """Calls on_empty() once when no registered client process is left."""

    def __init__(self, on_empty: Callable[[str], None], interval: float = 0.5) -> None:
        self._on_empty = on_empty
        self._interval = interval
        self._clients: dict[int, object] = {}
        self._lock = threading.Lock()
        self._fired = False
        self._stop = threading.Event()
        self._parent: int | None = None
        self._start_ppid: int | None = None
        self._thread = threading.Thread(target=self._run, name="client-watcher", daemon=True)

    def start(self) -> None:
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()

    def add(self, pid: int, parent: bool = False) -> bool:
        if pid <= 0:
            return False
        handle = _open(pid)
        if handle is None or not _alive(pid, handle):
            _close(handle)
            return False
        with self._lock:
            old = self._clients.pop(pid, None)
            _close(old)
            self._clients[pid] = handle
            if parent:
                self._parent = pid
                self._start_ppid = os.getppid() if sys.platform != "win32" else None
        return True

    def remove(self, pid: int) -> int:
        with self._lock:
            _close(self._clients.pop(pid, None))
            left = len(self._clients)
        if left == 0:
            self._fire("all clients detached")
        return left

    def count(self) -> int:
        with self._lock:
            return len(self._clients)

    def _fire(self, reason: str) -> None:
        with self._lock:
            if self._fired:
                return
            self._fired = True
        log.info("stopping the voice service: %s", reason)
        self._on_empty(reason)

    def _run(self) -> None:
        while not self._stop.wait(self._interval):
            with self._lock:
                gone = [pid for pid, h in self._clients.items() if not _alive(pid, h)]
                for pid in gone:
                    _close(self._clients.pop(pid))
                # POSIX: if we were re-parented (to launchd/init), the process that started us died.
                # Compared with the parent we had at start, so a wrapper process between the game
                # and the service cannot make us stop early; kill(0) above still watches the game.
                if self._parent is not None and self._start_ppid is not None and os.getppid() != self._start_ppid:
                    self._clients.pop(self._parent, None)
                    self._parent = None
                empty = not self._clients
            if gone:
                log.info("client process(es) exited: %s", gone)
            if empty:
                self._fire("no game process left")
                return


def hard_exit_after(seconds: float, code: int = 0) -> None:
    """Last resort if a clean shutdown hangs (e.g. a native library thread)."""

    def _kill():
        time.sleep(seconds)
        log.warning("clean shutdown took longer than %.0f s; exiting now", seconds)
        logging.shutdown()
        os._exit(code)

    threading.Thread(target=_kill, name="hard-exit", daemon=True).start()
