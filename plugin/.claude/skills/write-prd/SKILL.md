---
name: write-prd
description: Drafts a PRD with me in a target repo's docs/prd/, in the standard format /nightlight:plan-tasks turns into tasks, then opens a PR for it and merges it once I've approved the draft. Use when planning a feature before breaking it into tasks, to finish a draft PRD, or to restructure an older PRD or fold a research or plan doc into one.
disable-model-invocation: true
---

## Target repo

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. The target repo is, in order: the --add-dir repo if one is attached; else the repo the args name (a sibling checkout's name, or a path); else the current working directory's repo (`git rev-parse --show-toplevel`) when it is a git checkout other than `<nl>`; else list the git checkouts in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache), and ask me to pick. Resolve it to an absolute path. GitHub calls are REST: copy the `gh api` command below as written, and never use `gh issue`, `gh pr`, `gh label` or `gh repo`, which need GraphQL and fail in cloud sessions. `<owner/repo>` is `bash <nl>/lib/github.sh slug <repo-path>`.

Usage: `/nightlight:write-prd [repo] [topic]`, e.g. `/nightlight:write-prd lead map` or `/nightlight:write-prd c0d3ster lead map, building on docs/lead-map-research.md`. After the repo, the args are the topic in free text, which may also name a doc to build on (a research doc, a plan doc, an older PRD) and a second repo the work spans. No topic given: look for PRDs in `docs/prd/` with `Status: draft`. Some: list each with its unit count and what it still needs (Finishing a draft, below) in one line, and ask which to finish, or for a new topic. None: ask for a topic, in one line. The PRD is a doc in the repo whatever its `taskSource`; this skill never touches TASKS.md, issues or labels.

## Finishing a draft

A draft I picked, or a topic that names one, is a revision of that PRD, in place of a new one. Read it whole and list what stands between it and planning: every `Open decision:` and `## Open questions` entry, units with no acceptance criteria, missing `Stacks:`, `Depends on:` or `Status:` lines, sections of the Format left empty, and goals no unit covers. Then run the phases below with that list as what to ask and write. Keep what the draft already decides, and never re-ask it.

## Phase 1: gather

1. Announce: "Drafting a PRD for <topic> in `<repo>`", or "Finishing `<file>` in `<repo>`" for a draft. Use the topic to seed everything below: the code to look at, the questions to ask, the draft title.
2. Read the repo's CLAUDE.md and README, list `docs/prd/` and `docs/plans/`, and read any doc I named. A PRD on the same topic already exists: offer to revise it instead of writing a second one. A plan doc on the same topic exists: offer to convert it (Phase 2 step 6) instead of writing alongside it.
3. Look at the code the topic touches with targeted `Grep`/`Glob`, enough to name real files, models and commands in the design and acceptance criteria. Don't read whole trees.
4. Ask me, in one message, only what the code and docs don't answer: the problem, who it's for, goals, non-goals, constraints, and what the first milestone should deliver. Skip what's already clear.

## Phase 2: draft

1. Write the draft in the Format below and show it to me whole. Every milestone and proposed issue gets acceptance criteria I could check by hand or by test. Anything I haven't decided goes in that unit's `Open decision:` or in `## Open questions`; never guess on a judgment call.
2. Iterate until I approve. Keep the PRD to the decisions and the plan: no restating the research, no implementation code.
3. Before asking for approval, resolve every open item: each unit's `Open decision:` other than `none`, and each `## Open questions` entry. Ask about all of them in one message, each with the options you see and your recommendation, and let me decide or skip each one. A decision goes into the design and acceptance criteria, and its open item is removed (`Open decision: none`). A skipped item stays, marked `(deferred)` with who or what decides it. Revising a PRD: do the same for every open item it already has. Approval and the merge come only after every open item is decided or deferred, so `/nightlight:plan-tasks` reads a fully refined PRD.
4. Spans two repos: one PRD per repo, both in this format. The repo that owns most of the design holds the full PRD. The other holds a slim one (Summary, Goal, the contract between the repos, its own Milestones and Proposed issues, Open questions) that links back. Each lists only its own repo's units, both carry a `Related:` line linking the other, and a unit that needs the other repo's work says so in `Depends on:` as `<repo> <unit>` (e.g. `c0d3ster 3a`). `/nightlight:plan-tasks` reads only its own repo's PRD, and holds a unit that depends on another repo until that work lands.
5. Built on a research doc: once its recommendation is folded in, offer to delete the research doc in the same PR, so it can't surface again as its own work.
6. Converting a plan doc (a design or build plan, usually in `docs/plans/`, not in this Format): keep its decisions as the design sections and turn its phases or breakdown steps into milestones. Drop step-by-step instructions, verification checklists and "next step" notes. Check what has already shipped before marking anything: `git log` for the plan's topic, the files it names, and `nightlight:task-scout` in verify mode for any unit the log doesn't settle. Mark each shipped unit `Status: done`, and the PRD `Status: done` when every unit is. The plan's leftover open items become `Open decision:` lines or `## Open questions` (step 3 then resolves them), or are dropped when the code already settled them. The plan doc is deleted in the same PR, and every reference to it (code comments, docs, other PRDs) is repointed at the PRD's sections; list those files in the draft so I can check them.

