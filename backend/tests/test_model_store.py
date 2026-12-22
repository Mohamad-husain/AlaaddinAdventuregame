"""Whisper model download tests against a local HTTP server (loopback only, see conftest.py).

The server speaks enough HTTP for the real downloader: Range requests (206), redirects,
dropped connections, corrupted bodies and error codes, so resume, integrity checks and
retries are exercised for real, without the internet.
"""

import hashlib
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

import model_store  # noqa: E402

FILES = {
    "config.json": b'{"fake": true}\n',
    "model.bin": bytes(range(256)) * 4096,  # 1 MiB
}


class Behaviour:
    def __init__(self):
        self.drop_after = {}  # name -> bytes to send before cutting the connection (once)
        self.corrupt_once = set()
        self.status_once = {}  # name -> HTTP status to answer once
        self.always_status = {}
        self.ignore_range = False
        self.requests = []  # (name, range header)


def make_server(behaviour: Behaviour):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            if self.path.startswith("/redirect/"):
                self.send_response(302)
                self.send_header("Location", self.path[len("/redirect"):])
                self.end_headers()
                return
            name = self.path.rsplit("/", 1)[-1]
            rng = self.headers.get("Range")
            behaviour.requests.append((name, rng))
            if name in behaviour.always_status:
                self.send_error(behaviour.always_status[name])
                return
            if name in behaviour.status_once:
                self.send_error(behaviour.status_once.pop(name))
                return
            data = FILES.get(name)
            if data is None:
                self.send_error(404)
                return
            if name in behaviour.corrupt_once:
                behaviour.corrupt_once.discard(name)
                data = b"\0" * len(data)
            start = 0
            if rng and not behaviour.ignore_range:
                start = int(rng.split("=")[1].split("-")[0])
                if start >= len(data):
                    self.send_response(416)
                    self.end_headers()
                    return
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
            else:
                self.send_response(200)
            body = data[start:]
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            cut = behaviour.drop_after.pop(name, None)
            if cut is not None:
                self.wfile.write(body[:cut])
                self.wfile.flush()
                self.connection.shutdown(2)
                return
            self.wfile.write(body)

    srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


@pytest.fixture
def server():
    b = Behaviour()
    srv = make_server(b)
    yield b, f"http://127.0.0.1:{srv.server_address[1]}"
    srv.shutdown()


def spec_for(base_url, files=FILES, sha_override=None):
    fs = tuple(model_store.FileSpec(n, len(d), (sha_override or {}).get(n, hashlib.sha256(d).hexdigest()))
               for n, d in files.items())
    return model_store.ModelSpec(key="test", repo="example/fake-model", revision="0123456789abcdef0123",
                                 files=fs, base_url=base_url)


def store(tmp_path, base_url, **kw):
    kw.setdefault("retry_delays", (0.0, 0.0, 0.0))
    kw.setdefault("timeout", 5.0)
    return model_store.ModelStore(tmp_path / "models", spec_for(base_url), **kw)


def test_pinned_whisper_spec_matches_upstream_commit():
    s = model_store.WHISPER_SMALL
    assert s.repo == "Systran/faster-whisper-small"
    assert s.revision == "536b0662742c02347bc0e980a01041f333bce120"
    assert s.total_bytes == 486_212_372
    assert {f.name for f in s.files} == {"config.json", "model.bin", "tokenizer.json", "vocabulary.txt"}
    for f in s.files:
        assert len(f.sha256) == 64 and int(f.sha256, 16) >= 0
    assert s.url(s.files[0]).startswith("https://huggingface.co/Systran/faster-whisper-small/resolve/536b0662")


def test_fresh_download_verifies_and_marks_installed(server, tmp_path):
    b, url = server
    st = store(tmp_path, url)
    assert not st.is_installed() and st.bytes_on_disk() == 0
    path = st.install()
    assert st.is_installed() and Path(path, "model.bin").read_bytes() == FILES["model.bin"]
    marker = json.loads(Path(path, "installed.json").read_text())
    assert marker["revision"] == st.spec.revision and set(marker["files"]) == set(FILES)
    assert not list(Path(path).glob("*.part"))
    assert st.progress.downloaded == st.spec.total_bytes and st.progress.phase == "done"


def test_installed_model_is_reused_without_any_request(server, tmp_path):
    b, url = server
    store(tmp_path, url).install()
    n = len(b.requests)
    st = store(tmp_path, url)
    assert st.is_installed()
    st.install()
    assert len(b.requests) == n


def test_interrupted_download_resumes_with_range(server, tmp_path):
    b, url = server
    b.drop_after["model.bin"] = 300_000
    st = store(tmp_path, url)
    st.install()
    ranges = [r for n, r in b.requests if n == "model.bin"]
    assert ranges[0] is None and ranges[1] == "bytes=300000-"
    assert st.is_installed()


