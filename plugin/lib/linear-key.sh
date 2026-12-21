#!/usr/bin/env bash
# usage: bash lib/linear-key.sh <repo>
# Checks that LINEAR_API_KEY resolves for a repo (its env files, then the state
# dir's, per lib/env.sh) without printing it. Exits 0 when found. Otherwise
# prints how to create one and where to put it, and exits 1. Linear setup in
# /nightlight:migrate-tasks runs it before anything else; load_task_source
# prints the same help when the key is missing.
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$(dirname "${BASH_SOURCE[0]}")/paths.sh"

# nl_linear_key_help <repo> <state-dir>: what to do about a missing key. While
# the state dir has no .env and nightlight's own folder still has an .env, logs/
# or stats/ from an older version, it says to move those first: a new .env there
# would count as proof they were moved, and drop their settings. Existence only,
# never content.
nl_linear_key_help() {
  local root old=() f
  root="$(nl_abspath "$(dirname "${BASH_SOURCE[0]}")/..")"
  if [[ ! -f "$2/.env" ]]; then
    for f in .env logs stats; do [[ ! -e "$root/$f" ]] || old+=("$root/$f"); done
  fi
  if (( ${#old[@]} )); then
    echo "error: LINEAR_API_KEY not found, and nightlight's state still lives in its old folder."
    echo "Move it to $2 first, so its settings are kept (then add the key to $2/.env):"
    echo "  mv$(printf ' %q' "${old[@]}" "$2/")"
    return 0
  fi
  cat <<EOF
error: LINEAR_API_KEY not found in the env files of $1 or $2.
Create a personal API key in Linear under Settings > Account > Security & Access
(https://linear.app/settings/account/security), with read and write access.
Then add it to $2/.env for every repo, or to a gitignored .env.local in $1 for this one:
  LINEAR_API_KEY=lin_api_...
EOF
}

nl_linear_key_check() {
  local repo state
  repo="$(nl_abspath "${1:?usage: linear-key.sh <repo>}")" || { echo "error: can't find repo '$1'" >&2; return 1; }
  state="$(nl_state_dir)" || return 1
  env_get LINEAR_API_KEY "$repo" "$state" >/dev/null || { nl_linear_key_help "$repo" "$state"; return 1; }
  echo "LINEAR_API_KEY found"
}

[[ "${BASH_SOURCE[0]}" != "$0" ]] || nl_linear_key_check "$@"
