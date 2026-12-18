---
name: overnight
description: Ranks the ready tasks across your repos by priority, gets your approval on the order, and launches overnight.sh with exactly that order, detached from the session (in its own terminal window on Windows). Use when the work is already planned and you just want to run it; /nightlight:nightlight calls this as its last step. Run it only when the user asks to run it now, by name or in plain words, never when they only mention it, ask about it, or say to wait.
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

Args, in any order and all optional: `/nightlight:overnight [repo...] [stack] [only <repo>:<id>,...] [top <n>]`.

- **Repos:** each name is a sibling checkout's folder name or a path, and narrows the run to those repos. With none named, the repo set is, in order: the attached --add-dirs (each git checkout is one repo; a folder whose immediate subdirectories are git checkouts means every one of them); else the current working directory's repo when it is a git checkout other than `<nl>`; else every git checkout in the current folder, or beside `<nl>` when that is a clone (it has a `.git`; an installed copy sits in the plugin cache). Resolve each repo to an absolute path.
- **Stack:** a word that is not a repo, `only`, `top` or their values is a stack name (`/nightlight:overnight c0d3ster lead-conversion`, or `/nightlight:overnight lead-conversion` from inside the repo). It needs the repo set to resolve to exactly one repo; if it resolves to more, ask which repo the stack is in, never guess. It restricts the candidates to that stack's tasks and the ranking is stack order: skip step 2 and present the list as is. It combines with `only` and `top`.
- **only:** restricts the candidates to these task ids (local `#<n>`, issue numbers, Linear identifiers), per repo. A caller passes the ids it just planned this way. With exactly one repo and one stack's ids in stack order, the ranking is that order: skip step 2 and present the list as is.
- **top `<n>`:** caps the approved list at the first `n` ranked tasks.

Called from `/nightlight:nightlight`, the repo set, `only` list and any snapshot it already took come from there; don't re-ask for them. Never run code or plan tasks here: this skill only ranks, gets approval, and launches.

## Step 1: candidates

Run the dry-run for every repo in scope: `bash <nl>/overnight.sh <repo> --dry-run` per repo, chained with `;` in one Bash call. Each `<repo>\t<id>\t<stack>\t<title>` line is a task a run would dispatch, already filtered for blocked, needs-human, human-only decisions and existing PRs, in that repo's own dispatch order (file order locally; issue number or Linear creation order with priority regrouping remotely). With a stack, keep only the lines whose `<stack>` column matches it, in dry-run order. No line matches: say the stack has no dispatchable tasks in this repo, list the stacks that the dry-run does show, suggest `/nightlight:nightlight <repo> <stack>` to check what's holding it (blocked, undecided or unplanned members), and stop. Apply `only` if given. No candidates anywhere: say so, with each repo's `skip:` and `unplanned:` lines, suggest `/nightlight:nightlight plan` when anything is unplanned, and stop.

## Step 2: rank

Rank across repos. Hard constraints: within a repo, tasks of the same non-solo stack keep their dry-run order (overnight refuses otherwise), and a repo's own order is the tiebreak. Signals, strongest first:

- explicit priority: `nl:priority:high` / `nl:priority:low` labels, Linear priority (the dry-run order already reflects them; name them in the reason);
- unblocking: a task that `[!]` / `nl:blocked` items, `Depends on` lines or a later stack member waits on;
- an active PRD's next milestone (`docs/prd/*.md` whose `Status:` isn't `done`);
- small, contained fixes ahead of large features when nothing else separates them.

Rank from the titles and those signals. Open a task's full text (TASKS.md block, or `gh api repos/<owner/repo>/issues/<n> --jq .body`, or `get_issue`) only when its title doesn't say enough, and batch those reads in one turn.

## Step 3: approve

1. Present one numbered list: rank, repo, id, stack, title, one-line reason. overnight runs one repo at a time and finishes each with housekeeping, so the run order is grouped: repos in order of their best-ranked task, each repo's tasks in ranked order. Show that grouped order and the exact commands it becomes: `bash <nl>/cli/nightlight overnight <repo> --only <id>,<id>,...` per repo, joined with `;` (a failing repo doesn't stop the next).
2. Ask me to approve, reorder, drop tasks, or cap the count (for example "top 5"). Re-rank and show it again after any change; nothing runs until I approve.
3. Validate: run each approved command with `--dry-run` appended, chained in one Bash call. Its output must list exactly the approved ids in the approved order; a `--only` error (a stack listed out of order) or a missing id means fix the list with me and re-validate.

## Step 4: launch

1. Each repo in the approved order must be on its default branch (`git -C <repo> symbolic-ref --quiet --short refs/remotes/origin/HEAD`, strip `origin/`, fall back to `main` then `master`) with a clean tree (`git -C <repo> status --porcelain` empty): overnight checks out and pulls the default branch itself, and a dirty tree breaks that. Any that isn't: name it and drop it from the command, or stop if I'd rather fix it first.
2. Launch right away, without asking: the approval in Step 3 is the go. Run `bash <nl>/lib/detach.sh <first repo> "<the approved command line>"` (repo paths absolute; the whole `;` chain as one argument, so repos still run one at a time). Never run overnight inside this session any other way (no `run_in_background`): the run would die with the session. The script picks the launch for this machine:
   - **Linux and macOS:** it starts the run detached, waits up to 20 seconds for the repo's lock, and prints the PID, the log path and the stop command. Closing this session doesn't affect the run. If it says the run already ended or a repo was refused, relay that output (usually another run holds the lock) and don't retry or add `--force` unless I ask.
   - **Windows (Git Bash):** it opens one terminal window with the run's live output, which stays open afterwards for its summary. If it prints `no terminal window to open here`, relay the command it printed instead.

   Tell me in a few lines:
   - Linux and macOS: the PID, the log path (`tail -f` follows it), and the stop command exactly as printed. It stops the whole run and releases the lock; housekeeping is skipped, and the next run catches up;
   - Windows: logs land in `logs/<repo>/<date>/` in the state dir (`~/.config/nightlight` unless `NIGHTLIGHT_STATE_DIR` or `XDG_CONFIG_HOME` moves it), and Ctrl+C in the window stops the run and the repos after it (the window then waits for Enter);
   - keep the machine awake;
   - the plain command line, in case I'd rather run it in a terminal of my own;
   - `/nightlight:review-prs` for the morning.
3. End with the approved run order and its command.
