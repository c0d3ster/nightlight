# PRD: Linear without an API key

Status: active, 2026-12-01, revised 2026-12-18 for Linear's PascalCase MCP tools and 2026-12-21 while building M1 to M6. Owner: c0d3ster.
Inputs: [`docs/prd/task-sources.md`](task-sources.md) (Linear source as built), [`docs/prd/plugin-packaging.md`](plugin-packaging.md)

## Summary

Linear mode needs two credentials today: the Linear MCP login for every write, and a `LINEAR_API_KEY` in an `.env` file for every read the runner and skills make in bash. A plugin can ship the MCP server config, and the user logs in once, but it can't make people create a key and paste it into a file. This PRD makes the MCP login enough on its own: every read moves to the MCP, and the key is removed. (Until 2026-12-21 the plan kept it as a fallback. The plugin directory's validation flagged it, so it went.)

## Problem

`load_task_source` refuses to load Linear mode without the key, so `/discover-tasks` and `/plan-tasks` fail before they start even though every tracker write they make already goes through the MCP. The runner uses the key for six things:

| Use | Where |
|---|---|
| Eligibility gate and discovered count | `ts_is_eligible`, `ts_discovered_count` (`overnight.sh`, `plan.sh`) |
| Task listing and dispatch order | `ts_list_tasks` |
| Duplicate lookup for the skills | `ts_find_related` |
| `queued` and `started` status writes, ledger restores | `ts_linear_set_status`, `ts_linear_move`, `ts_linear_ledger_prune` |
| Stack notes read | `ts_stack_notes_export` |
| Stats counters | `ts_stats_counts` (`stats.sh`) |

Once nightlight is a plugin (see `plugin-packaging.md`), the key would sit in a state folder the user never otherwise opens, and setup would depend on a step people skip.

## Goals

1. With the Linear MCP logged in and no `LINEAR_API_KEY` anywhere, `/discover-tasks`, `/plan-tasks`, `/migrate-tasks` and `/tidy-issues` work in a Linear repo, including the duplicate lookup.
2. With no key, `overnight.sh <linear-repo>` lists, orders and dispatches tasks, writes `queued` and `started`, reads stack notes, and runs housekeeping, with the same dispatch order the key path produces for the same issues.
3. Nothing in the plugin reads, sends or names an API key.
4. An expired or missing MCP login fails the repo once, up front, with a message naming the fix, instead of failing every task.
5. A malformed tracker read from the MCP never dispatches a task: it fails the repo loudly.

## Non-goals

- Changing the GitHub or local sources. `gh` is already authenticated and stays.
- Machines where nobody can complete the MCP login. Linear mode doesn't support them.
- Parallel dispatch or any change to how one task session works.

## Users

- **Plugin users** with a Linear team, who set up the MCP once and never create a key.

## Design

### Access

The Linear MCP login is the only way in. `load_task_source` needs just `linear.teamId`. An old key in the state dir's `.env` is ignored and not exported to sessions.

### One snapshot

The key path today fetches and filters issues inside `ts_linear_fetch`, then lists and orders them in jq. Split that in two:

1. **Fetch** writes one normalized snapshot file per run: every open issue on the team carrying an `nl:*` section label (id, identifier, title, description, labels, state, priority, created time, comments), plus the team's statuses. It comes from a short `claude -p` session (small model, only the read tools it needs, built-in tools off, every known write tool denied) that is given the exact calls to make: `GetCurrentUser`, the team, then every `ListIssues` page. **The model doesn't write the snapshot.** `lib/linear-mcp.jq` parses the server's own tool results out of the session's event stream, counts only calls whose arguments match the ones it was given, and fails unless the pages join up from the first issue to a page whose `hasMore` is false (`ListIssues` returns no total). A dropped page, a cut-off result or a changed filter fails the repo, and issue text can't be reworded.
2. **Everything else reads the snapshot:** eligibility, listing, priority grouping, stack inheritance and discovered count, in the existing bash and jq.

A `jq` check runs on every snapshot before anything reads it. A failed check, a failed `GetCurrentUser` or a session error fails the repo with the exact reason, the same exit code 2 path `ts_is_eligible` uses for a failed lookup.

