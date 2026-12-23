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
              update_sh=${./packages/trae-cn/update.sh}

              # 1) Explicit checkout path argument.
              if [[ -n "''${1:-}" ]]; then
                exec bash "$update_sh" "$@"
              fi

              # 2) Current directory is the repo root or inside the checkout.
              if [[ -f packages/trae-cn/sources.json ]]; then
                exec bash "$update_sh" "$PWD"
              fi
              repo_root=$(git rev-parse --show-toplevel 2>/dev/null || true)
              if [[ -n "$repo_root" && -f "$repo_root/packages/trae-cn/sources.json" ]]; then
                exec bash "$update_sh" "$repo_root"
              fi

              # 3) Remote run from anywhere: clone the repo into a temp dir,
              # update it there, and optionally push when TRAE_CN_PUSH=1.
              tmp=$(mktemp -d)
              trap 'rm -rf "$tmp"' EXIT
              echo "Cloning trae-cn.nix into $tmp/repo ..."
              git clone --depth 1 https://github.com/yjymosheng/trae-cn.nix "$tmp/repo"
              bash "$update_sh" "$tmp/repo"
              if [[ -z "$(git -C "$tmp/repo" status --porcelain)" ]]; then
                echo "Already up to date"
                exit 0
              fi
              echo "--- diff ---"
              git -C "$tmp/repo" --no-pager diff
              if [[ "''${TRAE_CN_PUSH:-0}" == 1 ]]; then
                version=$(jq -r '.version' "$tmp/repo/packages/trae-cn/sources.json")
                git -C "$tmp/repo" config user.name "github-actions[bot]"
                git -C "$tmp/repo" config user.email "41898282+github-actions[bot]@users.noreply.github.com"
                git -C "$tmp/repo" commit -am "chore(trae-cn): update to $version"
                git -C "$tmp/repo" push
                echo "Pushed update to GitHub ($version)"
              else
                echo "Update prepared in a temporary clone (not pushed)."
                echo "Re-run with TRAE_CN_PUSH=1 to commit and push automatically."
              fi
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
