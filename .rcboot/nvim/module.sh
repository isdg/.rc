#!/usr/bin/env bash
# Module: neovim's config, fragments and plugins. Neovim itself comes from the
# nix module, on both OSes.

link nvim "$HOME/.config/nvim"

fragment nvim/rc.d/00-options.lua
fragment nvim/rc.d/01-russian.lua
fragment nvim/rc.d/02-fzf-layout.lua
fragment nvim/rc.d/03-lazy.lua
fragment nvim/rc.d/04-keys-editor.lua
fragment nvim/rc.d/05-keys-find.lua
fragment nvim/rc.d/06-keys-tree.lua
fragment nvim/rc.d/07-keys-edit.lua
fragment nvim/rc.d/08-keys-git.lua
fragment nvim/rc.d/09-keys-lsp.lua
fragment nvim/rc.d/10-keys-plugins.lua
fragment nvim/rc.d/11-colors.lua

source "$RC_BOOT/nvim/plugins.sh"
step install_nvim_plugins ensure_nvim_plugins
