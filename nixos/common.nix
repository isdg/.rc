# What every NixOS host of this repo shares. boot.sh links the dotfiles on
# top, as on Darwin and Debian; this file only provides the system.
{ pkgs, ... }:
{
  imports = [ ./packages.nix ];

  # Ghostty's TERM: without it ncurses tools (tig, tmux, htop) refuse to run.
  environment.systemPackages = [ pkgs.ghostty.terminfo ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  programs.zsh.enable = true;
  services.openssh.enable = true;
}
