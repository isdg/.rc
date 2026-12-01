#!/usr/bin/env bash
# Component: Package installation (Linux)

# True when the bootstrap level includes level $1.
_level() { [ "${RC_LEVEL:-3}" -ge "$1" ]; }

ensure_packages_linux() {
    echo "[STEP] Verifying packages..."
    local failed=0 cmd
    # Split required from optional: a tool not packaged on every distro would
    # report [FAIL] forever on a box that was in fact fine.
    local required=() optional=()
    if _level 1; then required+=(zsh git curl wget tmux vim); fi
    if _level 2; then
        required+=(fzf rg tig)
        optional+=(gh zoxide jq tree htop)
    fi
    # The rest of level 3 is the nix module's, checked there.
    if _level 3; then
        optional+=(cargo qemu-img gdb lldb rr)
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

# Names for dnf, yum, pacman and zypper up to the bootstrap level. yum has no
# ripgrep or zoxide; pacman calls gh github-cli.
_dist_pkgs() {
    local pm="$1" p
    local pkgs=()
    if _level 1; then pkgs+=(zsh git curl wget tmux vim); fi
    if _level 2; then pkgs+=(fzf ripgrep tig gh zoxide); fi
    for p in "${pkgs[@]}"; do
        case "$pm:$p" in
            yum:ripgrep|yum:zoxide) ;;
            pacman:gh) echo github-cli ;;
            *) echo "$p" ;;
        esac
    done
}

detect_package_manager() {
    if command -v apt-get > /dev/null 2>&1; then
        echo "apt"
    elif command -v dnf > /dev/null 2>&1; then
        echo "dnf"
    elif command -v yum > /dev/null 2>&1; then
        echo "yum"
    elif command -v pacman > /dev/null 2>&1; then
        echo "pacman"
    elif command -v zypper > /dev/null 2>&1; then
        echo "zypper"
    else
        echo "unknown"
    fi
}

install_packages_linux() {
    local pkg_manager
    pkg_manager=$(detect_package_manager)
    echo "[INFO] Detected package manager: $pkg_manager"
    echo "[STEP] Installing required packages..."

    case "$pkg_manager" in
        apt)
            sudo apt-get update || echo "[WARN] apt-get update had warnings, continuing..."
            if _level 1; then
                _apt_install "core" zsh git curl wget tmux vim man-db
            fi
            if _level 2; then
                _apt_install "tools" fzf ripgrep tig gh zoxide jq tree htop
            fi
            if _level 3; then
                _apt_install "base" python3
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
                _apt_install "record-replay debugger" rr
                # VMs: every system emulator plus qemu-img
                _apt_install "qemu" qemu-system qemu-utils
            fi
            ;;
        dnf|yum|pacman|zypper)
            local pkgs
            pkgs=($(_dist_pkgs "$pkg_manager"))
            if [ ${#pkgs[@]} -gt 0 ]; then
                if [ "$pkg_manager" = pacman ]; then
                    sudo pacman -Sy --noconfirm "${pkgs[@]}"
                else
                    sudo "$pkg_manager" install -y "${pkgs[@]}"
                fi || echo "[WARN] Some packages may have failed"
            fi
            ;;
        *)
            echo "[WARN] Unknown package manager. Please install manually:" \
                $(_dist_pkgs unknown)
            ;;
    esac

    # The rest is level 3 only: none of it is packaged everywhere.
    if ! _level 3; then
        echo "[OK] Packages installed"
        return 0
    fi

    # qemu names differ per distro and one unknown name aborts the whole
    # transaction, so it stays off the base lines (apt handles it above).
    case "$pkg_manager" in
        dnf)    sudo dnf install -y qemu qemu-img ;;
        yum)    sudo yum install -y qemu-kvm qemu-img ;;
        pacman) sudo pacman -S --noconfirm qemu-full ;;
        zypper) sudo zypper install -y qemu qemu-tools ;;
    esac || echo "[WARN] qemu install failed"

    echo "[OK] Packages installed"
}
