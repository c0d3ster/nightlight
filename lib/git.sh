#!/usr/bin/env bash
# nl_git <git args...>: git under a time limit, for the runner's read-only ref
# checks and network reads (show-ref, rev-parse, for-each-ref, fetch,
# ls-remote). A git.exe can wedge on Windows and never return, which once froze
# a whole overnight run for hours on a single show-ref. On timeout it warns on
# stderr and returns 124, which callers read like any other failed check.
#
# NL_GIT_TIMEOUT sets the limit in seconds (default 120). Without `timeout` or
# `gtimeout` (stock macOS) it runs git with no limit, as before. Not for
# commands that write (checkout, pull, push, commit, branch -D): killing one
# mid-write can leave a lock file behind.
nl_git() {
  local secs="${NL_GIT_TIMEOUT:-120}" t rc=0
  t="$(command -v timeout || command -v gtimeout)" || { git "$@"; return; }
  "$t" -k 5 "$secs" git "$@" || rc=$?
  [[ "$rc" != 124 && "$rc" != 137 ]] || { echo "warn: git $* timed out after ${secs}s" >&2; return 124; }
  return "$rc"
}
