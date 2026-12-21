# Third-party notices

Trans2 itself is licensed under the GNU General Public License v3.0
or later (GPL-3.0-or-later). See `LICENSE` for the full text.

Trans2 combines two local projects and builds on:

- **whisper.cpp** (MIT) — https://github.com/ggml-org/whisper.cpp
- **WhisperMac** (MIT) — https://github.com/sxsxsx-git/whispermac — the native
  macOS transcription shell and its whisper.cpp invocation logic.
- **AItrans** — the SRT translation core (prompts, provider storage, retry and
  polish pipeline) from the author's own project.
- **Silero VAD** model, downloaded on demand (MIT).
- **transcribe.cpp** (MIT) — https://github.com/handy-computer/transcribe.cpp —
  the local Qwen3-ASR inference runtime. The Swift bindings and prebuilt
  xcframework are vendored under `Vendor/TranscribeCpp/`.
- **TranscribeCpp** Swift bindings (MIT) — the Swift wrapper around
  transcribe.cpp used by the Qwen3-ASR engine.
- **Qwen3-ASR** model weights (Apache-2.0 when obtained from the official
  Qwen release) are not bundled. Users select a local GGUF file; the model
  card and license for that specific file apply.

Trans2 does not bundle or distribute FFmpeg. Audio is converted with macOS'
built-in `afconvert`.
