# PRD: Web sessions

Status: draft, 2026-12-18. Owner: c0d3ster.
Inputs: [`docs/prd/linear-without-api-key.md`](linear-without-api-key.md) (its MCP sessions need the session runtime below), [`docs/prd/plugin-packaging.md`](plugin-packaging.md), PRs #195 (model-invoked skills) and #196 (PascalCase Linear deletes), Anthropic's [code-review plugin](https://github.com/anthropics/claude-plugins-official/tree/main/plugins/code-review) (Apache 2.0)

## Summary

nightlight assumes your own machine: overnight starts one `claude -p` per task and detaches from the session, and `/nightlight:review-prs` depends on Claude Code's built-in `/code-review`. Cloud sessions (Claude Code on the web and claude.ai chats) keep working while you're away, so they can run the whole flow without your computer. This PRD adds a session runtime that runs overnight through subagents, replaces `/code-review` with nightlight's own stack-aware reviewer, and checks every skill on the web.

## Problem

- **`claude -p` may not be signed in.** In a claude.ai Project session on 2026-12-18, `claude -p` failed with "Claude Code isn't signed in inside this container". Informal overnight runs in other remote sessions worked, so it depends on the surface. When it fails, the runner can't start a single task.
- **Detaching doesn't fit.** `lib/detach.sh` exists so a run outlives the session. A cloud session keeps running only while its turn does, and stops background processes soon after it goes idle.
- **`/code-review` is missing on the web,** and `/nightlight:review-prs` stops at Phase 4 without it. It also reviews one diff in isolation: it doesn't see the parent PR, the stack notes, the task's acceptance criteria or `rules/overnight.md`.
- **The web install is untested.** The skills call scripts under the plugin root and the guard hook runs `${CLAUDE_PLUGIN_ROOT}/lib/guard.sh`. If either is missing on a surface, every `git`, `gh` and `rm` call is blocked, since the guard fails closed.

## Goals

1. In a session runtime, `/nightlight:overnight` runs the approved order to the end with no further input: the same branches, PRs, stack notes, `TASK_RESULT` lines and housekeeping a local run produces for the same tasks.
2. `/nightlight:review-prs` reviews with nightlight's own reviewer on every surface, and its findings cite the task's acceptance criteria and stack context where they apply.
3. One check decides whether a run uses `claude -p` (local) or subagents (session), and a flag overrides it.
4. Every skill is checked on Claude Code on the web and in a claude.ai chat, and the README states what works where.

## Non-goals

- **Scheduling.** Starting a run at a set time is a separate feature.
- **Changing the local runner.** Local runs keep `claude -p` per task, the lock, rate-limit waits and `detach.sh`.
- **Parallel tasks.** Tasks still run one at a time, as usage limits are shared.

## Users

Anyone running nightlight from a cloud session, and anyone using `/nightlight:review-prs`, which moves to the new reviewer everywhere.

## Runtime

`lib/runtime.sh` adds `nl_runtime`, which prints `local` or `session`:

- `NIGHTLIGHT_RUNTIME=local|session` wins when set, as does `overnight.sh --session` or `--local`.
- Otherwise, `local` unless `CLAUDE_CODE_REMOTE=true`. When it is set, one cheap `claude -p` auth probe decides: signed in means `local` (the runner works as it does today), not signed in means `session`.

The skills call it once and say which runtime they picked.

## Session runner

The ordering, branch names, base branches, stack notes, retries and prompts stay in `overnight.sh`, so both runtimes produce the same run. A task's prompt depends on the task before it (its branch and stack-notes entry), so the runner hands out one step at a time instead of a whole plan:

- `overnight.sh <repo> --only <ids> --session-step <state-file>` creates the state file on the first call (run number, dispatch list, lock) and prints one JSON object per call: `{"kind": "task", "id", "position", "branch", "base", "prompt"}`, then `{"kind": "housekeeping", "prompt"}`, then `{"kind": "done"}`.
- `overnight.sh --session-record <state-file> '<TASK_RESULT line>'` records a result. The next step reads it the way `dispatch` reads a `claude -p` result today, including the interrupted-attempt retry.
- **Usage limits:** a session run waits them out the same way a local run does. When a task-runner stops on a usage limit, `--session-record` gets the reset time (from the limit message, through the parser `check_rate_limit_block` uses) and the next step is `{"kind": "wait", "until": <epoch>}`. The skill sleeps in Bash calls under 10 minutes each until then, and steps again, which retries the same task from a clean branch. The same cap of 3 waits per task applies.
- `/nightlight:overnight` in a session runtime loops: step, start a `nightlight:task-runner` subagent with that prompt, record its `TASK_RESULT`, until `done`. Each task gets a fresh subagent, so no task sees another's context. The skill keeps its turn running until the run ends, then reports the run order, the PRs and anything blocked.
- `nightlight:task-runner` is a new agent with Read, Edit, Write, Grep, Glob and Bash, and no Agent tool. Its system prompt is `rules/overnight.md`, the same rules a `claude -p` task gets.
- **Linear mode:** the runner reads and updates Linear through short `claude -p` sessions (`lib/linear-mcp.sh`), which can't start here either. In a session runtime they run as subagents instead, each limited to the same few Linear tools. How their results get back to the runner still has to be designed: locally `lib/linear-mcp.jq` checks the server's own answers in the session's event stream, and a subagent doesn't give the runner one. The same completeness checks have to hold, so a dropped or cut-off read still stops the run.

