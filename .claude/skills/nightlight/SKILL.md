---
name: nightlight
description: The whole nightlight workflow in one session. Migrates repos that have never used nightlight, then asks whether to discover new work, plan existing work, or go straight to execution, and chains from there (discover → plan → execute, plan → execute). Ranks open tasks by priority across every repo, gets your approval on the order, and starts overnight.sh with exactly that order. Use when you'd otherwise ask "what's the next highest priority work across my repos?".
disable-model-invocation: true
hooks:
  PreToolUse:
    - matcher: "Bash|Read|mcp__.*"
      hooks:
        - type: command
          command: 'f="$(cd -P "$CLAUDE_PLUGIN_ROOT" 2>/dev/null && cd ../../.. && pwd)/lib/guard.sh"; [ -f "$f" ] || { echo "nightlight guard not found from $CLAUDE_PLUGIN_ROOT; re-run install.sh" >&2; exit 2; }; exec bash "$f"'
---

## Repos

`<nl>` below is the nightlight checkout holding this skill, as an absolute path: the skill's base directory with symlinks followed (it may be loaded through a link in `~/.claude/skills`), three levels up: `cd -P <skill base directory> && cd ../../.. && pwd`. Run scripts from `<nl>` by absolute path, never relative to the cwd.

Args, in any order and all optional: `/nightlight [repo...] [stack] [discover|plan|execute|overnight] [--deep]`.

- **Repos:** each name is a sibling checkout's folder name or a path, and narrows the run to those repos. With none named, the repo set is, in order: the attached --add-dirs (each git checkout is one repo; a folder whose subdirectories are git checkouts, `PROJECT_REPOS_DIR`, means every one of them); else the current working directory's repo when it is a git checkout other than `<nl>`; else every git checkout beside `<nl>`. Resolve each repo to an absolute path.
- **Stack:** a word that is not a step or a repo, given with exactly one repo, is a stack name in that repo (`/nightlight c0d3ster lead-map`). It replaces Step 2 with the Stack readiness step below. A word that is none of these: say so and ask, never guess.
- **Step:** quick-starts the flow at that point and skips the Step 2 question: `discover` → Step 3a, `plan` → Step 3b, `execute` or `overnight` → Step 4. Only `execute`/`overnight` (or picking Execute in Step 2) goes to ranking without the execute question; every other path asks first. Step 1 (fresh repos) still runs first, for the repos in scope only.
- `--deep` is passed to discover.

This skill orchestrates; the other skills do the work. "Run `/<skill>`" below means: read `<nl>/.claude/skills/<skill>/SKILL.md` and follow it, with the repo set given here as its attached repos (one repo: single-repo mode; several: its multi-repo mode, without re-asking which repos). Every approval and confirmation those skills ask for still applies; never skip or batch them. Announce each step in one line before starting it. Keep a running list of the task ids each step plans (per repo) for Step 4.

## Step 1: fresh repos

A repo is fresh when it has no `docs/nightlight-meta.json`: it has never been planned or migrated. Check every repo in one Bash call.

- None fresh: go to Step 2 silently.
- Some fresh: list them in one question (multi-select, none selected means skip all) asking which to migrate now, then for each chosen repo ask the destination: GitHub issues, Linear, or keep `TASKS.md` (local mode needs no migration; it becomes non-fresh at its first plan). Run `/migrate-tasks --to <github|linear>` for each, one repo at a time. A migration that stops (dirty tree, not on the default branch, declined flip) is reported and that repo carries on in its current mode.

## Step 2: choose the entry point

Before asking, get a one-line snapshot per repo so the choice is informed: `bash <nl>/overnight.sh <repo> --dry-run` per repo, chained with `;` in one Bash call (or `bash <nl>/overnight.sh --dry-run` once when the set is every repo under `PROJECT_REPOS_DIR`). Step 3b and Step 4 reuse this snapshot's commands. Count its `<repo>\t<id>\t<stack>\t<title>` lines per repo as ready tasks, and read each `unplanned: <repo> has N ...` line as that repo's unplanned count (`skip:` lines say why a repo or task is out). Show it as a short table: repo, ready, unplanned.

Then ask (skipped when the args named a step):

- **Discover** new work → Step 3a, then plan, then the execute question.
- **Plan** what's already queued or discovered → Step 3b, then the execute question.
- **Execute** the highest-priority work now → Step 4.

Recommend one: Plan when any repo has unplanned items, Execute when there are ready tasks and nothing unplanned, Discover when nothing is ready or unplanned.

## Stack readiness (stack arg only)

Unlike `overnight.sh --stack`, which dispatches whatever open tasks carry the tag, this makes sure the stack can actually be worked first. Gather, in one turn: the stack's dispatchable tasks (`bash <nl>/overnight.sh <repo> --stack <stack> --dry-run`), and every other item that belongs to it: `[!]`/`[/]` lines tagged with it and `## Discovered` or Decisions items with `Proposed stack: <stack>` (local `TASKS.md`), or every open issue labeled `nl:stack:<stack>` plus `nl:discovered` issues whose body proposes it (GitHub `gh api`, Linear `list_issues`). Nothing anywhere: say the stack doesn't exist in this repo, list the stacks that do, and ask.

Show the stack in order with each member's state, then resolve, in this order:

