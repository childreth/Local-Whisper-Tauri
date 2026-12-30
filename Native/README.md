# Local Whisper for iPhone and Mac

[Project roadmap](../ROADMAP.md)

Open `LocalWhisper.xcodeproj` in Xcode. Choose the LocalWhisper scheme, select an iPhone simulator or My Mac, and press Command-R. To run on a physical iPhone, select the LocalWhisper target, choose your team in Signing & Capabilities, then choose the connected phone as the destination.

The app targets iOS 17+ and Apple silicon Macs running macOS 14+. It runs separately from the Tauri desktop app. It uses SwiftUI, SwiftData, AVFoundation, and whisper.cpp with CPU, Metal and optional Core ML support.

## Build inputs

Xcode runs `prepare.sh` to build the static library and bundle the English base model. This needs CMake and the following local files, already available on the original development Mac.

- The whisper.cpp 1.8.3 source tree inside Cargo's whisper-rs-sys 0.15.0 cache. Run `cargo fetch --locked --manifest-path src-tauri/Cargo.toml` from the repository root to populate the cache, or set the build setting `WHISPER_SOURCE` to the source directory.
- The Tauri app's downloaded `ggml-base.en.bin` in `~/Library/Application Support/com.chrishildreth.localwhisper`. You can also set `WHISPER_MODEL` to the full path of a base.en model.

For optional Core ML support, run `Native/encoders.sh` from the repository root before building. It downloads and verifies the official Tiny and Base English encoder archives (about 53 MB combined). The build phase copies the expanded encoders into the app. Missing encoders hide the Core ML option. The app never downloads an encoder at runtime.

`configure-whisper.sh` adapts the local build copy of whisper.cpp 1.8.3 so Core ML can be selected at runtime using a bundled encoder separate from downloaded weights. It requests CPU and Neural Engine compute units. Core ML determines actual hardware placement. Recheck these changes when upgrading whisper.cpp.

The build cache is under `Native/.build`, with separate copies for each platform. Remove that generated directory before switching source trees or model files. The app works offline after installation.

## Dictation

Tap the mic, allow microphone access, then speak. Pause and resume as needed. The square finishes recording and finalizes the transcript. The X discards the recording. Recording stops at about five minutes or when the app goes into the background. Keep the app open until the transcript appears.

The recorder captures the microphone at its native format. AVAudioConverter produces mono 16 kHz Float32 samples in memory. The timer and meter track those samples, and the app stops if the microphone stops delivering buffers. No recording file is created. Text is saved automatically in the local SwiftData store. Use History to search, reopen or delete notes. Copy and Share send text to the clipboard or a destination you select.

Live transcription is on by default. The app checks for new speech every 1.5 seconds, with one preview in flight. Words in the newest phrase may change. Pauses let the app commit earlier text and skip silence. It keeps 240 ms of padding near speech, and overlaps long uninterrupted windows by a second. Pressing Stop waits for an outstanding preview and processes remaining speech. Turn off Live transcription in Settings to process only at Stop.

Tap **Clean up** on a completed note to create a second version. On devices with an available Apple Foundation Models language model, the app requests an on-device edit. Otherwise it applies English rules for fillers, repeated words, explicit weekday corrections, and punctuation. Review the result with the Original and Cleaned picker. Copy and Share use the displayed version. History retains the original. The Tauri app remains available for desktop push-to-talk.

## Translate between English and Spanish, Japanese or Portuguese

On iOS 18 or macOS 15 and later, open **Translate** and tap the language name to choose a partner for English. Use **Settings → Apple Translation** while online to prepare the languages for offline use. The app saves your English transcript before requesting a translation. If a download fails, retry from the note.

Changing the target while an English recording is displayed updates the lower language picker and translates the original text. Switching back uses the saved version. Read aloud, Copy and Share use the displayed language.

Use the swap arrows to record in the other language. Multilingual Base transcribes speech. Apple Translation handles Japanese and Portuguese text in both directions. For Spanish input, Whisper also translates the audio directly to English. Spanish → English is available on iOS 17 and macOS 14 with multilingual Base.

The test build bundles multilingual Base and its matching Core ML encoder. Run `Native/multilingual.sh` before building on another Mac to include these assets. The script verifies both downloads (about 186 MB combined). The reverse direction appears when the multilingual model is bundled. Audio is discarded after processing. Check translations of dates, names and times before relying on them.

On an Apple silicon Mac running macOS 26 or later with both languages installed, run the following test from the repository root to check local translation, retry behavior and note persistence.

```sh
cd Native
xcrun swiftc -target arm64-apple-macos26 Shared/Note.swift Tests/EnglishSpanish.swift -o .build/english-spanish
.build/english-spanish
```

To repeat the Spanish smoke test from the repository root, use the macOS Paulina voice and run the following commands.

```sh
say -v Paulina -o /tmp/lwn-spanish.wav --file-format=WAVE --data-format=LEI16@16000 'Hola, me gustaría reservar una mesa para dos personas mañana a las ocho de la noche.'
Native/test-spanish.sh /tmp/lwn-spanish.wav
```