**Stack notes are not in the snapshot.** A stack's second task needs the entry the first one wrote during the same run, and a copy from the start of the run would lack it and lead to a second document. The stack's document is read fresh for each stacked task.

**The sweep.** `lib/sweep-stacks.sh` also reads open stacks and stack notes, from inside the housekeeping session. That session reads them over the MCP and passes them with `--tracker <dir>`. A missing `open-stacks` file stops the sweep, so a failed read never makes a stack look finished.

### Status writes

Bash can't write status. Each write moves to a session that already exists:

- **`started`:** the task session sets its own issue to the `started` status as its first action, through `UpdateIssue` with the status's state ID, and says so in its `TASK_RESULT` note if the write failed.
- **`queued`:** the dispatch list only exists after ordering, which is after the fetch, so a second short session runs then, with only `RetrieveEntities` and `UpdateIssue` allowed, given the exact identifiers and target status. It reports which writes failed; failures warn and continue, as status writes do today.
- **Ledger restores:** housekeeping already runs over the MCP and gets the restore list in its prompt, built from `logs/<repo>/status-ledger.json`.

`queued` moves are written to the ledger before the session runs, so a move it made but didn't report can still be restored. The ledger stays the record of each issue's original status.

### Who runs the loop

`overnight.sh` stays the supervisor: the lock, leftover-process checks, Ctrl+C handling, rate-limit waits and one fresh `claude -p` per task are bash and already tested. The MCP-only work (fetch, `queued` writes) runs as short sessions the loop starts, so no step depends on one session staying alive all night. The ordering stays in jq over the snapshot.

Considered and not chosen: one orchestrator session that fetches, orders and launches each task through Bash. A task outlasts the Bash tool's 10-minute foreground limit, so it would have to wait on background tasks, which is unverified in headless mode, and a crash in it ends the night. Revisit if Claude Code gets a supported way for a headless session to supervise long child processes.

### Tool names

Linear's MCP server renamed its tools to PascalCase and changed several of them, so this was more than a rename. #200 moved every prompt, skill, the allowlist in `.claude/settings.json` and the tests to the new names and removed the snake_case rules. The table records the mapping the rest of this PRD uses.

