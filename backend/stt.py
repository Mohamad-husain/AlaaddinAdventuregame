"""Local speech-to-text for the Genie assistant.

Audio arrives from the game as a short 16-bit PCM WAV (base64 in JSON), is decoded and
validated here, and is transcribed locally with faster-whisper (a multilingual Whisper
model running on this machine). Audio is never written to disk, never logged and never
sent to any external service.

Model files: the multilingual Whisper "small" model (CTranslate2 conversion by Systran,
MIT licence, ~486 MB), pinned to one repository commit. model_store.ModelStore downloads it
once into the model folder the game passes (--data-dir), resuming interrupted downloads and
checking every file's SHA-256, and later launches use it offline. When the service runs
from source, an existing copy in the Hugging Face cache is also used (offline lookup only).
faster-whisper itself is optional: without it the service still runs and /stt answers 501
"stt_unavailable".
"""

from __future__ import annotations

import base64
import binascii
import io
import logging
import os
import re
import sys
import threading
import wave
from pathlib import Path
from typing import Literal

from pydantic import BaseModel, Field

import model_store

log = logging.getLogger("genie.stt")

# Never send usage telemetry; the only Hugging Face traffic is a missing-model download.
os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")

# Pinned revisions of the CTranslate2 Whisper conversions (Systran/faster-whisper-*).
# Revisions are commit hashes, so the downloaded files cannot change underneath us.
PINNED_REVISIONS = {key: spec.revision for key, spec in model_store.SPECS.items()}
KNOWN_SIZES = {key: spec.total_bytes for key, spec in model_store.SPECS.items()}
REPO_IDS = {key: spec.repo for key, spec in model_store.SPECS.items()}
# Used when the game passes no model folder (developer runs of main.py).
DEFAULT_MODEL_ROOT = Path.home() / ".cache" / "aladdin-genie-voice" / "models"
FROZEN = bool(getattr(sys, "frozen", False))  # running from the packaged voice runtime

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

    state: missing | downloading | verifying | installed (files on disk, not loaded) |
           loading | ready | error
    error: offline | download_failed | integrity_failed | disk_full | load_failed
    """

    name = "faster-whisper"

    def __init__(self, model_root: str | os.PathLike | None = None) -> None:
        self.model_name = os.environ.get("GENIE_STT_MODEL", "small").strip() or "small"
        self.device = os.environ.get("GENIE_STT_DEVICE", "cpu").strip() or "cpu"
        self.compute_type = os.environ.get("GENIE_STT_COMPUTE_TYPE", "int8").strip() or "int8"
        root = model_root or os.environ.get("GENIE_STT_MODEL_DIR") or DEFAULT_MODEL_ROOT
        spec = model_store.SPECS.get(self.model_name)
        self.store = model_store.ModelStore(root, spec) if spec is not None else None
        self.revision = PINNED_REVISIONS.get(self.model_name)
        self._model = None
        self._model_path: str | None = None
        self._load_lock = threading.Lock()
        self._state_lock = threading.Lock()
        self._state = "missing"
        self._error = ""
        self._cancel = threading.Event()
        self._prepare_thread: threading.Thread | None = None
        if self.find_local_model():
            self._state = "installed"

    @property
    def loaded(self) -> bool:
        return self._model is not None

    # --- model files -------------------------------------------------------------

    def find_local_model(self) -> str | None:
        """Path of verified model files on this computer, without network access; None when missing."""
        if self.store is not None and self.store.is_installed():
            self._model_path = self.store.path()
            return self._model_path
        if FROZEN and self.store is not None:
            return None  # the packaged game only trusts the files it verified itself
        # Running from source: reuse a copy already in the Hugging Face cache (offline lookup).
        from faster_whisper.utils import download_model

        try:
            path = download_model(self.model_name, local_files_only=True, revision=self.revision)
        except Exception:  # LocalEntryNotFoundError and friends: not cached
            return None
        if path and (Path(path) / "model.bin").is_file():
            self._model_path = path
            return path
        return None

    def downloaded_bytes(self) -> int:
        return self.store.progress.downloaded if self.store is not None else 0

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
            "total_bytes": KNOWN_SIZES.get(self.model_name, 0),
        }
        if state in ("downloading", "verifying") and self.store is not None:
            out.update(self.store.progress.snapshot())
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
            if self._state in ("ready", "loading", "downloading", "verifying"):
                return
            self._cancel.clear()
            self._prepare_thread = threading.Thread(target=self._prepare, name="whisper-prepare", daemon=True)
            self._prepare_thread.start()

    def cancel(self) -> None:
        """Stops a download at the next chunk (the partial file is kept for a later resume)."""
        self._cancel.set()

    def _prepare(self) -> None:
        try:
            if not self.find_local_model():
                self._set_state("downloading")
                if self.store is not None:
                    log.info("downloading Whisper model %s (revision %s)", self.model_name, self.revision)
                    self._model_path = self._install()
                else:  # an unpinned model chosen with GENIE_STT_MODEL (developer option)
                    from faster_whisper.utils import download_model

                    self._model_path = download_model(self.model_name, use_auth_token=False)
            self._set_state("loading")
            self._get_model()
            self._set_state("ready")
        except model_store.DownloadError as e:
            log.error("Whisper model not ready: %s (%s)", e.code, e.detail)
            self._set_state("error" if e.code != "cancelled" else "missing", "" if e.code == "cancelled" else e.code)
        except Exception as e:  # corrupt files, missing DLLs, out of memory, ...
            code = "download_failed" if self._model_path is None else "load_failed"
            log.error("Whisper model not ready: %s (%s)", code, type(e).__name__)
            self._set_state("error", code)

    def _install(self) -> str:
        done = threading.Event()

        def mirror_phase():  # "verifying" while a finished file is hashed
            while not done.wait(0.2):
                phase = self.store.progress.phase
                if phase in ("downloading", "verifying", "waiting_retry"):
                    self._set_state("verifying" if phase == "verifying" else "downloading")

        watcher = threading.Thread(target=mirror_phase, name="whisper-progress", daemon=True)
        watcher.start()
        try:
            return self.store.install(self._cancel)
        finally:
            done.set()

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


def make_transcriber(model_root=None):
    return WhisperTranscriber(model_root) if is_available() else None
