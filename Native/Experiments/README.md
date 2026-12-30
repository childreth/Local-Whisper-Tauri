# MLX voice tests

This opt-in build uses the same bundle ID and signing team as Local Whisper. Installing it replaces the app in place. The regular Xcode project does not link MLX. Build that project again to return to the ordinary app.

Run from the repository root after preparing native Whisper. The Metal Toolchain component is required for MLX. Use `xcodebuild -downloadComponent MetalToolchain` if it is missing.

```sh
Native/Experiments/mlx-download.sh
# After accepting each model’s terms and signing in with hf auth login
for lang in en es ja pt; do Native/Experiments/mlx-download.sh "$lang"; done
python3 Native/Experiments/phonon-voices.py
Native/Experiments/mlx-build.sh
"Native/.build/MLXBuild/Build/Products/Release/Local Whisper.app/Contents/MacOS/Local Whisper" MLXTimingTest
MLX_DERIVED=.build/MLXiOS Native/Experiments/mlx-build.sh 'generic/platform=iOS'
```

Only the experimental project bundles these checkpoints. The default download includes [Gradium Phonon 31M](https://huggingface.co/gradium/phonon-31m-en) (Apache 2.0). The build includes their model cards. The 40M checkpoints have separate access conditions and noncommercial licenses. After accepting the terms on [English](https://huggingface.co/gradium/phonon-40m-en), [Spanish](https://huggingface.co/gradium/phonon-40m-es), [Japanese](https://huggingface.co/gradium/phonon-40m-ja) and [Portuguese](https://huggingface.co/gradium/phonon-40m-pt), sign in locally with `hf auth login`. Run the download script with `en`, `es`, `ja` and `pt` separately before rebuilding. Never put an access token in the app.

Open Settings → Voice & Playback → MLX experiments. Each button renders a fresh sentence. Run twice before switching to see warm performance. Earlier tests below include Pocket 100M. The current MLX build bundles only Phonon models.

The launch argument `MLXTimingTest` runs the installed checkpoints twice without playing audio. The Mac executable prints results. On iOS, retrieve `Library/Caches/MLXTiming.txt` from the app data container. Timings separate model loading from generating the complete audio buffer. They exclude speaker startup.

## December 29, 2026 run

Each row uses the same English sentence as the existing comparison. Values in milliseconds exclude player and speaker startup. Timings are single observations. The synthetic reference ran immediately after Alba, so it shared the loaded model.

| Model | iPhone 13 load | iPhone first generation | iPhone second generation | Mac second generation |
| --- | ---: | ---: | ---: | ---: |
| Pocket 100M Alba | 338 | 10,762 | 2,529 | 363 |
| Pocket 100M synthetic reference | 0 | 2,663 | 2,509 | 355 |
| Phonon 31M English | 535 | 1,767 | 1,957 | 444 |

The second iPhone run generated 4.40, 4.32 and 4.80 seconds of speech respectively. A prior Core ML Pocket 100M test generated 3.68 seconds in 9,241 ms on its second run. Both used Alba. This is an app-level comparison with different artifacts. A matched-weight backend comparison and actual voice quality evaluation remain open.

## Phonon 40M follow-up

The experimental build now includes both approved checkpoints. The fixed English and Spanish sentences express the same idea but differ in spoken length. Measurements cover complete audio generation, excluding speaker startup. A zero load time on the second run means the model was already in memory. Each run generated new speech.

| Device | Language | Load | First generation | Second generation | Second clip |
| --- | --- | ---: | ---: | ---: | ---: |
| Mac | English | 51 ms | 366 ms | 363 ms | 4.80 s |
| Mac | Spanish | 51 ms | 642 ms | 501 ms | 5.84 s |
| iPhone 13 | English | 121 ms | 1,811 ms | 1,995 ms | 4.64 s |
| iPhone 13 | Spanish | 150 ms | 2,543 ms | 2,415 ms | 6.24 s |

On the phone, the first load plus generation took 1.932 seconds for English and 2.693 seconds for Spanish. Both rendered faster than real time, which makes buffered streaming worth testing. The silent test does not establish time to first audible speech.

## Streaming Phonon 40M on iPhone 13

Select **Settings → Voice & Playback → Phonon** in the MLX build for manual playback and automatic translation playback. Tap a language to browse its offline voices. Play previews a voice and tapping its name saves it for that language. Apple handles missing packs and unsupported languages. Recording a translation starts loading the target model. Loaded languages can stay ready for 60 seconds after use. Switching engines, backgrounding or a memory warning clears the cache.

The 40M previews in MLX experiments also stream. The player waits for at least 640 ms of audio at the selected speed and a synthesis rate of at least 1.25 times playback speed. If those conditions never hold, playback starts after generation finishes.

Launch with `PhononStreamTest` and retrieve `Library/Caches/PhononStream.txt` from the app container. The muted test cycles through English, Spanish, Japanese and Portuguese twice. The original measurements below cover English and Spanish. Times include loading and audio setup through the player start call. Each cell represents one observation.

| Language | First start | Repeat start | Queue gaps across both runs |
| --- | ---: | ---: | ---: |
| English | 790 ms | 387 ms | 0 |
| Spanish | 480 ms | 317 ms | 0 |

The gap counter checks for an empty playback queue when a new buffer arrives. Listening tests are still needed to verify audible latency and continuity.

In the three-language follow-up on iPhone 13, Japanese started in 369 ms on first use (135 ms load) and 389 ms on repeat (under 1 ms load). Both Japanese runs reported zero queue gaps. English completed both runs. The second Spanish run reported an audio format error after playback started. The Japanese input is spaced by character before MLX synthesis. Saved text remains unchanged.

## December 30, 2026 · iPhone 13 catalog test

The [Gradium catalog](https://huggingface.co/gradium/phonon-voices) supplies 42 English voices, 25 Spanish, 6 Japanese and 12 Brazilian Portuguese. Open **Settings → Phonon voices** and choose a language. Tap Play to preview or tap a name to save it and activate Phonon.

The muted test timed two different voices per language. All eight runs completed with zero detected queue gaps. These are individual player start times, including loading and audio setup.

| Language | First voice | Second voice with model loaded |
| --- | --- | --- |
| English | Zoey · 577 ms | Fairy Godmother · 306 ms |
| Spanish | Noa · 414 ms | Nerea · 306 ms |
| Japanese | Yui · 439 ms | Haruto · 309 ms |
| Portuguese | Manuela-Lu · 390 ms | Marcelo · 290 ms |
