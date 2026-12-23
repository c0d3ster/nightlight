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
# the user, since .env can hold private settings.
nl_state_dir() {
  local config="${XDG_CONFIG_HOME:-$HOME/.config}" d
  d="${NIGHTLIGHT_STATE_DIR:-$config/nightlight}"
  [[ "$d" == /* || "$d" =~ ^[A-Za-z]:[\\/] ]] || d="${NL_CALLER_PWD:-$PWD}/$d"
  (umask 077; mkdir -p "$d") && nl_abspath "$d" || { echo "error: can't create the state dir $d" >&2; return 1; }
}

# nl_rules_file: the workflow rules every overnight session gets in its system
# prompt, as an absolute path. Fails when the file is missing or empty.
nl_rules_file() {
  local f; f="$(nl_abspath "$(dirname "${BASH_SOURCE[0]}")/..")/rules/overnight.md"
  [[ -s "$f" ]] || { echo "error: the workflow rules are missing: $f" >&2; return 1; }
  printf '%s\n' "$f"
}

# nl_rules_copy <dir>: copies the rules to <dir>/overnight.md and prints that
# absolute path. A run passes the copy to every session, so checking out another
# branch (a stack base cut before the rules existed) can't remove or change them.
nl_rules_copy() {
  local src; src="$(nl_rules_file)" || return 1
  cp "$src" "$1/overnight.md" && nl_abspath "$1" | sed 's|$|/overnight.md|'
}

# nl_clone_root: the clone holding this plugin folder, as an absolute path, or
# fails when the plugin isn't in one (an install folder). In a clone the plugin
# is its plugin/ subfolder, so the clone's .git (a file in a worktree) sits one
# level up.
nl_clone_root() {
  local up; up="$(dirname "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)")"
  [[ -e "$up/.git" ]] && nl_abspath "$up"
}

# nl_pull: gets the latest nightlight, run from its folder. Only a clone pulls:
# checking for the clone's .git (a file in a worktree) also skips an install folder
# that happens to sit inside some other repo.
nl_pull() {
  [[ -e ../.git ]] || return 0
  git pull --quiet || echo "warn: could not pull latest nightlight rules, running with local copy"
}

# nl_resolve_repo <arg>: the target repo as an absolute path, or fails. In
# order: an absolute path; "." or a relative path, against NL_CALLER_PWD;
# nightlight's own folder name, when it's a clone (an install folder is named
# for its version); a bare name under PROJECT_REPOS_DIR, else in NL_CALLER_PWD.
# With PROJECT_REPOS_DIR unset, a clone's own scripts also try the folder beside
# the clone, so the README quick start works on a fresh clone.
nl_resolve_repo() {
  local a="$1" here="${NL_CALLER_PWD:-$PWD}" clone
  clone="$(nl_clone_root)" || clone=""
  if [[ "$a" == /* || "$a" =~ ^[A-Za-z]:[\\/] ]]; then nl_abspath "$a"
  elif [[ "$a" == . || "$a" == .. || "$a" == ./* || "$a" == ../* || "$a" == */* ]]; then nl_abspath "$here/$a"
  elif [[ -n "$clone" && "$a" == "$(basename "$clone")" ]]; then nl_abspath "$clone"
  elif [[ -n "${PROJECT_REPOS_DIR:-}" && -d "$PROJECT_REPOS_DIR/$a" ]]; then nl_abspath "$PROJECT_REPOS_DIR/$a"
  elif [[ -z "${PROJECT_REPOS_DIR:-}" && -n "$clone" && "$(nl_abspath "$here")/" == "$clone/"* && -d "$(dirname "$clone")/$a" ]]; then nl_abspath "$(dirname "$clone")/$a"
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
  local here nl top
  here="$(nl_abspath "${NL_CALLER_PWD:-$PWD}")" || return 1
  nl="$(nl_clone_root)" || nl="$(nl_abspath "$(dirname "${BASH_SOURCE[0]}")/..")"
  # Inside a repo's subfolder, the repo is the root.
  top="$(git -C "$here" rev-parse --show-toplevel 2>/dev/null)" && top="$(nl_abspath "$top")" && here="$top"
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
  _nl_walk "$root" "${NIGHTLIGHT_SCAN_DEPTH:-4}" 1
}
# A linked worktree (its .git is a file pointing into another repo's
# .git/worktrees/) isn't a repo of its own below the root, so one repo doesn't
# run several times a night.
_nl_walk() {
  local d="$1" n="$2" root="${3:-0}" c
  if [[ -e "$d/.git" ]]; then
    [[ "$root" == 1 || ! -f "$d/.git" ]] || [[ "$(<"$d/.git")" != *"/.git/worktrees/"* ]] || return 0
    printf '%s\n' "$d"; return 0
  fi
  (( n > 0 )) || return 0
  for c in "$d"/*/; do
    c="${c%/}"
    [[ -d "$c" && ! -L "$c" && "${c##*/}" != node_modules ]] || continue
    _nl_walk "$c" $((n - 1)) 0
  done
}

# nl_repo_key <state-dir> <repo-path>: the name logs/<key>/, stats/<key>.json and
# the Linear status ledger use for a repo. Its folder name, so existing history
# keeps working; only when another repo with the same folder name already owns
# that name (recorded in logs/<name>/.repo-path, and that folder still exists)
# is a checksum of the path added, as acquire_lock does for the lock.
nl_repo_key() {
  local state="$1" path="$2" name owner marker
  name="$(basename "$path")"; marker="$state/logs/$name/.repo-path"
  owner="$(cat "$marker" 2>/dev/null)" || owner=""
  if [[ -n "$owner" && "$owner" != "$path" && -d "$owner" ]]; then
    printf '%s-%s\n' "$name" "$(cksum <<< "$path" | cut -d' ' -f1)"; return 0
  fi
  mkdir -p "$state/logs/$name" && printf '%s\n' "$path" > "$marker"
  printf '%s\n' "$name"
}
