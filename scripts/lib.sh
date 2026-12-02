# shellcheck shell=bash
# Sourced by the update scripts, not run on its own.

# shellcheck disable=SC2034  # read by the scripts that source this
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

nix_cmd() {
  nix --extra-experimental-features "nix-command flakes" "$@"
}

# The workflow's token in CI, the gh login elsewhere, or nothing
github_token() {
  printf '%s' "${GH_TOKEN:-${GITHUB_TOKEN:-$(gh auth token 2>/dev/null || true)}}"
}
