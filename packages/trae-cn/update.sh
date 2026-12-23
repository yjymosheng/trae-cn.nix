#!/usr/bin/env nix-shell
#!nix-shell -i bash -p curl jq nix dpkg
# shellcheck shell=bash
set -euo pipefail

script_dir=$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# Locate the checkout whose packages/trae-cn/sources.json should be rewritten.
# `nix run github:yjymosheng/trae-cn.nix#update` executes this script from the
# read-only store, so prefer the current working tree / git checkout first.
pkg_dir="${1:-${TRAE_CN_PKG_DIR:-}}"
if [[ -n "$pkg_dir" ]]; then
  if [[ -f "$pkg_dir/sources.json" ]]; then
    :
  elif [[ -f "$pkg_dir/packages/trae-cn/sources.json" ]]; then
    pkg_dir="$pkg_dir/packages/trae-cn"
  else
    echo "Error: $pkg_dir does not look like a trae-cn.nix checkout or package dir." >&2
    exit 1
  fi
fi
if [[ -z "$pkg_dir" && -f "$PWD/packages/trae-cn/sources.json" ]]; then
  pkg_dir="$PWD/packages/trae-cn"
fi
if [[ -z "$pkg_dir" ]]; then
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null || true)
  if [[ -n "$repo_root" && -f "$repo_root/packages/trae-cn/sources.json" ]]; then
    pkg_dir="$repo_root/packages/trae-cn"
  fi
