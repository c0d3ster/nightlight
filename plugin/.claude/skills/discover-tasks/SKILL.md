---
name: discover-tasks
description: Finds work nobody has written down in a target repo (its memory, README claims, TODOs, skipped tests, plan or research docs, and gaps in its PRDs) and proposes additions to its TASKS.md § Discovered, or to the PRD they belong to. Also finishes draft PRDs with you. A finished PRD doesn't need it, since /nightlight:plan-tasks reads those itself. Use when looking for new work, when a draft PRD needs finishing, or when task ideas have accumulated in the repo's memory.
disable-model-invocation: true
---

Wrap task numbers (`#<n>`) in backticks in issue bodies, comments, commit messages and PR text, so GitHub does not autolink them to an unrelated issue. The rest of the workflow rules are in `<nl>/rules/overnight.md`.

## Target repo

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. The target repo is, in order: the --add-dir repo if one is attached; else the repo the args name (a sibling checkout's name, or a path); else the current working directory's repo (`git rev-parse --show-toplevel`) when it is a git checkout other than `<nl>`; else list the git checkouts in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache), and ask me to pick (one or more; each counts as attached below). Resolve it to an absolute path. Run scripts from `<nl>` by absolute path, never relative to the cwd. GitHub calls are REST: copy the `gh api` commands below as written, and never use `gh issue`, `gh pr`, `gh label` or `gh repo`, which need GraphQL and fail in cloud sessions. `<owner/repo>` is `github.repo` from the repo's `docs/nightlight-meta.json` for issues when set, else `bash <nl>/lib/github.sh slug <repo-path>` (PRs always use the latter). A merge's branch delete can be refused in cloud sessions: `merge-pr.sh` then warns, and you say so in the summary and carry on.

Sources are the repo's memory (Phases 1 and 2) and a deep scan of its docs, PRDs, README and code (Phase 2b). A PRD's existing units are never candidates: `/nightlight:plan-tasks` turns those into tasks directly. What discover does with PRDs is find work they missed, and finish the ones still in `draft`, which plan-tasks skips.

## Multi-repo mode

Determine this from the attached directories, never by assumption:

- One attached directory with a `.git` at its own root: it's a single target repo. Phases 1–4 below apply directly, exactly as written.
- Several attached directories that are git checkouts (what `discover.sh` attaches with no repo named), or one attached folder without a `.git` whose immediate subdirectories are checkouts: the repo set is those checkouts. Run this flow instead of a single Phases 1–4 pass:
  1. Announce: "Found N repo(s)." and list their folder names.
  2. Dispatch one `general-purpose` agent per repo for Phases 1 and 2 (memory, including the Dedupe lookups) and one `nightlight:task-scout` agent per repo for Phase 2b (subagents generally cannot spawn subagents, so dispatch `nightlight:task-scout` directly from here). All in a single message, foreground, batched in groups of ~8 if there are more than that, each told its one repo's absolute path and `<nl>`. Each reports candidates only, in the candidate shape below — report only, never ask, never write.
  3. Once every dispatch returns, go through repos in the order they were listed. For each one: run Phase 2b's doc choice and Phase 2c (present its candidates and get my approval), then immediately Phase 2d (PRDs), Phase 3 (write) and Phase 4 (finalize) for that repo, before moving to the next.

## Task source mode

Per repo (in multi-repo mode, each one in the set), read `taskSource` from its `docs/nightlight-meta.json` (missing file or field = `local`). Run `source <nl>/lib/task-source.sh && load_task_source <repo>` (it sets `TASK_SOURCE` and loads the `ts_*` functions); a load error means skip that repo and say why.

- `local`: Phases 1-4 apply exactly as written.
- `github` (remote): never edit TASKS.md, delete nothing from TASKS.md, and open no chore PR for this repo (a PRD PR from Phase 2d is the exception: PRDs are repo docs in every mode). Deltas:
  - Phase 3: after approval, run `bash <nl>/lib/ensure-labels.sh <target-repo-path>` (creates any missing `nl:*` labels, safe to repeat; GitHub rejects labels that don't exist), then for each approved candidate run `gh api -X POST repos/<owner/repo>/issues -f title='<task text>' -F body=@<file> -f 'labels[]=nl:discovered' --jq .html_url` (the file holds the rationale and source; label name from the repo's `labels.discovered` if set). Memory-sourced items still get their source memory file and MEMORY.md line deleted (step 3), but that is a local memory edit, not a commit. Announce "Done - N issue(s) created, N memory file(s) cleared."
  - Phase 4: skipped entirely. Report the created issue URLs instead.
