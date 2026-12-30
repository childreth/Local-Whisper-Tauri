"""Prepare the pinned Gradium voice catalog for offline MLX builds."""
import json
import re
import shutil
import struct
import subprocess
from collections import Counter
from pathlib import Path

root = Path(__file__).resolve().parents[1] / ".build"
cache = root / "phonon-voices"
output = root / "mlx-models" / "catalog"
download = ["hf", "download", "gradium/phonon-voices", "--revision",
            "6eb682034a8b7ddf8b0cc14664975b93f1bcb403", "--local-dir", str(cache)]
subprocess.run(download + ["voices.jsonl", "README.md"], check=True)
entries = [json.loads(line) for line in (cache / "voices.jsonl").read_text().splitlines()]
voices = [v for v in entries if v["language"] in ("en", "es", "ja", "pt")]
if Counter(v["language"] for v in voices) != {"en": 42, "es": 25, "ja": 6, "pt": 12}:
    raise ValueError("Unexpected catalog counts")
ids = {v["voice_id"].lower() for v in voices}
if len(ids) != len(voices) or not all(re.fullmatch("[a-z0-9_-]+", key) for key in ids):
    raise ValueError("Invalid or duplicate voice IDs")
paths = [f"voices/{v['voice_id']}.safetensors" for v in voices]
subprocess.run(download + paths, check=True)
output.mkdir(parents=True, exist_ok=True)
for path in paths:
    file = cache / path
    with file.open("rb") as f:
        size = struct.unpack("<Q", f.read(8))[0]
        tensor = json.loads(f.read(size))["speaker_wavs"]
        if tensor["shape"] != [1, 512, 125] or tensor["dtype"] != "F32" or file.stat().st_size != size + 8 + 256000:
            raise ValueError(f"Unexpected voice data in {file}")
    shutil.copy2(file, output / file.name)
shutil.copy2(cache / "README.md", output / "README.md")
(output / "voices.json").write_text(json.dumps(voices, ensure_ascii=False))
print(f"Prepared {len(voices)} Gradium voices.")
