# The VM host: installed from the official ISO by lima/nixos_install.sh,
# then run by Lima. The disk layout here is the one that script creates.
{ lib, pkgs, modulesPath, ... }:
let
  serial = if pkgs.stdenv.hostPlatform.isAarch64 then "ttyAMA0" else "ttyS0";
in
{
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ../lima.nix ];

  rc.level = 3;

  # Lima's vz gives every instance a fresh EFI variable store, so the
  # loader must boot from the fallback path, never a stored entry.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = false;
  boot.growPartition = true;
  # QEMU's serial port, then vz's console: the last one is /dev/console.
  boot.kernelParams = [ "console=tty0" "console=${serial}" "console=hvc0" ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    autoResize = true;
  };
  fileSystems."/boot" = {
    device = "/dev/disk/by-label/ESP";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };

  # boot.sh names the machine isg-nixos-<postfix> with hostnamectl.
  networking.hostName = "";
  networking.useDHCP = true;

  system.stateVersion = "26.11";
}
