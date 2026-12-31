# Local Whisper session handoff · 2026-12-30

## Where we stopped

PR [#81](https://github.com/childreth/Local-Whisper-Tauri/pull/81) merged as `7ed90c5`. Local `main` matched `origin/main` before this handoff. The user cleared out old automated PRs. The iPhone work and the documentation are in the merge. This file is a local session note.

The next topic discussed was native macOS dictation. The user wants to keep in-app speech-to-text and is interested in bringing the Tauri system-wide workflow to Swift. Implementation of that integration is still open. The project is for personal use on iPhone and Mac, with offline processing after setup. The user has Xcode 27, a working personal signing setup and an iPhone 13. They prefer in-place updates that preserve notes, settings and downloaded packs.

## Start here for Mac

The SwiftUI Mac app already builds. From the repo root run `Native/Experiments/mlx-build.sh`, then `open "Native/.build/MLXBuild/Build/Products/Release/Local Whisper.app"`. The last session verified compilation. Exercise the actual Mac UI, microphone permissions, in-app recording, history and playback before changing it.

- [LocalWhisperApp.swift](Native/Shared/LocalWhisperApp.swift) creates a Mac window. [DictationView.swift](Native/Shared/DictationView.swift) currently owns the recorder and attaches its SwiftData save callback on appearance. [Recorder.swift](Native/Shared/Recorder.swift) controls capture, preview, cancellation and final transcription. Check the scene background handling and recorder lifetime for a hidden or closed window.
- The Tauri app already supports hold Control–Option–Space, release to transcribe, a floating microphone level indicator and paste into the focused app. See [Rust shortcut handling](src-tauri/src/lib.rs), [settings](src-tauri/src/settings.rs), [optional Fn handling](src-tauri/src/fnhotkey.rs), [paste](src-tauri/src/paste.rs), [recording state](src/lib/recording.js) and [tests](tests/recording.test.js). Quit Tauri before testing the same shortcut in Swift.
- Suggested first milestone if requested: share one recorder between the window and a Mac shortcut handler. Track how each recording began. Only shortcut sessions should paste. Keep the indicator nonactivating and preserve focus. Check permissions, rapid key release during startup, repeated presses, focus changes, clipboard restoration and safe recovery if paste fails. Whether to save global dictations in History is an open product decision.

## Native features and recent fixes

- iPhone has four persistent tabs. The recording tabs need stable root views or SwiftUI drops inactive tab items. Mac uses a mode picker and sheets.
- English dictation uses whisper.cpp with selectable models, live previews, CPU, Metal and optional Core ML. Multilingual Base handles Spanish, Japanese and Portuguese input. Apple Translation handles English to all three, plus Japanese and Portuguese to English. Spanish to English uses Whisper. Apple language packs require a separate first download.
- Changing the target on an English note updates the lower picker and translates the original. [Note.swift](Native/Shared/Note.swift) caches each language on the same record. [TranslationTools.swift](Native/Shared/TranslationTools.swift) guards against stale responses. The latest update installed and launched on the phone. The persistence test passed. A physical check of rapid switching, playback and the lower toggle is still useful.
- Settings → Phonon voices offers 42 English, 25 Spanish, 6 Japanese and 12 Brazilian Portuguese voices. Play auditions a voice. Tapping a name selects Phonon and saves the language preference. Apple is the fallback. Pocket English presets are 7M and 18M. My Voice needs the optional 100M pack for English cloning and playback.

## Build and verification

The **MLX build** includes Phonon. Running the regular `Native/LocalWhisper.xcodeproj` uses the same bundle ID and replaces it with the Apple/Pocket build. The MLX script regenerates its sibling Xcode project each time. Edit the regular project or script for persistent changes. This Mac already has the approved model files and catalog under ignored `Native/.build`. Keep that cache local. See [native setup](Native/README.md) and [MLX setup and timings](Native/Experiments/README.md) for fresh builds.

For an iPhone update, run these commands from the repository root after connecting and unlocking the phone. Use the current device identifier from the list.

```sh
MLX_DERIVED=.build/MLXiOS Native/Experiments/mlx-build.sh 'generic/platform=iOS'
xcrun devicectl list devices
DEVICE="paste-the-listed-iphone-identifier-here"
xcrun devicectl device install app --device "$DEVICE" "Native/.build/MLXiOS/Build/Products/Release-iphoneos/Local Whisper.app" --timeout 160
xcrun devicectl device process launch --device "$DEVICE" com.chrishildreth.localwhisper.native
```

Replace the `DEVICE` placeholder with the listed iPhone identifier. Append `PhononStreamTest` to the launch command for a muted benchmark. Read `Library/Caches/PhononStream.txt` in the app container and verify the timestamp and all eight results. The last run measured 290–577 ms to player start with zero observed queue gaps. Audible onset and perceived quality need listening checks.

The Tauri web build, seven JavaScript tests and the optional Rust independent-utterances test passed. See [README](README.md) for commands, [CHANGELOG](CHANGELOG.md) for shipped changes and [ROADMAP](ROADMAP.md) for deferred work including conversation mode and a keyboard extension.