fi
if [[ -z "$pkg_dir" && "$script_dir" != /nix/store/* && -f "$script_dir/sources.json" ]]; then
  pkg_dir="$script_dir"
fi

if [[ -z "$pkg_dir" ]]; then
  echo "Error: no trae-cn.nix checkout found." >&2
  echo "Run from the repository root, pass the checkout path as the first argument," >&2
  echo "or set TRAE_CN_PKG_DIR=/path/to/trae-cn.nix/packages/trae-cn" >&2
  exit 1
fi
cd "$pkg_dir"

CURRENT_VERSION=$(jq -r '.version' sources.json)

API_URL="https://api.trae.ai/icube/api/v1/native/version/trae/cn/latest"
MAX_RETRIES=5
RETRY_DELAY=5

API_RESPONSE=""
LATEST_VERSION=""

for i in $(seq 1 $MAX_RETRIES); do
  API_RESPONSE=$(curl -fsSL \
    --connect-timeout 15 \
    --max-time 60 \
    --retry 2 \
    -H "Accept: application/json" \
    "$API_URL" 2>/dev/null || true)

  if [[ -n "$API_RESPONSE" ]]; then
    # The app version (e.g. 2.3.122315) is embedded in the download URLs.
    LATEST_VERSION=$(echo "$API_RESPONSE" \
      | jq -r '.data.manifest.linux.download[] | select(.region == "cn") | .["x64.deb"]' 2>/dev/null \
      | grep -oP '\d+\.\d+\.\d+' | head -1)
    if [[ -n "$LATEST_VERSION" && "$LATEST_VERSION" != "null" ]]; then
      break
    fi
  fi

  if [[ "$i" -lt "$MAX_RETRIES" ]]; then
    echo "API request attempt $i failed, retrying in ${RETRY_DELAY}s..." >&2
    sleep "$RETRY_DELAY"
    RETRY_DELAY=$((RETRY_DELAY * 2))
  fi
done

if [[ -z "$API_RESPONSE" || -z "$LATEST_VERSION" || "$LATEST_VERSION" == "null" ]]; then
  echo "Error: Could not fetch version info from API after $MAX_RETRIES attempts" >&2
  exit 1
fi

if [[ "$LATEST_VERSION" == "$CURRENT_VERSION" ]]; then
  echo "Already up to date ($LATEST_VERSION)"
  exit 0
fi

echo "Updating trae-cn: $CURRENT_VERSION -> $LATEST_VERSION"

CN_LINUX_DOWNLOADS=$(echo "$API_RESPONSE" | jq -c '.data.manifest.linux.download[] | select(.region == "cn")')
CN_DARWIN_DOWNLOADS=$(echo "$API_RESPONSE" | jq -c '.data.manifest.darwin.download[] | select(.region == "cn")')

declare -A PLATFORM_URLS
PLATFORM_URLS[x86_64-linux]=$(echo "$CN_LINUX_DOWNLOADS" | jq -r '.["x64.deb"]')
PLATFORM_URLS[aarch64-linux]=$(echo "$CN_LINUX_DOWNLOADS" | jq -r '.["arm64.deb"]')
PLATFORM_URLS[x86_64-darwin]=$(echo "$CN_DARWIN_DOWNLOADS" | jq -r '."intel"')
PLATFORM_URLS[aarch64-darwin]=$(echo "$CN_DARWIN_DOWNLOADS" | jq -r '."apple"')

# hex (base16) -> SRI, compatible with both legacy `nix-hash` and new `nix hash`
to_sri() {
  local hex="$1" sri=""
  if command -v nix-hash &>/dev/null; then
    sri=$(nix-hash --type sha256 --to-sri "$hex" 2>/dev/null || true)
  fi
  if [[ -z "$sri" ]] && command -v nix &>/dev/null; then
    sri=$(nix hash to-sri "sha256:$hex" 2>/dev/null || true)
  fi
  echo "$sri"
}

SOURCES="{}"
VSCODE_VERSION=""

for sys in x86_64-linux aarch64-linux x86_64-darwin aarch64-darwin; do
  url="${PLATFORM_URLS[$sys]}"

  if [[ -z "$url" || "$url" == "null" ]]; then
    echo "Warning: No URL for $sys, skipping"
    continue
  fi

  case "$sys" in
    x86_64-linux)   name="trae-cn-linux-x64.deb" ;;
    aarch64-linux)  name="trae-cn-linux-arm64.deb" ;;
    x86_64-darwin)  name="trae-cn-darwin-x64.dmg" ;;
    aarch64-darwin) name="trae-cn-darwin-arm64.dmg" ;;
  esac

  echo "Fetching $sys ($name)..."
  # Download once: --print-path yields the hash and the store path, so the
  # already-downloaded file can be reused to extract product.json below.
  prefetch_out=$(nix-prefetch-url --type sha256 --print-path "$url" 2>/dev/null || true)
  hash=$(printf '%s\n' "$prefetch_out" | grep -v '/nix/store/' | head -1)
  deb_path=$(printf '%s\n' "$prefetch_out" | grep '/nix/store/' | head -1)

  if [[ -z "$hash" ]]; then
    echo "Warning: Failed to fetch $sys, skipping"
    continue
  fi

  sri=$(to_sri "$hash")

  SOURCES=$(jq -n --argjson src "$SOURCES" --arg sys "$sys" --arg url "$url" --arg hash "$sri" \
    '$src + {($sys): {url: $url, hash: $hash}}')

  if [[ "$sys" == "x86_64-linux" && -n "$deb_path" ]]; then
    if command -v dpkg-deb &>/dev/null; then
      # product.json's `version` is the VS Code base version Trae is built on.
      # dpkg-deb --fsys-tarfile emits paths with a leading "./".
      VSCODE_VERSION=$(dpkg-deb --fsys-tarfile "$deb_path" 2>/dev/null \
        | tar -x -O --no-same-permissions --no-same-owner \
            "./usr/share/trae-cn/resources/app/product.json" 2>/dev/null \
        | jq -r '.version' 2>/dev/null || true)
    fi
  fi
done

if [[ -z "$VSCODE_VERSION" ]]; then
  echo "Warning: Could not determine vscodeVersion, keeping current value"
  VSCODE_VERSION=$(jq -r '.vscodeVersion' sources.json)
fi

jq -n --arg v "$LATEST_VERSION" --arg vs "$VSCODE_VERSION" --argjson s "$SOURCES" \
  '{version: $v, vscodeVersion: $vs, sources: $s}' > sources.json

echo "Updated to $LATEST_VERSION (VS Code $VSCODE_VERSION)"
