#!/usr/bin/env bash
# Component: Package installation (Debian)

# True when the bootstrap level includes level $1.
_level() { [ "${RC_LEVEL:-3}" -ge "$1" ]; }

ensure_packages_debian() {
    echo "[STEP] Verifying packages..."
    local failed=0 cmd
    # Split required from optional: nom and glow are not packaged on most
    # distros and prettier needs npm, so a single flat list reported [FAIL]
    # forever on a box that was in fact fine.
    local required=() optional=()
    if _level 1; then
        required+=(zsh git curl wget tmux vim)
        optional+=(mg)
    fi
    if _level 2; then
        required+=(fzf rg tig)
        optional+=(gh zoxide jq tree htop emacs)
    fi
    if _level 3; then
        required+=(nvim)
        optional+=(w3m sd prettier nom glow go cargo qemu-img)
        optional+=(gdb lldb dlv py-spy rr)
    fi

    for cmd in "${required[@]}"; do
        if command -v "$cmd" > /dev/null 2>&1; then
            echo "[OK] $cmd"
        else
            echo "[FAIL] $cmd not found"
            failed=1
        fi
    done
    for cmd in "${optional[@]}"; do
        if command -v "$cmd" > /dev/null 2>&1; then
            echo "[OK] $cmd"
        else
            echo "[SKIP] $cmd not found (optional)"
        fi
    done
    return $failed
}

# apt aborts the WHOLE transaction when a single name is unknown to it —
# "E: Unable to locate package glow" and nothing else on the line gets
# installed either. On Debian bookworm that one optional package silently took
# zsh, tmux, neovim, fzf and ripgrep down with it, and `|| echo "[WARN] …"`
# made it look like a partial success. So: split the list, install what this
# release actually ships, and name the rest instead of failing the batch.
_apt_install() {
    local label="$1"; shift
    local available=() missing=() pkg

    for pkg in "$@"; do
        if apt-cache show "$pkg" 2>/dev/null | grep -q '^Package:'; then
            available+=("$pkg")
        else
            missing+=("$pkg")
        fi
    done

    if [ ${#available[@]} -gt 0 ]; then
        sudo apt-get install -y "${available[@]}" \
            || echo "[WARN] $label: apt-get returned an error"
    fi
    if [ ${#missing[@]} -gt 0 ]; then
        echo "[WARN] $label: not packaged in this release — skipped: ${missing[*]}"
    fi
}

install_packages_debian() {
    echo "[STEP] Installing required packages..."
    sudo apt-get update \
        || echo "[WARN] apt-get update had warnings, continuing..."
    if _level 1; then
        _apt_install "core" zsh git curl wget tmux vim mg man-db
    fi
    if _level 2; then
        _apt_install "tools" fzf ripgrep tig gh zoxide jq tree htop emacs-nox
    fi
    if _level 3; then
        # glow is optional (nothing in this repo calls it) and absent
        # from bookworm — _apt_install drops it rather than letting it
        # veto the rest.
        _apt_install "base" neovim nodejs npm python3 w3m glow
        _apt_install "man pages" manpages-dev
        # Build toolchain
        _apt_install "build toolchain" build-essential pkg-config
        # Kernel module + full kernel build deps
        _apt_install "kernel build deps" \
            "linux-headers-$(uname -r)" \
            bc bison flex rsync kmod \
            libssl-dev libelf-dev libncurses-dev
        # USB userspace + headers
        _apt_install "USB tools" usbutils libusb-1.0-0-dev
        # Tracing & debugging (ltrace is x86-only in Debian, so it
        # drops out on an arm64 VM — without the split it took strace
        # and gdb with it)
        _apt_install "tracing tools" strace ltrace gdb lldb linux-perf
        _apt_install "debuggers" delve py-spy rr
        # Zig (compiler from apt; zls usually not packaged — install
        # manually from https://github.com/zigtools/zls/releases or
        # via `zigup`)
        _apt_install "zig" zig
        # VMs: every system emulator plus qemu-img
        _apt_install "qemu" qemu-system qemu-utils
    fi

    # The rest is level 3 only: none of it is packaged everywhere.
    if ! _level 3; then
        echo "[OK] Packages installed"
        return 0
    fi

    # prettier (markdown formatter used by conform.nvim)
    if command -v npm > /dev/null 2>&1; then
        sudo npm install -g prettier || echo "[WARN] prettier install failed"
    else
        echo "[WARN] npm not found, skipping prettier"
    fi

    # nom (terminal RSS reader) — not in apt, install via Go
    if command -v nom > /dev/null 2>&1; then
        echo "[SKIP] nom already installed"
    elif command -v go > /dev/null 2>&1; then
        go install github.com/guyfedwards/nom@latest \
            || echo "[WARN] nom install via 'go install' failed"
    else
        echo "[WARN] go not found, skipping nom (install from https://github.com/guyfedwards/nom/releases)"
    fi

    # sd (find & replace CLI, sed alternative) — newer tool, not in every
    # release, so keep it out of the bundled line above (a missing package
    # would abort the whole install). Try apt, then cargo if present.
    if command -v sd > /dev/null 2>&1; then
        echo "[SKIP] sd already installed"
    else
        sudo apt-get install -y sd || true
        if ! command -v sd > /dev/null 2>&1; then
            if ! command -v cargo > /dev/null 2>&1 || ! cargo install sd; then
                echo "[WARN] sd install failed (install via 'cargo install" \
                    "sd' or see https://github.com/chmln/sd)"
            fi
        fi
    fi

    echo "[OK] Packages installed"
}