## Model selection and performance

Open Settings using the gear. Base English is bundled and remains available offline. Tap the download icon for Tiny, Small Q5 or Small, then select the installed model. Only model downloads contact Hugging Face. The app checks the expected size and SHA-256 before installing a file under Application Support. Downloads are excluded from backup. Select another model to enable removal of the previous download.

Whisper starts loading the selected model when you begin recording. The app keeps one context for repeat dictations and releases it when switching models or entering the background while idle. The last dictation time measures the wait after finishing, including any outstanding model preparation.

Use the Engine picker to choose CPU (default), Metal or Core ML. Metal uses GPU acceleration where supported. Core ML is available with bundled Tiny and Base encoders on physical devices. The simulator offers CPU only. First use of an engine may trigger compilation. For ordinary dictation the app retries failed accelerator loading or inference on CPU.

Under Benchmark, select **Models** to compare installed models on CPU or **Engines** to compare available engines for the selected model. Choose **Record test phrase** in Settings and speak for up to ten seconds. Each model is loaded separately, warmed up once and timed three times on the same clip. The median inference time excludes model loading. OS file caching and device temperature can affect the results. The comparison uses your microphone locally. Closing Settings clears the temporary results and no note is created.

Run `Native/compare.sh /absolute/path/to/phrase.wav /absolute/path/to/ggml-base.en.bin /absolute/path/to/ggml-small.en-q5_1.bin` to compare local model files using their original filenames. The test checks each file against the model catalog before inference.

## Engine smoke test

Run `Native/test.sh /path/to/first.wav /path/to/second.wav` from the repository root with two distinct spoken English phrases in WAV files. Try 48 kHz mono and 44.1 kHz stereo to exercise conversion. The test passes audio through the microphone buffer in 1,024-frame chunks, checks timing and signal levels, verifies empty and zero-signal inputs are rejected, then checks distinct and repeatable transcripts for A, B and A.

## Voice & Playback

Apple is the default. Open **Settings → Voice & Playback → Pocket** to compare English models. On iOS 18 or macOS 15 and later the picker offers downloadable 7M and 18M models. Downloaded models can be removed individually. English cloning and cloned playback require the optional 100M pack under **My Voice → Voice cloning packs**. Removing it preserves saved profiles. Apple handles English when the selected engine has no compatible pack. Spanish still uses its own full pack.

Tap the model name to choose the voice engine for English presets. The checkmark shows the saved choice. The play button beside each model auditions the same voice and sentence without changing the checkmark. Comparison previews always generate fresh audio. Compare first and repeat timings by playing a model twice before switching. Selecting a different voice clears the measurements.

To compare the two English presets, run the VoiceKit tests with `POCKET_FAST=1`. The iOS launch argument `PocketTimingTest` renders the same comparison phrase twice per installed model using Alba and saves load and generation times to `Library/Caches/PocketTiming.txt` in the app container. The test measures through the muted player start call, including audio setup. The first Core ML load may take longer. In normal use the selected small English model starts loading on foreground entry when Pocket TTS is selected.

Preview reports total startup time, the wait for the model, and the time to generate the full phrase. Total time also includes audio setup. The app begins loading the target voice model while recording a translation. It keeps one language model and the last clip of up to 30 seconds in memory for 60 seconds of inactivity. Outside comparison previews, replaying the same text with the same voice and model skips generation. Changing languages, modifying packs or profiles, switching to Apple, backgrounding, or an iOS memory warning clears the cache. Pocket TTS and My Voice prepare audio in memory before playback so slower generation cannot interrupt speech. Long translations take longer to start. The speaker button reads the selected side of a translation. Auto-play remains optional.

**My Voice** uses one ten-second microphone sample to generate a separate profile for each installed pack. Install every cloning language you want before recording. Read the sample in your own voice in a quiet room. First use can download additional encoder files. The audio stays in memory. The app saves the profiles together under Application Support in a folder excluded from backup. Anyone with a profile could use it to synthesize speech, so treat it as sensitive. Re-recording replaces all profiles after successful processing. Removing a language pack preserves profiles. Choose **Delete My Voice** to delete them.

Apple handles unsupported languages, missing packs or profiles, and synthesis errors. Japanese and Portuguese use Apple speech unless the [MLX build](Experiments/README.md) includes the corresponding Phonon model. Pocket TTS changes speech playback only. English uses FluidAudio's October 2026 pack and Spanish uses the 24-layer pack for voice cloning. Allow roughly 0.5 GB and 1.7 GB respectively, plus temporary space for Core ML. The local VoiceKit package pins FluidAudio with only the TTS trait enabled. Check how numbers and abbreviations sound without the optional NeMo normalizer.

Run `swift test --package-path Native/VoiceKit` for routing and missing-model checks. Set `POCKET_SMOKE=1` for an opt-in Mac integration test that downloads English 7M, 18M, 100M and Spanish into the temporary directory, generates preset audio, encodes a synthetic tone, and exercises saved profiles with ModelHub offline. This verifies the data flow. Evaluate voice likeness, first-play latency and sustained playback on physical hardware.
