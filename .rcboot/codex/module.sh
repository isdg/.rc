#!/usr/bin/env bash
# Module: Codex CLI config.

# Linked though Codex rewrites it (project trust, hook hashes): those writes
# land in the repo on purpose.
link codex/config.toml "$HOME/.codex/config.toml"

codex_themes_dir="${CODEX_HOME:-$HOME/.codex}/themes"
link bat/themes/vs_dark.tmTheme "$codex_themes_dir/vs-dark.tmTheme"
link bat/themes/vs_light.tmTheme "$codex_themes_dir/vs-light.tmTheme"
