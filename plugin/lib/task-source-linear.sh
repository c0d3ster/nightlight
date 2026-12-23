#!/usr/bin/env bash
# Linear task source: tasks are open issues on one team carrying an nl:* section
# label. Sourced by overnight.sh's run_repo(); see docs/prd/task-sources.md
# ("Linear") for the design and the ts_* contract in "Switch and contract". Needs
# TS_LINEAR_TEAM_ID (team key like ENG, or a team UUID), set by load_task_source.
# Everything goes through the user's Linear MCP login (lib/linear-mcp.sh).

# Ids are Linear identifiers (ENG-142), so --stop-after is rejected.
TS_NUMERIC_IDS=0

# One read per run: ts_linear_fetch writes this file and everything else about
# the team's issues reads it. {complete, states: [{id, name}], issues:
# [{id, identifier, title, description, createdAt, priority (0 none, 1 urgent ..
# 4 low), state: {name, type}, labels: [name], comments: [{author, body}]}]}, with
# every open issue that carries a section label, Discovered included.
TS_LINEAR_SNAPSHOT=""

# Label names, overridable via the labels block in nightlight-meta.json.
ts_linear_label() {
  local key="$1" default="$2"
  jq -r --arg k "$key" --arg d "$default" '.[$k] // $d' <<< "${TS_LABELS_JSON:-{\}}"
}

# The dispatchable section labels as a JSON array, plus $1 when given.
ts_linear_sections() {
  jq -cn --arg a "$(ts_linear_label agentReady nl:agent-ready)" --arg v "$(ts_linear_label verify nl:verify)" \
    --arg r "$(ts_linear_label research nl:research)" --arg x "${1:-}" '[$a, $v, $r, $x] | map(select(. != ""))'
}

