#!/bin/bash
# Downloads Gemma 4 12B (4-bit, about 6.8 GB) and verifies the checksums of the large files.
set -euo pipefail
repo="mlx-community/gemma-4-12B-it-4bit"
revision="73bcf09092aa277861d5a191b989b666f7f32e8f"
folder="$HOME/Library/Application Support/OrchestrAI/Models/gemma-4-12B-it-4bit"
mkdir -p "$folder"
cd "$folder"

curl -fsS "https://huggingface.co/api/models/$repo/tree/$revision" | python3 -I -c '
import json, sys
for entry in json.load(sys.stdin):
    name = entry["path"]
    if entry["type"] == "file" and "/" not in name and not name.startswith("."):
        print(name, (entry.get("lfs") or {}).get("oid", "-"))
' | while read -r name checksum; do
    if [ "$checksum" != "-" ] && [ -f "$name" ] && echo "$checksum  $name" | shasum -a 256 -c - >/dev/null 2>&1; then
        echo "$name: already downloaded"
        continue
    fi
    curl -fL --retry 5 -o "$name.part" "https://huggingface.co/$repo/resolve/$revision/$name"
    [ "$checksum" = "-" ] || echo "$checksum  $name.part" | shasum -a 256 -c -
    mv "$name.part" "$name"
done
