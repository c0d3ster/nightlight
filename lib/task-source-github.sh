#!/usr/bin/env bash
# GitHub Issues task source: tasks are open issues carrying an nl:* section
# label. Sourced by overnight.sh's run_repo(); see docs/prd/task-sources.md
# ("GitHub") for the design and the ts_* contract in "Switch and contract".

# Every GitHub call is REST (lib/github.sh): GraphQL is blocked in cloud sessions.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/github.sh"

# --stop-after compares ids numerically; issue numbers are plain integers.
TS_NUMERIC_IDS=1

# One query per run: ts_is_eligible fetches and caches the merged, filtered,
# dispatch-ordered issue list here; ts_list_tasks reads the same file.
TS_GH_CACHE=""

# Label names, overridable via the labels block in nightlight-meta.json.
ts_gh_label() {
  local key="$1" default="$2"
  jq -r --arg k "$key" --arg d "$default" '.[$k] // $d' <<< "${TS_LABELS_JSON:-{\}}"
}

# Creates the nl:* labels the repo lacks (GitHub rejects labels that don't exist):
# the canonical set from the labels config (sections, blocked, needs-human,
# overnight, discovered, stack-notes) plus any extra names in $2... (e.g.
# nl:stack:<name>, nl:decision, nl:priority:high). Idempotent: lists once, creates
# only the missing names, tolerates "already exists". Prints "created <name>".
ts_gh_ensure_labels() {
  local repo_path="$1"; shift
  ts_gh_resolve_repo "$repo_path" || return 1
  local have err name rc=0
  have="$(gh_paged "repos/$TS_GITHUB_REPO/labels?per_page=100" '{name}' 2>&1)" \
    || { ts_gh_explain "listing labels failed" "$have"; return 1; }
  have="$(jq -r '.[].name' <<< "$have")"
  for name in "$(ts_gh_label agentReady nl:agent-ready)" "$(ts_gh_label verify nl:verify)" "$(ts_gh_label research nl:research)" \
    "$(ts_gh_label blocked nl:blocked)" "$(ts_gh_label needsHuman nl:needs-human)" "$(ts_gh_label overnight nl:overnight)" \
    "$(ts_gh_label discovered nl:discovered)" "$(ts_gh_label stackNotes nl:stack-notes)" "$@"; do
    [[ -n "$name" ]] || continue
    grep -qixF -- "$name" <<< "$have" && continue
    have="$have"$'\n'"$name"
    # A random color, as gh's label command picks. Both streams are captured:
    # gh api prints GitHub's error body (code "already_exists") on stdout.
    if err="$(gh_write -X POST "repos/$TS_GITHUB_REPO/labels" -f name="$name" \
      -f color="$(printf '%06x' $(( (RANDOM << 9 ^ RANDOM) & 0xffffff )))" 2>&1)"; then
      [[ "${DRY_RUN:-}" == 1 ]] && printf '%s\n' "$err" >&2
      echo "created $name"
    elif ! grep -qiE 'already.exists' <<< "$err"; then
      ts_gh_explain "creating label $name failed" "$err"; rc=1
    fi
  done
  return $rc
}

# Prints a one-line error naming the repo and classifying gh's stderr ($2) as
# an auth, repo or network failure, followed by gh's own message.
ts_gh_explain() {
  local what="$1" err="$2" kind="gh failed"
  if grep -qiE 'gh auth login|not logged in|authentication|bad credentials|HTTP 401|GH_TOKEN' <<< "$err"; then
    kind="authentication failed (run gh auth login or set GH_TOKEN)"
  elif grep -qiE 'could not resolve host|no such host|dial tcp|timed out|timeout|connection (refused|reset)|network is unreachable|error connecting' <<< "$err"; then
    kind="network error"
  elif grep -qiE 'could not resolve to a repository|HTTP 404|not found' <<< "$err"; then
    kind="repo not found or no access (check github.repo in docs/nightlight-meta.json)"
  fi
  echo "error: GitHub ${TS_GITHUB_REPO:-<unresolved repo>}: $what: $kind: ${err//$'
'/ }" >&2
}

