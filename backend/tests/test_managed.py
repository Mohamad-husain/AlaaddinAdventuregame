"""Managed mode: the game starts the voice service itself (packaged runtime).

Unit tests cover the session key, the Host check and the client endpoints in-process. The
process tests start the real service with Python on a loopback port the OS picks, exactly
as the game starts the packaged runtime, and check: registry, identity, single instance,
and that the service exits by itself when its game process is gone or detaches.
"""

import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

import lifecycle  # noqa: E402
import main as genie  # noqa: E402


class FakeWatcher:
    def __init__(self):
        self.pids = set()

    def add(self, pid, parent=False):
        if pid <= 0:
            return False
        self.pids.add(pid)
        return True

    def remove(self, pid):
        self.pids.discard(pid)
        return len(self.pids)

    def count(self):
        return len(self.pids)


class T:
    name = "faster-whisper"
    model_name = "fake"

    def status(self):
        return {"available": True, "state": "missing", "provider": self.name, "model": "fake", "loaded": False, "error": ""}

    def prepare_async(self):
        pass


def managed_client():
    stops = []
    session = genie.Session(instance="abc123", key="k" * 43, watcher=FakeWatcher(), on_shutdown=stops.append)
    c = TestClient(genie.create_app(genie.Settings(), transcriber=T(), session=session), client=("testclient", 5))
    return c, session, stops


def test_health_needs_no_key_and_reports_identity_but_not_the_key():
    c, s, _ = managed_client()
    r = c.get("/health")
    assert r.status_code == 200
    d = r.json()
    assert d["instance"] == "abc123" and d["service"] == "genie-voice" and d["pid"] == os.getpid()
    assert s.key not in r.text


@pytest.mark.parametrize("path", ["/stt/prepare", "/clients/attach", "/clients/detach", "/shutdown"])
def test_every_other_route_needs_the_session_key(path):
    c, s, stops = managed_client()
    assert c.post(path, json={"pid": 1}).status_code == 401
    assert c.post(path, json={"pid": 1}, headers={"X-Genie-Session": "wrong"}).status_code == 401
    assert stops == []


def test_stt_needs_the_session_key():
    c, s, _ = managed_client()
    assert c.post("/stt", json={"audio_wav_base64": "AAAAAAAAAA=="}).status_code == 401


def test_foreign_host_header_is_refused():
    c, s, _ = managed_client()
    for host in ("evil.example", "evil.example:8000", "127.0.0.1.evil.example"):
        assert c.get("/health", headers={"Host": host}).status_code == 403
    for host in ("127.0.0.1:5123", "localhost:80", "[::1]:9"):
        assert c.get("/health", headers={"Host": host}).status_code == 200


def test_attach_detach_and_shutdown_with_the_key():
    c, s, stops = managed_client()
    h = {"X-Genie-Session": s.key}
    assert c.post("/clients/attach", json={"pid": 4242}, headers=h).json() == {"clients": 1}
    assert c.post("/clients/attach", json={"pid": -1}, headers=h).status_code == 422
    assert c.post("/clients/detach", json={"pid": 4242}, headers=h).json() == {"clients": 0}
    assert c.post("/shutdown", headers=h).json() == {"stopping": True} and len(stops) == 1


def test_unmanaged_service_has_no_lifecycle_routes():
    c = TestClient(genie.create_app(genie.Settings(), transcriber=T()), client=("testclient", 5))
    assert c.post("/shutdown").status_code == 404
    assert c.get("/health").json()["instance"] == ""


def test_instance_lock_is_exclusive(tmp_path):
    a, b = lifecycle.InstanceLock(tmp_path / "x.lock"), lifecycle.InstanceLock(tmp_path / "x.lock")
    assert a.acquire() and not b.acquire()
    a.release()
    assert b.acquire()
    b.release()


def test_client_watcher_fires_when_the_last_client_detaches():
    fired = []
    w = lifecycle.ClientWatcher(fired.append, interval=0.05)
    assert w.add(os.getpid())
    assert not w.add(0)
    assert w.remove(os.getpid()) == 0 and len(fired) == 1


# --- real processes ------------------------------------------------------------------
# Note: a virtual environment's python.exe may be a small launcher that runs the real
# interpreter as a child, so the service's own pid is read from its registry / health.

def _sleeper():
    return subprocess.Popen([sys.executable, "-c", "import time; time.sleep(120)"])


def _start(data_dir: Path, parent_pid: int, instance: str):
    return subprocess.Popen([sys.executable, str(BACKEND / "main.py"), "--data-dir", str(data_dir), "--port", "0",
                             "--parent-pid", str(parent_pid), "--instance-id", instance], cwd=str(BACKEND))


