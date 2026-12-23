# Trae CN (ByteDance AI IDE) packaged on top of nixpkgs' VS Code builder.
# Upstream ships prebuilt Electron bundles (.deb on Linux, .dmg on macOS).
{
  lib,
  stdenv,
  buildVscode,
  fetchurl,
  dpkg,
  curl,
  openssl,
  undmg,
  commandLineArgs ? "",
  useVSCodeRipgrep ? stdenv.hostPlatform.isDarwin,
}:

let
  inherit (stdenv) hostPlatform;

  sourcesJson = lib.importJSON ./sources.json;

  sources = lib.mapAttrs (
    _: info:
    fetchurl {
      inherit (info) url hash;
    }
  ) sourcesJson.sources;

  source = sources.${hostPlatform.system};

in
(buildVscode {
  inherit commandLineArgs useVSCodeRipgrep;
  inherit (sourcesJson) version vscodeVersion;

  pname = "trae-cn";
  executableName = "trae-cn";
  longName = "Trae CN";
  shortName = "trae-cn";
  libraryName = "trae-cn";
  iconName = "trae-cn";

  src =
    if hostPlatform.isLinux then
      stdenv.mkDerivation {
        name = "trae-cn-source-${sourcesJson.version}";
        src = source;
        nativeBuildInputs = [ dpkg ];
        unpackPhase = ''
          dpkg-deb --fsys-tarfile $src | tar -x --no-same-permissions --no-same-owner
        '';
        installPhase = "mkdir -p $out && cp -r usr/share/trae-cn/* $out";
      }
    else
      source;

  sourceRoot =
    if hostPlatform.isLinux then "trae-cn-source-${sourcesJson.version}" else "Trae CN.app";
  sourceExecutableName = "trae-cn";
  dontFixup = hostPlatform.isDarwin;

  extraNativeBuildInputs = lib.optional hostPlatform.isDarwin undmg;

  tests = { };
  # Updates are handled by the repo's GitHub Actions workflow, not by the
  # package's own update script.
  updateScript = null;

  meta = {
    description = "AI-powered IDE by ByteDance, The Real AI Engine";
    longDescription = ''
      Trae CN is an AI-powered integrated development environment by ByteDance
      that provides intelligent code completion, code generation, and AI-assisted
      development features. Built on Electron/Chromium (based on VS Code
      ${sourcesJson.vscodeVersion}), it offers a modern development experience
      with advanced AI capabilities tailored for the Chinese market.
    '';
    homepage = "https://www.trae.ai/";
    changelog = "https://www.trae.ai/changelog";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    maintainers = [ ];
    platforms = [
      "aarch64-darwin"
      "aarch64-linux"
      "x86_64-darwin"
      "x86_64-linux"
    ];
    mainProgram = "trae-cn";
  };
}).overrideAttrs
  (
    oldAttrs:
    lib.optionalAttrs hostPlatform.isLinux {
      buildInputs = oldAttrs.buildInputs ++ [
        curl
        openssl
      ];
      autoPatchelfIgnoreMissingDeps = [
        "libc.musl-x86_64.so.1"
        "libsoup-3.0.so.0"
        "libwebkit2gtk-4.1.so.0"
      ];
      # nixpkgs' VS Code builder rewrites pkexec to NixOS' /run/wrappers/bin
      # path. Keep /usr/bin/pkexec in the search list too so the flake also
      # works on non-NixOS distros (Ubuntu/Fedora/...).
      postPatch = oldAttrs.postPatch + ''
        substituteInPlace resources/app/node_modules/@vscode/sudo-prompt/index.js \
          --replace-fail "'/run/wrappers/bin/pkexec'" "'/usr/bin/pkexec', '/run/wrappers/bin/pkexec'"
      '';
      preFixup = oldAttrs.preFixup + ''
        # Drop the musl-only native addons; they cannot be patched against
        # glibc and are never loaded on glibc systems (including NixOS).
        find $out -name "*musl*.node" -delete
        find $out -name "*musl*" -type d -exec rm -rf {} +
      '';
    }
  )
