"""Speech-to-text endpoint tests.

Fast tests use a fake transcriber (no model, no audio files). Real faster-whisper tests are
opt-in because they need the downloaded model and spoken clips:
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

    def __init__(self, text="What is Aladdin's special ability?", lang="en", delay=0.0, exc=None):
        self.text, self.lang, self.delay, self.exc = text, lang, delay, exc
        self.calls = []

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
    s.provider = "mock"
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
    assert h["stt"] == {"available": True, "provider": "faster-whisper", "model": "fake-small", "loaded": True}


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


def test_stt_body_limit_is_separate_from_chat():
    c = client(FakeTranscriber(), stt_max_body_bytes=30_000)
    assert c.post("/stt", json={"audio_wav_base64": b64(make_wav(1.0))}).status_code == 413  # ~43 KB b64 + json
    c = client(FakeTranscriber())
    assert c.post("/stt", json={"audio_wav_base64": b64(make_wav(1.0))}).status_code == 200  # > chat's 16 KB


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


# --- real faster-whisper (opt-in) -------------------------------------------------

real = pytest.mark.skipif(os.environ.get("GENIE_STT_REAL") != "1" or not stt.is_available(),
                          reason="set GENIE_STT_REAL=1 (needs faster-whisper and the downloaded model)")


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
