---
name: housekeeping
description: Catches a target repo's task list up with its merged PRs. Closes (or archives, for TASKS.md) every task whose overnight PR merged, moves Linear issues with an open PR to In Review, deletes merged stack branches, marks finished stacks done, and flags conflicting labels. Use after merging overnight PRs by hand. /nightlight:review-prs and the overnight runner follow the same steps.
disable-model-invocation: true
---

## Target repo

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. The target repo is, in order: the --add-dir repo if one is attached; else the repo the args name (a sibling checkout's name, or a path); else the current working directory's repo (`git rev-parse --show-toplevel`) when it is a git checkout other than `<nl>`; else list the git checkouts in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache), and ask me to pick. Resolve it to an absolute path. Run scripts from `<nl>` by absolute path, never relative to the cwd. GitHub calls are REST: use the script below or `gh api`, and never `gh issue`, `gh pr`, `gh label` or `gh repo`, which need GraphQL and fail in cloud sessions. `<owner/repo>` is `bash <nl>/lib/github.sh slug <repo-path>`, except that issues and milestones use `github.repo` from `docs/nightlight-meta.json` when it's set.

Usage: `/nightlight:housekeeping [repo]`. Nothing here needs approval: a merged PR is the approval, and no task is closed without one. This skill never implements, reviews or merges anything. `/nightlight:review-prs` and the overnight runner also follow these steps from this file; what their own prompt says about the run comes on top.

`taskSource` in the repo's `docs/nightlight-meta.json` picks the section below (missing means local). The label and status names used here are defaults: that file's `labels` and `linear.statuses` blocks override them. Wrap task ids in backticks in comments, commits and PR text.

`<task-prs>` is `bash <nl>/lib/pr-review.sh task-prs <repo-path> [<id>...]`: JSON of where each task's overnight PR stands (`state` `merged` or `open`, with the PR's number and url). A task that isn't in the output has no PR, or only ones closed unmerged: leave it alone. If the command fails, change no task and report the error.

`<sweep>` is `bash <nl>/lib/sweep-stacks.sh <repo-path>`, plus any `--keep <stack>` the caller gave. It deletes merged stack branches and works out which stacks are finished. Run it after the closes, don't second-guess its checks, and report what it prints.

## GitHub and Linear

1. **List** the open issues labeled `nl:agent-ready`, `nl:verify` or `nl:research`, with all their labels.
   - GitHub: `gh api --paginate 'repos/<owner/repo>/issues?state=open&labels=<label>&per_page=100' --jq '.[] | select(.pull_request | not) | {number, labels: [.labels[].name]}'`.
   - Linear: `ListIssues` per label (view `IssueLabel` with the id `ListIssueLabels` gives for that name on team `linear.teamId`; select `identifier`, `team`, `labels` and `status`; page with `skip`), keeping the team's issues and dropping those whose status type is `completed`, `canceled` or `duplicate`.
