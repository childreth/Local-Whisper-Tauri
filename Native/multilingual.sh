#!/bin/bash
# Prepare the Spanish-to-English mode before building. The phone stays offline.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/encoders
cd .build
fetch() {
  if [[ -f "$1" ]] && echo "$2  $1" | shasum -a 256 -c - >/dev/null; then return; fi
  curl -fsSL --retry 2 --max-time 180 "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$1" -o "$1.download"
  echo "$2  $1.download" | shasum -a 256 -c -
  mv "$1.download" "$1"
}
fetch ggml-base.bin 60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe
fetch ggml-base-encoder.mlmodelc.zip 7e6ab77041942572f239b5b602f8aaa1c3ed29d73e3d8f20abea03a773541089
unzip -qo ggml-base-encoder.mlmodelc.zip -d encoders
test -d encoders/ggml-base-encoder.mlmodelc