## Reviewer

nightlight's reviewer follows the pipeline of Anthropic's code-review plugin, which the built-in `/code-review` grew from, and adds what a stack needs. The plugin's own command can't be called as is: it uses `gh pr` (GraphQL, blocked in cloud sessions), and it reviews one PR with no stack or task context.

What it keeps from the plugin:

- **Independent reviewers in parallel:** two that check the diff against the repo's `CLAUDE.md` files scoped to the changed paths, and two that look for bugs in the changed code only.
- **A validation pass:** every finding goes to its own subagent that confirms it against the code, and only confirmed findings survive.
- **A high-signal bar:** flag code that won't parse or run, logic that is wrong for every input, and rule breaks you can quote. Not style, not input-dependent guesses, not pre-existing issues, not what a linter catches.

What it adds:

- **Stack context:** each reviewer gets the PR's own diff (`<own_base>..origin/<head>` from `pr-review.sh list`), its parent PR and the latest stack-notes entry, so it doesn't flag the parent's work or miss a break with it.
- **Acceptance criteria:** a third check compares the diff with the task's acceptance criteria, which Phase 5 currently looks up separately. An unmet criterion is a finding like a bug.
- **nightlight's rules:** task branches never touch task-state files, schema changes stop at the schema, and no `--no-verify`, as quotable rules alongside `CLAUDE.md`.
- **REST only,** through `pr-review.sh` and `gh api` GETs.

The orchestrator is the `/nightlight:review-prs` session itself, since subagents can't start subagents. Phase 4 starts the reviewer agents for every PR in parallel (none checks anything out), then the validators for their findings. The review level picks the models and how many reviewers run: `low` runs one bug reviewer and one rules reviewer with no validation pass, `high` (the default) runs the full set. Each surviving finding is one line: path, line, `important|nit|pre-existing`, the claim, a failure scenario. Phase 5 triages those as it does today, and `/code-review` is no longer called.

## Milestones

Stacks: `runtime: M1 -> M2 -> M3`, `review: M4 -> M5`, `solo: M6`

### M1: Runtime detection

Status: todo
Adds `lib/runtime.sh` with `nl_runtime`, `NIGHTLIGHT_RUNTIME`, and `--session` / `--local` on `overnight.sh`.
Acceptance: tests cover the override, `CLAUDE_CODE_REMOTE` unset (local), and set with a stubbed probe that succeeds (local) or fails (session). `overnight.sh --session --dry-run` lists the same tasks as `--dry-run`. `bash test/run.sh` passes on Linux and macOS.
Depends on: none
Open decision: none

### M2: Step and record interface

Status: todo
Adds `--session-step` and `--session-record` per the Session runner section, built on the existing prompt builders and dispatch bookkeeping.
Acceptance: a test runs a three-task fixture (two stacked, one solo) through step and record with stubbed results and asserts each step's branch, base and prompt match what `dispatch` would build for `claude -p`, that the second stacked task's prompt carries the first one's stack-notes entry, and that the housekeeping prompt lists all three results. A second `--session-step` while the first run's state file is live refuses with the lock message.
Depends on: M1
Open decision: none

### M3: Session runs from /nightlight:overnight

Status: todo
Adds `nightlight:task-runner` and the session loop to `/nightlight:overnight` (and through it, `/nightlight:nightlight`).
Acceptance: in a cloud session against a disposable repo, a `top 3` approved run with two stacked tasks and one solo task opens three PRs with the right bases, appends two stack-notes entries, runs housekeeping, and ends with a report, with no input after the approval. A task-runner call that matches a deny rule is caught by the guard the skill registered (checked with a test call), since the guard has to cover subagents before this ships. A run that hits a usage limit waits for the reset and finishes, and a test drives the `wait` step with a stubbed limit message.
Depends on: M2
Open decision: none

### M4: nightlight's reviewer

Status: todo
Adds the reviewer and validator agents and the review steps per the Reviewer section, with its output format.
Acceptance: against a fixture PR whose diff adds a bug, touches `TASKS.md` on a task branch and misses one acceptance criterion, the review returns all three as `important` with file and line. Against a clean fixture PR it returns no `important` findings. A finding the validator can't confirm is dropped. The agents' tools exclude Edit, Write and Agent, and nothing calls `gh pr`.
Depends on: none
Open decision: none

### M5: review-prs uses nightlight's reviewer

Status: todo
Phase 4 runs nightlight's reviewer per PR. Phase 5 drops its separate acceptance-criteria lookup, since the reviewer gets the criteria. README and the skill description stop naming `/code-review`.
Acceptance: `/nightlight:review-prs review-only` on a repo with two stacked PRs reports findings for both in a claude.ai chat and in the terminal. `grep -r code-review .claude/skills README.md` finds nothing.
Depends on: M4
Open decision: none

### M6: Web install check

Status: todo
Adds the plugin on claude.ai and in a Claude Code web session, runs each skill once (read-only where it has a mode for that), and records the result. Fixes what breaks: a missing plugin root or guard, a script path, an MCP name.
Acceptance: a README table lists each skill against terminal, Claude Code on the web and claude.ai chat, with every cell checked by hand. A skill that can't work on a surface says why in the table, and the skill tells you the same when you start it there.
Depends on: none
Open decision: none

## Open questions

1. In Linear mode, how does the runner check what a subagent read, with no event stream to parse? See Session runner. Settle it before M3 is planned.
