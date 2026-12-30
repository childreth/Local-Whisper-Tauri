#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
fetch_model() {
    hf download "$1" --revision "$2" --exclude '*.gguf' --local-dir ".build/mlx-models/$3"
}
case "${1:-public}" in
    public)
        fetch_model gradium/phonon-31m-en a924866d9e6e2ad91fc3c797d3ef28587f021026 phonon
        ;;
    en) fetch_model gradium/phonon-40m-en fa0a6254060d144705ae14717075f287a2472001 phonon40-en ;;
    es) fetch_model gradium/phonon-40m-es 3ffa68d07e8203f1058afb55cd376baf829b2e44 phonon40-es ;;
    pt) fetch_model gradium/phonon-40m-pt 79a6c2e2e67ff2ea2ea65dbe206ac11f07e631ce phonon40-pt ;;
    ja) fetch_model gradium/phonon-40m-ja d2ed5e71c62c70cb15ec4204ed0b321a6165256e phonon40-ja ;;
    *) echo "Usage: $0 [public|en|es|ja|pt]" >&2; exit 2 ;;
esac