def test_partial_file_left_by_a_previous_run_is_resumed(server, tmp_path):
    b, url = server
    st = store(tmp_path, url)
    st.dir.mkdir(parents=True)
    (st.dir / "model.bin.part").write_bytes(FILES["model.bin"][:500_000])
    assert st.bytes_on_disk() == 500_000
    st.install()
    assert ("model.bin", "bytes=500000-") in b.requests and st.is_installed()


def test_server_ignoring_range_restarts_the_file(server, tmp_path):
    b, url = server
    b.ignore_range = True
    st = store(tmp_path, url)
    st.dir.mkdir(parents=True)
    (st.dir / "model.bin.part").write_bytes(FILES["model.bin"][:1000])
    st.install()
    assert (st.dir / "model.bin").read_bytes() == FILES["model.bin"]


def test_corrupted_download_is_deleted_and_fetched_again(server, tmp_path):
    b, url = server
    b.corrupt_once.add("model.bin")
    st = store(tmp_path, url)
    st.install()
    assert [n for n, _ in b.requests].count("model.bin") == 2 and st.is_installed()


def test_persistent_checksum_mismatch_fails_without_installing(server, tmp_path):
    b, url = server
    st = model_store.ModelStore(tmp_path / "m", spec_for(url, sha_override={"model.bin": "0" * 64}),
                                retry_delays=(0.0,), timeout=5.0)
    with pytest.raises(model_store.DownloadError) as e:
        st.install()
    assert e.value.code == "integrity_failed"
    assert not st.is_installed() and not (st.dir / "model.bin").exists() and not (st.dir / "installed.json").exists()


def test_transient_server_error_is_retried(server, tmp_path):
    b, url = server
    b.status_once["model.bin"] = 503
    st = store(tmp_path, url)
    st.install()
    assert st.is_installed() and st.progress.attempt == 2


def test_not_found_is_permanent_and_not_retried(server, tmp_path):
    b, url = server
    b.always_status["model.bin"] = 404
    st = store(tmp_path, url)
    with pytest.raises(model_store.DownloadError) as e:
        st.install()
    assert e.value.code == "download_failed" and not e.value.transient
    assert [n for n, _ in b.requests].count("model.bin") == 1


def test_offline_gives_up_after_the_retries(tmp_path):
    import socket

    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()  # nothing listens here any more: connection refused, like being offline
    slept = []
    st = model_store.ModelStore(tmp_path / "m", spec_for(f"http://127.0.0.1:{port}"),
                                retry_delays=(1.0, 2.0), timeout=2.0)
    with pytest.raises(model_store.DownloadError) as e:
        st.install(sleep=slept.append)
    assert e.value.code == "offline" and e.value.transient and slept == [1.0, 2.0]


def test_redirects_are_followed(server, tmp_path):
    b, url = server
    st = store(tmp_path, url + "/redirect")
    st.install()
    assert st.is_installed()


def test_cancel_stops_and_keeps_the_partial_file(server, tmp_path):
    b, url = server
    cancel = threading.Event()
    st = store(tmp_path, url)
    orig = st._fetch

    def fetch_then_cancel(f, part, offset, c):
        if f.name == "model.bin":
            cancel.set()
        return orig(f, part, offset, c)

    st._fetch = fetch_then_cancel
    with pytest.raises(model_store.DownloadError) as e:
        st.install(cancel)
    assert e.value.code == "cancelled" and not st.is_installed()


def test_not_enough_disk_space_fails_before_downloading(server, tmp_path, monkeypatch):
    b, url = server

    class Usage:
        free = 10

    monkeypatch.setattr(model_store.shutil, "disk_usage", lambda p: Usage)
    with pytest.raises(model_store.DownloadError) as e:
        store(tmp_path, url).install()
    assert e.value.code == "disk_full" and b.requests == []


def test_wrong_size_or_revision_is_not_installed(server, tmp_path):
    b, url = server
    st = store(tmp_path, url)
    st.install()
    (st.dir / "config.json").write_bytes(b"x")
    assert not st.is_installed()
    st.install()  # repaired: only the damaged file is fetched again
    assert st.is_installed() and [n for n, _ in b.requests].count("model.bin") == 1
    m = json.loads((st.dir / "installed.json").read_text())
    m["revision"] = "other"
    (st.dir / "installed.json").write_text(json.dumps(m))
    assert not st.is_installed()


def test_only_public_model_files_are_requested(server, tmp_path):
    b, url = server
    store(tmp_path, url).install()
    assert {n for n, _ in b.requests} == set(FILES)
