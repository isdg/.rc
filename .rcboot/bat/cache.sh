#!/usr/bin/env bash
# bat's theme cache. bat refuses a cache another version built, so a brew
# upgrade breaks every call, and edits to bat/themes register only on rebuild.

# Stale: no cache, built by another bat, or older than a theme file.
_bat_cache_stale() {
    local cache config built
    cache="$(bat --cache-dir)"
    config="$(bat --config-dir)"
    [ -f "$cache/metadata.yaml" ] && [ -f "$cache/themes.bin" ] || return 0
    built="$(sed -n 's/^bat_version: *//p' "$cache/metadata.yaml")"
    [ "$built" = "$(bat --version | cut -d' ' -f2)" ] || return 0
    [ -n "$(find "$config/themes" -type f -newer "$cache/themes.bin" \
        2>/dev/null)" ]
}

build_bat_cache() {
    command -v bat >/dev/null 2>&1 || return 0
    _link_changed bat || _bat_cache_stale || return 0
    if bat cache --build >/dev/null 2>&1; then
        echo "[OK] Rebuilt bat theme cache"
    else
        echo "[FAIL] bat cache --build failed"
        return 1
    fi
}

ensure_bat_cache() {
    command -v bat >/dev/null 2>&1 || return 0
    if _bat_cache_stale; then
        echo "[FAIL] bat theme cache is stale: run bat cache --build"
        return 1
    fi
    echo "[OK] bat theme cache"
}
