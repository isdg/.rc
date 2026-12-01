#!/usr/bin/env bash
# Component: Nix and the level-3 tool set nix/flake.lock pins (shared)

RC_NIX_VERSION=2.36.0
RC_NIX_DEFAULT="${RC_NIX_DEFAULT:-/nix/var/nix/profiles/default}"
RC_NIX_PROFILE="$HOME/.local/state/nix/profiles/rc"
RC_NIX_STAMP="$RC_NIX_PROFILE/share/rc-level3"

# The installer's hook in /etc/bashrc reaches interactive shells only, and
# never the pinned profile, so the rest of this bash run is set up here.
_nix_shell_env() {
    local f
    export PATH="$RC_NIX_PROFILE/bin:$RC_NIX_DEFAULT/bin:$PATH"
    [ -z "${NIX_SSL_CERT_FILE:-}" ] || return 0
    for f in /etc/ssl/certs/ca-certificates.crt \
        "$RC_NIX_DEFAULT/etc/ssl/certs/ca-bundle.crt"; do
        if [ -e "$f" ]; then
            export NIX_SSL_CERT_FILE="$f"
            return 0
        fi
    done
}

# Prints the [SKIP] line and succeeds when Nix cannot serve this machine: the
# flake builds nothing for its system or, with no Nix yet, the Linux installer
# would refuse it or leave a daemon nothing can start.
_nix_unsupported() {
    local root="${RC_NIX_SYSROOT:-}" system systems options why
    system="$(uname -m)-$RC_OS"
    system="${system/arm64/aarch64}"
    systems="$(sed -n 's/^ *systems = \[\(.*\)\];$/\1/p' \
        "$DOTFILES_DIR/nix/flake.nix" | tr -d '"')"
    # The last mount listed on / is the one in effect.
    options="$(awk '$2 == "/" { o = $4 } END { print o }' \
        "$root/proc/mounts" 2> /dev/null)"
    if [[ " $systems " != *" $system "* ]]; then
        why="nix/flake.nix builds nothing for $system"
    elif [ "$RC_OS" = darwin ] || command -v nix > /dev/null 2>&1; then
        return 1
    elif [ "$(getenforce 2> /dev/null)" = Enforcing ]; then
        why="SELinux is enforcing, which the Nix installer refuses"
    elif [ ! -d "$root/run/systemd/system" ]; then
        why="no systemd to run the Nix daemon"
    elif [ -e "$root/run/ostree-booted" ] || [[ ",$options," == *,ro,* ]]
    then
        why="/ is read-only, so the installer cannot create /nix"
    else
        return 1
    fi
    echo "[SKIP] Nix and the level-3 tool set: $why"
}

ensure_nix() {
    echo "[STEP] Verifying Nix..."
    if command -v nix > /dev/null 2>&1; then
        echo "[OK] $(nix --version)"
    else
        echo "[FAIL] Nix not installed (run ./.rcboot/boot.sh)"
        return 1
    fi
}

install_nix() {
    echo "[STEP] Checking Nix..."
    if command -v nix > /dev/null 2>&1; then
        echo "[SKIP] $(nix --version) already installed"
        return 0
    fi

    # A pinned release, so every fresh boot gets the same Nix. A file rather
    # than a pipe: a failed download must stop here, not run an empty script.
    local installer rc=0
    installer="$(mktemp)"
    echo "[INFO] Installing Nix $RC_NIX_VERSION (multi-user; asks for sudo)..."
    if ! curl -fsSL -o "$installer" \
        "https://releases.nixos.org/nix/nix-$RC_NIX_VERSION/install"; then
        echo "[FAIL] Could not download the Nix $RC_NIX_VERSION installer"
        rc=1
    elif ! sh "$installer" --daemon --yes --no-channel-add; then
        echo "[FAIL] The Nix installer failed — see output above"
        rc=1
    fi
    rm -f "$installer"
    [ "$rc" -eq 0 ] || return "$rc"
    _nix_shell_env
    echo "[OK] $(nix --version) installed"
}

_nix_env_current() {
    cmp -s "$DOTFILES_DIR/nix/flake.nix" "$RC_NIX_STAMP/flake.nix" \
        && cmp -s "$DOTFILES_DIR/nix/flake.lock" "$RC_NIX_STAMP/flake.lock"
}

ensure_nix_env() {
    echo "[STEP] Verifying the level-3 tool set..."
    if _nix_env_current; then
        echo "[OK] Level-3 tool set built from nix/flake.lock"
    else
        echo "[FAIL] Level-3 tool set not built from nix/flake.lock" \
            "(run ./.rcboot/boot.sh)"
        return 1
    fi
}

# path:, not the git repo the flake sits in, so evaluation copies nix/ alone
# into the store rather than every tracked file (fonts included).
install_nix_env() {
    echo "[STEP] Building the level-3 tool set (nix/flake.lock)..."
    if _nix_env_current; then
        echo "[SKIP] Level-3 tool set already built from nix/flake.lock"
        return 0
    fi
    mkdir -p "$(dirname "$RC_NIX_PROFILE")"
    if ! nix build --no-link --profile "$RC_NIX_PROFILE" \
        "path:$DOTFILES_DIR/nix"; then
        echo "[FAIL] Could not build nix/flake.nix — see output above"
        return 1
    fi
    echo "[OK] Level-3 tool set built"
    # Every generation is a GC root; past 30 days one is no longer a rollback
    # anyone wants, only disk `nix store gc` cannot free.
    nix profile wipe-history --profile "$RC_NIX_PROFILE" --older-than 30d \
        || echo "[WARN] Could not drop level-3 generations older than 30 days"
}
