#!/usr/bin/env bash
# First-run checks for the entry scripts, sourced after they cd into nightlight.
# A fresh clone needs nothing set up by hand: a missing tool or gh login is
# named with its fix, and a missing .env is created in the state dir from
# .env.example after asking for PROJECT_REPOS_DIR (only with a terminal to ask on).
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

# nl_setup: checks tools and gh login, creates .env on first run, loads it, and
# sets NL_STATE. Exits with what to do when something is missing. An .env still
# in nightlight's folder stops it too: asking again would write a second .env
# without the old one's settings, and hide the notice.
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
    nl_first_env
  fi
  set -a; source "$NL_STATE/.env"; set +a
  [[ -n ${PROJECT_REPOS_DIR:-} ]] || { echo "error: set PROJECT_REPOS_DIR in $NL_STATE/.env to the folder holding your repos" >&2; exit 1; }
  [[ -d $PROJECT_REPOS_DIR ]] || { echo "error: PROJECT_REPOS_DIR ($PROJECT_REPOS_DIR) isn't a folder. Fix it in $NL_STATE/.env" >&2; exit 1; }
}

# nl_first_env: asks for the repos folder (default: the one holding nightlight)
# and writes .env. Without a terminal it says how to do it by hand instead.
nl_first_env() {
  local default dir
  [[ -t 0 ]] || { echo "error: no .env yet. Copy $PWD/.env.example to $NL_STATE/.env and set PROJECT_REPOS_DIR, or run this from a terminal to be asked." >&2; exit 1; }
  default="$(nl_abspath ..)"
  echo "First run: creating $NL_STATE/.env"
  read -rp "Folder holding your repos [$default]: " dir
  dir="${dir:-$default}"
  dir="$(nl_abspath "${dir/#\~/$HOME}")" || { echo "error: that isn't a folder" >&2; exit 1; }
  nl_write_env "$dir"
  echo "Saved PROJECT_REPOS_DIR=$dir. Optional settings (model, Linear key) are in .env too."
}

# nl_write_env <dir>: the state dir's .env from .env.example with
# PROJECT_REPOS_DIR set to dir, replacing the template's line (commented or not)
# or appending one.
nl_write_env() {
  awk -v line="PROJECT_REPOS_DIR=$1" '
    !done && /^#?[[:space:]]*PROJECT_REPOS_DIR=/ { print line; done = 1; next }
    { print }
    END { if (!done) print line }
  ' .env.example > "$NL_STATE/.env"
}
