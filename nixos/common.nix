# What every NixOS host of this repo shares. boot.sh links the dotfiles on
# top, as on Darwin and Debian; this file only provides the system.
{ ... }:
{
  imports = [ ./packages.nix ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  programs.zsh.enable = true;
  services.openssh.enable = true;
}
