#!/usr/bin/env bash
# First-run checks for the entry scripts, sourced after they cd into nightlight
# and source lib/paths.sh. A fresh clone needs nothing set up by hand: a missing
# tool or gh login is named with its fix, and a missing .env is created from
# .env.example after asking for PROJECT_REPOS_DIR (only with a terminal to ask on).

# nl_setup: checks tools and gh login, creates .env on first run, loads it.
# Exits with what to do when something is missing.
nl_setup() {
  local missing=() t
  for t in git claude jq gh; do command -v "$t" >/dev/null || missing+=("$t"); done
  if (( ${#missing[@]} )); then
    echo "error: missing ${missing[*]}. Install it first (see README Requirements)." >&2
    exit 1
  fi
  gh auth token >/dev/null 2>&1 || { echo "error: gh isn't logged in. Run: gh auth login" >&2; exit 1; }
  [[ -f .env ]] || nl_first_env
  set -a; source .env; set +a
  [[ -n ${PROJECT_REPOS_DIR:-} ]] || { echo "error: set PROJECT_REPOS_DIR in $PWD/.env to the folder holding your repos" >&2; exit 1; }
  [[ -d $PROJECT_REPOS_DIR ]] || { echo "error: PROJECT_REPOS_DIR ($PROJECT_REPOS_DIR) isn't a folder. Fix it in $PWD/.env" >&2; exit 1; }
}

# nl_first_env: asks for the repos folder (default: the one holding nightlight)
# and writes .env. Without a terminal it says how to do it by hand instead.
nl_first_env() {
  local default dir
  [[ -t 0 ]] || { echo "error: no .env yet. Copy .env.example to .env in $PWD and set PROJECT_REPOS_DIR, or run this from a terminal to be asked." >&2; exit 1; }
  default="$(nl_abspath ..)"
  echo "First run: creating $PWD/.env"
  read -rp "Folder holding your repos [$default]: " dir
  dir="${dir:-$default}"
  dir="$(nl_abspath "${dir/#\~/$HOME}")" || { echo "error: that isn't a folder" >&2; exit 1; }
  nl_write_env "$dir"
  echo "Saved PROJECT_REPOS_DIR=$dir. Optional settings (model, Linear key) are in .env too."
}

# nl_write_env <dir>: .env from .env.example with PROJECT_REPOS_DIR set to dir,
# replacing the template's line (commented or not) or appending one.
nl_write_env() {
  awk -v line="PROJECT_REPOS_DIR=$1" '
    !done && /^#?[[:space:]]*PROJECT_REPOS_DIR=/ { print line; done = 1; next }
    { print }
    END { if (!done) print line }
  ' .env.example > .env
}
