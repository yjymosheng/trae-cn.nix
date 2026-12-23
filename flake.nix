{
  description = "Third-party Nix flake packaging Trae CN (ByteDance AI IDE)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      eachSystem = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = eachSystem (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
        in
        {
          trae-cn = pkgs.callPackage ./packages/trae-cn/package.nix { };
          default = self.packages.${system}.trae-cn;
        }
      );

      # `nix run .#update` -> fetches the latest Trae CN release and rewrites
      # packages/trae-cn/sources.json in the current checkout.
      apps = eachSystem (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
          update = pkgs.writeShellApplication {
            name = "update-trae-cn";
            runtimeInputs = with pkgs; [
              bash
              coreutils
              curl
              dpkg
              git
              gnugrep
              gnused
              jq
              nix
            ];
            text = ''
              set -euo pipefail
              # When run from a checkout, operate on that checkout's package dir.
              if [[ -d packages/trae-cn ]]; then
                exec bash packages/trae-cn/update.sh
              fi
              exec bash ${./packages/trae-cn/update.sh}
            '';
          };
        in
        {
          update = {
            type = "app";
            program = "${update}/bin/update-trae-cn";
          };
          default = self.apps.${system}.update;
        }
      );
    };
}
