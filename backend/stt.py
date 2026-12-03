"""Optional offline speech-to-text for the Genie assistant (voice bonus).

Audio arrives from the game as a short 16-bit PCM WAV (base64 in JSON), is decoded and
validated here, and is transcribed locally with faster-whisper (a multilingual Whisper
model running on this machine). Audio is never written to disk, never logged and never
sent to any external service.

faster-whisper is optional: if it is not installed the backend still runs and /stt answers
501 "stt_unavailable". The model downloads once from Hugging Face on first use into the
Hugging Face cache (or GENIE_STT_MODEL_DIR), outside the repository.
"""

from __future__ import annotations

import base64
import binascii
import io
import logging
import os
import re
import threading
import wave
from typing import Literal

from pydantic import BaseModel, Field

log = logging.getLogger("genie.stt")

SAMPLE_RATE = 16000
MAX_AUDIO_SEC = 15.0
MIN_AUDIO_SEC = 0.3
MAX_TEXT_CHARS = 300  # same limit as a typed chat message
SUPPORTED_LANGUAGES = ("en", "ar")

# Spelling hints so game names come out right. Used only when the language is known,
# because an English hint would bias Whisper's automatic language detection.
_PROMPTS = {
    "en": "Aladdin, Jafar, Jasmine, Genie, Agrabah, special ability, controls, arena.",
    "ar": "علاء الدين، جعفر، ياسمين، الجني، أغرابة، القدرة الخاصة، الأزرار، الساحة.",
}


class SttRequest(BaseModel):
    audio_wav_base64: str = Field(min_length=8)
    language: Literal["auto", "en", "ar"] = "auto"
    client_request_id: str = Field(default="", max_length=64)


class SttError(Exception):
    def __init__(self, status: int, code: str) -> None:
        super().__init__(code)
        self.status = status
        self.code = code


def decode_wav(b64: str, max_sec: float = MAX_AUDIO_SEC) -> tuple[bytes, float]:
    """Validates a base64 WAV (16 kHz, mono, 16-bit PCM). Returns (pcm_bytes, seconds)."""
    try:
        raw = base64.b64decode(b64, validate=True)
    except (binascii.Error, ValueError):
        raise SttError(422, "invalid_audio_encoding")
    try:
        with wave.open(io.BytesIO(raw), "rb") as w:
            channels, width, rate, frames = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
            pcm = w.readframes(frames)
    except (wave.Error, EOFError):
        raise SttError(422, "invalid_wav")
    if channels != 1 or width != 2 or rate != SAMPLE_RATE:
        raise SttError(422, "unsupported_wav_format")
    seconds = len(pcm) / (2 * SAMPLE_RATE)
    if seconds < MIN_AUDIO_SEC:
        raise SttError(422, "audio_too_short")
    if seconds > max_sec + 0.5:
        raise SttError(413, "audio_too_long")
    return pcm, seconds


def clean_text(text: str) -> str:
    text = re.sub(r"[\x00-\x1f\x7f]", " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text[:MAX_TEXT_CHARS].rstrip()


def is_available() -> bool:
    try:
        import faster_whisper  # noqa: F401
        import numpy  # noqa: F401
    except ImportError:
        return False
    return True


class WhisperTranscriber:
    """Loads the model lazily (first request) and serializes transcriptions."""

    name = "faster-whisper"

    def __init__(self) -> None:
        self.model_name = os.environ.get("GENIE_STT_MODEL", "small").strip() or "small"
        self.device = os.environ.get("GENIE_STT_DEVICE", "cpu").strip() or "cpu"
        self.compute_type = os.environ.get("GENIE_STT_COMPUTE_TYPE", "int8").strip() or "int8"
        self.download_root = os.environ.get("GENIE_STT_MODEL_DIR") or None
        self._model = None
        self._load_lock = threading.Lock()

    @property
    def loaded(self) -> bool:
        return self._model is not None

    def _get_model(self):
        with self._load_lock:
            if self._model is None:
                from faster_whisper import WhisperModel

                log.info("loading STT model %s on %s/%s", self.model_name, self.device, self.compute_type)
                self._model = WhisperModel(
                    self.model_name,
                    device=self.device,
                    compute_type=self.compute_type,
                    download_root=self.download_root,
                )
            return self._model

    def transcribe(self, pcm: bytes, language: str) -> dict:
        """Blocking; run it in a worker thread. language: auto | en | ar."""
        import numpy as np

        audio = np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0
        model = self._get_model()
        lang = None if language == "auto" else language
        text, info = self._run(model, audio, lang)
        detected = info.language
        if lang is None and detected not in SUPPORTED_LANGUAGES:
            # The game only supports English and Arabic: retry with the likelier of the two.
            probs = dict(info.all_language_probs or [])
            best = "ar" if probs.get("ar", 0.0) > probs.get("en", 0.0) else "en"
            text, info = self._run(model, audio, best)
            detected = best
        return {
            "text": clean_text(text),
            "language": detected if detected in SUPPORTED_LANGUAGES else "en",
            "language_probability": round(float(info.language_probability or 0.0), 3),
        }

    @staticmethod
    def _run(model, audio, lang):
        segments, info = model.transcribe(
            audio,
            language=lang,
            beam_size=1,
            vad_filter=True,
            condition_on_previous_text=False,
            initial_prompt=_PROMPTS.get(lang) if lang else None,
        )
        return " ".join(s.text.strip() for s in segments), info


def make_transcriber():
    return WhisperTranscriber() if is_available() else None