2. **Look up** `<task-prs>` with those ids. No ids: go to step 5.
3. **Merged:** close the issue, then comment `Done in <PR url>.`. Create `nl:overnight` first if it's missing (`bash <nl>/lib/ensure-labels.sh <repo-path>`, or Linear's `CreateIssueLabel`); `pnpm stats` counts completions from it.
   - GitHub: `gh api -X PATCH repos/<owner/repo>/issues/<n> -f state=closed -f state_reason=completed -f 'labels[]=<label>'...`. `labels[]` replaces the whole set, so send every current label except `nl:blocked` and `nl:needs-human`, plus `nl:overnight`. Comment with `gh api -X POST repos/<owner/repo>/issues/<n>/comments -f body='Done in <PR url>.'`.
   - Linear: one `UpdateIssue` with `state` set to the done status (default `Done`, by its id from the team's `issueStates`, read once with `RetrieveEntities`) and `labels` operations that add `nl:overnight` and remove whichever of `nl:blocked` and `nl:needs-human` it has, then `PostComment`. With `linear.statuses.done` set to `null`, leave the status out, and skip issues already labeled `nl:overnight`. If the team lacks that status, change nothing and report it.
4. **Open:** GitHub: nothing to do. Linear: `UpdateIssue` to the review status (default `In Review`) unless it's already there, that status is `null`, or the team lacks it.
5. **Stacks:** run `<sweep>`. If it can't read the tracker it changes nothing: report that and carry on.
   - Linear: the sweep can't read the tracker itself. Read what it needs over the MCP first, write it to a new empty folder (in your scratch dir if you were given one, else from `mktemp -d`), and run `<sweep> --tracker <folder>`. If any of these reads fails, don't run it: report that and carry on.
     - `open-stacks`: the name of every stack with an open issue, blocked and needs-human ones included, one per line, read after step 3's closes. List the team's issues with `ListIssues` (view `Team`, facet `all`, filter `{"statusType": {"$not": ["completed", "canceled", "duplicate"]}}`, selecting `identifier` and `labels`, paging with `skip` until you have `totalCount`) and take their `nl:stack:<name>` labels. None: write the file empty.
     - For each document titled `stack-notes: <stack>` or `[done] stack-notes: <stack>` that belongs to this team or one of its Projects (`ListDocuments`, paged, selecting `title` and `parent` with its `teams`, then `RetrieveEntities` for the `body`): `<stack>.md` with every `Branch: ` line of its body, copied exactly, and `<stack>.ref` with `document <id>, currently titled "<title>"`.
   - For each `notes <stack>: <object>` line, retitle that object `[done] stack-notes: <stack>` unless its title already starts with `[done]`. GitHub: `gh api -X PATCH repos/<owner/repo>/issues/<number> -f title='[done] stack-notes: <stack>'`. Linear: `UpdateDocument` with its id and the title only, never its content.
   - Milestones: the sweep closes a finished stack's GitHub milestone, and Linear derives its own. Never create, reopen or edit one here.
   - A `removed-legacy <stack>` line means an old `docs/stack-notes/<stack>.md` was staged for removal. Only then is there anything to commit: follow "Housekeeping PR" below with just that removal.
6. **Conflicting labels:** an open issue from step 1 with both `nl:blocked` and `nl:needs-human`, or more than one section label, gets one comment describing the conflict (skip it if an earlier comment already does). Change no labels.

Never touch `TASKS.md`, `docs/tasks-archive/` or the counters in `docs/nightlight-meta.json` in these modes.

## Local (TASKS.md)

Before starting: the checkout must be clean, or stop and say so. If `gh api 'repos/<owner/repo>/pulls?state=open&per_page=100' --jq '.[] | select(.head.ref | test("^overnight/.*-housekeeping$")) | .html_url'` prints a PR, stop and link it: it may already archive the same tasks, so it has to merge first. Otherwise note the current branch to return to, then check out the default branch and pull.

1. **Look up** `<task-prs>` with the ids of every task line in `TASKS.md`, whatever its glyph.
2. Go through the lines. "Archive" means: record the task's number, text, PR number and notes in this run's archive file, remove its line from `TASKS.md`, and count it in `tasksCompleted`.
   - `[ ]` with a merged PR: archive it, noting that an earlier housekeeping missed it.
   - `[/]` (NEEDS HUMAN) with a merged PR: archive it, noting that it needed a human step. Still open: leave it.
   - `[x]` (checked off by hand): archive it if its PR merged. If its PR isn't merged, set it back to `[/]` with the pending step. With no overnight PR, look for the PR it names or `git log`, and if neither shows the work landed, leave it and report it.
   - `[!]` blocked on another task or a PR: check each one (`gh api repos/<owner/repo>/pulls/<n> --jq '{state, merged_at}'`; for a task, its PR from `<task-prs>` or `docs/tasks-archive/`). All merged: set it back to `[ ]` and drop the BLOCKED note. Blocked for any other reason, or a check failed: leave it exactly as it is.
3. Run `<sweep>` on the housekeeping branch, after the edits: it reads `TASKS.md` for stacks with open tasks, and stages the removal of finished stacks' notes files. It commits nothing.
4. If nothing changed, say so and open no PR. Otherwise follow "Housekeeping PR".

The archive file is always new: `docs/tasks-archive/<YYYY-MM-DD>.md`, or `<YYYY-MM-DD>-r<R>.md` when that exists. Counters live in `docs/nightlight-meta.json` (create it with `nextTaskNumber: 1, tasksCompleted: 0, tasksBlocked: 0` if missing).

## Housekeeping PR

One branch from the default branch, `overnight/<YYYY-MM-DD>/r<R>-housekeeping`. `R` is the run number the caller gave, else 1 + the highest `r<N>` on that date's local and `origin` `overnight/` branches. One commit, pushed, then `gh api -X POST repos/<owner/repo>/pulls -f head=<branch> -f base=<default branch> -f title='chore: session housekeeping <date>' -F body=@<file> --jq .html_url` (PRs are always on origin's repo). List any removed stack-notes files in the body. Never merge it, and return to the starting branch afterwards.

## Report

In a few lines: tasks closed or archived (marking any that were needs-human, since their manual steps may still be pending), moved to In Review, unblocked; stacks finished; branches deleted or that couldn't be; the housekeeping PR if there is one; and anything that failed or needs me.
