#!/usr/bin/env bash
# Tests for voice.sh: install and ensure against a throwaway $HOME, with
# cargo, curl and plc stubbed. Run: bash .rcboot/plc/voice_test.sh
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

mkdir -p "$HOME/.cargo/bin" "$HOME/plc/plc-voice"
PATH="$HOME/.cargo/bin:/usr/bin:/bin"
cat > "$HOME/.cargo/bin/cargo" <<'S'
#!/bin/sh
echo "$*" >> "$HOME/cargo.log"
S
cat > "$HOME/.cargo/bin/curl" <<'S'
#!/bin/sh
echo x >> "$HOME/curl.log"
mkdir -p "$HOME/.local/share/plc"
while [ "$1" != -o ]; do shift; done
printf model > "$2"
S
cat > "$HOME/.cargo/bin/plc" <<'S'
#!/bin/sh
case "$*" in
    "plugin enable "*) touch "$HOME/enabled" ;;
    plugin) [ -f "$HOME/enabled" ] && echo "  voice  enabled    ~/x" ;;
esac
S
chmod +x "$HOME"/.cargo/bin/*

PLC_SRC="$HOME/plc"
source "$here/voice.sh"

ensure_voice >/dev/null; check "nothing installed fails" $? 1

install_voice >/dev/null 2>&1
check "a wrong checksum keeps no model" \
    "$(ls "$HOME/.local/share/plc")" ""
ensure_voice >/dev/null; check "no model fails" $? 1

VOICE_MODEL_SHA="$(printf model | shasum -a 256 | cut -d' ' -f1)"
install_voice >/dev/null 2>&1
check "the model is in place" "$(cat "$VOICE_MODEL")" model
check "plc-voice is built" "$(tail -1 "$HOME/cargo.log")" \
    "install --path $HOME/plc/plc-voice"
ensure_voice >/dev/null; check "all installed passes" $? 0

install_voice >/dev/null 2>&1
check "the model is downloaded once" "$(grep -c x "$HOME/curl.log")" 2

model="$(sed -n 's/^voice\.model = //p' "$here/../../plc/plcrc")"
check "plcrc names the model" "${model/#\~/$HOME}" "$VOICE_MODEL"

exit "$((fails > 0))"
