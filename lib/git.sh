#!/usr/bin/env bash
# nl_git <git args...>: git under a time limit, for the runner's read-only ref
# checks and network reads (show-ref, rev-parse, for-each-ref, fetch,
# ls-remote). A git.exe can wedge on Windows and never return, which once froze
# a whole overnight run for hours on a single show-ref. On timeout it warns on
# stderr and returns 124, which callers read like any other failed check.
#
# NL_GIT_TIMEOUT sets the limit in seconds (default 120). macOS has no `timeout`,
# so the perl it ships does the same job there. Not for commands that write (checkout, pull, push, commit, branch -D):
# killing one mid-write can leave a lock file behind.
nl_perl_timeout() {
  # Its own process group, so git's children are stopped with it.
  perl -e '
    my $secs = shift; my $pid = fork;
    if (!$pid) { setpgrp; exec @ARGV; exit 127 }
    $SIG{ALRM} = sub { kill "-TERM", $pid; sleep 1; kill "-KILL", $pid; exit 124 };
    alarm $secs; waitpid $pid, 0;
    exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
  ' "$@"
}
nl_git() {
  local secs="${NL_GIT_TIMEOUT:-120}" rc=0
  if command -v timeout >/dev/null; then timeout -k 5 "$secs" git "$@" || rc=$?
  elif command -v perl >/dev/null; then nl_perl_timeout "$secs" git "$@" || rc=$?
  else git "$@"; return
  fi
  [[ "$rc" != 124 && "$rc" != 137 ]] || { echo "warn: git $* timed out after ${secs}s" >&2; return 124; }
  return "$rc"
}
