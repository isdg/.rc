#!/usr/bin/env bash
# Tests for plc.sh: install and ensure against a throwaway $HOME, with
# cargo, git and plc stubbed. Run: bash .rc/plc/plc_test.sh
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
cat > "$HOME/.cargo/bin/git" <<'S'
#!/bin/sh
[ "$1" = clone ] || exit 0
[ -e "$HOME/offline" ] && exit 1
mkdir -p "$3/.git" "$3/kinds"
touch "$3/kinds/isg.kind" "$3/kinds/murmur.kind" "$3/kinds/todo.kind" \
    "$3/kinds/top.kind"
S
cat > "$HOME/.cargo/bin/plc" <<'S'
#!/bin/sh
case "$1 ${2-}" in
    "plugin enable")
        case "$3" in
            *.kind) [ -e "$3" ] || exit 1; name="$(basename "$3" .kind)" ;;
            *) [ -x "$3" ] || exit 1; name="${5:-${3##*/plc-}}" ;;
        esac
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
    "$(awk '{ print $1 }' "$HOME/enabled" | xargs)" \
    "ledger orphans random bar earth lr isg murmur todo top"
ensure_plc >/dev/null; check "a missing plugin fails" $? 1

rm "$HOME/broken" "$HOME/enabled" "$HOME/cargo.log"
install_plc >/dev/null 2>&1
check "plc is built before its plugins" "$(xargs < "$HOME/cargo.log")" \
    "plc plc-lsp$(printf ' plc-%s' ledger graph orphans random bar earth)"
check "lr is the ledger" "$(awk '$1 == "lr" { print $3 }' "$HOME/enabled")" \
    "$HOME/.cargo/bin/plc-ledger"
check "a kind is enabled by its file" \
    "$(awk '$1 == "isg" { print $3 }' "$HOME/enabled")" \
    "$HOME/plc-isg/kinds/isg.kind"
ensure_plc >/dev/null; check "all installed passes" $? 0

rm -rf "$HOME/plc-isg" "$HOME/enabled"; touch "$HOME/offline"
install_plc >/dev/null 2>&1; check "no plc-isg is no failure" $? 0
check "plc's own plugins do without it" \
    "$(awk '{ print $1 }' "$HOME/enabled" | xargs)" \
    "ledger graph orphans random bar earth lr"
ensure_plc >/dev/null; check "a missing kind fails" $? 1

exit "$((fails > 0))"
