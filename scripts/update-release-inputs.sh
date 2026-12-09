#!/usr/bin/env bash
# Moves each flake input named as an argument, pinned in flake.nix to a
# release tag (github:<owner>/<repo>/<tag>), to its repository's newest
# release, then relocks it. Pre-releases and drafts are skipped. Prints
# "<input>: <old> -> <new>" for each one that moved and exits 1 if any could
# not be checked or moved.
set -euo pipefail

# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
FLAKE="$REPO_ROOT/flake.nix"

token="$(github_token)"
latest_release() {
  local auth=()
  [ -n "$token" ] && auth=(-H "Authorization: Bearer $token")
  curl -fsSL "${auth[@]}" "https://api.github.com/repos/$1/releases/latest" | jq -r .tag_name
}

rc=0
moved=()
for input in "$@"; do
  # The url line of `  <input> = {` ... `};`
  url="$(awk -v n="$input" '
    $1 == n && $2 == "=" && $3 == "{" { inside = 1; next }
    inside && $1 == "url" { print; exit }
    inside && $1 == "};" { exit }
  ' "$FLAKE" | sed -n 's/.*"github:\([^"]*\)".*/\1/p')"
  if ! [[ "$url" =~ ^([^/]+/[^/]+)/([^/]+)$ ]]; then
    echo "$input: not pinned to a tag as github:<owner>/<repo>/<tag>, left where it was" >&2
    rc=1
    continue
  fi
  repo="${BASH_REMATCH[1]}"
  old="${BASH_REMATCH[2]}"
  if ! new="$(latest_release "$repo")" || ! [[ "$new" =~ ^v?[0-9][A-Za-z0-9._-]*$ ]]; then
    echo "$input: no usable release found for $repo, left at $old" >&2
    rc=1
    continue
  fi
  [ "$new" = "$old" ] && continue
  sed -i "s|\"github:$repo/$old\"|\"github:$repo/$new\"|" "$FLAKE"
  moved+=("$input")
  echo "$input: $old -> $new"
done

if [ "${#moved[@]}" -gt 0 ]; then
  (cd "$REPO_ROOT" && nix_cmd flake lock)
fi
exit "$rc"
