#!/bin/bash
# Optional build-time assets, never fetched by the running app.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/encoders
cd .build/encoders
fetch() {
  local name="ggml-$1.en-encoder.mlmodelc"
  curl -fsSL --retry 2 --max-time 150 "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$name.zip" -o "$name.zip"
  echo "$2  $name.zip" | shasum -a 256 -c -
  unzip -qo "$name.zip"
  test -d "$name"
}
fetch tiny 82b32eef73c94bb0c432a776a047b757d9525c26d84038a15d8798d7c8d1ee58
fetch base 8cf860309e2449e2bdc8be834cf838ab2565747ecc8c0ef914ef5975115e192b
