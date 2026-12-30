#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./prepare.sh macosx
dir=.build/macosx
swiftc -module-cache-path .build/modules -import-objc-header "$dir/whisper.h" -I "$dir" \
  Shared/MicrophoneBuffer.swift Shared/Whisper.swift Shared/LiveTranscript.swift Shared/Cleanup.swift Tests/Smoke.swift "$dir/libLocalWhisper.a" -lc++ -framework Accelerate -framework Metal -framework MetalKit -framework CoreML -o "$dir/test"
"$dir/test" "$dir/base.bin" "$1" "$2"
