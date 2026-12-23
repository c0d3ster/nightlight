# PRD: Task sources

Status: done, 2026-12-01. Owner: c0d3ster.
Inputs: replaces `docs/plans/multi-task-source.md` (deleted with this PRD). Follow-up: [`docs/prd/linear-without-api-key.md`](linear-without-api-key.md).

## Summary

nightlight reads its backlog from one of three sources per target repo: local `TASKS.md` (the default), GitHub Issues, or a Linear team. The shared foundation was built once and proven on GitHub first, then Linear added only what differs. Every milestone below has shipped; this PRD records the decisions so later work builds on them instead of a plan doc.

## Problem

`TASKS.md` was the only backlog. Repos whose work already lives in GitHub Issues or Linear had to mirror it into a file, and the file's sections, stack tags and archive had no equivalent in a tracker.

## Goals

1. A repo picks its source with `taskSource` in `docs/nightlight-meta.json`; a repo with no field behaves exactly as before.
2. The runner, housekeeping and the skills share one contract, so a source is one module plus its write path.
3. Remote sources need no file commits on a normal run.
4. Nothing is dispatched from text a stranger can write.

## Non-goals

- GitHub sub-issues or "blocked by" relations as the stack model. Stacks stay `nl:stack:<name>` labels so all three sources match one to one; revisit only if labels prove clumsy.
- Custom Linear workflow states. Labels carry nightlight's sections, so a team needs no admin setup.

## Users

- **Repo owners** choosing where their backlog lives.
- **Overnight runs and the skills**, which read and write through the contract.

## Design

### Switch and contract

`taskSource` is `local` (default), `github` or `linear`; only the chosen block (`github.repo`, `linear.teamId`, `linear.statuses`, optional `labels`) is read. `lib/task-source.sh` loads `lib/task-source-<name>.sh`, and every module implements `ts_is_eligible` (exit 0, 1, or 2 for a failed lookup, never reported as "no tasks"), `ts_list_tasks` (`id\tstack\tblockfile`, the blockfile a synthesized task body), `ts_task_result_re`, `ts_find_related`, `ts_ensure_group` / `ts_close_group`, and for remote sources the stack-notes and stats hooks. `TASK_RESULT` takes the source's own id (`#<n>` for local and GitHub, the bare identifier for Linear). `--stop-after` needs numeric ids (`TS_NUMERIC_IDS`) and errors on Linear.

### Labels

| TASKS.md | Remote source |
|---|---|
| Agent-Ready, Verify, Research, Decisions, Discovered | `nl:agent-ready`, `nl:verify`, `nl:research`, `nl:decision`, `nl:discovered` |
| `[stack: <name>]` | `nl:stack:<name>` (none inherits the previous, `nl:stack:solo` is solo) |
| `[!]`, `[/]` | `nl:blocked`, `nl:needs-human`, set only by housekeeping |
| `[ ]` / `[x]` | the tracker's own open or closed state |
| `docs/stack-notes/<stack>.md` | tracker notes: a Linear document or a GitHub tracking issue per stack |
| `docs/tasks-archive/` | the tracker's closed history |

Names are overridable through `labels`. Missing labels are created on first use. Contradictory labels from a partial write are flagged by housekeeping, never silently fixed. Dispatch order: GitHub by issue number with `nl:priority:high` / `nl:priority:low` reordering whole groups; Linear by creation time with native priority reordering whole groups.

### Skills

`/plan-tasks` and `/discover-tasks` detect the source per repo. Remote mode writes issues and labels on approval and skips the commit-and-PR finalize. Both skills look up related open and closed items for every candidate, confirm "looks implemented" matches with `task-scout` in verify mode, and ask per match; nothing is dropped silently. `task-scout` and `task-investigator` stay read-only and source-neutral.

### Housekeeping

Reconciling `TASK_RESULT` against real git and PR state is shared. Remote housekeeping closes an issue only after its PR merges (PR bodies never use closing keywords), labels blocked and needs-human issues with a comment, adds `nl:overnight` on close for the counters, and reads stack notes from the tracker. A normal remote run commits nothing; only removing a legacy stack-notes file opens a housekeeping PR.

### GitHub

