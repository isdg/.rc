#!/usr/bin/env bash
# Runs the nix module against a throwaway HOME and Nix root, with curl, the
# installer and nix stubbed to record what they are asked.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$(dirname "$here")")"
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

mkdir -p "$tmp/bin" "$tmp/dots/nix"
cp "$repo/nix/flake.nix" "$repo/nix/nix.conf" "$tmp/dots/nix/"
echo lock-1 > "$tmp/dots/nix/flake.lock"

# nix build --no-link --profile P path:DIR leaves DIR's flake files in P, as
# the stamp derivation in nix/flake.nix does.
cat > "$tmp/nix" <<EOF
#!/bin/sh
echo "nix \$*" >> "$tmp/calls"
case "\$1" in
    --version) echo "nix (Nix) 2.36.0" ;;
    build)
        mkdir -p "\$4/share/rc-level3"
        cp "\${5#path:}/flake.nix" "\${5#path:}/flake.lock" \
            "\$4/share/rc-level3/" ;;
esac
EOF
cat > "$tmp/bin/curl" <<EOF
#!/bin/sh
echo "curl \$*" >> "$tmp/calls"
[ ! -e "$tmp/offline" ] || exit 22
cat > "\$3" <<'INSTALLER'
echo "installer \$*" >> "$tmp/calls"
mkdir -p "$tmp/default/bin"
cp "$tmp/nix" "$tmp/default/bin/nix"
chmod +x "$tmp/default/bin/nix"
INSTALLER
EOF
chmod +x "$tmp/bin/curl"

# run install|ensure: one boot.sh pass over the module; its output lands in
# $tmp/out, what it called in $tmp/calls.
run() {
    : > "$tmp/calls"
    (
        # As in boot.sh, whose install pass stops at the first failed step.
        [ "$1" = ensure ] || set -e
        HOME="$tmp/home" DOTFILES_DIR="$tmp/dots"
        RC_NIX_DEFAULT="$tmp/default" PATH="$tmp/bin:/usr/bin:/bin"
        source "$repo/.rcboot/lib.sh"
        RC_MODE="$1"
        source "$here/module.sh"
        echo "failures=$RC_FAILURES"
    ) > "$tmp/out" 2>&1
}
called() { grep -qxF -- "$1" "$tmp/calls"; }
matched() { grep -q -- "$1" "$tmp/calls"; }
uncalled() { ! grep -q -- "^$1" "$tmp/calls"; }
said() { grep -q -- "$1" "$tmp/out"; }
profile="$tmp/home/.local/state/nix/profiles/rc"

run install
url='https://releases\.nixos\.org/nix/nix-2\.36\.0/install'
check "a fresh install downloads the pinned installer" matched \
    "^curl -fsSL -o [^ ]* $url\$"
check "...runs it multi-user, unattended, without channels" called \
    "installer --daemon --yes --no-channel-add"
check "...builds the flake into its own profile" called \
    "nix build --no-link --profile $profile path:$tmp/dots/nix"
check "...drops generations past 30 days" called \
    "nix profile wipe-history --profile $profile --older-than 30d"
check "...and links nix.conf" \
    test "$(readlink "$tmp/home/.config/nix/nix.conf")" = \
    "$tmp/dots/nix/nix.conf"

run ensure
check "ensure passes after it" said '^failures=0$'

run install
check "a second install downloads nothing" uncalled curl
check "...and builds nothing" uncalled "nix build"

echo lock-2 > "$tmp/dots/nix/flake.lock"
run ensure
check "ensure fails once flake.lock moves" said '^failures=1$'
check "...and says so" said '^\[FAIL\] Level-3 tool set not built'
run install
check "install rebuilds it" called \
    "nix build --no-link --profile $profile path:$tmp/dots/nix"
run ensure
check "...after which ensure passes" said '^failures=0$'

rm -rf "$tmp/home" "$tmp/default"
touch "$tmp/offline"
run install
check "a failed download runs no installer" uncalled installer
check "...and says so" said '^\[FAIL\] Could not download the Nix 2.36.0'
check "...but does not stop the run" said '^failures='
run ensure
check "ensure then reports Nix missing" said '^\[FAIL\] Nix not installed'

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
