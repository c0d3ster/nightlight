---
name: nightlight
description: The whole nightlight workflow in one session. Migrates repos that have never used nightlight, then asks whether to discover new work, plan existing work, or go straight to execution, and chains from there (discover → plan → execute, plan → execute). Ends by running /nightlight:overnight, which ranks the ready tasks, gets your approval on the order, and starts overnight.sh. Use when you'd otherwise ask "what's the next highest priority work across my repos?". Run it only when the user asks to run it now, by name or in plain words, never when they only mention it, ask about it, or say to wait.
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

## Repos

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. Run scripts from `<nl>` by absolute path, never relative to the cwd.

Args, in any order and all optional: `/nightlight:nightlight [repo...] [stack] [discover|plan|execute|overnight] [--deep]`.

- **Repos:** each name is a sibling checkout's folder name or a path, and narrows the run to those repos. With none named, the repo set is, in order: the attached --add-dirs (each git checkout is one repo; a folder whose immediate subdirectories are git checkouts means every one of them); else the current working directory's repo when it is a git checkout other than `<nl>`; else every git checkout in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache). Resolve each repo to an absolute path.
- **Stack:** a word that is not a step or a repo, given with exactly one repo, is a stack name in that repo (`/nightlight:nightlight c0d3ster lead-map`). It replaces Step 2 with the Stack readiness step below. A word that is none of these: say so and ask, never guess.
- **Step:** quick-starts the flow at that point and skips the Step 2 question: `discover` → Step 3a, `plan` → Step 3b, `execute` or `overnight` → Step 4. Only `execute`/`overnight` (or picking Execute in Step 2) goes to ranking without the execute question; every other path asks first. Step 1 (fresh repos) still runs first, for the repos in scope only.
- `--deep` is passed to discover.

This skill orchestrates; the other skills do the work. Running a skill (as in `/nightlight:plan-tasks`) below means: read `<nl>/.claude/skills/<skill>/SKILL.md` and follow it, with the repo set given here as its attached repos (one repo: single-repo mode; several: its multi-repo mode, without re-asking which repos). Every approval and confirmation those skills ask for still applies; never skip or batch them. Announce each step in one line before starting it. Keep a running list of the task ids each step plans (per repo) for Step 4.

## Step 1: fresh repos

A repo is fresh when it has no `docs/nightlight-meta.json`: it has never been planned or migrated. Check every repo in one Bash call.

- None fresh: go to Step 2 silently.
- Some fresh: list them in one question (multi-select, none selected means skip all) asking which to migrate now, then for each chosen repo ask the destination: GitHub issues, Linear, or keep `TASKS.md` (local mode needs no migration; it becomes non-fresh at its first plan). Run `/nightlight:migrate-tasks --to <github|linear>` for each, one repo at a time. A migration that stops (dirty tree, not on the default branch, declined flip) is reported and that repo carries on in its current mode.

## Step 2: choose the entry point

Before asking, get a one-line snapshot per repo so the choice is informed: `bash <nl>/overnight.sh <repo> --dry-run` per repo, chained with `;` in one Bash call. Step 3b reuses this snapshot's commands. Count its `<repo>\t<id>\t<stack>\t<title>` lines per repo as ready tasks, and read each `unplanned: <repo> has N ...` line as that repo's unplanned count (`skip:` lines say why a repo or task is out). Show it as a short table: repo, ready, unplanned.

Then ask (skipped when the args named a step):

- **Discover** new work → Step 3a, then plan, then the execute question.
- **Plan** what's already queued or discovered → Step 3b, then the execute question.
- **Execute** the highest-priority work now → Step 4.

Recommend one: Plan when any repo has unplanned items, Execute when there are ready tasks and nothing unplanned, Discover when nothing is ready or unplanned.

## Stack readiness (stack arg only)

Unlike `overnight.sh --stack`, which dispatches whatever open tasks carry the tag, this makes sure the stack can actually be worked first. Gather, in one turn: the stack's dispatchable tasks (`bash <nl>/overnight.sh <repo> --stack <stack> --dry-run`), and every other item that belongs to it: `[!]`/`[/]` lines tagged with it and `## Discovered` or Decisions items with `Proposed stack: <stack>` (local `TASKS.md`), or every open issue labeled `nl:stack:<stack>` plus `nl:discovered` issues whose body proposes it (GitHub `gh api`, Linear `list_issues`). Nothing anywhere: say the stack doesn't exist in this repo, list the stacks that do, and ask.

Show the stack in order with each member's state, then resolve, in this order:

1. **Unplanned members:** run `/nightlight:plan-tasks` scoped to them (Step 3b rules, including the merged-Finalize check), then re-run the dry-run.
2. **Open decisions** (`Open decision:` lines, `nl:decision` items in the stack): name them; the members that depend on them can't run until I decide. Ask me to settle each now (planning writes it as `Decided:`) or to run only the members ahead of it.
3. **Blocked members** (`[!]`, `nl:blocked`): every later member would build without that work, so the run stops just before the first one. Show its reason; a block on a merged dependency is cleared by the next housekeeping, so say so rather than guess.
4. **Cross-repo waits** (`Waits on:`, `Depends on: <other repo>`): name them and whether the other side shipped (its PR state); unshipped means stop before that member.
5. **Needs-human members** (`[/]`, `nl:needs-human`): fine to build on (stacks don't wait for review), but list the pending human step.

The runnable prefix is the stack's dispatchable tasks in order, up to the first member that a decision, block, or wait stops. Show it and ask whether to execute it or stop here, unless the args also named `execute` or `overnight`. Executing goes to Step 4 with just that prefix, which `/nightlight:overnight` keeps in stack order. An empty prefix: say what has to happen first and stop.

## Step 3a: discover

Run `/nightlight:discover-tasks [--deep]`. Then go straight to Step 3b for the repos where discovery added anything (and any with older unplanned items). Nothing added and nothing unplanned anywhere: say so and go to Step 4 with "highest priority".

## Step 3b: plan

Run `/nightlight:plan-tasks` on the repos with unplanned items (Discovered, or `nl:discovered` issues; per the dry-run snapshot, plus anything Step 3a just added). No repo has any: say so and skip to Step 4. Record the ids each repo's approved write assigned (local `#<n>`, issue numbers, Linear identifiers) and confirm its Finalize merged (local mode) before moving on: overnight reads the default branch, so an unmerged plan PR means those tasks don't exist yet for dispatch. Say which repos that affects.

Then always ask the execute question, whichever step led here: execute **the work just planned**, **the highest-priority work overall** (which may include it), or **stop here**. Recommend the work just planned when this run discovered it, the highest priority otherwise. Stop ends with the Step 5 summary and no run.

## Step 4: execute

Run `/nightlight:overnight` with the repo set in scope. Pass `only <repo>:<id>,...` with the ids Step 3b recorded when I chose the work just planned, or the stack's runnable prefix from Stack readiness (one repo, stack order). With "highest priority", pass no `only`. It ranks, gets my approval, and launches the run outside this session (detached on Linux and macOS, in its own window on Windows); every approval in it still applies. Relay what it reports: the log path and how to stop the run, or a refused start.

## Step 5: summary

End with a summary: repos migrated, items discovered, tasks planned (ids), and the run order and command `/nightlight:overnight` launched, with its log path and stop command (or that I stopped before running, or the start was refused).

Do not implement any code in this session; overnight's own task sessions do that.
