"""Local speech-to-text for the Genie assistant.

Audio arrives from the game as a short 16-bit PCM WAV (base64 in JSON), is decoded and
validated here, and is transcribed locally with faster-whisper (a multilingual Whisper
model running on this machine). Audio is never written to disk, never logged and never
sent to any external service.

Model files: the multilingual Whisper "small" model (CTranslate2 conversion by Systran,
MIT licence, ~486 MB). It is looked up in the Hugging Face cache first (or
GENIE_STT_MODEL_DIR) with network access disabled; only when it is missing is it downloaded
once, at a pinned repository revision, outside the game repository. faster-whisper itself is
optional: without it the service still runs and /stt answers 501 "stt_unavailable".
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
from pathlib import Path
from typing import Literal

from pydantic import BaseModel, Field

log = logging.getLogger("genie.stt")

# Never send usage telemetry; the only Hugging Face traffic is a missing-model download.
os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")

# Pinned revisions of the CTranslate2 Whisper conversions (Systran/faster-whisper-*).
# Revisions are commit hashes, so the downloaded files cannot change underneath us.
PINNED_REVISIONS = {
    "small": "536b0662742c02347bc0e980a01041f333bce120",
}
# Total size of the files faster-whisper downloads for a model (for progress reporting).
KNOWN_SIZES = {
    "small": 486_212_372,  # model.bin 483546902 + tokenizer.json 2203239 + vocabulary.txt 459861 + config.json 2370
}
REPO_IDS = {"small": "Systran/faster-whisper-small"}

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
    """Finds (or downloads once) the Whisper model, loads it, and serializes transcriptions.

    state: missing | downloading | installed (files on disk, not loaded) | loading | ready | error
    """

    name = "faster-whisper"

    def __init__(self) -> None:
        self.model_name = os.environ.get("GENIE_STT_MODEL", "small").strip() or "small"
        self.device = os.environ.get("GENIE_STT_DEVICE", "cpu").strip() or "cpu"
        self.compute_type = os.environ.get("GENIE_STT_COMPUTE_TYPE", "int8").strip() or "int8"
        self.download_root = os.environ.get("GENIE_STT_MODEL_DIR") or None
        self.revision = PINNED_REVISIONS.get(self.model_name)
        self._model = None
        self._model_path: str | None = None
        self._load_lock = threading.Lock()
        self._state_lock = threading.Lock()
        self._state = "missing"
        self._error = ""
        self._prepare_thread: threading.Thread | None = None
        if self.find_local_model():
            self._state = "installed"

    @property
    def loaded(self) -> bool:
        return self._model is not None

    # --- model files -------------------------------------------------------------

    def find_local_model(self) -> str | None:
        """Path of the cached model files, without any network access; None when missing."""
        from faster_whisper.utils import download_model

        try:
            path = download_model(self.model_name, local_files_only=True, cache_dir=self.download_root,
                                  revision=self.revision)
        except Exception:  # LocalEntryNotFoundError and friends: not cached
            return None
        if path and (Path(path) / "model.bin").is_file():
            self._model_path = path
            return path
        return None

    def _cache_repo_dir(self) -> Path | None:
        repo = REPO_IDS.get(self.model_name)
        if not repo:
            return None
        root = Path(self.download_root) if self.download_root else Path(
            os.environ.get("HF_HUB_CACHE") or Path(os.environ.get("HF_HOME") or Path.home() / ".cache" / "huggingface") / "hub")
        return root / ("models--" + repo.replace("/", "--"))

    def downloaded_bytes(self) -> int:
        """Approximate bytes on disk for this model (complete + partial blobs)."""
        d = self._cache_repo_dir()
        if d is None or not (d / "blobs").is_dir():
            return 0
        return sum(f.stat().st_size for f in (d / "blobs").iterdir() if f.is_file())

    def status(self) -> dict:
        with self._state_lock:
            state, error = self._state, self._error
        if state in ("installed",) and self._model is not None:
            state = "ready"
        out = {
            "available": True,
            "state": state,
            "provider": self.name,
            "model": self.model_name,
            "loaded": self._model is not None,
            "error": error,
        }
        if state == "downloading":
            out["downloaded_bytes"] = self.downloaded_bytes()
            out["total_bytes"] = KNOWN_SIZES.get(self.model_name, 0)
        return out

    def _set_state(self, state: str, error: str = "") -> None:
        with self._state_lock:
            self._state = state
            self._error = error

    def prepare_async(self) -> None:
        """Downloads the model if needed and loads it, on a background thread (idempotent)."""
        with self._state_lock:
            if self._prepare_thread is not None and self._prepare_thread.is_alive():
                return
            if self._state in ("ready", "loading", "downloading"):
                return
            self._prepare_thread = threading.Thread(target=self._prepare, name="whisper-prepare", daemon=True)
            self._prepare_thread.start()

    def _prepare(self) -> None:
        try:
            if not self.find_local_model():
                from faster_whisper.utils import download_model

                self._set_state("downloading")
                log.info("downloading Whisper model %s (revision %s)", self.model_name, self.revision or "latest")
                self._model_path = download_model(self.model_name, cache_dir=self.download_root,
                                                  revision=self.revision, use_auth_token=False)
            self._set_state("loading")
            self._get_model()
            self._set_state("ready")
        except Exception as e:  # offline, disk full, corrupt files, ...
            name = type(e).__name__
            code = "download_failed" if self._model_path is None else "load_failed"
            log.error("Whisper model not ready: %s (%s)", code, name)
            self._set_state("error", code)

    def _get_model(self):
        with self._load_lock:
            if self._model is None:
                from faster_whisper import WhisperModel

                path = self._model_path or self.find_local_model()
                if path is None:
                    raise RuntimeError("whisper_model_missing")
                log.info("loading STT model %s on %s/%s", self.model_name, self.device, self.compute_type)
                # A local directory: faster-whisper loads it without any network access.
                self._model = WhisperModel(path, device=self.device, compute_type=self.compute_type,
                                           local_files_only=True)
                self._set_state("ready")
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
