#!/usr/bin/env bash
# usage: bash lib/sweep-stacks.sh <repo-path> [--keep <stack>]... [--tracker <dir>]
#
# The stack sweep for any task source, run by the housekeeping skill after it
# closes merged tasks. Local mode is lib/stack-notes.sh as is. GitHub and Linear
# export the tracker's stack notes first, keep every stack that still has an
# open nl:stack issue, and follow the sweep's output with what the caller needs:
#   notes <stack>: <tracker object>    for each finished stack, to retitle "[done]"
# A finished stack's GitHub milestone is closed here (Linear derives its own).
# Linear: this runs inside a session that has the MCP, so that session reads the tracker and passes what it found with --tracker <dir>:
#   open-stacks    every stack with an open nl:stack issue, one name per line
#                  (an empty file when there are none; required)
#   <stack>.md     the "Branch: ..." lines of that stack's notes document
#   <stack>.ref    document <id>, currently titled "<title>"
# If the tracker can't be read it exits 1 before sweeping, so a lookup failure
# never makes a stack look finished.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/paths.sh"
repo="$(nl_abspath "${1:?usage: sweep-stacks.sh <repo-path> [--keep <stack>]...}")" || exit 1
shift
tracker="" args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --tracker) tracker="$(nl_abspath "${2:?--tracker needs a dir}")" || { echo "error: no such dir: $2"; exit 1; }; shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
set -- ${args[@]+"${args[@]}"}
NL_CALLER_PWD="${NL_CALLER_PWD:-$PWD}"
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
source lib/jq.sh
source lib/task-source.sh

load_task_source "$repo" || exit 1
[[ "$TASK_SOURCE" != local ]] || exec bash lib/stack-notes.sh "$repo" "$@"

if [[ -n "$tracker" ]]; then
  notes="$tracker"
  open="$(tr -d '\r' < "$notes/open-stacks")" || { echo "error: $notes/open-stacks is missing, nothing swept"; exit 1; }
elif [[ "$TASK_SOURCE" == linear ]]; then
  echo "needs --tracker: read the open stacks and stack notes over the MCP and pass them. Nothing swept"; exit 1
else
  notes="$(mktemp -d)" || exit 1
  trap 'rm -rf "$notes"' EXIT
  ts_stack_notes_export "$repo" "$notes" || { echo "error: can't read the tracker's stack notes, nothing swept"; exit 1; }
  open="$(ts_open_stacks "$repo")" || { echo "error: can't list open stacks, nothing swept"; exit 1; }
fi
keep=()
while IFS= read -r stack; do [[ -n "$stack" ]] && keep+=(--keep "$stack"); done <<< "$open"

out="$(bash lib/stack-notes.sh "$repo" --remote "$notes" "$@" ${keep[@]+"${keep[@]}"})" || { printf '%s\n' "$out"; exit 1; }
printf '%s\n' "$out"
while IFS= read -r stack; do
  [[ -n "$stack" ]] || continue
  [[ ! -s "$notes/$stack.ref" ]] || echo "notes $stack: $(cat "$notes/$stack.ref")"
  ts_close_group "$repo" "$stack" 2>&1
done < <(sed -n 's/^finished //p' <<< "$out")