- `linear` (remote): same deltas as `github`, but the tracker is the repo's Linear team (`linear.teamId`) and every write goes through the Linear MCP tools, never `gh api` issue or label calls:
  - Dedupe: look up with `SearchEntities` instead of `ts_find_related` (see Dedupe). "reopen" is `UpdateIssue` with `state: {type: "unstarted"}`, "link as follow-up" is `PostComment` on the related issue.
  - Phase 3: after approval, create `nl:discovered` if the team lacks it (`ListIssueLabels` for the team with that `name`, then `CreateIssueLabel`), then `CreateIssue` to create one issue per approved candidate with the task text as the title, the rationale and source as the description, and the `nl:discovered` label (name from `labels.discovered` if set). Memory-sourced items still get their source memory file and MEMORY.md line deleted (step 3). Announce "Done - N issue(s) created, N memory file(s) cleared."
  - Phase 4: skipped entirely. Report the created issue URLs instead.

## Dedupe (every mode)

For each candidate, before proposing it, run `ts_find_related <repo> "<short distinctive phrase from the candidate>"` (output: state, id, title or file:line). Local matches by fixed string, so keep the phrase short. In `linear` mode there is no `ts_find_related`: call `SearchEntities` (`entityType: "Issue"`, `includeArchived: true`, `teamIds: ["<team UUID>"]`, `queries` with up to 5 phrases of 1 to 5 words, selecting `identifier`, `title`, `team` and `statusType`). It matches by meaning, so judge each result yourself, and drop issues of other teams. Also compare it with the units of every PRD in `docs/prd/`, whatever its status: a unit that covers it is a match, shown as `docs/prd/<file> <unit>` with the unit's status. Run all of a repo's lookups in one Bash call (`linear`: all its calls in one turn). For matches that look implemented, confirm with a cheap code check: dispatch `nightlight:task-scout` in verify mode (prompt: the candidate text, the related items with ids and states, and the repo path). Then show every match in the proposal with its id, state (open, closed, archived, or looks implemented) and a one-line reason, and ask per match: skip the candidate, reopen the closed item, link the candidate to it as a follow-up, or create it anyway. Never drop a candidate silently. Candidates with no matches proceed as normal.

Announce each phase to me in one line before starting it.

## Phase 1: locate memory

1. Announce: "Scanning `<repo>`'s memory for task candidates."
2. Determine self-targeting by comparing paths, never by assumption: get the target repo's absolute path (see Target repo) and this session's own primary working directory (from environment info). Self-targeting applies ONLY if these two paths are the same directory — i.e. nightlight is discovering on itself. State the comparison result explicitly before proceeding (e.g. "target repo == primary dir, this is self-targeting" or "target repo != primary dir, treating as a separate repo").
3. Self-targeting confirmed: the target repo's memory is just this session's own memory, already loaded — use its MEMORY.md directly, skip step 4.
4. Not self-targeting: find the entry in `~/.claude/projects/` whose name matches the target repo's absolute path (`:` and path separators → `-`) — that's its own memory folder, distinct from nightlight's since memory is scoped to the session's primary directory, not add-dir targets. Confirm against the real listing rather than assuming the encoding.
5. No matching folder, or no MEMORY.md: say so plainly and carry on with Phase 2b.

## Phase 2: memory

1. Read the target repo's MEMORY.md and its indexed files. Pull only entries reading as concrete, discrete work: most `project`-type memories are context, not tasks. A memory that only points at a doc (a research doc, a plan) is not a candidate itself: Phase 2b reads the doc.
2. Run the Dedupe lookups for every candidate.

## Phase 2b: deep scan

1. Dispatch one `nightlight:task-scout` agent (foreground, absolute repo path in the prompt) for the read-only Docs, PRDs, README, and code passes, or use its result directly if already inside a per-repo dispatch. Its agent file defines the passes and the output contract.
2. Choose docs. The scan's `## Docs` summary lists every non-PRD plan, spec and research doc with how much is implemented and how many untracked items remain. When it lists 2+ docs with candidates, or any research doc, show it as a numbered list (path, kind, `~N% implemented`, items remaining; research docs marked "opt-in, no candidates yet") and ask which to break out into Discovered. Skip the question for a single doc with candidates and no research docs. Drop the candidates of every doc I don't pick. For research docs I pick, re-dispatch `nightlight:task-scout` (foreground, repo path plus "Include research docs: <paths>") and add its doc candidates to the list. README, code and memory candidates are not affected by this choice.
3. Run the Dedupe lookups for the scan's candidates.

## Phase 2c: propose

