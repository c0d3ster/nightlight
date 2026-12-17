#!/usr/bin/env bash
# lib/git.sh: nl_git passes git's output and exit code through, and gives up on
# a git that never returns.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/git.sh"

test_passes_through() {
  local c; c="$(make_repo acme/app)"
  eq "$(nl_git -C "$c" rev-parse --abbrev-ref HEAD)" "main" "stdout"
  local rc=0; nl_git -C "$c" rev-parse --verify --quiet refs/heads/nope || rc=$?
  eq "$rc" 1 "git's own exit code"
}
# What macOS uses, tested wherever perl is.
test_perl_timeout() {
  command -v perl >/dev/null || return 0
  local rc=0 start=$SECONDS
  eq "$(nl_perl_timeout 5 bash -c 'echo out; exit 3'; echo "rc $?")" $'out\nrc 3' "output and exit code pass through"
  nl_perl_timeout 1 bash -c 'sleep 30; true' || rc=$?
  eq "$rc" 124 "timeout exit code"
  (( SECONDS - start < 10 )) || fail "took $((SECONDS - start))s"
}
test_perl_forwards_signal() {
  command -v perl >/dev/null || return 0
  case "$OSTYPE" in msys*|cygwin*) return 0 ;; esac # no process-group signals there; macOS is the target
  printf '#!/usr/bin/env bash\necho $$ > "$1"\nsleep 30\n' > "$TMP/child.sh"; chmod +x "$TMP/child.sh"
  # Signal the whole group, as Ctrl+C and lib/detach.sh's kill do. The wrapper
  # survives TERM (a trap, reset on exec) so perl's own status lands in a file.
  local i p
  set -m
  NL="$NL" TMP="$TMP" bash -c 'trap : TERM; source "$NL/lib/git.sh"; nl_perl_timeout 60 bash "$TMP/child.sh" "$TMP/pid"; echo $? > "$TMP/rc"' &
  p=$!
  set +m
  for i in 1 2 3 4 5 6 7 8 9 10; do [[ -s "$TMP/pid" ]] && break; sleep 0.5; done
  kill -TERM -- "-$p"
  for i in 1 2 3 4 5 6 7 8 9 10; do [[ -s "$TMP/rc" ]] && break; sleep 0.5; done
  wait "$p" 2>/dev/null
  eq "$(cat "$TMP/rc")" 143 "exit 128+TERM"
  for i in 1 2 3 4 5 6; do kill -0 "$(cat "$TMP/pid")" 2>/dev/null || break; sleep 0.5; done
  kill -0 "$(cat "$TMP/pid")" 2>/dev/null && { kill -KILL "$(cat "$TMP/pid")"; fail "child survived the signal"; }
  return 0
}
test_perl_path_fails_fast_on_prompts() {
  command -v perl >/dev/null || return 0
  mkdir -p "$TMP/bin"; printf '#!/usr/bin/env bash\n[[ "$1" == config ]] && exit 1\necho "$GIT_TERMINAL_PROMPT|${GIT_SSH_COMMAND:-}"\n' > "$TMP/bin/git"; chmod +x "$TMP/bin/git"
  # Hide `timeout` so nl_git takes the perl path.
  timeout() { return 127; }; command() { [[ "$1 $2" == "-v timeout" ]] && return 1; builtin command "$@"; }
  eq "$(PATH="$TMP/bin:$PATH" nl_git x)" "0|ssh -o BatchMode=yes" "default"
  eq "$(GIT_SSH_COMMAND=mine PATH="$TMP/bin:$PATH" nl_git x)" "0|mine" "user's ssh command kept"
  unset -f command timeout
}
test_times_out() {
  mkdir -p "$TMP/bin"; printf '#!/usr/bin/env bash\n[[ "$1" == config ]] && exit 1\nsleep 30\n' > "$TMP/bin/git"; chmod +x "$TMP/bin/git"
  local rc=0 start=$SECONDS
  PATH="$TMP/bin:$PATH" NL_GIT_TIMEOUT=1 nl_git show-ref --verify --quiet refs/heads/x 2>"$TMP/err" || rc=$?
  eq "$rc" 124 "timeout exit code"
  (( SECONDS - start < 10 )) || fail "took $((SECONDS - start))s"
  has "$(cat "$TMP/err")" "warn: git show-ref --verify --quiet refs/heads/x timed out after 1s"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
