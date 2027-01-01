#!/usr/bin/env bash
# Component: Package installation (NixOS). nixos/ declares the whole system;
# install switches to it, and ensure checks that the running system is the
# one HEAD builds, with nothing installed beside it. Uncommitted changes are
# only reported: Claude and Codex write to their linked configs.

_nixos_flake() { echo "$DOTFILES_DIR/nixos"; }

# hosts/<postfix>.nix when this machine has one, else the VM host.
_nixos_host() {
    local postfix
    postfix="$(cat "${RC_ISG_DIR:-$HOME/.config/isg}/postfix" 2>/dev/null)"
    if [ -n "$postfix" ] && [ -f "$(_nixos_flake)/hosts/$postfix.nix" ]; then
        echo "$postfix"
    else
        echo "vm-$(uname -m)"
    fi
}

install_packages_nixos() {
    local ref
    ref="$(_nixos_flake)#$(_nixos_host)"
    echo "[STEP] Switching the system to $ref..."
    # --sudo builds as this user and only activates as root: root may not
    # read a flake in a repository it does not own.
    if nixos-rebuild switch --sudo --flake "$ref"; then
        echo "[OK] System switched to $ref"
    else
        echo "[FAIL] nixos-rebuild switch failed"
        return 1
    fi
}

ensure_packages_nixos() {
    echo "[STEP] Verifying the system..."
    local failed=0
    ensure_commands || failed=1
    _ensure_system || failed=1

    if [ -n "$(nix profile list 2>/dev/null)" ]; then
        echo "[FAIL] Packages installed outside the flake (nix profile list)"
        failed=1
    fi
    return $failed
}

_ensure_system() {
    local failed=0 host rev head toplevel want have

    host="$(_nixos_host)"
    rev="$(nixos-version --configuration-revision 2>/dev/null)"

    # A modified tree evaluates to another system, so compare the commits.
    if ! git -C "$DOTFILES_DIR" diff --quiet HEAD; then
        echo "[WARN] Uncommitted changes in $DOTFILES_DIR:" \
            "commit, then run boot.sh"
        head="$(git -C "$DOTFILES_DIR" rev-parse HEAD)"
        if [ "${rev%-dirty}" = "$head" ]; then
            echo "[OK] System built from HEAD ($rev)"
            return 0
        fi
        echo "[FAIL] System built from ${rev:-no recorded revision}," \
            "HEAD is $head: run boot.sh"
        return 1
    fi

    case "$rev" in
        "" | unknown | *-dirty)
            echo "[FAIL] System built from ${rev:-no recorded revision}," \
                "not a commit: commit, then run boot.sh"
            failed=1 ;;
        *) echo "[OK] System built from commit $rev" ;;
    esac

    toplevel="nixosConfigurations.$host.config.system.build.toplevel"
    want="$(nix eval --raw "$(_nixos_flake)#$toplevel.outPath" 2>/dev/null)"
    have="$(readlink -f /run/current-system)"
    if [ -n "$want" ] && [ "$want" = "$have" ]; then
        echo "[OK] Running the system HEAD builds for $host"
    else
        echo "[FAIL] Running $have; HEAD builds ${want:-nothing} for $host:" \
            "run boot.sh"
        failed=1
    fi
    return $failed
}
