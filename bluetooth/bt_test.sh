#!/usr/bin/env bash
# Checks how bt resolves a device query, then builds bt and checks its
# usage errors; nothing here touches the Bluetooth hardware.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0

check() {
    local what="$1"; shift
    if "$@"; then
        echo "ok   $what"
    else
        echo "FAIL $what"
        fails=$((fails + 1))
    fi
}

if [ "$(uname)" != Darwin ]; then
    echo "skip: bt is Darwin-only"
    exit 0
fi

cat > "$tmp/main.swift" << 'EOF'
let names = ["Magic Keyboard isg", "Magic Keyboard", "JBL Go 3", "AirPods"]
let addresses = [
    "38-09-fb-1b-60-99", "38-09-fb-28-76-15", "10-28-74-a7-fe-64",
    "f8-cb-15-f0-ac-52",
]
for query in CommandLine.arguments.dropFirst() {
    let hits = resolve(query, names: names, addresses: addresses)
    print(hits.map(String.init).joined(separator: ","))
}
EOF
swiftc -O -o "$tmp/resolve" "$here/Match.swift" "$tmp/main.swift"

resolves() {
    test "$("$tmp/resolve" "$1")" = "$2"
}

check "a substring names one device" resolves jbl 2
check "case is ignored" resolves AIRPODS 3
check "an exact name beats a longer one" resolves "magic keyboard" 1
check "a shared substring names several" resolves magic 0,1
check "a dashed address names its device" resolves 10-28-74-A7-FE-64 2
check "a colon address names its device" resolves 10:28:74:a7:fe:64 2
check "an unknown name names none" resolves sony ""
check "an empty query names none" resolves "" ""

usage_fails() {
    local code=0
    "$tmp/bt" "$@" 2> "$tmp/err" || code=$?
    [ "$code" -eq 2 ] && grep -q '^bt: usage:' "$tmp/err"
}

check "builds" "$here/build.sh" "$tmp"
check "an unknown command is a usage error" usage_fails pair
check "connect needs a device" usage_fails connect
check "on takes no argument" usage_fails on now
check "scan needs whole seconds" usage_fails scan soon
check "scan needs at least a second" usage_fails scan 0
check "scan stops at a minute" usage_fails scan 61
check "scan takes one argument" usage_fails scan 5 more

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
