#!/usr/bin/env bash
# Path helpers for the entry scripts. Each script sets NL_CALLER_PWD to the
# caller's directory before it cd's into nightlight, so a relative repo
# argument means what the caller meant.

# nl_abspath <dir>: absolute path. Git Bash's pwd -W gives the uppercase drive
# letter form (C:/...) that Claude Code's directory-trust store matches; other
# platforms don't have -W and use pwd -P.
nl_abspath() { (cd "$1" 2>/dev/null && { pwd -W 2>/dev/null || pwd -P; }); }

# nl_state_dir: the folder holding .env, logs/ and stats/ (locks and the Linear
# status ledger are under logs/), as an absolute path, created on first use. It
# is never nightlight's own folder, which a plugin update replaces. Private to
# the user, since .env can hold an API key.
nl_state_dir() {
  local config="${XDG_CONFIG_HOME:-$HOME/.config}" d
  d="${NIGHTLIGHT_STATE_DIR:-$config/nightlight}"
  [[ "$d" == /* || "$d" =~ ^[A-Za-z]:[\\/] ]] || d="${NL_CALLER_PWD:-$PWD}/$d"
  (umask 077; mkdir -p "$d") && nl_abspath "$d" || { echo "error: can't create the state dir $d" >&2; return 1; }
}

# nl_pull: gets the latest nightlight, run from its folder. Only a clone pulls:
# checking for its own .git (a file in a worktree) also skips an install folder
# that happens to sit inside some other repo.
nl_pull() {
  [[ -e .git ]] || return 0
  git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"
}

# nl_resolve_repo <arg>: the target repo as an absolute path, or fails. In
# order: an absolute path; "." or a relative path, against NL_CALLER_PWD;
# nightlight's own folder name, when it's a clone (an install folder is named
# for its version); a bare name under PROJECT_REPOS_DIR, else in NL_CALLER_PWD.
nl_resolve_repo() {
  local a="$1" here="${NL_CALLER_PWD:-$PWD}" nl
  nl="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  if [[ "$a" == /* || "$a" =~ ^[A-Za-z]:[\\/] ]]; then nl_abspath "$a"
  elif [[ "$a" == . || "$a" == .. || "$a" == ./* || "$a" == ../* || "$a" == */* ]]; then nl_abspath "$here/$a"
  elif [[ -e "$nl/.git" && "$a" == "$(basename "$nl")" ]]; then nl_abspath "$nl"
  elif [[ -d "${PROJECT_REPOS_DIR:-}/$a" ]]; then nl_abspath "$PROJECT_REPOS_DIR/$a"
  else nl_abspath "$here/$a"
  fi || { echo "error: can't find repo '$a' (a path, or a folder under PROJECT_REPOS_DIR)" >&2; return 1; }
}

# nl_repos_root: the folder a command with no repo argument covers, as an
# absolute path. The caller's folder, so running from ~/Documents covers every
# repo under it and running inside a repo covers just that one. Falls back to
# PROJECT_REPOS_DIR when the caller's folder says nothing about which repos are
# meant: nightlight's own folder (a clone's scripts, pnpm), home or / (cron, a
# detached run). Fails with what to do when neither applies.
nl_repos_root() {
  local here nl
  here="$(nl_abspath "${NL_CALLER_PWD:-$PWD}")" || return 1
  nl="$(nl_abspath "$(dirname "${BASH_SOURCE[0]}")/..")"
  if [[ "$here/" != "$nl/"* && "$here" != "$(nl_abspath "$HOME")" && "$here" != / ]]; then
    printf '%s\n' "$here"
  elif [[ -n ${PROJECT_REPOS_DIR:-} ]]; then
    nl_abspath "$PROJECT_REPOS_DIR" || { echo "error: PROJECT_REPOS_DIR ($PROJECT_REPOS_DIR) isn't a folder" >&2; return 1; }
  else
    echo "error: no repo given. Run this from inside a repo or the folder holding your repos, name a repo, or set PROJECT_REPOS_DIR in $(nl_state_dir)/.env" >&2
    return 1
  fi
}

# nl_find_repos <root>: every git checkout at or under root, one absolute path
# per line, sorted. A checkout's own subfolders aren't searched (submodules,
# vendored code). Skips hidden folders, node_modules and symlinks, and goes at
# most NIGHTLIGHT_SCAN_DEPTH (default 4) levels below root.
nl_find_repos() {
  local root
  root="$(nl_abspath "$1")" || { echo "error: can't find folder '$1'" >&2; return 1; }
  _nl_walk "$root" "${NIGHTLIGHT_SCAN_DEPTH:-4}"
}
_nl_walk() {
  local d="$1" n="$2" c
  [[ ! -e "$d/.git" ]] || { printf '%s\n' "$d"; return 0; }
  (( n > 0 )) || return 0
  for c in "$d"/*/; do
    c="${c%/}"
    [[ -d "$c" && ! -L "$c" && "${c##*/}" != node_modules ]] || continue
    _nl_walk "$c" $((n - 1))
  done
}
