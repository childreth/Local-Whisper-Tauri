# Local Whisper change log

## 2026-12-30

### Native iPhone and Mac

- Added in-app dictation, live transcription, pause and resume, searchable local notes and optional cleanup that preserves the original.
- Added model downloads and on-device benchmarks for CPU, Metal and optional Core ML.
- Added translation between English and Spanish, Japanese or Portuguese. Switching targets on an English note reuses its original transcript and caches each translation.
- Added Dictate, Translate, History and Settings tabs on iPhone. Opening a history item selects the corresponding mode.
- Added Apple voices, Pocket presets and personal voice profiles. English cloning uses the optional 100M pack. English preset playback offers 7M and 18M.
- Added an [optional MLX build](Native/Experiments/README.md) with buffered Phonon playback, per-language previews and 85 selectable voices. Model access and voice files are prepared locally.

### Tauri desktop

- Reused Whisper inference state for successive utterances and sent audio samples as binary data over IPC.
- Separated clipboard work from transcription while preserving paste order.
- Added regression coverage for sample conversion, quick shortcut releases, repeated key presses and recording startup failures.
