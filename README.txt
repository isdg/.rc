
RUN-COMMANDS
============

A minimal, keyboard-driven only dev environment for Darwin and Linux.
Built for hardware systems programming and large codebases where heavy
IDEs feel sluggish, overloaded.

Includes configs for:
  - zsh (plain zsh, no framework + isg theme (forked from sobole) + fzf,
    fzf-tab)
  - vim and neovim
  - tmux (with tpm, tmux-resurrect, omni and orchbus)
  - ghostty
  - git (with delta as the pager), tig
  - lldb
  - readline/libedit keys (~/.inputrc, ~/.editrc)
  - fzf, bat
  - k9s (skins + log plugins)
  - ssh client and gpg-agent
  - hammerspoon (window slots and splits, keyboard scrolling, translate
    popup)
  - lockmirror (a lock that leaves the screen looking as it was)
  - claude code (settings, status line, skills plugin)
  - light/dark theme across the terminal tools, generated from one palette
  - jetbrains mono + computer modern fonts
  - darwin defaults & key remapping


My personal feeling is that I don't like the concept of an IDE as a whole.
Why should some piece of software lead your way of working, especially
given three "when" facts: when almost all technologies are modular enough,
when you know what to do, and when you can responsibly build your own way
of working? Also, here we use only the keyboard, because I feel the mouse is
only for learning how to use a computer first and for poor user-centric OS
context switch designs.

Let us find our own way to compress the information we flow which is not guided 
by any other instruments.

-------------------------------------------------------------------------------
QUICK START
-------------------------------------------------------------------------------

Clone into ~/.rc:

    > git clone https://github.com/isdg/.rc.git "$HOME/.rc"
    > cd "$HOME/.rc"

Run the bootstrap (one script for Darwin and Linux):

    > ./.rcboot/boot.sh

The bootstrap is modular (see .rcboot/) and handles:
Homebrew, packages, Nix, dotfile symlinks, vim-plug + plugins, fzf, fonts,
tig, key remapping, and Darwin defaults.

Each .rcboot/<name>/module.sh links and installs one tool and enables its
rc.d/ fragments (links in ~/.config/rc/<tool>/). .rcboot/modules lists the
modules by level, in run order; --level=N runs those up to N:

    0  bare   nothing yet (reserved for a POSIX sh/vi setup)
    1  core   zsh, tmux, vim without plugins, git, ssh, gpg
    2  tools  + fzf, fzf-tab, zoxide, syntax highlighting, delta, bat, tig
    3  full   + Nix and its pinned tools, nvim and lazy.nvim, vim-plug +
              coc, tpm with omni/orchbus, Ghostty, fonts, Claude, k9s,
              GUI apps, toolchains (default)

    > ./.rcboot/boot.sh --level=2

Packages follow the level too: darwin/Brewfile and the Linux lists are cut
by it. Level 3's CLI tools come from nix/flake.nix instead: one set for
Darwin and Linux, the same versions on both, pinned by nix/flake.lock.
Where Nix cannot run (a system the flake does not list; on Linux, SELinux
enforcing, no systemd or a read-only /), the nix module says why and
level 3 goes on without those tools. Going down a level switches off the fragments above it; packages stay
installed.

Any level can be verified without changing anything:

    > ./.rcboot/boot.sh --ensure [--level=N]

An install ends with the same checks, and exits non-zero if one fails.

Restart your terminal (or `exec zsh`) when it finishes.

Some Darwin settings cannot be scripted. lockmirror/README.txt lists the
steps its lock needs once per Mac.