1. **Unplanned members:** run `/plan-tasks` scoped to them (Step 3b rules, including the merged-Finalize check), then re-run the dry-run.
2. **Open decisions** (`Open decision:` lines, `nl:decision` items in the stack): name them; the members that depend on them can't run until I decide. Ask me to settle each now (planning writes it as `Decided:`) or to run only the members ahead of it.
3. **Blocked members** (`[!]`, `nl:blocked`): every later member would build without that work, so the run stops just before the first one. Show its reason; a block on a merged dependency is cleared by the next housekeeping, so say so rather than guess.
4. **Cross-repo waits** (`Waits on:`, `Depends on: <other repo>`): name them and whether the other side shipped (its PR state); unshipped means stop before that member.
5. **Needs-human members** (`[/]`, `nl:needs-human`): fine to build on (stacks don't wait for review), but list the pending human step.

The runnable prefix is the stack's dispatchable tasks in order, up to the first member that a decision, block, or wait stops. Show it and ask whether to execute it or stop here, unless the args also named `execute` or `overnight`. Executing goes to Step 4 with just that prefix: ranking is the stack order, so skip the cross-repo ranking and present the list, the command (`bash <nl>/overnight.sh <repo> --only <ids>`), and the approval. An empty prefix: say what has to happen first and stop.

## Step 3a: discover

Run `/discover-tasks [--deep]`. Then go straight to Step 3b for the repos where discovery added anything (and any with older unplanned items). Nothing added and nothing unplanned anywhere: say so and go to Step 4 with "highest priority".

## Step 3b: plan

Run `/plan-tasks` on the repos with unplanned items (Discovered, or `nl:discovered` issues; per the dry-run snapshot, plus anything Step 3a just added). No repo has any: say so and skip to Step 4. Record the ids each repo's approved write assigned (local `#<n>`, issue numbers, Linear identifiers) and confirm its Finalize merged (local mode) before moving on: overnight reads the default branch, so an unmerged plan PR means those tasks don't exist yet for dispatch. Say which repos that affects.

Then always ask the execute question, whichever step led here: execute **the work just planned**, **the highest-priority work overall** (which may include it), or **stop here**. Recommend the work just planned when this run discovered it, the highest priority otherwise. Stop ends with the Step 5 summary and no run.

## Step 4: rank and approve

1. Candidates: re-run the dry-run for every repo in scope (planning changed the queues). Each line is a task a run would dispatch, already filtered for blocked, needs-human, human-only decisions and existing PRs, in that repo's own dispatch order (file order locally; issue number or Linear creation order with priority regrouping remotely). "Just planned" keeps only the ids Step 3b recorded.
2. Rank across repos. Hard constraints: within a repo, tasks of the same non-solo stack keep their dry-run order (overnight refuses otherwise), and a repo's own order is the tiebreak. Signals, strongest first:
   - explicit priority: `nl:priority:high` / `nl:priority:low` labels, Linear priority (the dry-run order already reflects them; name them in the reason);
   - unblocking: a task that `[!]` / `nl:blocked` items, `Depends on` lines or a later stack member waits on;
   - an active PRD's next milestone (`docs/prd/*.md` whose `Status:` isn't `done`);
   - small, contained fixes ahead of large features when nothing else separates them.
     Rank from the titles and those signals. Open a task's full text (TASKS.md block, or `gh api repos/<owner/repo>/issues/<n> --jq .body`, or `get_issue`) only when its title doesn't say enough, and batch those reads in one turn.
3. Present one numbered list: rank, repo, id, stack, title, one-line reason. overnight runs one repo at a time and finishes each with housekeeping, so the run order is grouped: repos in order of their best-ranked task, each repo's tasks in ranked order. Show that grouped order and the exact commands it becomes:
   `bash <nl>/overnight.sh <repo> --only <id>,<id>,...` per repo, joined with `;` (a failing repo doesn't stop the next).
   Ask me to approve, reorder, drop tasks, or cap the count (for example "top 5"). Re-rank and show it again after any change; nothing runs until I approve.
4. Validate: run each approved command with `--dry-run` appended, chained in one Bash call. Its output must list exactly the approved ids in the approved order; a `--only` error (a stack listed out of order) or a missing id means fix the list with me and re-validate.

## Step 5: launch

1. Each repo in the approved order must be on its default branch (`git -C <repo> symbolic-ref --quiet --short refs/remotes/origin/HEAD`, strip `origin/`, fall back to `main` then `master`) with a clean tree (`git -C <repo> status --porcelain` empty): overnight checks out and pulls the default branch itself, and a dirty tree breaks that. Any that isn't: name it and drop it from the command, or stop if I'd rather fix it first.
2. Launch right away, without asking: the approval in Step 4 (or `execute`) is the go. Run `bash <nl>/lib/new-window.sh "<the approved command line>"` (the whole `;` chain as one argument, so repos still run one at a time). It returns at once and opens one terminal window (mintty on Windows, Terminal.app on macOS, the desktop's terminal on Linux) with the run's live output. Never run overnight inside this session (no `run_in_background`): the run would die with the session and its output would be hidden. Tell me in a few lines:
   - the window stays open after the run for its summary, and closing it early stops the run;
   - logs land in `<nl>/logs/<repo>/<date>/`; keep the machine awake;
   - the plain command line, in case I'd rather run it in a terminal of my own;
   - `/review-prs` for the morning.
     If it prints `no terminal window to open here`, relay the command it printed instead.
3. End with a summary: repos migrated, items discovered, tasks planned (ids), and the approved run order with its command.

Do not implement any code in this session; overnight's own task sessions do that.
