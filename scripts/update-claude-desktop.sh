#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIN="$REPO_ROOT/diy-packages/claude-desktop.json"
APT="https://downloads.claude.ai/claude-desktop/apt/stable"

usage() {
  cat >&2 <<EOF2
Usage: $0

Moves the Claude Desktop pin in diy-packages/claude-desktop.json to the newest
claude-desktop in Anthropic's apt repository. Version and hash come from the
repository's Packages index, nothing is downloaded but that.
EOF2
  exit 1
}

[ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && usage

json_field() {
  grep -oP "\"$1\"\\s*:\\s*\"\\K[^\"]+" | head -1
}

current="$(json_field version <"$PIN")"

if ! index="$(curl -fsSL --retry 3 "$APT/dists/stable/main/binary-amd64/Packages")"; then
  echo "claude-desktop: could not reach $APT" >&2
  exit 1
fi

# newest stanza for the package: version and the .deb's sha256
latest="$(
  printf '%s\n' "$index" | awk '
    BEGIN { RS = ""; FS = "\n" }
    {
      pkg = ""; ver = ""; sum = ""
      for (i = 1; i <= NF; i++) {
        if ($i == "Package: claude-desktop") pkg = 1
        if ($i ~ /^Version: /) ver = substr($i, 10)
        if ($i ~ /^SHA256: /) sum = substr($i, 9)
      }
      if (pkg && ver != "" && sum != "") print ver "\t" sum
    }
  ' | sort -V | tail -1
)"
version="${latest%%$'\t'*}"
sha256="${latest#*$'\t'}"

if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || [[ ! "$sha256" =~ ^[0-9a-f]{64}$ ]]; then
  echo "claude-desktop: no usable entry in the Packages index ('$latest')" >&2
  exit 1
fi

if [ "$version" = "$current" ]; then
  echo "claude-desktop: up to date ($current)"
  exit 0
fi

hash="$(nix --extra-experimental-features nix-command hash convert --hash-algo sha256 --to sri "$sha256")"
printf '{\n  "version": "%s",\n  "hash": "%s"\n}\n' "$version" "$hash" >"$PIN"
echo "claude-desktop: $current -> $version"