# Fails, naming the check, unless stdin is a complete snapshot. Runs before
# anything reads one, so a bad read never dispatches a task.
ts_linear_check_snapshot() {
  local why
  # Slurped, so an empty file is caught too.
  why="$(jq -rs '
    def check(cond; msg): if cond then empty else msg end;
    def str: type == "string" and length > 0;
    if length != 1 or (.[0] | type) != "object" then "not a snapshot" else .[0] |
    [check(.complete == true; "complete is not true, so a page may be missing"),
     check(.states | type == "array" and all(.[]; (.id | str) and (.name | str)); "states"),
     check(.issues | type == "array"; "issues is not a list"),
     (.issues | arrays[] | (.identifier // "an issue" | tostring) as $i |
       check(.identifier | type == "string" and test("^[A-Za-z0-9]+-[0-9]+$"); "\($i): identifier"),
       check(.id | str; "\($i): id"), check(.title | str; "\($i): title"),
       check(.description == null or (.description | type == "string"); "\($i): description"),
       check(.createdAt | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T"); "\($i): createdAt"),
       check(.priority | type == "number"; "\($i): priority"),
       check(.state | type == "object" and (.name | str) and (.type | str); "\($i): state"),
       check(.labels | type == "array" and all(.[]; str); "\($i): labels"),
       check(.comments | type == "array"; "\($i): comments")),
     check((.issues | arrays | map(.identifier)) as $a | ($a | length) == ($a | unique | length); "an issue is listed twice")
    ] | first // empty end' 2>/dev/null)" || why="not valid JSON"
  [[ -z "$why" ]] || { echo "error: the Linear task list failed its check: $why" >&2; return 1; }
}

# Writes and checks this run's snapshot. No-op if already done.
ts_linear_fetch() {
  [[ -n "$TS_LINEAR_SNAPSHOT" && -f "$TS_LINEAR_SNAPSHOT" ]] && return 0
  local labels file
  labels="$(ts_linear_sections "$(ts_linear_label discovered nl:discovered)")" || return 1
  file="$(mktemp)" || return 1
  nl_linear_fetch_issues "$TS_LINEAR_TEAM_ID" "$labels" > "$file" && ts_linear_check_snapshot < "$file" || { rm -f "$file"; return 1; }
  TS_LINEAR_SNAPSHOT="$file"
}

# The snapshot's dispatchable issues as a JSON array: drops blocked, needs-human
# and Discovered-only ones, and orders the rest by creation time within a stack
# and Linear priority between stacks and solo tasks (a stack takes its best
# member's priority, unprioritized last, ties by creation time).
ts_linear_ordered() {
  jq -c --argjson s "$(ts_linear_sections)" --arg b "$(ts_linear_label blocked nl:blocked)" \
    --arg n "$(ts_linear_label needsHuman nl:needs-human)" --arg p "$(ts_linear_label stackPrefix nl:stack:)" '
    .issues
    | map(select((.labels | any(.[]; . as $l | $s | index($l))) and (.labels | index($b) | not) and (.labels | index($n) | not)))
    | map(. + {stack: ([.labels[] | select(startswith($p)) | ltrimstr($p)] | first // null)})
    | sort_by(.createdAt)
    # Resolve inherited stacks in creation order, before any regrouping.
    | reduce .[] as $i ({prev: "solo", out: []};
        ($i.stack // .prev) as $s | .prev = $s | .out += [$i + {stack: $s}])
    | .out
    # Priority orders whole groups, never tasks inside a stack: each non-solo
    # stack is one group ranked by its best member, each solo task its own group.
    # Linear priority is 1 urgent .. 4 low, 0 none; none ranks last.
    | map(. + {gk: (if .stack == "solo" then "solo:" + .identifier else .stack end),
               rank: (if .priority == 0 then 5 else .priority end)})
    | (group_by(.gk) | map({key: .[0].gk, value: {rank: (map(.rank) | min), first: (map(.createdAt) | min)}}) | from_entries) as $g
    | sort_by([$g[.gk].rank, $g[.gk].first, .createdAt])
  ' < "$TS_LINEAR_SNAPSHOT"
}

# Any open dispatchable work? Prints nothing; exit status is the answer: 0
# eligible, 1 nothing to do, 2 the lookup failed (error already on stderr). Also
# takes the snapshot ts_list_tasks reads.
# Open Discovered issues also count, so a repo holding only those still reaches
# planning. They are never dispatched.
ts_is_eligible() {
  ts_linear_fetch || return 2
  ts_linear_ordered | jq -e 'length > 0' >/dev/null && return 0
  local n; n="$(ts_discovered_count "$1")" || return 2
  [[ "$n" -gt 0 ]]
}

# Prints the number of open Discovered issues; if the read fails prints 0,
# reports the error on stderr and returns 1.
ts_discovered_count() {
  ts_linear_fetch || { echo 0; return 1; }
  jq --arg l "$(ts_linear_label discovered nl:discovered)" '[.issues[] | select(.labels | index($l))] | length' < "$TS_LINEAR_SNAPSHOT"
}

# Writes one synthesized block file per issue under $2 (clearing anything
# already there) and prints "<identifier>\t<effective-stack>\t<blockfile>"
# lines in dispatch order (see ts_linear_ordered). Effective stack is the
# nl:stack:* label, else the previous task's stack in creation order (solo if
# none yet). Comments come from workspace users.
ts_list_tasks() {
  local outdir="$2"
  mkdir -p "$outdir"
  rm -f "$outdir"/*.task
  ts_linear_fetch || return 1
  local ordered; ordered="$(ts_linear_ordered)" || return 1

  local idx=0 prev_stack="" id stack file
  while IFS=$'\t' read -r id stack; do
    id="${id%$'\r'}"; stack="${stack%$'\r'}"
    [[ "$stack" == "null" || -z "$stack" ]] && stack="${prev_stack:-solo}"
    prev_stack="$stack"
    idx=$((idx+1))
    file="$outdir/$(printf '%04d' "$idx")-$id.task"
    jq -r --arg id "$id" --arg s "$stack" '
      .[] | select(.identifier == $id)
      | "- [ ] \(.identifier) [stack: \($s)] \(.title)\n\n\(.description // "")"
        + ([.comments[]
            | "\n\n### Comment by \(.author // "unknown")\n\n\(.body // "")"] | join(""))
    ' <<< "$ordered" | tr -d '\r' > "$file"
    printf '%s\t%s\t%s\n' "$id" "$stack" "$file"
  done < <(jq -r '.[] | "\(.identifier)\t\(.stack // "")"' <<< "$ordered")
}

# How this source writes a task id in the TASK_RESULT line: the bare identifier.
ts_task_result_label() {
  printf '%s' "$1"
}

# Regex (ERE) matching this task's own TASK_RESULT line, anchored at line start.
ts_task_result_re() {
  local id="$1"
  printf '%s' "^TASK_RESULT: $(ts_task_result_label "$id") "
}

# ---- Issue status (linear.statuses in nightlight-meta.json) ----
# Four phases, each a status name or null (leave the issue alone): queued
# (default null), started ("In Progress"), review ("In Review"), done ("Done").
# queued and started are written here by the runner; review and done by the
# housekeeping prompt. Dispatch never reads status beyond completed/canceled.

# Name configured for phase $1, empty when null or unset-with-null-default.
ts_linear_status_for() {
  local phase="$1" default='null'
  case "$phase" in started) default='"In Progress"' ;; review) default='"In Review"' ;; done) default='"Done"' ;; esac
  jq -r --arg k "$phase" --argjson d "$default" '(if has($k) then .[$k] else $d end) // empty' <<< "${TS_LINEAR_STATUSES_JSON:-{\}}"
}

# Prints the team's status id for name $1 (case-insensitive), nothing if the
# team has none.
ts_linear_state_id() {
  ts_linear_fetch || return 1
  jq -r --arg n "$1" '.states | map(select(.name | ascii_downcase == ($n | ascii_downcase))) | first.id // empty' < "$TS_LINEAR_SNAPSHOT" | tr -d '\r'
}

# Prints the status issue $1 should get for phase $2, nothing when the phase is
# null, the issue isn't in the snapshot or it already has that status.
ts_linear_target() {
  local target; target="$(ts_linear_status_for "$2")"
  [[ -z "$target" ]] || jq -r --arg i "$1" --arg t "$target" \
    '.issues[] | select(.identifier == $i) | select(.state.name != $t) | $t' < "$TS_LINEAR_SNAPSHOT" | tr -d '\r'
}

# Records issue $2's move to status $3 in ledger file $1, a JSON object
# {"<id>": {"original": <status before nightlight touched it>, "set": <status>}}.
# An existing entry keeps its original, so a crashed run's issue is not
# recorded as "In Progress" the next time around. Housekeeping restores
# leftovers from the ledger, only while the issue still has the "set" status, so
# an entry for a move that failed does nothing.
ts_linear_record() {
  local ledger="$1" tmp
  mkdir -p "$(dirname "$ledger")"
  [[ -s "$ledger" ]] || echo '{}' > "$ledger"
  tmp="$(mktemp)"
  jq --arg i "$2" --arg t "$3" --arg o "$(jq -r --arg i "$2" '.issues[] | select(.identifier == $i) | .state.name' < "$TS_LINEAR_SNAPSHOT" | tr -d '\r')" \
    '.[$i] = ((.[$i] // {original: $o}) + {set: $t})' < "$ledger" > "$tmp" && mv "$tmp" "$ledger" || rm -f "$tmp"
}

# Notes in the snapshot that issue $1 now has status $2.
ts_linear_moved() {
  local tmp; tmp="$(mktemp)"
  jq -c --arg i "$1" --arg t "$2" '(.issues[] | select(.identifier == $i) | .state.name) = $t' < "$TS_LINEAR_SNAPSHOT" > "$tmp" \
    && mv "$tmp" "$TS_LINEAR_SNAPSHOT" || rm -f "$tmp"
}

# Records issue $2's move to phase $3's status in ledger $1 (no-op when there is
# nothing to change). The task session makes the move (ts_linear_started_prompt).
# A status the team lacks warns and skips (the MCP cannot create statuses).
ts_linear_move() {
  local ledger="$1" id="$2" target
  target="$(ts_linear_target "$id" "$3")"
  [[ -n "$target" ]] || return 0
  [[ -n "$(ts_linear_state_id "$target")" ]] || { echo "warn: team $TS_LINEAR_TEAM_ID has no status named \"$target\", leaving $id as is" >&2; return 0; }
  ts_linear_record "$ledger" "$id" "$target"
  ts_linear_moved "$id" "$target"
}

# Moves every issue given after ledger $1 to the queued status, in one short
# MCP session. Each is recorded first: a move the session made but didn't get to report can still be restored.
ts_linear_queue() {
  local ledger="$1" id target name="" state uuids=() ids=() moved i; shift
  for id; do
    target="$(ts_linear_target "$id" queued)"
    [[ -z "$target" ]] || { name="$target"; ids+=("$id"); }
  done
  [[ ${#ids[@]} -gt 0 ]] || return 0
  state="$(ts_linear_state_id "$name")"
  [[ -n "$state" ]] || { echo "warn: team $TS_LINEAR_TEAM_ID has no status named \"$name\", queueing nothing" >&2; return 0; }
  for id in "${ids[@]}"; do
    uuids+=("$(jq -r --arg i "$id" '.issues[] | select(.identifier == $i) | .id' < "$TS_LINEAR_SNAPSHOT" | tr -d '\r')")
    ts_linear_record "$ledger" "$id" "$name"
  done
  moved="$(nl_linear_set_states "$state" "${uuids[@]}" | tr -d '\r')"
  for i in "${!ids[@]}"; do
    if grep -qxF -- "${uuids[i]}" <<< "$moved"; then ts_linear_moved "${ids[i]}" "$name"
    else echo "warn: couldn't move ${ids[i]} to \"$name\"" >&2; fi
  done
}

# Prompt text telling task $1's session to set the started status itself.
# Nothing when there is nothing to change.
# Call it before ts_linear_move, which marks the issue as moved.
ts_linear_started_prompt() {
  local target state uuid
  target="$(ts_linear_target "$1" started)"; [[ -n "$target" ]] || return 0
  state="$(ts_linear_state_id "$target")"; [[ -n "$state" ]] || return 0
  uuid="$(jq -r --arg i "$1" '.issues[] | select(.identifier == $i) | .id' < "$TS_LINEAR_SNAPSHOT" | tr -d '\r')"
  printf '%s' "Before anything else, move the issue to \"$target\" with one UpdateIssue call, exactly {\"issue\": {\"id\": \"$uuid\"}, \"state\": {\"id\": \"$state\"}}. If that fails, carry on with the task and say so in your TASK_RESULT note. That call is the only change you make to the issue."
}

# Drops ledger entries whose issue is no longer in a runner-set status
# (queued, started or review names): housekeeping or a person already moved it.
# An issue the snapshot doesn't have is closed or no longer a task.
ts_linear_ledger_prune() {
  local ledger="$1" id cur
  [[ -s "$ledger" ]] || return 0
  local sets; sets="$(jq -cn --arg a "$(ts_linear_status_for queued)" --arg b "$(ts_linear_status_for started)" \
    --arg c "$(ts_linear_status_for review)" '[$a, $b, $c] | map(select(. != ""))')"
  while IFS= read -r id; do
    id="${id%$'\r'}"
    cur="$(jq -r --arg i "$id" '[.issues[] | select(.identifier == $i) | .state.name][0] // "(closed)"' < "$TS_LINEAR_SNAPSHOT" | tr -d '\r')"
    jq -e --arg c "$cur" 'index($c)' <<< "$sets" >/dev/null && continue
    local tmp; tmp="$(mktemp)"
    jq --arg i "$id" 'del(.[$i])' < "$ledger" > "$tmp" && mv "$tmp" "$ledger" || rm -f "$tmp"
  done < <(jq -r 'keys[]' < "$ledger")
}

# Optional grouping hooks (docs/prd/task-sources.md, "Linear"). A Linear
# milestone lives inside a Project and is created only by /nightlight:plan-tasks
# through the MCP tools (CreateProject, CreateProjectMilestone, UpdateIssue), so the shell side
# has nothing to do: both stay no-ops, and callers need no declare -F guard.
# A milestone has no state parameter, so Linear derives its
# completed or open status from its issues; there is nothing to close or reopen.
ts_ensure_group() { return 0; }
ts_close_group() { return 0; }

# ---- Stack notes held by the tracker (docs/prd/task-sources.md, "Housekeeping") ----
# One Linear document per non-solo stack, titled "stack-notes: <stack>", attached
# to the stack's project (found through its milestone, see /nightlight:plan-tasks)
# or, with no project, to the team. Each task appends its entry with one
# UpdateDocument patch. A finished stack's document is retitled
# "[done] stack-notes: <stack>". Writes stay in the claude -p subprocess (MCP).
# Never cached: a task needs the entry the one before it wrote this same run.

# Writes <dir>/<stack>.md (the document content) and <dir>/<stack>.ref (one line
# naming the document) for each stack-notes document of this team, or just stack
# $3 when given. Documents of other teams are ignored (matched through the
# document's team or its project's teams). Fails if they can't all be read.
ts_stack_notes_export() {
  local dir="$2" only="${3:-}" notes stack row
  mkdir -p "$dir"
  notes="$(nl_linear_fetch_notes "$TS_LINEAR_TEAM_ID" "$only")" || return 1
  # Rows: stack, tab, base64 of the document JSON (content has newlines).
  while IFS=$'\t' read -r stack row; do
    stack="${stack%$'\r'}"
    [[ -n "$stack" ]] || continue
    printf '%s' "$row" | base64 -d | jq -r '.content // ""' | tr -d '\r' > "$dir/$stack.md"
    printf '%s' "$row" | base64 -d | jq -r '"document \(.id), currently titled \"\(.title)\""' > "$dir/$stack.ref"
  done < <(jq -r '.[] | "\(.stack)\t\(@json | @base64)"' <<< "$notes")
}

# Prompt text telling a task session how to write its stack-notes entry.
# $1 stack, $2 ref line from ts_stack_notes_export (empty: no document yet).
ts_stack_notes_write_instructions() {
  local stack="$1" ref="${2:-}"
  if [[ -z "$ref" ]]; then
    printf '%s' "Stack notes live in the tracker, not in a file. No notes document exists for this stack yet: find the stack's Linear Project through its milestone (ListProjects for team $TS_LINEAR_TEAM_ID with each project's milestones, the milestone named \"$stack\") and create the document with CreateDocument (title \"stack-notes: $stack\", parent that Project, content your entry). If the stack has no Project or milestone, attach it to the team instead (parent Team $TS_LINEAR_TEAM_ID), and never create a Project yourself."
    return 0
  fi
  printf '%s' "Stack notes live in the tracker, not in a file: the notes are $ref. Add your entry with ONE UpdateDocument call on that id: read the document's last lines with RetrieveEntities, then send one content operation of type \"patch\" that adds a blank line and your entry after the last line (never \"replace\", never edit earlier content). If its title starts with \"[done] \" (the stack was finished and is now resumed), also pass title \"stack-notes: $stack\" in that same call."
}

# Counts for stats.sh: prints "<overnight> <manual> <blocked>". overnight =
# completed issues labelled nl:overnight; manual = completed issues with a
# section label but no nl:overnight; blocked = open issues labelled nl:blocked.
ts_stats_counts() {
  nl_linear_fetch_counts "$TS_LINEAR_TEAM_ID" "$(ts_linear_sections)" "$(ts_linear_label overnight nl:overnight)" "$(ts_linear_label blocked nl:blocked)"
}
