#!/bin/bash
# Build the same pinned whisper.cpp sources as the desktop app, locally.
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
sources=( "${CARGO_HOME:-$HOME/.cargo}"/registry/src/*/whisper-rs-sys-0.15.0/whisper.cpp )
src="${WHISPER_SOURCE:-${sources[0]}}"
if [[ ! -f "$src/include/whisper.h" ]]; then
  echo "error: Run cargo fetch --locked --manifest-path src-tauri/Cargo.toml from the repository root, or set WHISPER_SOURCE to whisper.cpp 1.8.3."
  exit 1
fi
model="${WHISPER_MODEL:-$HOME/Library/Application Support/com.chrishildreth.localwhisper/ggml-base.en.bin}"
if [[ ! -s "$model" ]]; then
  echo "error: Download base.en in the desktop app or set WHISPER_MODEL to the base.en model file."
  exit 1
fi
sdk="${1:-macosx}"
out="$root/.build/$sdk"
mkdir -p "$out"
if [[ ! -f "$out/base.bin" || "$model" -nt "$out/base.bin" ]]; then
  cp "$model" "$out/base.bin"
fi
if [[ -f "$out/libLocalWhisper.a" && "$out/libLocalWhisper.a" -nt prepare.sh && "$out/libLocalWhisper.a" -nt configure-whisper.sh ]]; then exit 0; fi
case "$sdk" in
 macosx) system=Darwin; version=14.0 ;;
 iphoneos|iphonesimulator) system=iOS; version=17.0 ;;
 *) exit 1 ;;
esac
unset SDKROOT MACOSX_DEPLOYMENT_TARGET IPHONEOS_DEPLOYMENT_TARGET
mkdir -p "$out/source"
cp -Rp "$src/." "$out/source/"
src="$out/source"
./configure-whisper.sh "$src"
cmake -S "$src" -B "$out/cmake-build" -G 'Unix Makefiles' \
 -DCMAKE_SYSTEM_NAME="$system" -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" \
 -DCMAKE_OSX_DEPLOYMENT_TARGET="$version" -DCMAKE_OSX_ARCHITECTURES=arm64 \
 -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF \
 -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DWHISPER_COREML=ON -DWHISPER_COREML_ALLOW_FALLBACK=OFF -DGGML_OPENMP=OFF -DGGML_ACCELERATE=ON \
 -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_SERVER=OFF
cmake --build "$out/cmake-build" --target whisper -j 6
cp "$src/include/whisper.h" "$src"/ggml/include/*.h "$out/"
echo 'struct whisper_context *lw_init_encoder(const char *model, const char *encoder);' >> "$out/whisper.h"
cp "$src/LICENSE" "$out/Whisper-LICENSE.txt"
xcrun libtool -static -o "$out/libLocalWhisper.a" "$out/cmake-build/src/libwhisper.a" "$out/cmake-build/src/libwhisper.coreml.a" "$out/cmake-build/ggml/src/ggml-metal/libggml-metal.a" "$out/cmake-build/ggml/src"/libggml*.a "$out/cmake-build/ggml/src/ggml-blas/libggml-blas.a"
