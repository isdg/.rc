#!/usr/bin/env bash
# Tests for plc.sh: install and ensure against a throwaway $HOME, with
# cargo, git and plc stubbed. Run: bash .rcboot/plc/plc_test.sh
set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOME="$(mktemp -d)"
trap 'rm -rf "$HOME"' EXIT
fails=0

check() {
    if [ "$2" = "$3" ]; then
        echo "ok: $1"
    else
        echo "FAIL: $1: got '$2', want '$3'"
        fails=$((fails + 1))
    fi
}

mkdir -p "$HOME/.cargo/bin" "$HOME/plc/.git"
PATH="$HOME/.cargo/bin:/usr/bin:/bin"
cat > "$HOME/.cargo/bin/cargo" <<'S'
#!/bin/sh
bin="${3##*/}"
[ "$bin" = "$(cat "$HOME/broken" 2>/dev/null)" ] && exit 1
echo "$bin" >> "$HOME/cargo.log"
[ -e "$HOME/.cargo/bin/$bin" ] || printf '#!/bin/sh\n' > "$HOME/.cargo/bin/$bin"
chmod +x "$HOME/.cargo/bin/$bin"
S
printf '#!/bin/sh\n' > "$HOME/.cargo/bin/git"
cat > "$HOME/.cargo/bin/plc" <<'S'
#!/bin/sh
case "$1 ${2-}" in
    "plugin enable")
        [ -x "$3" ] || exit 1
        name="${5:-${3##*/plc-}}"
        echo "  $name  enabled    $3" >> "$HOME/enabled" ;;
    "plugin ") cat "$HOME/enabled" 2>/dev/null ;;
esac
S
chmod +x "$HOME"/.cargo/bin/*
_export_buildable_sdk() { :; }

source "$here/plc.sh"

ensure_plc >/dev/null; check "nothing installed fails" $? 1

echo plc-graph > "$HOME/broken"
install_plc >/dev/null 2>&1; check "a failed build is no failure" $? 0
check "the other plugins are enabled" \
    "$(awk '{ print $1 }' "$HOME/enabled" | xargs)" "ledger orphans bar earth lr"
ensure_plc >/dev/null; check "a missing plugin fails" $? 1

rm "$HOME/broken" "$HOME/enabled" "$HOME/cargo.log"
install_plc >/dev/null 2>&1
check "plc is built before its plugins" "$(xargs < "$HOME/cargo.log")" \
    "plc plc-lsp plc-ledger plc-graph plc-orphans plc-bar plc-earth"
check "lr is the ledger" "$(awk '$1 == "lr" { print $3 }' "$HOME/enabled")" \
    "$HOME/.cargo/bin/plc-ledger"
ensure_plc >/dev/null; check "all installed passes" $? 0

exit "$((fails > 0))"
