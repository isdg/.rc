#!/usr/bin/env bash
# bat's cache checks against a stub bat whose version and dirs the test sets.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/cache.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0

mkdir -p "$tmp/bin" "$tmp/cache" "$tmp/config/themes"
cat > "$tmp/bin/bat" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    --cache-dir)   echo "$STUB/cache" ;;
    --config-dir)  echo "$STUB/config" ;;
    --version)     echo "bat $STUB_VERSION" ;;
    "cache --build")
        printf 'bat_version: %s\n' "$STUB_VERSION" \
            > "$STUB/cache/metadata.yaml"
        touch "$STUB/cache/themes.bin" "$STUB/built" ;;
esac
EOF
chmod +x "$tmp/bin/bat"
export PATH="$tmp/bin:$PATH" STUB="$tmp" STUB_VERSION=0.27.0
_link_changed() { return 1; }

check() {
    local what="$1"; shift
    if "$@"; then
        echo "ok   $what"
    else
        echo "FAIL $what"
        fails=$((fails + 1))
    fi
}

cached_by() {
    printf 'bat_version: %s\n' "$1" > "$tmp/cache/metadata.yaml"
    touch "$tmp/cache/themes.bin"
}
rebuilds() {
    rm -f "$tmp/built"
    build_bat_cache > /dev/null && [ -e "$tmp/built" ]
}

touch -t 202001010000 "$tmp/config/themes/vs_dark.tmTheme"

check "stale with no cache" _bat_cache_stale
check "ensure fails with no cache" eval '! ensure_bat_cache > /dev/null'
check "build rebuilds a missing cache" rebuilds
check "fresh after the build" eval '! _bat_cache_stale'
check "ensure passes after the build" eval 'ensure_bat_cache > /dev/null'
check "build leaves a fresh cache alone" eval '! rebuilds'

cached_by 0.26.1
check "stale when another bat built it" _bat_cache_stale
check "build rebuilds after an upgrade" rebuilds

cached_by 0.27.0
touch -t 202001010000 "$tmp/cache/themes.bin"
touch "$tmp/config/themes/vs_dark.tmTheme"
check "stale when a theme is newer" _bat_cache_stale
check "build rebuilds after a theme edit" rebuilds

cached_by 0.27.0
_link_changed() { return 0; }
check "build rebuilds when the link changed" rebuilds

if [ "$fails" -eq 0 ]; then echo "all passed"; else exit 1; fi
