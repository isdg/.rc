{
  description = "NixOS hosts of the .rc dotfiles";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      # The commit the system was built from; ensure checks it against HEAD.
      revision = {
        system.configurationRevision =
          self.rev or self.dirtyRev or "unknown";
      };
      host = modules: lib.nixosSystem {
        modules = [ ./common.nix revision ] ++ modules;
      };
      vm = system: host [ ./hosts/vm.nix { nixpkgs.hostPlatform = system; } ];
      # A machine's own hosts/<postfix>.nix lives on its setup/<machine>
      # branch and sets its platform itself. In a VM it leaves
      # networking.hostName "", as vm.nix does: boot.sh adds the 4 hex.
      machines = lib.mapAttrs'
        (file: _: lib.nameValuePair
          (lib.removeSuffix ".nix" file)
          (host [ ./hosts/${file} ]))
        (lib.filterAttrs (file: _: file != "vm.nix")
          (builtins.readDir ./hosts));
    in {
      nixosConfigurations = machines // {
        vm-aarch64 = vm "aarch64-linux";
        vm-x86_64 = vm "x86_64-linux";
      };
    };
}
