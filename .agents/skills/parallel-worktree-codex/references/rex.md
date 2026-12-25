# Rex as an optional Codex launcher

Use this only when the user asks for Rex, or already wants its tabs/panes used. The coordination, isolation, review and cleanup rules in [SKILL.md](../SKILL.md) and [orchestration.md](orchestration.md) still apply. Rex does not manage Codex subagents or Git worktrees.

Notes marked "observed" come from Rex server build 2522 on macOS. Prefer the installed `--help` and actual state when they differ.

## Guard

- Before any Rex command that acts on a session, require a non-empty `REX_BLOCK` and a current session from `rex whoami --json`. Otherwise use a Codex-native or plain Git workflow, or ask the user to start Codex in a Rex tab.
- Read `--help` for the subcommands you use; `rex skill show` prints Rex's own agent guide.
- Do not restart or stop the Rex server, edit `init.lua` or app settings, or turn on Remote Control without authorization.
- Target full IDs. Labels can be duplicated. Never send input to your own block (`$REX_BLOCK`).

Terms: a Rex *session* is a workspace, a *window* is a tab, and a *block* is a pane.

## Start a worker

Provision and verify the worktree first ([manual provisioning](orchestration.md#safe-manual-worktree-provisioning-for-parallel-writers)). Then open one unsplit window per worker:

```bash
test -d "$worktree" || exit 1
created=$(rex window new "$label" -c "$worktree" --focus=false --json) || exit 1
window_id=$(printf '%s' "$created" | jq -er '.window_id')
block_id=$(printf '%s' "$created" | jq -er '.block_ids[0]')
rex block call -b "$block_id" process | jq '.foreground | {pid, name, cwd}'
```

- **A missing `-c` directory is not an error: the shell starts in the home directory** (observed). Do not send anything until `foreground.cwd` matches the worktree's real path (`pwd -P`; `/tmp` is `/private/tmp` on macOS).
- Start `codex` from that shell with options confirmed by `codex --help`, then check that the foreground process and cwd are the expected ones.
- If a create command times out, check `rex window ls --json` before retrying.

## Send, observe, stop

```bash
rex capture -b "$block_id" --trim | tail -n 60     # confirm an empty Codex prompt first
rex send -b "$block_id" "Read $task_file and follow it exactly. Stop when it is done." &&
  rex send-key -b "$block_id" enter
```

- `rex send` types text verbatim and does not press Enter. Keep the request to one line; a newline may submit it early. Never send to a shell, a trust/approval/authentication dialog, or a worker that is mid-turn.
- `rex block call -b ID program_status` lists what a program reports about itself. Do not assume Codex reports anything: an empty list means unknown, not idle. Even a reported `done` or `idle` only means the turn stopped. Read the screen and check Git state.
- `rex wait` waits for a program or block to *end*, not for a turn to finish. Poll with a short limit instead, and do not treat a timeout as failure or as permission to resend.
- Closing the Rex app leaves workers running. After a server restart, reconcile blocks, processes and Codex session IDs before resuming anything.

## Cleanup

With cleanup authorized and ownership confirmed: end Codex normally and confirm the shell is back in the foreground, recheck changes, run `git worktree remove` without `--force`, and only then `rex window close "$window_id"` for windows this run created. Closing a window ends every program in it. Do not close the coordinator's window or anything pre-existing, and use `rex kill` only on a session this run created.
