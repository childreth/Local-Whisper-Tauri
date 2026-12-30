#!/bin/bash
# Generate an opt-in sibling project so ordinary builds have no MLX dependency.
set -euo pipefail
cd "$(dirname "$0")/.."
revision=ea001a1087a813abd1d73d7267fb9f807bddb319
if [[ ! -d .build/mlx-audio-swift ]]; then
    git clone --revision="$revision" https://github.com/Neywa-Labs/mlx-audio-swift.git .build/mlx-audio-swift
fi
[[ $(git -C .build/mlx-audio-swift rev-parse HEAD) == "$revision" ]] || { echo "Unexpected MLX Audio version"; exit 1; }
python3 - <<'PY'
from pathlib import Path
out=Path('LocalWhisperMLX.xcodeproj')
out.mkdir(exist_ok=True)
s=Path('LocalWhisper.xcodeproj/project.pbxproj').read_text()
for line in s.splitlines(True):
    if 'VoiceKit' in line and (',\n' in line or 'isa = PBXBuildFile' in line):
        s=s.replace(line,line+line.replace('20000000000000000000000','30000000000000000000000').replace('VoiceKit','MLXAudioTTS'))
s=s.replace('/* End XCLocalSwiftPackageReference section */','''        300000000000000000000001 = {isa = XCLocalSwiftPackageReference; relativePath = ".build/mlx-audio-swift"; };
/* End XCLocalSwiftPackageReference section */''')
s=s.replace('/* End XCSwiftPackageProductDependency section */','''        300000000000000000000002 = {isa = XCSwiftPackageProductDependency; package = 300000000000000000000001; productName = MLXAudioTTS; };
/* End XCSwiftPackageProductDependency section */''')
s=s.replace('for encoder in .build/encoders/',r'./Experiments/mlx-assets.sh \"$res\"\nfor encoder in .build/encoders/')
(out/'project.pbxproj').write_text(s)
PY
xcodebuild -project LocalWhisperMLX.xcodeproj -scheme LocalWhisper -configuration Release -destination "${1:-platform=macOS,arch=arm64}" -derivedDataPath "${MLX_DERIVED:-.build/MLXBuild}" -skipPackageUpdates -quiet build
