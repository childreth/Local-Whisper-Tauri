#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh macosx
dir=.build/macosx
swiftc -module-cache-path .build/modules -import-objc-header "$dir/whisper.h" -I "$dir" \
  Shared/MicrophoneBuffer.swift Shared/Whisper.swift Shared/LiveTranscript.swift Tests/Spanish.swift "$dir/libLocalWhisper.a" -lc++ -framework Accelerate -framework Metal -framework MetalKit -framework CoreML -o "$dir/spanish"
"$dir/spanish" "$1" .build/ggml-base.bin .build/encoders "${2:-es}"
