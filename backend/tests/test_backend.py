"""Local voice service tests: loopback-only, no cloud providers, no .env, no API keys.

No network (see conftest.py), no credentials, no model download: Whisper is faked here and
in test_stt.py; the real model is opt-in there.
"""

import os
import re
import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

BACKEND = Path(__file__).resolve().parents[1]
ROOT = BACKEND.parent
sys.path.insert(0, str(BACKEND))

import main as genie  # noqa: E402
import stt  # noqa: E402


class ReadyTranscriber:
    name = "faster-whisper"
    model_name = "fake-small"
    loaded = True

    def __init__(self, state="ready"):
        self.state = state
        self.prepare_calls = 0

    def status(self):
        return {"available": True, "state": self.state, "provider": self.name, "model": self.model_name,
                "loaded": self.state == "ready", "error": "download_failed" if self.state == "error" else ""}

    def prepare_async(self):
        self.prepare_calls += 1

    def transcribe(self, pcm, language):
        return {"text": "hello", "language": "en", "language_probability": 0.9}


def make_client(transcriber=None, client=("testclient", 50000), **overrides) -> TestClient:
    s = genie.Settings()
    for k, v in overrides.items():
        setattr(s, k, v)
    return TestClient(genie.create_app(s, transcriber=transcriber), client=client)


# --- health ------------------------------------------------------------------------

def test_health_identifies_the_local_voice_service():
    d = make_client(ReadyTranscriber()).get("/health").json()
    assert d["status"] == "ok" and d["service"] == "genie-voice" and d["version"] == genie.VERSION
    assert d["stt"]["state"] == "ready" and d["stt"]["available"] is True
    # No LLM provider fields any more.
    assert "provider" not in d and "model" not in d and "ready" not in d


def test_health_without_faster_whisper_reports_unavailable():
    d = make_client(None).get("/health").json()
    assert d["stt"]["available"] is False and d["stt"]["state"] == "unavailable"


# --- cloud chat removed ------------------------------------------------------------

def test_chat_endpoint_no_longer_exists():
    c = make_client(ReadyTranscriber())
    assert c.post("/chat", json={"message": "hi"}).status_code in (404, 405)


def test_no_cloud_provider_code_left():
    src = (BACKEND / "main.py").read_text(encoding="utf-8") + (BACKEND / "stt.py").read_text(encoding="utf-8")
    for needle in ["anthropic", "genai", "gemini", "GEMINI_API_KEY", "ANTHROPIC_API_KEY", "GENIE_PROVIDER",
                   "MockProvider", "/chat"]:
        assert needle.lower() not in src.lower(), needle
    assert not hasattr(genie, "make_provider")


def test_requirements_have_no_cloud_sdks():
    for name in ("requirements.txt", "requirements-dev.txt"):
        text = (BACKEND / name).read_text(encoding="utf-8").lower()
        for pkg in ("google-genai", "google-generativeai", "anthropic", "openai", "python-dotenv"):
            assert pkg not in text, (name, pkg)
    assert "faster-whisper" in (BACKEND / "requirements.txt").read_text(encoding="utf-8")


def test_cloud_templates_removed():
    assert not (BACKEND / ".env.example").exists()
    assert not (BACKEND / "requirements-voice.txt").exists()


# --- no .env, no API keys ----------------------------------------------------------

def test_runtime_never_loads_a_dotenv_file():
    src = (BACKEND / "main.py").read_text(encoding="utf-8") + (BACKEND / "stt.py").read_text(encoding="utf-8")
    assert "dotenv" not in src and "load_dotenv" not in src
    assert not re.search(r"""['"]\.env['"]""", src)


def test_runtime_reads_no_credential_variables():
    src = (BACKEND / "main.py").read_text(encoding="utf-8") + (BACKEND / "stt.py").read_text(encoding="utf-8")
    names = set(re.findall(r"""environ(?:\.get)?\(\s*['"]([A-Z0-9_]+)['"]""", src))
    names |= set(re.findall(r"""environ\[\s*['"]([A-Z0-9_]+)['"]""", src))
    assert names, "expected some GENIE_STT_* settings"
    for n in names:
        assert not any(w in n for w in ("KEY", "TOKEN", "SECRET", "PASSWORD")), n
        assert n.startswith(("GENIE_", "HF_HUB_CACHE", "HF_HOME")), n


def test_service_starts_with_an_empty_environment(monkeypatch):
    for k in list(os.environ):
        if k.startswith(("GENIE_", "GEMINI", "ANTHROPIC", "GOOGLE")):
            monkeypatch.delenv(k, raising=False)
    s = genie.Settings()
    assert s.stt_max_audio_sec == stt.MAX_AUDIO_SEC and s.stt_rate_limit == 12
    assert make_client(ReadyTranscriber()).get("/health").status_code == 200


# --- loopback only -----------------------------------------------------------------

@pytest.mark.parametrize("host,ok", [
    ("127.0.0.1", True), ("::1", True), ("localhost", True), ("127.0.0.5", True),
    ("0.0.0.0", False), ("192.168.1.10", False), ("10.0.0.2", False), ("example.com", False), ("", False),
])
def test_is_loopback_host(host, ok):
    assert genie.is_loopback_host(host) is ok


def test_main_refuses_non_loopback_bind(capsys):
    assert genie.main(["--host", "0.0.0.0", "--port", "8123"]) == 2
    assert "local only" in capsys.readouterr().err


def test_requests_from_other_machines_are_refused():
    c = make_client(ReadyTranscriber(), client=("192.168.1.50", 40000))
    r = c.get("/health")
    assert r.status_code == 403 and r.json()["error"] == "forbidden_non_local_client"
    assert make_client(ReadyTranscriber(), client=("127.0.0.1", 40000)).get("/health").status_code == 200


# --- request limits ----------------------------------------------------------------

def test_body_limit_on_other_routes():
    c = make_client(ReadyTranscriber())
    r = c.post("/stt/prepare", content=b"x" * 20000, headers={"content-type": "application/json"})
    assert r.status_code == 413


def test_invalid_content_length():
    c = make_client(ReadyTranscriber())
    r = c.post("/stt", content=b"{}", headers={"content-length": "abc", "content-type": "application/json"})
    assert r.status_code == 400


def test_sliding_window_limiter():
    lim = genie.SlidingWindowLimiter(2, 60.0)
    assert lim.check("a", 0.0) == 0.0 and lim.check("a", 1.0) == 0.0
    assert lim.check("a", 2.0) > 0
    assert lim.check("a", 61.0) == 0.0


# --- model preparation via the API -------------------------------------------------

def test_prepare_endpoint_starts_preparation():
    t = ReadyTranscriber(state="missing")
    d = make_client(t).post("/stt/prepare").json()
    assert t.prepare_calls == 1 and d["state"] == "missing"


def test_prepare_flag_starts_preparation_at_startup():
    t = ReadyTranscriber(state="missing")
    genie.create_app(genie.Settings(), transcriber=t, prepare=True)
    assert t.prepare_calls == 1


def test_gitignore_keeps_secrets_and_runtime_files_out():
    text = (ROOT / ".gitignore").read_text(encoding="utf-8")
    for pattern in (".env", "backend/.venv/", "*.gguf", "*.part", "backend/.runtime/"):
        assert pattern in text, pattern