-------------------------------------------------------------------------------
LAYOUT
-------------------------------------------------------------------------------

    .rcboot/        install scripts (boot.sh, lib.sh, modules registry
                    + one folder with a module.sh per tool)
    zsh/            .zshrc loader + rc.d/ fragments (NN-name.zsh), isg theme
    vim/            .vimrc loader + rc.d/ fragments, color schemes, coc
    nvim/           init.lua loader + rc.d/ fragments (NN-name.lua), lua/
                    libraries, lazy plugin specs
    tmux/           .tmux.conf loader + rc.d/ fragments (NN-name.conf)
    ghostty/        terminal config
    git/            .gitconfig
    tig/            git TUI config
    lldb/           .lldbinit
    readline/       .inputrc + .editrc: line keys for psql, lldb, sqlite3...
    fonts/          JetBrains Mono + Computer Modern
    darwin/         Darwin system defaults + Brewfile; launchd/ holds
                    hr and ~/.rcstate sync jobs run at login and every 12 h,
                    loaded at level 3, driven by hand with
                    launchd/agents.sh (logs in ~/Library/Logs/rc)
    nix/            flake.nix + flake.lock: level 3's CLI tools and our own
                    (plc, oui, hr, omni, orchbus) for Darwin and Linux,
                    built into ~/.local/state/nix/profiles/rc; nix.conf.
                    Bump all: nix flake update --flake path:nix; one
                    tool: nix flake update plc --flake path:nix
    prompt/         shell prompt definitions
    hr/             hrrc, linked to ~/.hr/.hrrc: hr's default vault and
                    settings
    colima/         template new Colima profiles are created from (4 CPU,
                    8 GiB); seeded once to ~/.colima/_templates/
    lspmux/         lspmux config: idle rust-analyzers live 8 hours, so
                    reopening a project skips the reindex (Darwin)
    lima/           Debian VM template with this repo bootstrapped inside;
                    launched by hand (lima/README.txt)
    oui/            .ouirc, the typing test's defaults; linked to
                    ~/.ouirc (history goes to ~/.rcstate instead)
    plc/            palace notes system (README.txt); plcrc, linked to
                    ~/.plc/.plcrc: the default vault
    postfix/        name pools: machine/ for hostnames (isg-<os>-<name>,
                    picked once into ~/.config/isg/postfix), git/ for
                    worktrees; the other lists are candidates
    sh/             standalone scripts (theme toggle, ghostty padding)
    manuals/        command and tool reference sheets (*.txt)
    misc/           task log, worktree manifest, inventories

-------------------------------------------------------------------------------
MANUAL SETUP (if you'd rather not run bootstrap)
-------------------------------------------------------------------------------

1. Link the core dotfiles:

    > ln -fs "$HOME/.rc/zsh/.zshrc"      "$HOME/.zshrc"
    > ln -fs "$HOME/.rc/vim/.vimrc"      "$HOME/.vimrc"
    > ln -fs "$HOME/.rc/tmux/.tmux.conf" "$HOME/.tmux.conf"
    > ln -fs "$HOME/.rc/nvim"            "$HOME/.config/nvim"

   Then enable the rc.d/ fragments you want: a fragment is on when it is
   linked into ~/.config/rc/<tool>/. tmux loads nothing until it is; zsh,
   vim and nvim load all of rc.d/ while that directory does not exist.

    > mkdir -p "$HOME/.config/rc/tmux"
    > ln -fs "$HOME"/.rc/tmux/rc.d/*.conf "$HOME/.config/rc/tmux/"

   There is no framework to install and no theme link to make — .zshrc is
   plain zsh and sources zsh/isg.zsh-theme and zsh/banner.zsh from the
   repo directly.

   Anything true of this machine rather than of the config — the ssh keys
   log_ssh loads into the agent, paths only this box has — goes in
   ~/.zshrc.local, which .zshrc sources when it is present:

    > cp "$HOME/.rc/zsh/zshrc.local.example" "$HOME/.zshrc.local"

   That file stays outside the repo on purpose. ~/.zshrc is a symlink into the
   working tree, so anything kept on a setup/<machine> branch follows HEAD and
   vanishes the moment you check out something else.

2. Install vim-plug and plugins:

    > curl -fLo ~/.vim/autoload/plug.vim --create-dirs \
        https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
    > vim +PlugInstall +qall

3. Install TPM and tmux plugins:

    > git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm

   Then inside tmux: prefix + I

4. Reload:

    > source ~/.zshrc

-------------------------------------------------------------------------------
NOTES
-------------------------------------------------------------------------------

  - tmux prefix bindings: see tmux/rc.d/ (new windows open to the
    right of current; & kills window and moves focus left).
  - manuals/splits.txt is the split/pane reference: nvim's <C-w> layer,
    tmux's second layer and Hammerspoon's Alt+W windows share one set of
    keys, and it says where they differ.
  - zsh/keys.txt is the command-line key reference: vi mode and the
    nvim-style <Space> leader.
  - sh/toggle_theme.sh switches Darwin light/dark mode and adjacent terminal
    themes in one shot.
  - misc/manifest.txt lists the git worktrees used alongside main.
