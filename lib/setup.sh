#!/usr/bin/env bash
# First-run checks for the entry scripts, sourced after they cd into nightlight.
# A fresh clone or plugin install needs nothing set up by hand: a missing tool
# or gh login is named with its fix, and .env is optional.
source "${BASH_SOURCE[0]%/*}/paths.sh"

# nl_state: sets NL_STATE to the state dir. While that has no .env, points out
# state an older version left in nightlight's folder, with the command to move it.
nl_state() {
  local old=() f
  NL_STATE="$(nl_state_dir)" || exit 1
  [[ ! -f "$NL_STATE/.env" ]] || return 0
  for f in .env logs stats; do [[ ! -e "$f" ]] || old+=("$PWD/$f"); done
  (( ${#old[@]} )) || return 0
  echo "notice: nightlight's state now lives in $NL_STATE. Move yours with: mv$(printf ' %q' "${old[@]}" "$NL_STATE/")" >&2
}

# nl_setup: checks tools and gh login, loads the state dir's .env when there is
# one, and sets NL_STATE. Exits with what to do when something is missing. An
# .env still in nightlight's folder stops it too, until it's moved: running
# without it would silently drop its settings and hide the notice. .env is
# optional: every setting in it has a default, and repos come from the folder
# a command runs in (lib/paths.sh nl_repos_root).
nl_setup() {
  local missing=() t
  for t in git claude jq gh; do command -v "$t" >/dev/null || missing+=("$t"); done
  if (( ${#missing[@]} )); then
    echo "error: missing ${missing[*]}. Install it first (see README Requirements)." >&2
    exit 1
  fi
  gh auth token >/dev/null 2>&1 || { echo "error: gh isn't logged in. Run: gh auth login" >&2; exit 1; }
  nl_state
  if [[ ! -f "$NL_STATE/.env" ]]; then
    [[ ! -f .env ]] || { echo "error: no .env in $NL_STATE yet. Run the command above, then try again." >&2; exit 1; }
    return 0
  fi
  set -a; source "$NL_STATE/.env"; set +a
  [[ -z ${PROJECT_REPOS_DIR:-} || -d $PROJECT_REPOS_DIR ]] || { echo "error: PROJECT_REPOS_DIR ($PROJECT_REPOS_DIR) isn't a folder. Fix it in $NL_STATE/.env" >&2; exit 1; }
}