All GitHub calls are REST through `gh api` (cloud sessions can't use the GraphQL-backed `gh` subcommands). Trust boundary: only labeled issues are dispatched, and applying a label needs triage access; comments are included only from `OWNER`, `MEMBER` or `COLLABORATOR` authors. A non-solo stack is also a milestone, closed when the stack finishes.

### Linear

Reads go through short `claude -p` sessions over the Linear MCP since 1.1.0 (see [`linear-without-api-key.md`](linear-without-api-key.md), which removed the API key M11 and M12 below were built on); every write runs in a `claude -p` session through the Linear MCP, after the OAuth persistence gate passed (7 headless launches reused the login). Issue status follows the work through `linear.statuses` and a ledger that restores issues the runner moved. A non-solo stack is a milestone inside a Project named after the PRD; only `/plan-tasks` creates them. One team per repo. Making the key optional is [`linear-without-api-key.md`](linear-without-api-key.md).

## Milestones

Stacks: `foundation: M1 -> M2 -> M3`, `github: M4 -> M5 -> M6 -> M7 -> M8 -> M9`, `linear: M10 -> M11 -> M12 -> M13 -> M14 -> M15`, `remote: M16 -> M17`

### M1: Local module with no behavior change

Status: done
`lib/task-source-local.sh` holds the old split and gate; the local regex stays exactly `#([0-9]+)`.
Acceptance: a local run is unchanged.
Depends on: none
Open decision: none

### M2: Generic TASK_RESULT and --stop-after

Status: done
Matching uses `ts_task_result_re`; `--stop-after` checks `TS_NUMERIC_IDS`.
Acceptance: local and GitHub ids match; `--stop-after` errors on Linear.
Depends on: M1
Open decision: none

### M3: taskSource config and module selection

Status: done
`load_task_source` reads the meta file and loads the module.
Acceptance: a repo with no `taskSource` runs as local.
Depends on: M2
Open decision: none

### M4: GitHub module

Status: done
Listing, eligibility, result regex, comment author filter, REST-only access, priority labels.
Acceptance: issues list in number order with stack columns; unlabeled and stranger-labeled issues aren't dispatched.
Depends on: M3
Open decision: none

### M5: Script eligibility through the module

Status: done
`plan.sh` and `discover.sh` use `ts_is_eligible`.
Acceptance: no-arg runs skip repos with no open work.
Depends on: M4
Open decision: none

### M6: Skill mode detection and dedupe

Status: done
Remote write paths, skipped finalize, related-item lookup with `task-scout` verify.
Acceptance: a remote discover creates labeled issues and opens no PR.
Depends on: M5
Open decision: none

### M7: Remote housekeeping

Status: done
Close on merge, blocked and needs-human labels, contradictory-label flagging.
Acceptance: an issue closes only after its PR merges.
Depends on: M6
Open decision: none

### M8: GitHub permissions and docs

Status: done
Narrow allow and deny entries, README and `CLAUDE.md` sections.
Acceptance: delete-shaped `gh` calls are denied.
Depends on: M7
Open decision: none

### M9: GitHub milestones per stack

Status: done
`ts_ensure_group` / `ts_close_group` for GitHub.
Acceptance: a finished stack's milestone closes and reopens on resume.
Depends on: M8
Open decision: none

### M10: Linear OAuth persistence gate

Status: done
Passed 2026-11-03: 7 headless launches reused the login. Multi-day token refresh and parallel launches weren't tested.
Acceptance: independent headless sessions reuse the MCP login.
Depends on: M3
Open decision: none

### M11: Linear key resolution

Status: done
`LINEAR_API_KEY` from the repo's env files, then nightlight's.
Acceptance: the first gitignored match wins; a tracked file warns.
Depends on: M10
Open decision: none

### M12: Linear module

Status: done
GraphQL listing with priority grouping and `TS_NUMERIC_IDS=0`.
Acceptance: dispatch order matches creation time within a stack.
Depends on: M11
Open decision: none

### M13: Linear writes over the MCP

Status: done
Housekeeping and skill writes through `mcp__linear__*`; Project and milestone per stack from `/plan-tasks`.
Acceptance: a task session reads its issue and housekeeping closes it after merge.
Depends on: M12
Open decision: none

### M14: Linear status follows the work

Status: done
`linear.statuses` and the status ledger.
Acceptance: an interrupted run's issues return to their original status.
Depends on: M13
Open decision: none

### M15: Linear permissions, migration and docs

Status: done
Narrow MCP allow list, `migrate.sh --to linear`, README and `CLAUDE.md`.
Acceptance: delete tools are denied; a TASKS.md repo migrates to a Linear team.
Depends on: M14
Open decision: none

### M16: PR-less remote housekeeping

Status: done
Counters from `nl:overnight`, stack notes in the tracker, legacy notes fallback (NITE-19).
Acceptance: a normal remote run commits nothing.
Depends on: M7, M13
Open decision: none

### M17: Migrate existing GitHub issues

Status: done
`/migrate-tasks` adopts a repo's existing issues without a TASKS.md.
Acceptance: existing issues get section labels and dispatch.
Depends on: M16
Open decision: none

## Open questions

None.