Announce: "Found N candidate(s) from memory, M from the deep scan." Present the list grouped by source (memory, each PRD's gaps, each picked doc, README, code), each doc group as its proposed stacks with every unit listed in order and its open decision noted: task text, one-line rationale, source, and the Dedupe matches. I can rename or regroup the stacks and settle open decisions here. A PRD gap is shown as the unit it would become in that PRD, with its acceptance criteria; I can send it to Discovered instead. A memory candidate that belongs to a PRD not marked `done` is offered the same way. Then list the draft PRDs with what each still needs, and ask which to finish now. Write nothing until I approve; accept/reject individually.

## Phase 2d: PRDs

Skip this phase when I approved no PRD gap and picked no draft. It runs before Phase 3, one PRD at a time, each on its own PR, so the tree is clean for the next.

- **Finish a draft I picked:** follow `<nl>/.claude/skills/write-prd/SKILL.md` as a revision of that PRD, starting from its approved gaps and what the scan says is missing. Its Phase 2 (settling every open item) and approval apply in full. It ends as `Status: active`, merged, and ready for `/nightlight:plan-tasks`.
- **Add approved gaps to any other PRD:** add each as a new unit in the PRD's own format, with a new id after the last one (existing ids never change), and place it in the `Stacks:` line. The PRD has `## Proposed issues`: the unit has to be an entry there, since planning ignores the milestones then; put it under the milestone it belongs to, or a new milestone when that one is `Status: done`. Leave the PRD's `Status:` as it is. Show me the diff, then commit, PR and merge it as write-prd Phase 3 steps 2 to 8 do, with the commit `docs(prd): add N unit(s) to <title>`.

These go in the PRD only, never in Discovered too: `/nightlight:plan-tasks` picks them up from there. A memory that became a PRD unit is cleared like any other approved one (Phase 3 step 3). A PRD PR that doesn't merge: report its URL and carry on.

## Phase 3: write approved candidates

1. Announce: "Writing N approved item(s) to TASKS.md."
2. Append each approved candidate that didn't go into a PRD under `## Discovered` (create if absent): one-line description + source, plus, for doc candidates, `Proposed stack: <name> (<order>)`, `Depends on`, and `Open decision` (in remote modes, as lines in the issue body). A decision I made here is written as `Decided: <decision>` in place of `Open decision`; omit `Open decision: none`. No `#<n>` or `[stack]` tag (or stack label) — `/nightlight:plan-tasks` assigns those, starting from the proposed stack.
3. Memory-sourced items: delete the source memory file and its MEMORY.md line. Leave rejected candidates untouched.
4. Announce: "Done — N item(s) added to TASKS.md § Discovered, N memory file(s) cleared."

## Phase 4: finalize

Uncommitted content in the target repo's working tree is dangerous — lost work, or silently swept into unrelated commits. Don't leave the TASKS.md edit uncommitted. Once written:

1. Confirm discovery is done and I want these additions committed + PR'd. Don't proceed without an explicit yes — I may want another discover pass first.
2. Resolve the default branch: `git -C <repo> symbolic-ref --quiet --short refs/remotes/origin/HEAD` (strip `origin/`), falling back to local `main` then `master` — same resolution `overnight.sh`'s `default_branch()` uses.
3. Target repo's current branch (`git -C <repo> branch --show-current`) doesn't match that default? STOP — don't branch, commit, or PR. Tell me which branch it's actually on and that the edit is staying uncommitted; committing here would silently fold it into unrelated in-progress work. I'll switch branches or handle it myself, then re-run finalize.
4. Matches: pull latest, branch off it as `chore/tasks-discover-<YYYY-MM-DD>` (append `-2`, `-3`... if taken locally or on the remote).
5. Stage only what this phase touched — TASKS.md and any memory files deleted in step 3. Never `git add -A`; the working tree may hold unrelated uncommitted work that isn't yours to commit.
6. Commit as `chore(tasks): discover N candidate task(s)`, body listing each item and its memory source.
7. Push, open a PR (`gh api -X POST repos/<owner/repo>/pulls -f head=<branch> -f base=<default> -f title='<title>' -F body=@<file> --jq .html_url`) targeting the default branch — title matches the commit, body summarizes the additions.
8. Report the PR URL.
9. Merge it: `bash <nl>/lib/merge-pr.sh <repo> <branch-name>` (a rebase merge, then a best-effort branch delete), using the exact branch name from step 4 (not a PR number — the script only merges `chore/tasks-discover-*` branches, and that's what the scoped permission matches against). This is safe specifically because every item going in was already explicitly approved by me in Phase 2c — the merge completes something already signed off on, it doesn't approve anything new.
10. Merge command fails (e.g. branch protection requires a review)? Report the failure plainly and leave the PR open. Don't retry, don't force, don't fall back to raw `git merge` — that stays denied regardless.
11. Merge succeeds: `git -C <repo> checkout` the default branch and pull latest, so the working tree's TASKS.md reflects the merge before this session ends — that's what lets a later `/nightlight:plan-tasks` or `overnight.sh` run see these additions without anyone merging by hand.

Do not implement any code in this session. Do not touch `docs/tasks-archive/` or `docs/nightlight-meta.json`.
