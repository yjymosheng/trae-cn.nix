{
  description = "Third-party Nix flake packaging Trae CN (ByteDance AI IDE)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs?ref=nixos-26.11";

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

      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
    in
    {
      packages = eachSystem (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          trae-cn = pkgs.callPackage ./packages/trae-cn/package.nix { };
          default = self.packages.${system}.trae-cn;
        }
      );

      # `nix run .#update` fetches the latest Trae CN release and rewrites
      # packages/trae-cn/sources.json in the current checkout.
      apps = eachSystem (
        system:
        let
          pkgs = pkgsFor system;
          update = pkgs.writeShellApplication {
            name = "update-trae-cn";
            runtimeInputs = with pkgs; [
              bash
              cacert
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
              if [[ -d packages/trae-cn ]]; then
                exec bash packages/trae-cn/update.sh "$@"
              fi
              exec bash ${./packages/trae-cn/update.sh} "$@"
            '';
          };
        in
        {
          # `nix run github:yjymosheng/trae-cn.nix` -> launch Trae CN.
          default = {
            type = "app";
            program = "${self.packages.${system}.trae-cn}/bin/trae-cn";
          };

          # `nix run .#update` -> rewrite packages/trae-cn/sources.json in a
          # git checkout (not useful from a store copy of the flake).
          update = {
            type = "app";
            program = "${update}/bin/update-trae-cn";
          };
        }
      );

      formatter = eachSystem (system: (pkgsFor system).nixfmt);
    };
}
