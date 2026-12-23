#!/usr/bin/env bash
# usage: bash lib/detach.sh <repo> "<command line>"
#
# Starts an overnight command line so it outlives the Claude session it was
# launched from, then reports the log, the PID and how to stop it.
# /nightlight:overnight launches runs this way. Pass a whole `;` chain to run
# several repos one after another; <repo> is the first one, and the log goes in
# its folder. Paths in the command line must be absolute.
#
# Linux and macOS: a background process in its own process group, output in
# logs/<repo>/<date>/detached-<time>.log in the state dir. Waits until the run
# has the repo's lock and is dispatching, or has ended, so a refused start is
# reported here and not just in the log. NL_DETACH_WAIT caps that wait in seconds (default 90:
# a Linear repo is read or checked through a short claude session first).
# Windows: a visible window instead (lib/new-window.sh).

source "$(dirname "${BASH_SOURCE[0]}")/new-window.sh"

nl_detach() {
  local usage='usage: detach.sh <repo> "<command line>"'
  local repo="${1:?$usage}" cmd="${2:?$usage}" state dir log pid status errors i
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) nl_open_window "$cmd"; return ;;
  esac

  repo="$(nl_abspath "$repo")" || { echo "error: can't find repo '$1'" >&2; return 1; }
  state="$(nl_state_dir)" || return 1
  dir="$state/logs/$(basename "$repo")/$(date +%F)"
  log="$dir/detached-$(date +%H%M%S)-$$.log"
  mkdir -p "$dir" || return 1

  # claude can refuse to start when it looks nested inside another session, and
  # every claude -p of the run would inherit this session's identity after it is
  # gone. Configuration and auth variables stay.
  unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID \
    CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN CLAUDE_CODE_AGENT \
    CLAUDE_EFFORT CLAUDE_PID
  # Either way $! leads its own process group, so closing the session doesn't
  # reach the run, and one kill reaches all of it.
  if command -v setsid >/dev/null; then
    setsid nohup bash -c "$cmd" </dev/null >"$log" 2>&1 &
    pid=$!
  else # macOS
    set -m
    nohup bash -c "$cmd" </dev/null >"$log" 2>&1 &
    pid=$!
    set +m
  fi

  # overnight.sh prints "=== <repo> ===" once it holds the lock, but can still
  # die in its git setup; "--- dispatching" means it got past that. A run with
  # nothing to dispatch never prints it and ends by itself.
  for (( i = 0; i < ${NL_DETACH_WAIT:-90} * 2; i++ )); do
    kill -0 "$pid" 2>/dev/null && ! grep -q '^--- dispatching' "$log" || break
    sleep 0.5
  done

  if ! kill -0 "$pid" 2>/dev/null; then
    status=0; wait "$pid" || status=$?
    echo "the run already ended (exit $status). Its output:"
    tail -n 20 "$log"
    echo "log: $log"
    return "$status"
  fi
  disown "$pid" 2>/dev/null
  errors="$(grep -A1 -E '^error: ([^ ]+ already has an overnight run|could not acquire lock|leftover claude|[^ ]+: task source lookup failed|can.t resolve target repo)' "$log")"
  if [[ -n "$errors" ]]; then
    printf 'a repo in this run was refused, the rest goes on:\n%s\n' "$errors"
  elif ! grep -q '^=== ' "$log"; then
    echo "still starting, so the repo's lock isn't confirmed yet. Check the log."
  elif ! grep -q '^--- dispatching' "$log"; then
    echo "still starting: the run holds the lock but hasn't dispatched a task yet (git setup, or nothing to run). Check the log."
  fi
  echo "started detached (pid $pid)"
  echo "log: $log"
  # The whole group: bash only acts on a signal once its current claude exits.
  echo "stop it, and release its lock: kill -TERM -- -$pid"
}

[[ "${BASH_SOURCE[0]}" != "$0" ]] || nl_detach "$@"
