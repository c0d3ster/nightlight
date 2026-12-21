#!/usr/bin/env bash
# usage: bash lib/pr-review.sh <command> <repo-path> [args]
#   list <repo> [--head-prefix <p>] [<pr>...]  open PRs in stack order, each with
#                                              its own commit range and whether
#                                              it's stale (JSON array)
#   feedback <repo> <pr> [--summary]           trusted review feedback not yet
#                                              handled (JSON)
#   checks <repo> <pr> [--wait <seconds>]      CI state of the PR's head (JSON)
#   reply <repo> <pr> <comment-id> <file>      replies in an inline review thread,
#                                              marking it handled
#   note <repo> <pr> <file> <id>...            one PR comment marking review and
#                                              PR-comment ids handled
#   restack <repo> <pr>                        rebases a stale PR onto its base and
#                                              every PR stacked on it onto its parent
#   merge <repo> <pr>                          rebase-merges the PR, then retargets
#                                              and restacks every PR stacked on it
#   task-prs <repo> [<id>...]                  tasks with an open or merged
#                                              overnight PR (JSON: id, state, pr,
#                                              url, merged_at), all or just these
#
# /nightlight:review-prs runs its GitHub and git plumbing through here. "Own
# commit range": a stacked PR's diff against its base is only its own work, but once a parent
# was rebase-merged without a restack, the child's branch still carries the
# parent's old commits, and GitHub shows them in its diff. `git cherry` finds
# those (their patches are already on the base): such a PR is stale, and
# restacking it onto own_base's replacement makes its diff exactly its own work.
#
# Handled feedback is tracked on GitHub itself, through the marker the reply and
# note commands append, so a second run skips what the first one answered.
# DRY_RUN=1 prints GitHub writes and pushes instead of running them.

set -u
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/github.sh"

MARK='<!-- nightlight-review'
# Review bots whose comments count as feedback (humans count by repo role).
REVIEW_BOTS="${NIGHTLIGHT_REVIEW_BOTS:-coderabbitai[bot] copilot-pull-request-reviewer[bot] Copilot github-advanced-security[bot] sourcery-ai[bot] greptile-apps[bot] cursor[bot] claude[bot]}"

die() { echo "error: $*" >&2; exit "${2:-1}"; }
num() { [[ "$1" =~ ^[0-9]+$ ]] || die "not a number: $1" 2; }

# own <repo> <base-ref> <head-ref>: {own_base, own_commits, upstream_commits,
# mixed}. upstream_commits are commits whose patch is already on the base.
# mixed means one sits after one of the PR's own, so the range falls back to the
# merge base (a rebase from there still drops the upstream patches).
own() {
  local r="$1" b="$2" h="$3" mb line first="" plus=0 minus=0 mixed=false base
  git -C "$r" rev-parse -q --verify "$h^{commit}" >/dev/null \
    || { jq -cn '{own_base: null, own_commits: 0, upstream_commits: 0, mixed: false, error: "head branch not on origin"}'; return; }
  mb="$(git -C "$r" merge-base "$b" "$h" 2>/dev/null)" \
    || { jq -cn '{own_base: null, own_commits: 0, upstream_commits: 0, mixed: false, error: "no merge base with the base branch"}'; return; }
  while read -r line; do
    case "$line" in
      '+ '*) plus=$((plus+1)); [[ -z "$first" ]] && first="${line#+ }" ;;
      '- '*) minus=$((minus+1)); [[ -n "$first" ]] && mixed=true ;;
    esac
  done < <(git -C "$r" cherry "$b" "$h" "$mb")
  if [[ "$mixed" == true ]]; then base="$mb"
  elif [[ -n "$first" ]]; then base="$(git -C "$r" rev-parse "$first^")"
  else base="$(git -C "$r" rev-parse "$h")"
  fi
  jq -cn --arg b "$base" --argjson n "$plus" --argjson u "$minus" --argjson m "$mixed" \
    '{own_base: $b, own_commits: $n, upstream_commits: $u, mixed: $m}'
}

