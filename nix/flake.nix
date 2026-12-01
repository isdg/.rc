{
  description = "Level 3 of .rc: one pinned tool set for Darwin and Linux";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems
        (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (pkgs: {
        default = pkgs.buildEnv {
          name = "rc-level3";
          paths = with pkgs; [
            # Editor and terminal
            neovim
            sd
            tokei
            tree
            vifm
            nom # terminal RSS reader
            glow # terminal markdown renderer
            w3m

            # Dev tools
            tree-sitter
            protobuf
            prettier

            # Languages and runtimes
            nodejs
            openjdk
            maven
            zig
            zls
            go # builds the hr binary
            delve
            py-spy

            # Infra CLIs
            k9s
            argocd
            grafanactl
            grafana-loki # for logcli
            prometheus.cli # promtool alone, not the server
            livekit-cli
            cloudflared
            sentry-cli
            dive

            # What .rcboot/nix compares with the checkout: the same two files
            # mean the same tool set, with no evaluation and no network.
            (runCommandLocal "rc-level3-stamp" { } ''
              mkdir -p $out/share/rc-level3
              cp ${./flake.nix} $out/share/rc-level3/flake.nix
              cp ${./flake.lock} $out/share/rc-level3/flake.lock
            '')
          ];
        };
      });
    };
}