| Was | Now | What changed |
|---|---|---|
| `whoami` | `GetCurrentUser` | |
| `list_teams`, `get_team` | `ListTeams`, `RetrieveEntities` (Team) | |
| `list_issues` | `ListIssues` (Team view, `filter`), `SearchEntities` for text lookups | Text search moved to `SearchEntities` |
| `get_issue`, `list_comments` | `RetrieveEntities` (Issue, `selectByType` for comments) | Takes identifiers like `ENG-142` and returns the UUID the write tools need |
| `list_issue_statuses` | `RetrieveEntities` (Team, `issueStates`) | No separate tool |
| `list_issue_labels`, `create_issue_label` | `ListIssueLabels`, `CreateIssueLabel` | |
| `save_issue` | `CreateIssue`, `UpdateIssue` | Updates take the issue's UUID. Status is a state ID or type, so a status name in `linear.statuses` is resolved to its ID through the team's `issueStates`. Labels on update are add/remove deltas, so a write no longer replaces the whole label set |
| `save_comment` | `PostComment` | Target is `{type: Issue, id: <UUID>}` |
| `list_projects`, `list_milestones` | `ListProjects`, `SearchEntities` (Project), `RetrieveEntities` (Project) | |
| `save_project`, `save_milestone` | `CreateProject`, `UpdateProject`, `CreateProjectMilestone`, `UpdateProjectMilestone` | |
| `get_document`, `list_documents` | `RetrieveEntities` (Document), `ListDocuments` | |
| `save_document` | `CreateDocument`, `UpdateDocument` | No append. A stack-notes entry is added with a `patch` operation that inserts it after the document's last line |
| `delete_*` | `Delete*`, `RemoveTeamMember` | All denied (#196) |

### Stats

`stats.sh` starts one short MCP session that returns the three counts (`overnight`, `manual`, `blocked`) as JSON, using the same label queries as `ts_stats_counts`. A failed session prints `n/a` for Linear counts and a one-line reason, and the rest of the stats still print.

### Docs and plugin

README and `rules/overnight.md` describe the MCP setup only, and the README tells 1.0 users to delete and revoke the old key.

## Milestones

Stacks: `linear-mcp: M7 -> M1 -> M2 -> M3 -> M5 -> M6`, `linear-skills: M7 -> M4`

### M1: Snapshot contract on the key path

Status: in review
Splits `ts_linear_fetch` into a fetch that writes the normalized snapshot and readers that use only the snapshot. Adds the schema check and the `complete` flag. The key path is the only fetcher in this milestone, so behavior doesn't change.
Acceptance: `ts_is_eligible`, `ts_list_tasks`, `ts_discovered_count` read only the snapshot file (`ts_stack_notes_export` reads fresh, see above). A test feeds a fixture snapshot and asserts the same dispatch order and stack columns as the current code produces for the same issues. A snapshot with `complete: false`, a missing field or bad JSON fails with exit code 2 and a message naming the check. `bash test/run.sh` passes.
Depends on: M7
Open decision: none

### M2: MCP fetcher and access mode

Status: in review
Drops the key and the GraphQL path, and adds the MCP fetch session that writes the snapshot. Runs `GetCurrentUser` first, so an expired login costs one cheap call instead of a night of failed tasks.
Acceptance: `overnight.sh <repo> --limit 1` against a disposable Linear team dispatches the first task in Linear's own priority and creation order. With a logged-out MCP, the run stops before dispatch with one message naming `/mcp` as the fix. Tests stub the fetch session's output.
Depends on: M1
Open decision: none

### M3: Status writes without the key

Status: in review
Moves `started` into the task prompt, adds the post-ordering `queued` session, and passes ledger restores to housekeeping.
Acceptance: with no key, a `--limit 2` run moves the two dispatched issues to `queued` at the start and each to `started` as it runs, and records both in the ledger. Killing the run mid-task and running again restores the unfinished issue's original status through housekeeping. A test asserts the task prompt includes the exact `started` call.
Depends on: M2
Open decision: none

### M4: Skills read Linear through the MCP only

Status: in review
`/discover-tasks`, `/plan-tasks`, `/migrate-tasks` and `/tidy-issues` stop calling `ts_find_related` and other key-path helpers in Linear mode. The duplicate lookup uses `SearchEntities` (`entityType: Issue`, `includeArchived: true`) for each candidate's phrase, and `ListIssues` with a `$contains` filter for exact references (`PRD:` and `Migrated from TASKS.md`), since `SearchEntities` matches by meaning.
Acceptance: with no key in any env file, `/discover-tasks` on a Linear repo with an approved PRD lists candidates, shows matches for a unit that already has an issue, and creates the approved issues. A static test asserts no skill text runs `ts_find_related` for Linear mode.
Depends on: M7
Open decision: none

### M5: Stats without the key

Status: in review
`stats.sh` uses an MCP session for Linear counts, per the Stats section.
Acceptance: with no key, `stats.sh` prints Linear counts matching a manual count in the Linear UI for the same team. With the MCP logged out it prints `n/a` and a reason, and the GitHub and local repos still print. A test covers the `n/a` path with a stubbed failing session.
Depends on: M2
Open decision: none

### M6: Docs

Status: in review
README, `CLAUDE.md` and `plugin-packaging.md` updated per the Docs and plugin section.
Acceptance: the README's Linear setup works top to bottom on a machine with no key. `grep` finds no statement that Linear mode requires `LINEAR_API_KEY`.
Depends on: M3, M4, M5, M7
Open decision: none

### M7: PascalCase tool names

Status: done (#200)
Moves every prompt, skill, `rules/overnight.md`, the `.claude/settings.json` allowlist and the tests to the new tool names per the Tool names section, and removes the snake_case rules. Status writes resolve names to state IDs, and stack-notes entries are appended with a patch.
Acceptance: `grep -rE 'mcp__linear__[a-z_]+|\b(save_issue|save_comment|save_document|list_issues)\b'` over `.claude`, `rules`, `lib` and `overnight.sh` finds nothing. Against a disposable Linear team on the current server, `/nightlight:plan-tasks` creates a labeled issue in a milestone, a task session appends a stack-notes entry without changing earlier ones, and housekeeping moves an issue to the `review` and `done` statuses by name. Every allowed tool name matches one the server lists. `bash test/run.sh` passes.
Depends on: none
Open decision: none

## Open questions

None.
