#!/usr/bin/env bash
# Module: Codex CLI config.

# Linked though Codex rewrites it (project trust, hook hashes): those writes
# land in the repo on purpose.
link codex/config.toml "$HOME/.codex/config.toml"