# Sets TS_GITHUB_REPO to github.repo, else the target repo's origin.
ts_gh_resolve_repo() {
  [[ -n "$TS_GITHUB_REPO" ]] && return 0
  local out
  if out="$(gh_slug "$1" 2>&1)"; then TS_GITHUB_REPO="$out"; return 0; fi
  ts_gh_explain "can't resolve the repo from origin (or set github.repo in docs/nightlight-meta.json)" "$out"
  return 1
}

# Fetches open issues (raw REST objects) for each section label once, merges, drops blocked and
# needs-human, and orders them: issue number within a stack, priority label
# between groups (a non-solo stack is one group ranked by its best member, each
# solo task its own group; high first, unlabeled next, low last; ties by lowest
# issue number). Inherited stacks resolve in number order before regrouping.
# No-op if already cached this run.
ts_gh_fetch() {
  local repo_path="$1"
  [[ -n "$TS_GH_CACHE" && -f "$TS_GH_CACHE" ]] && return 0
  ts_gh_resolve_repo "$repo_path" || return 1
  local sections=("$(ts_gh_label agentReady nl:agent-ready)" "$(ts_gh_label verify nl:verify)" "$(ts_gh_label research nl:research)")
  local blocked needs_human stack_prefix prio_high prio_low
  prio_high="$(ts_gh_label priorityHigh nl:priority:high)"
  prio_low="$(ts_gh_label priorityLow nl:priority:low)"
  blocked="$(ts_gh_label blocked nl:blocked)"
  needs_human="$(ts_gh_label needsHuman nl:needs-human)"
  stack_prefix="$(ts_gh_label stackPrefix nl:stack:)"

  local raw; raw="$(mktemp)"
  local label
  for label in "${sections[@]}"; do
    gh_issues "$TS_GITHUB_REPO" open "$label" >> "$raw" \
      || { echo "error: listing issues failed for label $label" >&2; rm -f "$raw"; return 1; }
  done

  TS_GH_CACHE="$(mktemp)"
  jq -s --arg b "$blocked" --arg n "$needs_human" --arg p "$stack_prefix" --arg ph "$prio_high" --arg pl "$prio_low" '
    add
    | unique_by(.number)
    | map(select(([.labels[].name] | index($b) | not) and ([.labels[].name] | index($n) | not)))
    | map(. + {stack: ([.labels[].name | select(startswith($p)) | ltrimstr($p)] | first // null)})
    | sort_by(.number)
    | reduce .[] as $i ({prev: "solo", out: []};
        ($i.stack // .prev) as $s | .prev = $s | .out += [$i + {stack: $s}])
    | .out
    | map(. + {gk: (if .stack == "solo" then "solo:\(.number)" else .stack end),
               rank: (([.labels[].name] | if index($ph) then 0 elif index($pl) then 2 else 1 end))})
    | (group_by(.gk) | map({key: .[0].gk, value: {rank: (map(.rank) | min), first: (map(.number) | min)}}) | from_entries) as $g
    | sort_by([$g[.gk].rank, $g[.gk].first, .number])
  ' < "$raw" > "$TS_GH_CACHE" || { rm -f "$raw" "$TS_GH_CACHE"; TS_GH_CACHE=""; return 1; }
  rm -f "$raw"
}

# Any open dispatchable work? Prints nothing; exit status is the answer: 0
# eligible, 1 nothing to do, 2 the lookup failed (error already on stderr). Also
# primes the cache ts_list_tasks reads.
# Open Discovered issues also count, so a repo holding only those still reaches
# planning. They stay out of ts_gh_fetch's cache: ts_list_tasks reads it, and
# Discovered items must never be dispatched.
ts_is_eligible() {
  ts_gh_fetch "$1" || return 2
  jq -e 'length > 0' < "$TS_GH_CACHE" >/dev/null && return 0
  local n; n="$(ts_discovered_count "$1")" || return 2
  [[ "$n" -gt 0 ]]
}

# Prints the number of open Discovered issues; on a gh failure prints 0, reports
# the error on stderr and returns 1.
ts_discovered_count() {
  local out err; err="$(mktemp)"
  ts_gh_resolve_repo "$1" || { rm -f "$err"; echo 0; return 1; }
  if out="$(gh_issues "$TS_GITHUB_REPO" open "$(ts_gh_label discovered nl:discovered)" 2>"$err")"; then
    rm -f "$err"; jq length <<< "$out"; return 0
  fi
  ts_gh_explain "listing issues failed for the discovered label" "$(cat "$err")"
  rm -f "$err"; echo 0; return 1
}

# Writes one synthesized block file per issue under $2 (clearing anything
# already there) and prints "<number>\t<effective-stack>\t<blockfile>"
# lines in dispatch order (see ts_gh_fetch). Effective stack is the nl:stack:*
# label, else the previous task's stack (solo if none yet), resolved in fetch.
# Only OWNER/MEMBER/COLLABORATOR comments make it into the block; the issue body
# is included as-is since the section label (which needs triage access to apply)
# is the gate. Comments are fetched here, one call per issue that has any (REST's
# comments count), so ts_is_eligible's fetch stays one call per label.
ts_list_tasks() {
  local repo_path="$1" outdir="$2"
  mkdir -p "$outdir"
  rm -f "$outdir"/*.task
  ts_gh_fetch "$repo_path" || return 1

  # Comments go to jq on stdin, after the cache: a long thread passed as an
  # argument would hit the kernel's per-argument size limit.
  local idx=0 num stack ncom file comments="$outdir/.comments.json"
  while IFS=$'\t' read -r num stack ncom; do
    num="${num%$'\r'}"; stack="${stack%$'\r'}"; ncom="${ncom%$'\r'}"
    idx=$((idx+1))
    file="$outdir/$(printf '%04d' "$idx")-$num.task"
    echo '[]' > "$comments"
    if [[ "$ncom" != 0 ]]; then
      gh_paged "repos/$TS_GITHUB_REPO/issues/$num/comments?per_page=100" > "$comments" \
        || { echo "error: reading comments of issue #$num failed" >&2; rm -f "$comments"; return 1; }
    fi
    cat "$TS_GH_CACHE" "$comments" | jq -rs --argjson n "$num" --arg s "$stack" '
      .[1] as $c | .[0][] | select(.number == $n)
      | "- [ ] #\(.number) [stack: \($s)] \(.title)\n\n\(.body // "")"
        + ([$c[]
            | select(.author_association == "OWNER" or .author_association == "MEMBER" or .author_association == "COLLABORATOR")
            | "\n\n### Comment by \(.user.login // "unknown")\n\n\(.body // "")"] | join(""))
    ' | tr -d '\r' > "$file"
    printf '%s\t%s\t%s\n' "$num" "$stack" "$file"
  done < <(jq -r '.[] | "\(.number)\t\(.stack)\t\(.comments // 0)"' < "$TS_GH_CACHE")
  rm -f "$comments"
}

# How this source writes a task id in the TASK_RESULT line the prompt asks for.
ts_task_result_label() {
  printf '%s' "#$1"
}

# Regex (ERE) matching this task's own TASK_RESULT line, anchored at line start.
ts_task_result_re() {
  local id="$1"
  printf '%s' "^TASK_RESULT: $(ts_task_result_label "$id") "
}

# Open and closed issues whose title or body match $2. Prints
# "<state>\t#<n>\t<title>", state being open or closed.
ts_find_related() {
  local repo_path="$1" query="$2"
  # Defuse GitHub search syntax: quotes, qualifier colons, leading "-" negation.
  # Keep "#" and "(" (migrate markers like "Migrated from TASKS.md #5 (").
  query="$(printf '%s' "$query" | tr -d '"' | tr ':' ' ' | tr -s '[:space:]' ' ' \
    | sed -E 's/(^| )-+/\1/g; s/^ +//; s/ +$//')"
  [[ -z "$query" ]] && return 0
  ts_gh_resolve_repo "$repo_path" || return 1
  gh api "search/issues?q=$(gh_uri "$query repo:$TS_GITHUB_REPO is:issue")&per_page=30" \
    --jq '.items[] | "\(.state)\t#\(.number)\t\(.title)"'
}

# Prints "<number> <state>" for the milestone titled $1 (any state), or nothing.
# Title equals the stack name.
ts_gh_milestone_lookup() {
  local title="$1"
  gh_paged "repos/$TS_GITHUB_REPO/milestones?state=all&per_page=100" '{number, state, title}' 2>/dev/null \
    | jq -r --arg t "$title" '.[] | select(.title == $t) | "\(.number) \(.state)"' | head -n1
}

# Ensures an open milestone titled after stack $2 exists: creates it (with
# description $3) if missing, reopens it if closed. No-op for solo. Idempotent.
# The nl:stack label is authoritative for dispatch, so a gh failure warns and
# returns 0.
ts_ensure_group() {
  local repo_path="$1" stack="$2" desc="${3:-}"
  [[ -z "$stack" || "$stack" == "solo" ]] && return 0
  ts_gh_resolve_repo "$repo_path" || return 0
  local found num state
  found="$(ts_gh_milestone_lookup "$stack")"
  if [[ -z "$found" ]]; then
    gh_write -X POST "repos/$TS_GITHUB_REPO/milestones" -f title="$stack" -f description="$desc" >/dev/null \
      || echo "warning: couldn't create milestone \"$stack\"; continuing (the label is authoritative)" >&2
    return 0
  fi
  read -r num state <<< "$found"
  [[ "$state" == "open" ]] && return 0
  gh_write -X PATCH "repos/$TS_GITHUB_REPO/milestones/$num" -f state=open >/dev/null \
    || echo "warning: couldn't reopen milestone \"$stack\"; continuing (the label is authoritative)" >&2
  return 0
}

# Closes the milestone titled after stack $2. No-op for solo, a missing
# milestone, or one already closed. Idempotent; failures warn and return 0.
ts_close_group() {
  local repo_path="$1" stack="$2"
  [[ -z "$stack" || "$stack" == "solo" ]] && return 0
  ts_gh_resolve_repo "$repo_path" || return 0
  local found num state
  found="$(ts_gh_milestone_lookup "$stack")"
  [[ -z "$found" ]] && return 0
  read -r num state <<< "$found"
  [[ "$state" == "closed" ]] && return 0
  gh_write -X PATCH "repos/$TS_GITHUB_REPO/milestones/$num" -f state=closed >/dev/null \
    || echo "warning: couldn't close milestone \"$stack\"; continuing (the label is authoritative)" >&2
  return 0
}

# Names of the stacks with an open issue, one per line, blocked ones included.
ts_open_stacks() {
  local raw
  ts_gh_resolve_repo "$1" || return 1
  raw="$(gh_issues "$TS_GITHUB_REPO" open)" || return 1
  jq -r --arg p "$(ts_gh_label stackPrefix nl:stack:)" \
    '[.[].labels[].name | select(startswith($p)) | ltrimstr($p)] | unique[]' <<< "$raw" | tr -d '\r'
}

# ---- Stack notes held by the tracker (docs/prd/task-sources.md, "Housekeeping") ----
# One tracking issue per non-solo stack, titled "stack-notes: <stack>" and
# labelled nl:stack-notes (no section label, so it is never dispatched or
# counted). Each task appends its entry as one comment. A finished stack's issue
# is retitled "[done] stack-notes: <stack>" and stays open.

# Writes <dir>/<stack>.md (every comment body, oldest first, blank-line
# separated) and <dir>/<stack>.ref (one line naming the tracking issue) for each
# stack-notes issue, or just stack $3 when given. Writes nothing for a stack
# with no issue. Fails if gh does. Comments are fetched only for the stacks
# written, and only from issues that have any.
ts_stack_notes_export() {
  local repo_path="$1" dir="$2" only="${3:-}"
  ts_gh_resolve_repo "$repo_path" || return 1
  mkdir -p "$dir"
  local raw
  raw="$(gh_issues "$TS_GITHUB_REPO" all "$(ts_gh_label stackNotes nl:stack-notes)")" || return 1
  local stack num ncom title
  # One row per stack, its first issue in list order (newest first).
  while IFS=$'\t' read -r stack num ncom title; do
    [[ -n "$stack" && ( -z "$only" || "$stack" == "$only" ) ]] || continue
    if [[ "$ncom" == 0 ]]; then
      : > "$dir/$stack.md"
    else
      gh_paged "repos/$TS_GITHUB_REPO/issues/$num/comments?per_page=100" \
        | jq -r 'map(.body // "") | join("\n\n")' | tr -d '\r' > "$dir/$stack.md"
      [[ "${PIPESTATUS[0]}" == 0 ]] || return 1
    fi
    printf 'issue #%s, currently titled "%s"\n' "$num" "$title" > "$dir/$stack.ref"
  done < <(jq -r '
    map(select(.title | test("^([[]done[]] )?stack-notes: "))
      | . + {stack: (.title | sub("^[[]done[]] "; "") | sub("^stack-notes: "; ""))})
    | unique_by(.stack)[] | "\(.stack)\t\(.number)\t\(.comments // 0)\t\(.title)"' <<< "$raw" | tr -d '\r')
}

# Prompt text telling a task session how to write its stack-notes entry.
# $1 stack, $2 ref line from ts_stack_notes_export (empty: no issue yet).
ts_stack_notes_write_instructions() {
  local stack="$1" ref="${2:-}" label r="${TS_GITHUB_REPO:-<owner>/<repo>}"
  label="$(ts_gh_label stackNotes nl:stack-notes)"
  local comment="\`gh api -X POST repos/$r/issues/<number>/comments -F body=@<file> --jq .html_url\`"
  if [[ -z "$ref" ]]; then
    printf '%s' "Stack notes live in the tracker, not in a file. No tracking issue exists for this stack yet: create it with \`gh api -X POST repos/$r/issues -f title='stack-notes: $stack' -f 'labels[]=$label' -f body='Stack notes for $stack. One comment per task; do not edit.' --jq .number\` (the label already exists; give the issue no other labels), then post your entry as a comment with $comment."
    return 0
  fi
  printf '%s' "Stack notes live in the tracker, not in a file: the tracking issue is $ref. Post your entry as ONE new comment with $comment (never edit earlier comments). If its title starts with \"[done] \" (the stack was finished and is now resumed), also drop that prefix with \`gh api -X PATCH repos/$r/issues/<number> -f title='stack-notes: $stack'\`."
}

# Counts for stats.sh: prints "<overnight> <manual> <blocked>". overnight =
# closed issues labelled nl:overnight; manual = closed issues with a section
# label but no nl:overnight, minus ones closed as not planned (tidy's stale
# closes); blocked = open issues labelled nl:blocked.
ts_stats_counts() {
  local repo_path="$1"
  ts_gh_resolve_repo "$repo_path" || return 1
  local overnight_label blocked_label
  overnight_label="$(ts_gh_label overnight nl:overnight)"
  blocked_label="$(ts_gh_label blocked nl:blocked)"
  local closed="" label raw
  for label in "$(ts_gh_label agentReady nl:agent-ready)" "$(ts_gh_label verify nl:verify)" "$(ts_gh_label research nl:research)" "$overnight_label"; do
    raw="$(gh_issues "$TS_GITHUB_REPO" closed "$label")" || return 1
    closed="$closed$raw"
  done
  local blocked
  blocked="$(gh_issues "$TS_GITHUB_REPO" open "$blocked_label")" || return 1
  blocked="$(jq length <<< "$blocked")"
  jq -rs --arg o "$overnight_label" --argjson b "$blocked" '
    (add // []) | unique_by(.number) as $all
    | ($all | map(select([.labels[].name] | index($o))) | length) as $ov
    | ($all | map(select(([.labels[].name] | index($o) | not) and .state_reason != "not_planned")) | length) as $man
    | "\($ov) \($man) \($b)"' <<< "$closed"
}