## Phase 3: write and open a PR

1. Write `docs/prd/<slug>.md` (`<slug>` from the title, kebab-case; a revision keeps its file) with `Status: active`: my approval in Phase 2 finishes it, and `/nightlight:plan-tasks` skips a `draft`. Keep `draft` only if I say it isn't ready to plan (running this skill with no topic offers to finish it later), and `done` when every unit already shipped. Two repos: write each one, then run steps 2 to 6 per repo.
2. Resolve the default branch: `git -C <repo> symbolic-ref --quiet --short refs/remotes/origin/HEAD` (strip `origin/`), falling back to local `main` then `master`. The current branch (`git -C <repo> branch --show-current`) doesn't match it: STOP, leave the file uncommitted, and tell me which branch it's on.
3. Pull latest, branch off it as `docs/prd-<slug>` (append `-2`, `-3`... if taken locally or on the remote).
4. Stage only the PRD file, any research doc I agreed to delete, and for a plan conversion the deleted plan doc and the files repointed at the PRD. Never `git add -A`.
5. Commit as `docs(prd): <title>` (or `docs(prd): revise <title>`), push, and open a PR: `gh api -X POST repos/<owner/repo>/pulls -f head=<branch> -f base=<default> -f title='<title>' -F body=@<file> --jq .html_url`. The body is the Summary plus the milestone list.
6. Merge it: `bash <nl>/lib/merge-pr.sh <repo> <branch-name>` (a rebase merge, then a best-effort branch delete), using the exact branch name from step 3, not a PR number: the script only merges `docs/prd-*` branches, and that's what the scoped permission matches against. This is safe because I approved the draft in Phase 2; the merge completes something already signed off on, it doesn't approve anything new.
7. Merge command fails (e.g. branch protection requires a review)? Report the failure and the PR URL plainly and leave the PR open. Don't retry, don't force, and don't fall back to raw `git merge` or `gh api` merges, which stay denied.
8. Merge succeeds: `git -C <repo> checkout` the default branch and pull latest, then report the merged PR URL. Run `/nightlight:plan-tasks` next to turn its units into tasks.

Do not implement any code in this session.

## Format

The lines `/nightlight:plan-tasks` and `lib/prd.sh` parse are the `Status:` header, the `Stacks:` line, and each unit's title, `Status:`, `Acceptance:`, `Depends on:` and `Open decision:` lines. Keep their spelling exact; everything else is free prose.

```markdown
# PRD: <Title>

Status: draft|active|done, <YYYY-MM-DD>. Owner: <who>.
Related: <other repo> [`docs/prd/<file>.md`](<link>)   (only when it spans two repos)
Inputs: <research docs, issues or PRs this builds on, with links>   (optional)

## Summary

<2-3 sentences: what this builds and why now.>

## Problem

## Goals

1. <outcome, checkable>

## Non-goals

- <out of scope for this PRD, and why>

## Users

## <Design sections, one per topic: data model, API or contract, UI, pipeline, rollout...>

## Milestones

Stacks: `<stack>: M1 -> M2`, `<stack>: M3`, `solo: M4`

### M1: <title>

Status: todo
<What it delivers, in a few lines.>
Acceptance: <checkable criteria>
Depends on: none
Open decision: none

### M2: <title>

Status: todo
...
Depends on: M1

## Proposed issues

Optional. Use it when a milestone is more than one PR; each entry is one PR.

- **M1.1 <title>.** Acceptance: <criteria>. Depends on: none.
- **M1.2 <title>.** Acceptance: <criteria>. Depends on: M1.1. Open decision: <question>.

## Open questions

1. <question, and who or what decides it>
```

- **Status:** `draft` while it's being written, `active` once approved and ready to plan, `done` when every milestone shipped. `/nightlight:plan-tasks` skips a `draft` or `done` PRD and any unit marked `Status: done`; flip a unit to `done` when its work merges.
- **Units:** with `## Proposed issues`, each entry is a unit and its milestone is the prefix (`M1.2`). Without it, each milestone is one unit and should fit one PR, or say "may need splitting".
- **Stacks:** units that build on each other share a stack, in order; independent ones are `solo`. Stacks over proposed issues use their ids (`core: M1.1 -> M1.2`). `/nightlight:plan-tasks` keeps these by default, and in Linear mode names the Project after the PRD's title.
- **Ids are permanent:** once a PRD is merged, never renumber a unit. Add new ones at the end (`M5`, `M1.4`). Planned tasks point back with `PRD: docs/prd/<file> <unit>`, which is how planning knows a unit is already tracked.
