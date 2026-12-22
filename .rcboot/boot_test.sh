#!/usr/bin/env bash
# Runs boot.sh over stub modules in a throwaway tree: an install ends with
# the ensure pass, and its exit status counts the checks that failed.
set -uo pipefail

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

boot="$tmp/dots/.rcboot"
mkdir -p "$boot/ok" "$boot/bad" "$tmp/home"
cp "$here/boot.sh" "$here/lib.sh" "$boot/"

cat > "$boot/ok/module.sh" <<EOF
install_ok() { echo install >> "$tmp/calls"; }
ensure_ok() { echo ensure >> "$tmp/calls"; }
reload_ok() { echo finally >> "$tmp/calls"; }
step install_ok ensure_ok
finally reload_ok
EOF
cat > "$boot/bad/module.sh" <<'EOF'
ensure_bad() { echo "[FAIL] bad is broken"; return 1; }
step - ensure_bad
EOF

# run <module...> -- <boot.sh args...>: one boot.sh run over the given
# modules at level 1; output and exit status land in $tmp/out.
run() {
    : > "$boot/modules"
    while [ "$1" != -- ]; do
        echo "1 $1" >> "$boot/modules"
        shift
    done
    shift
    : > "$tmp/calls"
    HOME="$tmp/home" bash "$boot/boot.sh" --level=1 "$@" > "$tmp/out" 2>&1
    echo "exit=$?" >> "$tmp/out"
}
calls() { [ "$(tr '\n' ' ' < "$tmp/calls")" = "$1" ]; }
said() { grep -q -- "$1" "$tmp/out"; }
silent() { ! said "$1"; }

run ok --
check "a clean install exits 0" said '^exit=0$'
check "...installs, reloads once, then verifies" calls "install finally ensure "
check "...and says it is complete" said 'Installation Complete!'

run ok bad --
check "an install with a failed check exits 1" said '^exit=1$'
check "...counts it" said '1 check(s) failed!'
check "...names it" said '^\[FAIL\] bad is broken'
check "...and does not claim completion" silent 'Installation Complete!'

run ok -- --ensure
check "ensure alone exits 0" said '^exit=0$'
check "...only verifies" calls "ensure "
check "...and gives no next steps" silent 'Next steps'

mkdir -p "$boot/tools" "$tmp/home/.cargo/bin" "$tmp/home/go/bin"
for bin in "$tmp/home/.cargo/bin/rust-tool" "$tmp/home/go/bin/go-tool"; do
    printf '#!/bin/sh\nexit 0\n' > "$bin"
    chmod +x "$bin"
done
cat > "$boot/tools/module.sh" <<'EOF'
ensure_tools() { command -v rust-tool && command -v go-tool; }
step - ensure_tools
EOF
echo ID=nixos > "$tmp/os-release"
RC_UNAME=Linux RC_OS_RELEASE="$tmp/os-release" run tools -- --ensure
check "NixOS finds Cargo and Go tools without zsh" said '^exit=0$'

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
