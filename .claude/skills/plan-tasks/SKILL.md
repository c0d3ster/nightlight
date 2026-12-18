---
name: plan-tasks
description: Plans and stack-annotates a target repo's TASKS.md. Use when starting a planning session to break down Agent-Ready tasks, assign [stack] annotations, and flag prerequisites before an overnight run. Run it only when the user asks to run it now, by name or in plain words, never when they only mention it, ask about it, or say to wait.
hooks:
  PreToolUse:
    - matcher: "Bash"
      hooks:
        - type: command
          if: "Bash(git *)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
        - type: command
          if: "Bash(gh *)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
        - type: command
          if: "Bash(rm *)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
    - matcher: "Read"
      hooks:
        - type: command
          if: "Read(//**/.env*)"
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
    - matcher: "mcp__[Ll]inear__delete_(comment|attachment|status_update|diff_comment)|mcp__[Pp]laywright__browser_(run_code_unsafe|file_upload)"
      hooks:
        - type: command
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/lib/guard.sh" || exit 2'
---

Wrap task numbers (`#<n>`) in backticks in issue bodies, comments, commit messages and PR text, so GitHub does not autolink them to an unrelated issue. The rest of the workflow rules are in `<nl>/rules/overnight.md`.

## Target repo

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. The target repo is, in order: the --add-dir repo if one is attached; else the repo the args name (a sibling checkout's name, or a path); else the current working directory's repo (`git rev-parse --show-toplevel`) when it is a git checkout other than `<nl>`; else list the git checkouts in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache), and ask me to pick (one or more; each counts as attached below). Resolve it to an absolute path. Run scripts from `<nl>` by absolute path, never relative to the cwd. GitHub calls are REST: copy the `gh api` commands below as written, and never use `gh issue`, `gh pr`, `gh label` or `gh repo`, which need GraphQL and fail in cloud sessions. `<owner/repo>` is `github.repo` from the repo's `docs/nightlight-meta.json` for issues when set, else `bash <nl>/lib/github.sh slug <repo-path>` (PRs always use the latter). A merge's branch delete can be refused in cloud sessions: `merge-pr.sh` then warns, and you say so in the summary and carry on.

Read the target repo's TASKS.md, CLAUDE.md, and docs/nightlight-meta.json (if present — `nextTaskNumber` is the next number to assign; treat a missing file as `nextTaskNumber: 1`).

## Multi-repo mode

