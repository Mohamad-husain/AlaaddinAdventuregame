"""Speech-to-text endpoint tests.

Fast tests use a fake transcriber (no model, no audio files) and fake model downloads.
The external network is blocked for the whole run (conftest.py). Real faster-whisper tests
are opt-in because they need the cached model and spoken clips; they load it offline:
  GENIE_STT_REAL=1                 load the real model and transcribe synthetic audio
  GENIE_STT_TEST_WAV_DIR=<folder>  also transcribe en_q.wav ("What is Aladdin's special
                                   ability?") and ar_q.wav (Arabic of the same question)
No audio is committed to the repository.
"""

import base64
import io
import math
import os
import struct
import sys
import wave
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))

import main as genie  # noqa: E402
import stt  # noqa: E402


def make_wav(seconds=1.0, rate=16000, channels=1, width=2, freq=220.0, amp=0.3) -> bytes:
    n = int(seconds * rate)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(width)
        w.setframerate(rate)
        frames = bytearray()
        for i in range(n):
            v = int(amp * 32767 * math.sin(2 * math.pi * freq * i / rate))
            sample = struct.pack("<h", v) if width == 2 else bytes([128 + v // 256])
            frames += sample * channels
        w.writeframes(bytes(frames))
    return buf.getvalue()


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


class FakeTranscriber:
    name = "faster-whisper"
    model_name = "fake-small"
    loaded = True

    def __init__(self, text="What is Aladdin's special ability?", lang="en", delay=0.0, exc=None, state="ready"):
        self.text, self.lang, self.delay, self.exc, self.state = text, lang, delay, exc, state
        self.calls = []
        self.prepare_calls = 0

    def status(self):
        return {"available": True, "state": self.state, "provider": self.name, "model": self.model_name,
                "loaded": self.state == "ready", "error": "download_failed" if self.state == "error" else ""}

    def prepare_async(self):
        self.prepare_calls += 1

    def transcribe(self, pcm, language):
        import time

        self.calls.append((len(pcm), language))
        if self.delay:
            time.sleep(self.delay)
        if self.exc:
            raise self.exc
        return {"text": self.text, "language": self.lang, "language_probability": 0.99}


def client(transcriber=None, **overrides):
    s = genie.Settings()
    for k, v in overrides.items():
        setattr(s, k, v)
    return TestClient(genie.create_app(s, transcriber=transcriber))


# --- availability --------------------------------------------------------------

def test_stt_unavailable_returns_501_and_health_says_so():
    c = client(None)
    assert c.post("/stt", json={"audio_wav_base64": b64(make_wav())}).status_code == 501
    assert c.get("/health").json()["stt"]["available"] is False


def test_health_reports_stt_model():
    h = client(FakeTranscriber()).get("/health").json()
    assert h["stt"] == {"available": True, "state": "ready", "provider": "faster-whisper", "model": "fake-small",
                        "loaded": True, "error": ""}


@pytest.mark.parametrize("state,code", [("missing", "stt_model_downloading"), ("downloading", "stt_model_downloading"),
                                        ("error", "stt_model_missing")])
def test_stt_while_model_not_ready_is_503_and_starts_preparing(state, code):
    t = FakeTranscriber(state=state)
    r = client(t).post("/stt", json={"audio_wav_base64": b64(make_wav())})
    assert r.status_code == 503 and r.json()["error"] == code
    assert t.calls == [] and t.prepare_calls == 1


def test_stt_with_installed_but_unloaded_model_transcribes():
    t = FakeTranscriber(state="installed")
    assert client(t).post("/stt", json={"audio_wav_base64": b64(make_wav())}).status_code == 200


# --- success ---------------------------------------------------------------------

@pytest.mark.parametrize("lang", ["auto", "en", "ar"])
def test_stt_success_passes_language_and_pcm(lang):
    t = FakeTranscriber()
    r = client(t).post("/stt", json={"audio_wav_base64": b64(make_wav(1.0)), "language": lang})
    assert r.status_code == 200
    d = r.json()
    assert d["text"] == "What is Aladdin's special ability?" and d["language"] == "en"
    assert d["provider"] == "faster-whisper" and d["duration_sec"] == 1.0
    assert t.calls == [(32000, lang)]


def test_stt_arabic_text_round_trips():
    t = FakeTranscriber(text="ما هي القدرة الخاصة لعلاء الدين؟", lang="ar")
    d = client(t).post("/stt", json={"audio_wav_base64": b64(make_wav())}).json()
    assert d["language"] == "ar" and d["text"].startswith("ما هي")


# --- validation and limits -------------------------------------------------------

@pytest.mark.parametrize("payload,status,code", [
    ({"audio_wav_base64": "@@@not-base64@@@"}, 422, "invalid_audio_encoding"),
    ({"audio_wav_base64": b64(b"RIFF....not a wav file at all")}, 422, "invalid_wav"),
    ({"audio_wav_base64": b64(make_wav(rate=44100))}, 422, "unsupported_wav_format"),
    ({"audio_wav_base64": b64(make_wav(channels=2))}, 422, "unsupported_wav_format"),
    ({"audio_wav_base64": b64(make_wav(0.1))}, 422, "audio_too_short"),
    ({"audio_wav_base64": b64(make_wav(17.0))}, 413, "audio_too_long"),
])
def test_invalid_audio_rejected(payload, status, code):
    t = FakeTranscriber()
    r = client(t).post("/stt", json=payload)
    assert r.status_code == status and r.json()["error"] == code
    assert t.calls == []  # the model never sees invalid audio


def test_bad_language_is_422():
    r = client(FakeTranscriber()).post("/stt", json={"audio_wav_base64": b64(make_wav()), "language": "fr"})
    assert r.status_code == 422


def test_stt_body_limit_is_separate_from_other_routes():
    c = client(FakeTranscriber(), stt_max_body_bytes=30_000)
    assert c.post("/stt", json={"audio_wav_base64": b64(make_wav(1.0))}).status_code == 413  # ~43 KB b64 + json
    c = client(FakeTranscriber())
    assert c.post("/stt", json={"audio_wav_base64": b64(make_wav(1.0))}).status_code == 200  # > the 16 KB default


def test_stt_rate_limited():
    c = client(FakeTranscriber(), stt_rate_limit=2)
    codes = [c.post("/stt", json={"audio_wav_base64": b64(make_wav(0.5))}).status_code for _ in range(3)]
    assert codes == [200, 200, 429]


def test_stt_timeout_returns_504():
    c = client(FakeTranscriber(delay=1.0), stt_timeout=0.2)
    r = c.post("/stt", json={"audio_wav_base64": b64(make_wav(0.5))})
    assert r.status_code == 504 and r.json()["error"] == "stt_timeout"


def test_stt_model_failure_is_500_without_details():
    c = client(FakeTranscriber(exc=RuntimeError("C:/Users/secret/path model load failed")))
    r = c.post("/stt", json={"audio_wav_base64": b64(make_wav(0.5))})
    assert r.status_code == 500 and r.json() == {"error": "stt_failed"}


def test_clean_text_limits_and_strips():
    assert stt.clean_text("  hello\n\tworld \x00 ") == "hello world"
    assert len(stt.clean_text("a" * 1000)) == stt.MAX_TEXT_CHARS


# --- Whisper model provisioning (faked download and load; no network) ---------------

class FakeModel:
    def __init__(self, path, **kwargs):
        self.path, self.kwargs = path, kwargs


@pytest.fixture
def fake_whisper(monkeypatch, tmp_path):
    """download_model / WhisperModel stand-ins that record calls and create files in tmp_path."""
    if not stt.is_available():
        pytest.skip("faster-whisper not installed")
    import faster_whisper
    import faster_whisper.utils as fw_utils

    calls = {"local_only": [], "download": [], "fail_download": False, "cached": False}
    model_dir = tmp_path / "snap"

    def fake_download_model(name, local_files_only=False, cache_dir=None, revision=None, use_auth_token=None, **kw):
        if local_files_only:
            calls["local_only"].append((name, revision))
            if calls["cached"]:
                return str(model_dir)
            raise FileNotFoundError("not cached")
        calls["download"].append((name, revision, use_auth_token))
        if calls["fail_download"]:
            raise ConnectionError("offline")
        model_dir.mkdir(parents=True, exist_ok=True)
        (model_dir / "model.bin").write_bytes(b"x")
        calls["cached"] = True
        return str(model_dir)

    monkeypatch.setattr(fw_utils, "download_model", fake_download_model)
    monkeypatch.setattr(faster_whisper, "WhisperModel", FakeModel)
    monkeypatch.setenv("GENIE_STT_MODEL_DIR", str(tmp_path / "cache"))
    return calls, model_dir


def _wait_state(t, states, timeout=5.0):
    import time

    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if t.status()["state"] in states:
            return t.status()["state"]
        time.sleep(0.02)
    return t.status()["state"]


def test_missing_model_is_detected_without_network(fake_whisper):
    calls, _ = fake_whisper
    t = stt.WhisperTranscriber()
    assert t.status()["state"] == "missing"
    assert calls["local_only"] == [("small", stt.PINNED_REVISIONS["small"])] and calls["download"] == []


def test_missing_model_downloads_once_at_pinned_revision_then_loads_locally(fake_whisper):
    calls, model_dir = fake_whisper
    t = stt.WhisperTranscriber()
    t.prepare_async()
    t.prepare_async()  # duplicate request while preparing: ignored
    assert _wait_state(t, ("ready", "error")) == "ready"
    assert calls["download"] == [("small", stt.PINNED_REVISIONS["small"], False)]  # no auth token sent
    assert isinstance(t._model, FakeModel) and t._model.path == str(model_dir)
    assert t._model.kwargs["local_files_only"] is True
    t.prepare_async()  # already ready: nothing happens
    assert len(calls["download"]) == 1


def test_cached_model_is_reused_without_download(fake_whisper):
    calls, model_dir = fake_whisper
    model_dir.mkdir(parents=True)
    (model_dir / "model.bin").write_bytes(b"x")
    calls["cached"] = True
    t = stt.WhisperTranscriber()
    assert t.status()["state"] == "installed"
    t.prepare_async()
    assert _wait_state(t, ("ready", "error")) == "ready"
    assert calls["download"] == []


def test_offline_with_missing_model_reports_error_and_can_retry(fake_whisper):
    calls, _ = fake_whisper
    calls["fail_download"] = True
    t = stt.WhisperTranscriber()
    t.prepare_async()
    assert _wait_state(t, ("error",)) == "error"
    assert t.status()["error"] == "download_failed"
    calls["fail_download"] = False
    t.prepare_async()  # e.g. the internet came back
    assert _wait_state(t, ("ready",)) == "ready"


def test_download_progress_counts_cache_blobs(fake_whisper, tmp_path):
    t = stt.WhisperTranscriber()
    blobs = tmp_path / "cache" / "models--Systran--faster-whisper-small" / "blobs"
    blobs.mkdir(parents=True)
    (blobs / "abc.incomplete").write_bytes(b"x" * 1000)
    (blobs / "def").write_bytes(b"x" * 500)
    assert t.downloaded_bytes() == 1500
    t._set_state("downloading")
    s = t.status()
    assert s["downloaded_bytes"] == 1500 and s["total_bytes"] == stt.KNOWN_SIZES["small"]


# --- real faster-whisper (opt-in) -------------------------------------------------

real = pytest.mark.skipif(os.environ.get("GENIE_STT_REAL") != "1" or not stt.is_available(),
                          reason="set GENIE_STT_REAL=1 (needs faster-whisper and the downloaded model)")


@real
def test_real_whisper_cached_model_loads_offline():
    # conftest.py blocks every non-loopback connection: this proves the cached model is used.
    t = stt.WhisperTranscriber()
    assert t.status()["state"] == "installed", "the Whisper small model is not cached on this PC"
    t.prepare_async()
    assert _wait_state(t, ("ready", "error"), timeout=120) == "ready"


@real
def test_real_whisper_returns_no_words_for_a_tone():
    t = stt.WhisperTranscriber()
    pcm, _ = stt.decode_wav(b64(make_wav(1.5)))
    out = t.transcribe(pcm, "auto")
    assert out["language"] in ("en", "ar") and len(out["text"]) < 40


@real
@pytest.mark.parametrize("name,lang,expect", [
    ("en_q.wav", "auto", ["aladdin", "special", "ability"]),
    ("en_q.wav", "en", ["aladdin", "special", "ability"]),
    ("ar_q.wav", "auto", ["القدرة", "الخاصة"]),
    ("ar_q.wav", "ar", ["القدرة", "الخاصة"]),
])
def test_real_whisper_clips(name, lang, expect):
    folder = os.environ.get("GENIE_STT_TEST_WAV_DIR", "")
    path = Path(folder) / name
    if not folder or not path.exists():
        pytest.skip("set GENIE_STT_TEST_WAV_DIR to a folder with en_q.wav and ar_q.wav")
    pcm, _ = stt.decode_wav(b64(path.read_bytes()))
    out = stt.WhisperTranscriber().transcribe(pcm, lang)
    expected_lang = "ar" if name.startswith("ar") else "en"
    assert out["language"] == expected_lang
    assert all(w in out["text"].lower() for w in expect), out["text"]
