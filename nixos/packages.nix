# The package set, cut by level like darwin/Brewfile and packages/debian.sh.
# .rc/packages/commands.sh lists what each level must provide; keep the
# two in step.
{ config, lib, pkgs, ... }:
let
  level = config.rc.level;
  # rr and ltrace are x86_64 only; drop what this platform cannot build.
  available = lib.filter
    (p: lib.meta.availableOn pkgs.stdenv.hostPlatform p);
in
{
  options.rc.level = lib.mkOption {
    type = lib.types.ints.between 1 3;
    default = 3;
    description = "The bootstrap level whose packages this host carries.";
  };

  config = {
    nixpkgs.config.allowUnfreePredicate = p:
      lib.getName p == "claude-code";

    # Brings gpg too; its pinentry is the terminal one.
    programs.gnupg.agent.enable = true;

    environment.systemPackages = available (with pkgs;
      lib.optionals (level >= 1) [
        zsh git curl wget tmux vim mg man-pages rsync
      ]
      ++ lib.optionals (level >= 2) [
        fzf ripgrep tig gh zoxide direnv jq tree htop emacs-nox bat
        delta fd
      ]
      ++ lib.optionals (level >= 3) [
        neovim nodejs-slim python3 w3m sd prettier glow tree-sitter
        go cargo rustc gcc gnumake pkg-config zig elan
        # nvim's servers: mason's prebuilt ones cannot run on NixOS.
        clang-tools rust-analyzer gopls typescript-language-server zls
        # Claude Code's pyright-lsp plugin.
        pyright
        gdb lldb delve py-spy rr strace ltrace
        qemu qemu-utils k9s argocd
        claude-code codex
      ]);

    fonts.packages = lib.optionals (level >= 3) [ pkgs.jetbrains-mono ];
  };
}
