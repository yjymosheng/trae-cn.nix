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

      apps = eachSystem (system: {
        # `nix run github:yjymosheng/trae-cn.nix` -> launch Trae CN.
        default = {
          type = "app";
          program = "${self.packages.${system}.trae-cn}/bin/trae-cn";
        };
      });

      formatter = eachSystem (system: (pkgsFor system).nixfmt);
    };
}
