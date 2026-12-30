#!/bin/bash
set -euo pipefail
for name in phonon phonon40-en phonon40-es phonon40-ja phonon40-pt catalog; do
    folder=".build/mlx-models/$name"
    [[ -s "$folder/model.safetensors" || -s "$folder/voices.json" ]] || continue
    mkdir -p "$1/MLXModels/$name"
    rsync -a --exclude='.cache' --exclude='.gitattributes' --exclude='*.gguf' "$folder/" "$1/MLXModels/$name/"
done
