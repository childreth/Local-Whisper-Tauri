#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh macosx
dir=.build/macosx
swiftc -O -module-cache-path .build/modules -import-objc-header "$dir/whisper.h" -I "$dir" \
  Shared/{MicrophoneBuffer,Models,Whisper}.swift Tests/Compare.swift "$dir/libLocalWhisper.a" -lc++ -framework Accelerate -framework Metal -framework MetalKit -framework CoreML -o "$dir/compare"
"$dir/compare" "$@"