def _registry(data_dir: Path, instance: str, timeout=30.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            d = json.loads((data_dir / lifecycle.REGISTRY_NAME).read_text(encoding="utf-8"))
            if d.get("instance") == instance:
                return d
        except (OSError, ValueError):
            pass
        time.sleep(0.1)
    raise AssertionError("the service never published its registry")


def _get(port, path, key=None, method="GET", body=None):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", method=method,
                                 data=None if body is None else json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json", **({"X-Genie-Session": key} if key else {})})
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def test_service_lifecycle_with_real_processes(tmp_path):
    game = _sleeper()
    second_game = _sleeper()
    svc = _start(tmp_path, game.pid, "inst-one")
    other = None
    try:
        reg = _registry(tmp_path, "inst-one")
        assert reg["host"] == "127.0.0.1" and len(reg["session"]) >= 32
        status, health = _get(reg["port"], "/health")
        assert status == 200 and health["instance"] == "inst-one" and health["service"] == "genie-voice"
        assert health["pid"] == reg["pid"]
        # Nothing is downloaded or loaded until the game asks ("installed" = a developer HF-cache copy).
        assert health["stt"]["state"] in ("missing", "installed", "unavailable")
        assert _get(reg["port"], "/stt/prepare", method="POST", body={})[0] == 401

        # A second service for the same user refuses to start (the game then reuses the first).
        other = _start(tmp_path, game.pid, "inst-two")
        assert other.wait(timeout=60) == genie.EXIT_ALREADY_RUNNING
        assert _registry(tmp_path, "inst-one")["pid"] == reg["pid"]

        # A second game window attaches; the first game exits; the service keeps running.
        assert _get(reg["port"], "/clients/attach", reg["session"], "POST", {"pid": second_game.pid}) == (200, {"clients": 2})
        game.kill()
        game.wait()
        time.sleep(2.0)
        assert svc.poll() is None and _get(reg["port"], "/health")[0] == 200

        # The last game window goes away (crash/kill): the service stops by itself and cleans up.
        second_game.kill()
        second_game.wait()
        assert svc.wait(timeout=20) == 0
        assert not (tmp_path / lifecycle.REGISTRY_NAME).exists()
    finally:
        for p in (svc, other, game, second_game):
            if p is not None and p.poll() is None:
                p.kill()


_GAME_THAT_STARTS_THE_SERVICE = (
    "import os, subprocess, sys, time\n"
    "subprocess.Popen(sys.argv[1:] + ['--parent-pid', str(os.getpid())], cwd=os.path.dirname(sys.argv[2]))\n"
    "time.sleep(120)\n"
)


def test_service_stops_when_the_game_that_started_it_is_killed(tmp_path):
    # Same process tree as the real game: the game launches the service, so the service is its
    # child (on macOS it is re-parented to launchd when the game dies).
    game = subprocess.Popen([sys.executable, "-c", _GAME_THAT_STARTS_THE_SERVICE, sys.executable,
                             str(BACKEND / "main.py"), "--data-dir", str(tmp_path), "--port", "0",
                             "--instance-id", "inst-child"])
    try:
        reg = _registry(tmp_path, "inst-child")
        assert _get(reg["port"], "/health")[0] == 200
        time.sleep(1.5)  # several watcher ticks: a live parent must not stop the service
        assert _get(reg["port"], "/health")[0] == 200
        game.kill()
        game.wait()
        end = time.monotonic() + 20
        while (tmp_path / lifecycle.REGISTRY_NAME).exists() and time.monotonic() < end:
            time.sleep(0.2)
        assert not (tmp_path / lifecycle.REGISTRY_NAME).exists(), "the service kept running after the game was killed"
        with pytest.raises(OSError):
            _get(reg["port"], "/health")
    finally:
        if game.poll() is None:
            game.kill()


def test_service_stops_when_its_only_game_detaches(tmp_path):
    game = _sleeper()
    svc = _start(tmp_path, game.pid, "inst-detach")
    try:
        reg = _registry(tmp_path, "inst-detach")
        assert _get(reg["port"], "/clients/detach", reg["session"], "POST", {"pid": game.pid}) == (200, {"clients": 0})
        assert svc.wait(timeout=20) == 0
        # The lock is gone with the process: a new service can start straight away.
        again = _start(tmp_path, game.pid, "inst-again")
        try:
            reg2 = _registry(tmp_path, "inst-again")
            assert _get(reg2["port"], "/health")[1]["instance"] == "inst-again"
        finally:
            again.kill()
            again.wait()
    finally:
        for p in (svc, game):
            if p.poll() is None:
                p.kill()


def test_service_refuses_to_start_without_a_living_game(tmp_path):
    dead = _sleeper()
    dead.kill()
    dead.wait()
    svc = _start(tmp_path, dead.pid, "inst-dead")
    assert svc.wait(timeout=60) == 1
    assert not (tmp_path / lifecycle.REGISTRY_NAME).exists()
