# trae-cn.nix

Third-party Nix flake packaging **Trae CN** (ByteDance's AI IDE), built on top
of nixpkgs' VS Code builder (`buildVscode`, from
`pkgs/applications/editors/vscode/generic.nix`).

## Usage

As a flake input:

```nix
{
  inputs.trae-cn.url = "github:yjymosheng/trae-cn.nix";
  # ...
}
```

Then in your system/user configuration:

```nix
# NixOS
environment.systemPackages = [ inputs.trae-cn.packages.${pkgs.system}.trae-cn ];

# Home Manager
home.packages = [ inputs.trae-cn.packages.${pkgs.system}.trae-cn ];
```

`allowUnfree = true` is required (Trae is proprietary).

Or directly:

```bash
nix run github:yjymosheng/trae-cn.nix
nix build github:yjymosheng/trae-cn.nix
```

Supported platforms: `x86_64-linux`, `aarch64-linux`, `x86_64-darwin`,
`aarch64-darwin`.

## How it works

- `packages/trae-cn/package.nix` reuses nixpkgs' VS Code generic builder and
  feeds it Trae's prebuilt Electron bundle. On Linux the `.deb` is unpacked
  with `dpkg-deb`; on macOS the `.dmg` is unpacked with `undmg`.
- `packages/trae-cn/sources.json` pins the current Trae version, the VS Code
  base version, and the download URL + hash for each platform.
- `packages/trae-cn/update.sh` queries Trae's release API, downloads the
  artifacts, recomputes hashes, and rewrites `sources.json`. It also extracts
  `product.json` from the Linux package to determine the VS Code base version.

## Updating

```bash
./packages/trae-cn/update.sh   # or: nix run .#update
```

The GitHub Actions workflow `.github/workflows/update.yml` runs this monthly (on the 1st) and commits when a new version is available.
It can also be triggered manually from the Actions tab.