More than one target repo attached (`plan.sh`'s no-arg mode passes one `--add-dir` per repo that has open, unchecked `TASKS.md` work): read TASKS.md/CLAUDE.md/docs/nightlight-meta.json for every attached repo, keeping each repo's state separate — `#<n>` numbering, `[stack]` names, and `nextTaskNumber` are all per-repo, never shared or cross-referenced across repos. Investigate (parallel) below dispatches across every attached repo's items in one combined batch; Synthesize then runs once per repo, in the order the repos were attached, each with its own approval, write, and finalize before moving to the next. One repo attached: today's flow, unchanged.

`## Discovered` holds raw, un-triaged candidates (no `#<n>`, no `[stack]`) — they're in scope below alongside native Agent-Ready/Verify/Research/Decisions items, for every attached repo.

## Task source mode

Per attached repo, read `taskSource` from its `docs/nightlight-meta.json` (missing file or field = `local`). Run `source <nl>/lib/task-source.sh && load_task_source <repo>` (it sets `TASK_SOURCE` and loads the `ts_*` functions); a load error means skip that repo and say why. Modes are per repo, so one session can mix them.

- `local`: everything in this file applies exactly as written.
- `github` (remote): the tracker replaces TASKS.md and `nightlight-meta.json`'s numbering. Never read, edit, or commit TASKS.md or open a chore PR for this repo. Deltas, applied where the named step appears below:
  - Items: the open issues labeled `nl:discovered` (`gh api --paginate 'repos/<owner/repo>/issues?state=open&labels=nl:discovered&per_page=100' --jq '.[] | select(.pull_request | not) | {number, title, body, labels: [.labels[].name]}'`), plus any open `nl:*`-sectioned issues I name. `nl:decision` issues are listed for visibility but human-only: never triaged, investigated, or dispatched. An item's text is the issue title and body, its id is the issue number.
  - Investigate: unchanged. The prompt is the issue's text and number plus the repo path; the agent needs no source-specific logic.
  - Synthesize step 2 (assign `#<n>`): skipped, the issue number is the id. Stack names are still per repo.
  - Synthesize write: after approval, run `bash <nl>/lib/ensure-labels.sh <target-repo-path> nl:stack:<name>...` (one extra arg per stack label, using the repo's stack prefix; creates whatever is missing, safe to repeat), then apply labels with one PATCH per issue: `gh api -X PATCH repos/<owner/repo>/issues/<n> -f 'labels[]=<section>' -f 'labels[]=nl:stack:<name>' --jq .html_url`. `labels[]` on a PATCH replaces the whole set, so also resend every current label you keep (from the listing) and leave out `nl:discovered` (labels come from the repo's `labels` block, defaults `nl:agent-ready`/`nl:verify`/`nl:research`/`nl:decision`, stack prefix `nl:stack:`). Breakdowns overwrite the issue body in that same PATCH (`-F body=@<file>`), not a comment. Position: issue number is the order, so skip the position question.
  - Milestones: for each non-solo stack, run `source <nl>/lib/task-source.sh && load_task_source <repo> && ts_ensure_group <repo> <stack> "<description>"` (description from the planning synthesis; creates or reopens the milestone titled with the stack name, warns and continues on failure), then add `-F milestone=<number>` to that issue's PATCH, the number from `gh api 'repos/<owner/repo>/milestones?state=all&per_page=100' --jq '.[] | select(.title == "<stack>") | .number'`. `solo` gets none; the `nl:stack:<name>` label stays authoritative for dispatch.
  - Finalize: skipped entirely. The write landed on approval; report the issue URLs instead.
- `linear` (remote): same as `github` (never touch TASKS.md, no chore PR, Finalize skipped, no position question), except the tracker is the repo's Linear team (`linear.teamId`) and every read and write goes through the Linear MCP tools, never `gh api` issue or label calls. Deltas:
  - Items: the team's open issues labeled `nl:discovered` (`list_issues` filtered by team and label), plus any open `nl:*`-sectioned issues I name. `nl:decision` issues are listed for visibility but human-only: never triaged, investigated, or dispatched. An item's id is the Linear identifier (`ENG-142`); there is no `#<n>` to assign.
  - Synthesize write: after approval, create any missing section or `nl:stack:<name>` label (`list_issue_labels`, then `create_issue_label`), then `save_issue` with the new label set. `save_issue` replaces the whole label list, so read the issue's current labels first, resend the ones you keep, add the section and stack labels, and drop `nl:discovered`. Breakdowns overwrite the issue description via the same `save_issue` call (keep the original intent, add acceptance criteria, and put agent-only detail in a collapsible "Agent notes" section), not a comment.
  - Milestones (non-solo stacks only; `solo` gets none, the `nl:stack:<name>` label stays authoritative for dispatch): a stack is a Linear project milestone, and milestones only exist inside a Project (a PRD in the repo's team). There is no stored stack-to-project map. For each stack, find its milestone by name with `list_projects` (`includeMilestones: true`, filtered by team). Found in exactly one Project: use that Project and milestone. Found in several Projects: warn and skip the stack, never guess. Not found: when the stack's items carry a `PRD:` line, default to the Project named after that PRD's title (its `# PRD: <Title>` heading), looked up by name with `list_projects` and proposed for creation if missing. Otherwise ask which existing Project (PRD) the stack belongs to (look it up by name with `list_projects` first so nothing is duplicated) or offer to create one. No Project chosen: skip the stack with a warning. List "will create Linear Project X and milestone Y" in the approval proposal, and create nothing until approved. After approval, `save_project` (only if new; needs `name` and `addTeams: [<team>]`), `save_milestone` (`project`, `name` = the stack name, `description` from the synthesis), then pass `project` and `milestone` in each issue's `save_issue` call. A failed call warns and continues. Only `/nightlight:plan-tasks` creates Projects or milestones; overnight runs and housekeeping only read.
  - Dedupe actions: "reopen" is `save_issue` to an unstarted status (`list_issue_statuses` for the team's names), "link as follow-up" is `save_comment` on the related issue; the code check is the same `nightlight:task-scout` verify mode.

## Dedupe (every mode)

Before Investigate, for each Discovered item run `ts_find_related <repo> "<short distinctive phrase from the item>"` (output: state, id, title or file:line). Local matches by fixed string, so keep the phrase short. Ignore a match that is the item itself. For matches that look implemented, confirm with a cheap code check: dispatch `nightlight:task-scout` in verify mode (prompt: the item text, the related items with ids and states, and the repo path), in parallel with the other lookups. Then show every match in the proposal with its id, state (open, closed, archived, or looks implemented) and a one-line reason, and ask per match: skip the item, reopen the closed one, link the item to it as a follow-up, or create it anyway. Never drop an item silently. Items with no matches proceed as normal.

## Investigate (parallel)

Every unchecked item across every attached repo (including Discovered ones) gets its own investigation — dispatch one `nightlight:task-investigator` agent per item, all as parallel foreground tool calls in a single message, regardless of which repo it belongs to. Never investigate items one at a time in the main thread; that's the slow path this phase replaces. If there are more than ~8 items total, dispatch in batches of that size rather than serially one-by-one.

Each dispatch is self-contained (the agent has no memory of this session): its prompt is just the item's exact text and its repo's absolute path. The agent file defines the standing instructions and the four-part report (section, breakdown, prerequisites, touch-points); never implement.

## Synthesize

Once every dispatched investigation has returned, process repos one at a time, in the order they were attached (single-repo mode: just the one). For each repo:

1. Cross-reference reported touch-points and dependencies across that repo's items only — stacks and numbering never cross repos: share `[stack: <name>]`, in execution order, if they depend on each other or touch the same files; independent items get `[stack: solo]`. When in doubt, stack. An item carrying a `Proposed stack:` line (from `/nightlight:discover-tasks`, which I already approved) keeps that stack name and order by default; deviate only with a stated reason in the proposal. An item with an `Open decision:` line goes to Decisions unless I settle it at approval, in which case it becomes `Decided:`. An item whose `Depends on` names another repo's work (e.g. `c0d3ster 3a`) stays in Discovered (remote: keeps `nl:discovered`) with a `Waits on: <repo> <unit>` note, unless I say to plan it anyway; a task session can't wait on another repo. An item with a `PRD: docs/prd/<file> <unit>` line keeps it: at the end of its TASKS.md line as `(PRD: docs/prd/<file> <unit>)`, or as a line in the issue body, so task sessions can read that PRD section and `/nightlight:discover-tasks` can match it later.
2. Assign each item a stable `#<n>`, starting from that repo's own `nextTaskNumber` and incrementing per item, in write order.
3. Propose where each item lands in its target section's existing list — default to the bottom, but ask me explicitly where I want each one; I may want something worked first (e.g. a quick bug fix ahead of a bigger feature).

Present the full proposal for my approval BEFORE writing anything — triage decisions (for former Discovered items), breakdowns/numbers/stack tags, and proposed position per item. Show each item's full text exactly as it will be written (TASKS.md lines, or the whole issue body in remote modes), not a summary. Use the same terms everywhere: "stack" (never track or chain), `Decided:` and `Open decision:` (never gate). After I approve:

- Write the breakdowns, `#<n>` numbers, and `[stack]` tags into that repo's TASKS.md at the approved position — every checkbox line gets its number right after the checkbox, before the stack tag (e.g. `- [ ] #48 [stack: auth] Add rate limiting to login endpoint`).
- Remove triaged items from that repo's `## Discovered`.
- Update that repo's `docs/nightlight-meta.json`'s `nextTaskNumber` to one past the highest number assigned (create it with `nextTaskNumber`, `tasksCompleted: 0`, `tasksBlocked: 0` if missing). If it has no `testCommand`, run `bash <nl>/lib/test-cmd.sh <repo>` while synthesizing, show the result in the proposal as the repo's test command (or the one its CLAUDE.md names, if that differs), and write the approved command as `"testCommand"`. Nothing found writes nothing: overnight then detects it at run time.

Then immediately run Finalize (below) for that repo before starting the next repo's Synthesize.

## Finalize

Uncommitted content in the target repo's working tree is dangerous — lost work, or silently swept into unrelated commits. Don't leave the TASKS.md/nightlight-meta.json edits uncommitted. Once written, for this repo:

1. Confirm planning is done and I want these changes committed + PR'd. Don't proceed without an explicit yes.
2. Resolve the default branch: `git -C <repo> symbolic-ref --quiet --short refs/remotes/origin/HEAD` (strip `origin/`), falling back to local `main` then `master` — same resolution `overnight.sh`'s `default_branch()` uses.
3. Target repo's current branch (`git -C <repo> branch --show-current`) doesn't match that default? STOP — don't branch, commit, or PR. Tell me which branch it's actually on and that the changes are staying uncommitted; committing here would silently fold them into unrelated in-progress work. I'll switch branches or handle it myself, then re-run finalize.
4. Matches: pull latest, branch off it as `chore/tasks-plan-<YYYY-MM-DD>` (append `-2`, `-3`... if taken locally or on the remote).
5. Stage only TASKS.md and `docs/nightlight-meta.json`. Never `git add -A`; the working tree may hold unrelated uncommitted work that isn't yours to commit.
6. Commit as `chore(tasks): number and stack N task(s)`, body listing the task numbers and stack names assigned.
7. Push, open a PR (`gh api -X POST repos/<owner/repo>/pulls -f head=<branch> -f base=<default> -f title='<title>' -F body=@<file> --jq .html_url`) targeting the default branch — title matches the commit, body summarizes the assignments.
8. Report the PR URL.
9. Merge it: `bash <nl>/lib/merge-pr.sh <repo> <branch-name>` (a rebase merge, then a best-effort branch delete), using the exact branch name from step 4 (not a PR number — the script only merges `chore/tasks-plan-*` branches, and that's what the scoped permission matches against). This is safe specifically because the breakdown/numbering/stacking going in was already explicitly approved by me in Synthesize — the merge completes something already signed off on, it doesn't approve anything new.
10. Merge command fails (e.g. branch protection requires a review)? Report the failure plainly and leave the PR open. Don't retry, don't force, don't fall back to raw `git merge` — that stays denied regardless.
11. Merge succeeds: `git -C <repo> checkout` the default branch and pull latest, so the working tree's TASKS.md reflects the merge before this repo's finalize is done — that's what lets a later `overnight.sh` run see the numbering/stacking without anyone merging by hand.

Do not implement any code in this session.
