#!/usr/bin/env bash
# Build every payload source in tools/payloads into tools/payloads/<name>.bin
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for src in "$here"/payloads/*.S; do
    out="${src%.S}.bin"
    echo "AS  $(basename "$src") -> $(basename "$out")"
    aarch64-linux-gnu-as -I "$here/../testdata" "$src" -o "${out%.bin}.o"
    aarch64-linux-gnu-objcopy -O binary "${out%.bin}.o" "$out"
    rm -f "${out%.bin}.o"
done
echo "done"
