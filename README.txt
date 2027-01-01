
RUN-COMMANDS
============

A minimal, keyboard-driven only dev environment for Darwin, Debian and
NixOS. Built for hardware systems programming and large codebases where
heavy IDEs feel sluggish, overloaded.

Includes configs for:
  - zsh (plain zsh, no framework + isg theme (forked from sobole) + fzf,
    fzf-tab)
  - vim and neovim
  - tmux (with tpm, tmux-resurrect, omni and obp)
  - ghostty
  - git (with delta as the pager), tig
  - lldb
  - psql (.psqlrc and libpq connection services)
  - readline/libedit keys (~/.inputrc, ~/.editrc)
  - mg and emacs, both near stock, for the terminal
  - fzf, bat
  - k9s (skins + log plugins)
  - ssh client and gpg-agent
  - hammerspoon (window slots and splits, keyboard scrolling, click hints,
    translate popup)
  - lockmirror (a lock that leaves the screen looking as it was)
  - bt (bluetooth power and connections, built from source)
  - claude code (settings, keybindings, status line, skills plugin)
  - codex cli (config, instructions, rules, hooks, standalone skills)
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

Run the bootstrap (one script for Darwin, Debian and NixOS):

    > ./.rc/boot.sh

The bootstrap is modular (see .rc/) and handles:
Homebrew, packages, dotfile symlinks, vim-plug + plugins, fzf, fonts,
tig, key remapping, and Darwin defaults.

Each .rc/<name>/module.sh links and installs one tool and enables its
rc.d/ fragments (links in ~/.config/rc/<tool>/). .rc/modules lists the
modules by level, in run order; --level=N runs those up to N:

    0  bare   nothing yet (reserved for a POSIX sh/vi setup)
    1  core   zsh, tmux, vim without plugins, git, ssh, gpg, mg
    2  tools  + fzf, fzf-tab, zoxide, direnv, syntax highlighting, delta, bat,
              tig, emacs
    3  full   + nvim and lazy.nvim, vim-plug + coc, tpm with omni/obp,
              Ghostty, fonts, Claude, k9s, GUI apps, toolchains (default)

    > ./.rc/boot.sh --level=2

Packages follow the level too: darwin/Brewfile, the Debian lists and the
NixOS flake are cut by it. Going down a level switches off the fragments
above it; packages stay installed.

Any level can be verified without changing anything:

    > ./.rc/boot.sh --ensure [--level=N]

An install ends with the same checks, and exits non-zero if one fails.

Restart your terminal (or `exec zsh`) when it finishes.

Some Darwin settings cannot be scripted. darwin/lockmirror/README.txt lists
the steps its lock needs once per Mac.

-------------------------------------------------------------------------------
LAYOUT
-------------------------------------------------------------------------------

    .rc/            what the setup itself runs on: install scripts
                    (boot.sh, lib.sh, modules registry + one folder with a
                    module.sh per tool), and rcd/, which keeps this
                    machine's tmux sessions, agents, worktrees and jobs as
                    one tree; `rc` reads it
    zsh/            .zshrc loader + rc.d/ fragments (NN-name.zsh), isg theme
    vim/            .vimrc loader + rc.d/ fragments, color schemes, coc
    nvim/           init.lua loader + rc.d/ fragments (NN-name.lua), lua/
                    libraries, lazy plugin specs
    tmux/           .tmux.conf loader + rc.d/ fragments (NN-name.conf)
    ghostty/        terminal config
    git/            .gitconfig
    delta/          git's pager: options + light and dark themes
    tig/            git TUI config
    fzf/            fzf's colours, light and dark, for every picker
    bat/            bat themes
    k9s/            skins + log plugins
    emacs/          init.el, near stock, for the terminal
    mg/             .mg, for the small Emacs that Darwin ships
    ssh/            ssh client config
    gpg/            gpg-agent.conf (Darwin)
    lldb/           .lldbinit
    readline/       .inputrc + .editrc: line keys for psql, lldb, sqlite3...
    psql/           .psqlrc + pg_service.conf; setup/<machine> appends its
                    remote services, ~/.pgpass stays out of the repo
    fonts/          JetBrains Mono + Computer Modern
    theme/          palette.sh and the templates that generate.sh turns into
                    each tool's light and dark theme
    darwin/         Darwin system defaults + Brewfile; launchd/ holds
                    hr and ~/.rcstate sync jobs run at login and every 12 h
                    and rcd, kept running; loaded at level 3, driven by
                    hand with launchd/agents.sh (logs in
                    ~/Library/Logs/rc). Tools
                    that only exist on Darwin nest here: hammerspoon/,
                    lockmirror/ and bluetooth/ (bt)
    prompt/         standalone prompts: general, software philosophy, PR
                    conventions, text style
    hr/             hrrc, linked to ~/.hr/.hrrc: hr's default vault and
                    settings
    colima/         template new Colima profiles are created from (4 CPU,
                    8 GiB); seeded once to ~/.colima/_templates/
    lspmux/         lspmux config: idle rust-analyzers live 8 hours, so
                    reopening a project skips the reindex (Darwin)
    claude/         Claude Code: settings, keybindings, CLAUDE.md, rules,
                    hooks, status line, themes and the skills plugin
    codex/          config, AGENTS.md, hooks and rules link into the Codex
                    home; standalone skills link into ~/.agents/skills
    lima/           Debian and NixOS VM templates with this repo
                    bootstrapped inside; launched by hand (lima/README.txt)
    nixos/          flake for NixOS hosts: packages by level, the Lima VM
                    host and its guest module; a machine's own
                    hosts/<postfix>.nix lives on its setup/<machine> branch
    oui/            .ouirc, the typing test's defaults; linked to
                    ~/.ouirc (history goes to ~/.rcstate instead)
    plc/            palace notes system (README.txt); plcrc, linked to
                    ~/.plc/.plcrc: the default vault
    postfix/        name pools: machine/ for hostnames (isg-<os>-<name>,
                    plus -<4 hex> in a VM; picked once into
                    ~/.config/isg/postfix), git/ for worktrees; the other
                    lists are candidates
    sh/             standalone scripts (theme toggle, ghostty padding)
    manuals/        command and tool reference sheets (*.txt)
    misc/           task log, worktree manifest, inventories
    tests/          sample sources in several languages, to check how
                    colours look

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
  - sh/toggle_theme.sh (tc) switches the terminal tools between light and
    dark in one shot; the macOS appearance stays as it is.
  - `rc ls worktree` lists the git worktrees, with the branch and agent in
    each.
  - s (rcs) redraws the banner with its logs. rc lists this machine's
    tmux sessions, agents, worktrees and jobs; without rcctl installed
    it is rcs too.
  - rctime times a new shell's startup, then splits it by file and
    lists the slowest steps.
  - VERSION holds the version and LOG.txt the release notes, newest
    first: read it after a pull to see which keys and commands changed.
  - Colours come from theme/palette.sh and theme/templates/: edit those,
    then run `bash theme/generate.sh`. Generated files get overwritten.
  - Tests are *_test.sh beside what they test; rcd's run with
    `cargo test` in .rc/rcd.
  - Longer guides sit beside their tool: vim/, nvim/, tig/, plc/, lima/
    and .rc/rcd/ each have a README.txt.
