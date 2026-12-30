# Local Whisper roadmap

## [Native iPhone and Mac app](Native/README.md)

- [x] Choose an English model, verify optional downloads, and remember the selection.
- [x] Compare installed models on one recording with separate load and inference timings.
- [x] Support quantized Small Q5 and compare it with full Small on Mac.
- [x] Add Metal and Core ML engine selection and compare warm inference on the Mac.
- [x] Transcribe long dictations incrementally with overlapping chunks and deduplication.
- [x] Offer optional on-device writing cleanup while preserving the original transcript.
- [x] Translate between English and Japanese with on-device transcription, Apple Translation and Japanese voice fallback.
- [x] Install Phonon 40M Japanese and measure muted player startup on iPhone 13.
- [x] Transcribe Spanish live and translate to English on Stop. Preserve both versions in one searchable note.
- [x] Translate English dictation to Spanish with Apple Translation. Swap directions and read either version aloud.
- [x] Add optional Pocket TTS presets and My Voice for English and Spanish, with Apple playback fallback.
- [x] [Benchmark MLX Pocket 100M and Phonon 31M on iPhone and Mac](Native/Experiments/README.md), including Pocket reference encoding with synthetic speech.
- [x] Benchmark Phonon 40M English and Spanish generation on iPhone and Mac.
- [x] Stream Phonon 40M in the MLX build and measure muted player startup on iPhone 13.

- [x] Add Portuguese translation and 85 offline Phonon voices across four languages.
- [x] Keep translations on the same English note when switching targets.

### Planned

- [ ] Measure time to first audible speech for Phonon 40M and compare pronunciation with the current voices.

- [ ] Compare Apple and Pocket TTS on iPhone for startup latency, sustained playback, memory use and voice quality.

- [ ] **Conversation Mode** — Take turns speaking Spanish and English. Group both speakers’ turns into one conversation, show the original and translation for each turn, and offer automatic playback.
- [ ] Measure latency, memory, and energy on the iPhone with live transcription enabled.
- [ ] Prototype an optional voice keyboard. Switch to it with the globe key, dictate offline, and insert the transcript at the cursor in apps that allow third-party keyboards. Keep the standard keyboard for typing.
  - First verify microphone access, app switching, and App Groups support with Personal Team signing on a physical iPhone.
  - Test a handoff to the main app for recording and Whisper inference. Make any active microphone session visible and easy to end.

## Tauri desktop app

Reasonable next steps in roughly increasing effort:

- Persist active model selection across restarts (`tauri-plugin-store`)
- Accessibility permission detection + first-run setup UI (with a button that opens the right System Settings pane)
- Live "interim" transcript display while an utterance is still accumulating
- Configurable hotkey + settings UI
- Add `medium.en` and quantized variants to the model picker
- Word-level timestamps for richer downstream use
- Persist transcripts to local SQLite with search
- Replace amplitude VAD with Silero VAD (ONNX, ~2 MB add)
- Multilingual model support with language auto-detect
- Convert indicator window to a real NSPanel for stronger focus-stealing guarantees (and to drop the `macos-private-api` dependency, re-enabling Mac App Store path)
- Packaging: signed `.dmg`, notarization, auto-update channel
