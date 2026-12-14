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
test_times_out() {
  mkdir -p "$TMP/bin"; printf '#!/usr/bin/env bash\nsleep 30\n' > "$TMP/bin/git"; chmod +x "$TMP/bin/git"
  local rc=0 start=$SECONDS
  PATH="$TMP/bin:$PATH" NL_GIT_TIMEOUT=1 nl_git show-ref --verify --quiet refs/heads/x 2>"$TMP/err" || rc=$?
  eq "$rc" 124 "timeout exit code"
  (( SECONDS - start < 10 )) || fail "took $((SECONDS - start))s"
  has "$(cat "$TMP/err")" "warn: git show-ref --verify --quiet refs/heads/x timed out after 1s"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