# open_prs <slug>: every open PR, trimmed to what stacking needs.
open_prs() {
  gh_paged "repos/$1/pulls?state=open&per_page=100" \
    '{number, title, draft, url: .html_url, author: .user.login, head: .head.ref, head_sha: .head.sha, base: .base.ref,
      fork: (.head.repo.full_name != .base.repo.full_name), needs_human: ((.body // "") | test("NEEDS HUMAN"))}'
}

cmd_list() {
  local repo="$1" prefix="" slug prs ordered pr own_json extra='[]'; shift
  local -a want=()
  while (($#)); do
    case "$1" in
      --head-prefix) prefix="${2:?--head-prefix needs a value}"; shift 2 ;;
      *) num "$1"; want+=("$1"); shift ;;
    esac
  done
  slug="$(gh_slug "$repo")" || exit 1
  git -C "$repo" fetch -q --prune origin || die "git fetch failed in $repo"
  prs="$(open_prs "$slug")" || exit 1
  # parent: the open PR whose head is this one's base. Walk roots by number,
  # children right after their parent, so each stack is contiguous.
  ordered="$(jq -c --arg p "$prefix" --argjson want "$(printf '%s\n' "${want[@]}" | jq -sc 'map(select(. != null))')" '
    (map(select(.fork | not) | {key: .head, value: .number}) | from_entries) as $byhead
    | map(. + {parent: $byhead[.base]}) as $prs
    | def visit($n; $d; $r):
        ($prs[] | select(.number == $n) | . + {depth: $d, stack_root: $r,
          children: [$prs[] | select(.parent == $n) | .number] | sort}),
        ($prs | map(select(.parent == $n)) | sort_by(.number)[] | visit(.number; $d + 1; $r));
      [$prs | map(select(.parent == null)) | sort_by(.number)[] | visit(.number; 0; .number)]
    | map(select(($want | length == 0) or (.number as $n | $want | index($n))))
    | map(select(.head | startswith($p)))' <<< "$prs")" || die "can't order the PR list"
  while read -r pr; do
    [[ -n "$pr" ]] || continue
    own_json="$(own "$repo" "origin/$(jq -r .base <<< "$pr")" "origin/$(jq -r .head <<< "$pr")")"
    # JSON goes in on stdin, never as arguments: Windows caps a command line at 32 KB.
    extra="$(printf '%s\n%s\n%s\n' "$extra" "$own_json" "$(jq .number <<< "$pr")" | jq -sc '.[0] + [.[1] + {number: .[2]}]')"
  done < <(jq -c '.[] | select(.fork | not)' <<< "$ordered" | tr -d '\r')
  # stale: GitHub's diff would show commits that are already on the base.
  printf '%s\n%s\n' "$ordered" "$extra" | jq -s '.[1] as $extra | .[0]
    | map(.number as $n | . + (($extra | map(select(.number == $n)) | first) // {own_base: null})
    | .stale = ((.upstream_commits // 0) > 0 or (.mixed // false)))'
}

cmd_feedback() {
  local repo="$1" pr="$2" summary="${3:-}" slug inline reviews comments
  num "$pr"; slug="$(gh_slug "$repo")" || exit 1
  inline="$(gh_paged "repos/$slug/pulls/$pr/comments?per_page=100" \
    '{id, reply_to: .in_reply_to_id, author: .user.login, bot: (.user.type == "Bot"), assoc: .author_association,
      path, line: (.line // .original_line), outdated: (.position == null), body, url: .html_url}')" || exit 1
  reviews="$(gh_paged "repos/$slug/pulls/$pr/reviews?per_page=100" \
    '{id, author: .user.login, bot: (.user.type == "Bot"), assoc: .author_association, state, body: (.body // ""), url: .html_url}')" || exit 1
  comments="$(gh_paged "repos/$slug/issues/$pr/comments?per_page=100" \
    '{id, author: .user.login, bot: (.user.type == "Bot"), assoc: .author_association, body: (.body // ""), url: .html_url}')" || exit 1
  # On stdin, not as arguments: a PR's comments easily pass Windows' 32 KB command line.
  printf '%s\n%s\n%s\n' "$inline" "$reviews" "$comments" | jq -s \
    --arg mark "$MARK" --arg bots "$REVIEW_BOTS" --arg summary "$summary" --argjson pr "$pr" '
    . as [$inline, $reviews, $comments]
    | ($bots | split(" ")) as $bots
    | def ours: .body | contains($mark);
      def trusted: (.assoc | IN("OWNER", "MEMBER", "COLLABORATOR")) or (.bot and (.author | IN($bots[])));
      ([$comments[] | select(ours) | .body | scan("nightlight-review handled: ([0-9 ]+)") | .[0] | split(" ")[]
        | select(. != "") | tonumber]) as $noted
    | ([$inline[] | select(.reply_to != null and ours) | .reply_to]) as $replied
    | def handled: (.id | IN(($noted + $replied)[])) or (.body | test("Addressed in commit"));
      def keep: select((ours | not) and (handled | not) and (.body | length > 0));
      [$inline[] | select(.reply_to == null) | keep] as $roots
    | {threads: [$roots[] | select(trusted) | . as $r
         | . + {replies: [$inline[] | select(.reply_to == $r.id and (ours | not)) | {author, body}]}
         | del(.reply_to, .bot, .assoc)],
       reviews: [$reviews[] | keep | select(trusted) | del(.bot, .assoc)],
       comments: [$comments[] | keep | select(trusted)
         | select((.bot and (.body | test("auto-generated comment"))) | not) | del(.bot, .assoc)],
       ignored: ([$roots[], ($reviews[] | keep), ($comments[] | keep)] | map(select(trusted | not) | .author) | unique)}
    | if $summary == "--summary"
      then {pr: $pr, threads: (.threads | length), reviews: (.reviews | length), comments: (.comments | length), ignored}
      else {pr: $pr} + . end'
}

# check_state <slug> <sha>: {state, failing, pending} over check runs (latest
# per name) and commit statuses. state is none when the commit has neither.
check_state() {
  local runs statuses
  runs="$(gh api --paginate "repos/$1/commits/$2/check-runs?per_page=100" \
    --jq '.check_runs[] | {id, name, state: (if .status != "completed" then "pending"
      elif (.conclusion | IN("success", "neutral", "skipped")) then "success" else "failure" end)}')" || return 1
  statuses="$(gh api "repos/$1/commits/$2/status" --jq '.statuses[] | {name: .context, state}')" || return 1
  jq -sc '
    (map(select(.id != null)) | group_by(.name) | map(max_by(.id))) + map(select(.id == null))
    | map(.state |= (if . == "error" then "failure" else . end))
    | {state: (if length == 0 then "none" elif any(.state == "failure") then "failure"
               elif any(.state == "pending") then "pending" else "success" end),
       failing: [.[] | select(.state == "failure") | .name],
       pending: [.[] | select(.state == "pending") | .name]}' <<< "$runs"$'\n'"$statuses"
}

cmd_checks() {
  local repo="$1" pr="$2" wait=0 slug info sha state start; shift 2
  [[ "${1:-}" == --wait ]] && { wait="${2:?--wait needs seconds}"; num "$wait"; }
  num "$pr"; slug="$(gh_slug "$repo")" || exit 1
  start="$(date +%s)"
  while :; do
    info="$(gh api "repos/$slug/pulls/$pr" --jq '{sha: .head.sha, mergeable, mergeable_state}')" || exit 1
    sha="$(jq -r .sha <<< "$info")"
    state="$(check_state "$slug" "$sha")" || exit 1
    [[ "$(jq -r .state <<< "$state")" == pending && $(( $(date +%s) - start )) -lt "$wait" ]] || break
    sleep 30
  done
  jq -n --argjson pr "$pr" --argjson i "$info" --argjson s "$state" '{pr: $pr} + $i + $s'
}

cmd_reply() {
  local repo="$1" pr="$2" id="$3" file="$4" slug
  num "$pr"; num "$id"; [[ -f "$file" ]] || die "no such file: $file" 2
  slug="$(gh_slug "$repo")" || exit 1
  gh_write -X POST "repos/$slug/pulls/$pr/comments/$id/replies" \
    -f body="$(cat "$file")"$'\n\n'"$MARK -->" --jq .html_url
}

cmd_note() {
  local repo="$1" pr="$2" file="$3" slug id; shift 3
  num "$pr"; [[ -f "$file" ]] || die "no such file: $file" 2
  (($#)) || die "note needs at least one handled id" 2
  for id in "$@"; do num "$id"; done
  slug="$(gh_slug "$repo")" || exit 1
  gh_write -X POST "repos/$slug/issues/$pr/comments" \
    -f body="$(cat "$file")"$'\n\n'"$MARK handled: $* -->" --jq .html_url
}


# Restacking state: ORDER is a branch and every open PR stacked on it, parents
# before children. TIP holds each one's origin tip before anything moves: the
# tips are the cut points, which works whether a parent was rebased, merged, or
# only had commits appended.
# PARENT and NUMBER, like TIP, run parallel to ORDER (bash 3.2 has no maps).
ORDER=() PARENT=() NUMBER=() TIP=()
# at <branch>: sets I to its index in ORDER.
at() { for I in "${!ORDER[@]}"; do [[ "${ORDER[I]}" != "$1" ]] || return 0; done; die "$1 is not in this stack"; }

# clean_and_fetch <repo>: the restack checks branches out, so the tree must be clean.
clean_and_fetch() {
  [[ -z "$(git -C "$1" status --porcelain --untracked-files=no)" ]] || die "$1 has uncommitted changes; commit or stash them first"
  git -C "$1" fetch -q --prune origin || die "git fetch failed in $1"
}

# pr_info <repo> <slug> <pr>: "<head> <sha> <base>" of an open, same-repo PR
# whose head origin has.
pr_info() {
  local info head sha
  info="$(gh api "repos/$2/pulls/$3" --jq '{state, head: .head.ref, sha: .head.sha, base: .base.ref,
    fork: (.head.repo.full_name != .base.repo.full_name)}')" || exit 1
  [[ "$(jq -r .state <<< "$info")" == open ]] || die "#$3 is not open"
  [[ "$(jq -r .fork <<< "$info")" == false ]] || die "#$3 is from a fork; handle it on GitHub"
  head="$(jq -r .head <<< "$info")" sha="$(jq -r .sha <<< "$info")"
  [[ "$(git -C "$1" rev-parse -q --verify "origin/$head")" == "$sha" ]] || die "origin/$head is not #$3's head $sha; fetch and retry"
  printf '%s %s %s\n' "$head" "$sha" "$(jq -r .base <<< "$info")"
}

# collect <repo> <slug> <branch>: fills ORDER, PARENT, NUMBER and TIP. A local
# copy of a branch above that differs from origin would be clobbered: refuse.
collect() {
  local repo="$1" open h n d i; local -a queue=("$3")
  open="$(open_prs "$2")" || exit 1
  ORDER=("$3"); TIP[0]="$(git -C "$repo" rev-parse -q --verify "origin/$3")" || die "origin/$3 is missing"
  while ((${#queue[@]})); do
    h="${queue[0]}"; queue=("${queue[@]:1}")
    while read -r n d; do
      [[ -n "$n" ]] || continue
      i=${#ORDER[@]}; ORDER+=("$d"); PARENT[i]="$h"; NUMBER[i]="$n"; queue+=("$d")
      TIP[i]="$(git -C "$repo" rev-parse -q --verify "origin/$d")" || die "origin/$d is missing; fetch and retry"
      local_matches "$repo" "$d"
    done < <(jq -r --arg h "$h" '[.[] | select(.base == $h and (.fork | not))] | sort_by(.number)[] | "\(.number) \(.head)"' <<< "$open" | tr -d '\r')
  done
}

local_matches() {
  git -C "$1" rev-parse -q --verify "refs/heads/$2" >/dev/null || return 0
  [[ "$(git -C "$1" rev-parse "refs/heads/$2")" == "$(git -C "$1" rev-parse "origin/$2")" ]] \
    || die "local $2 differs from origin/$2; push or reset it first"
}

# rebase_push <repo> <branch> <onto> <cut>: replays <cut>..origin/<branch> onto
# <onto> and pushes it with a lease on the tip it had.
rebase_push() {
  local repo="$1" b="$2" onto="$3" cut="$4" label I; at "$b"; label="#${NUMBER[I]:-?} ($b)"
  if [[ "${DRY_RUN:-}" == 1 ]]; then echo "DRY_RUN: restack $label onto $onto" >&2; return 0; fi
  git -C "$repo" checkout -q -B "$b" "origin/$b" || die "couldn't check out $b"
  git -C "$repo" rebase -q --onto "$onto" "$cut" "$b" \
    || die "restacking $b onto $onto hit a conflict; the rebase is still in progress in $repo, and the branches above it are not restacked yet" 3
  git -C "$repo" push -q --force-with-lease="$b:${TIP[I]}" origin "$b" || die "couldn't push the restacked $b"
  echo "restacked $label onto $onto"
}

# restack_above <repo> <onto>: every branch in ORDER after the first moves onto
# its restacked parent, the first one's children onto <onto>.
restack_above() {
  local i p I
  for ((i = 1; i < ${#ORDER[@]}; i++)); do
    p="${PARENT[i]}"; at "$p"
    if [[ "$I" == 0 ]]; then rebase_push "$1" "${ORDER[i]}" "$2" "${TIP[0]}"
    else rebase_push "$1" "${ORDER[i]}" "$p" "${TIP[I]}"; fi
  done
}

# restore <repo> <orig> <base> [gone]: back on the starting branch, or on the
# base (pulled) when that was <gone>. <gone>'s local copy goes once every commit
# of it is on the base.
restore() {
  local repo="$1" orig="$2" base="$3" gone="${4:-}"
  [[ "${DRY_RUN:-}" == 1 ]] && return 0
  if [[ -n "$orig" && "$orig" != "$gone" ]] && git -C "$repo" rev-parse -q --verify "refs/heads/$orig" >/dev/null; then
    git -C "$repo" checkout -q "$orig"
  else
    git -C "$repo" checkout -q "$base" && git -C "$repo" pull -q --ff-only origin "$base" \
      || echo "warning: couldn't fast-forward local $base" >&2
  fi
  [[ -n "$gone" ]] || return 0
  if git -C "$repo" rev-parse -q --verify "refs/heads/$gone" >/dev/null && [[ "$(git -C "$repo" branch --show-current)" != "$gone" ]] \
    && ! git -C "$repo" cherry "origin/$base" "$gone" | grep -q '^+'; then
    git -C "$repo" branch -q -D "$gone" && echo "deleted local $gone"
  fi
}

cmd_restack() {
  local repo="$1" pr="$2" slug head sha base o orig
  num "$pr"; slug="$(gh_slug "$repo")" || exit 1
  clean_and_fetch "$repo"
  read -r head sha base <<< "$(pr_info "$repo" "$slug" "$pr")" && [[ -n "$head" ]] || exit 1
  o="$(own "$repo" "origin/$base" "origin/$head")"
  if [[ "$(jq '.upstream_commits > 0 or .mixed' <<< "$o")" != true ]]; then
    echo "#$pr ($head) is not stale; nothing to restack"; return 0
  fi
  collect "$repo" "$slug" "$head"; local_matches "$repo" "$head"; NUMBER[0]="$pr"
  orig="$(git -C "$repo" branch --show-current)"
  rebase_push "$repo" "$head" "origin/$base" "$(jq -r .own_base <<< "$o")"
  if [[ "${DRY_RUN:-}" == 1 ]]; then restack_above "$repo" "origin/$head"; else restack_above "$repo" "$head"; fi
  restore "$repo" "$orig" "$base"
}

cmd_merge() {
  local repo="$1" pr="$2" slug head sha base i orig
  num "$pr"; slug="$(gh_slug "$repo")" || exit 1
  clean_and_fetch "$repo"
  read -r head sha base <<< "$(pr_info "$repo" "$slug" "$pr")" && [[ -n "$head" ]] || exit 1
  collect "$repo" "$slug" "$head"

  gh_write -X PUT "repos/$slug/pulls/$pr/merge" -f merge_method=rebase -f sha="$sha" >/dev/null || exit 1
  echo "merged #$pr ($head) into $base with rebase"
  # Retarget before the branch delete: deleting it closes PRs still based on it.
  for ((i = 1; i < ${#ORDER[@]}; i++)); do
    [[ "${PARENT[i]}" == "$head" ]] || continue
    gh_write -X PATCH "repos/$slug/pulls/${NUMBER[i]}" -f base="$base" >/dev/null \
      || die "couldn't retarget #${NUMBER[i]} to $base; $head was not deleted and nothing was restacked"
    echo "retargeted #${NUMBER[i]} to $base"
  done
  gh_delete_branch "$repo" "$head" || true

  [[ "${DRY_RUN:-}" == 1 ]] || git -C "$repo" fetch -q --prune origin || die "git fetch failed in $repo"
  orig="$(git -C "$repo" branch --show-current)"
  restack_above "$repo" "origin/$base"
  restore "$repo" "$orig" "$base" "$head"
}

# Where each task's overnight PR stands, read from overnight/* branch names: open
# when any of its PRs is open (its work isn't finished), else merged with the
# newest merged one. A task whose PRs were all closed unmerged is left out.
# Local tasks are -t<n>- and GitHub issues -i<n>-, never mixed, since an old task
# number can belong to an unrelated issue; Linear ids can't collide, so both count.
cmd_task_prs() {
  local repo="$1" slug source=local prs meta="$1/docs/nightlight-meta.json"; shift
  if [[ -f "$meta" ]]; then
    source="$(jq -r '.taskSource // "local"' < "$meta" | tr -d '\r')"
    [[ -n "$source" ]] || die "can't read $meta"
  fi
  slug="$(gh_slug "$repo")" || exit 1
  prs="$(gh_paged "repos/$slug/pulls?state=all&per_page=100" \
    '{number, state, merged_at, url: .html_url, head: .head.ref}')" || exit 1
  jq --arg source "$source" --arg ids "$*" '
    ($ids | ascii_upcase | split(" ") | map(ltrimstr("#") | select(. != ""))) as $want
    | ({local: "t(?<id>[0-9]+)", github: "i(?<id>[0-9]+)"}[$source] // "[it](?<id>[a-z][a-z0-9]*-[0-9]+)") as $id
    | [.[] | . + (.head | capture("^overnight/[0-9]{4}-[0-9]{2}-[0-9]{2}/r[0-9]+-[0-9]+-" + $id + "-"; "i"))
        | .id |= ascii_upcase]
    | map(select(.id as $i | ($want | length == 0) or ($want | index($i))))
    | group_by(.id)
    | map((map(select(.state == "open")) | max_by(.number)) // (map(select(.merged_at)) | max_by(.merged_at))
        | select(.) | {id, state: (if .merged_at then "merged" else "open" end), pr: .number, url, merged_at})' <<< "$prs"
}

cmd="${1:-}"; shift || true
case "$cmd" in
  list) (($# >= 1)) || die "usage: pr-review.sh list <repo> [--head-prefix <p>] [<pr>...]" 2; cmd_list "$@" ;;
  feedback) (($# >= 2)) || die "usage: pr-review.sh feedback <repo> <pr> [--summary]" 2; cmd_feedback "$@" ;;
  checks) (($# >= 2)) || die "usage: pr-review.sh checks <repo> <pr> [--wait <seconds>]" 2; cmd_checks "$@" ;;
  reply) (($# == 4)) || die "usage: pr-review.sh reply <repo> <pr> <comment-id> <body-file>" 2; cmd_reply "$@" ;;
  note) (($# >= 4)) || die "usage: pr-review.sh note <repo> <pr> <body-file> <id>..." 2; cmd_note "$@" ;;
  restack) (($# == 2)) || die "usage: pr-review.sh restack <repo> <pr>" 2; cmd_restack "$@" ;;
  merge) (($# == 2)) || die "usage: pr-review.sh merge <repo> <pr>" 2; cmd_merge "$@" ;;
  task-prs) (($# >= 1)) || die "usage: pr-review.sh task-prs <repo> [<id>...]" 2; cmd_task_prs "$@" ;;
  *) die "usage: pr-review.sh list|feedback|checks|reply|note|restack|merge|task-prs <repo-path> ..." 2 ;;
esac
