#!/usr/bin/env bash
# Builds bt into a directory (default ~/.local/bin).
#
#   build.sh [dir]
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dest="${1:-$HOME/.local/bin}"

mkdir -p "$dest"
swiftc -O -module-name bt -o "$dest/bt.new" "$src"/*.swift
mv "$dest/bt.new" "$dest/bt"
