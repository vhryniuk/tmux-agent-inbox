# tmux-agent-inbox

A small tmux plugin for keeping track of coding agents. It marks panes as working, blocked, or finished and gives you a quick way to jump to the ones that need attention.

> **Very early stage:** this is experimental software. The setup, options, and state model may change.

![tmux-agent-inbox dashboard showing agent activity in tmux](assets/tmux-agent-inbox-dashboard.png)

## What it does

- Adds a compact agent summary to the tmux status line
- Opens an agent dashboard with `prefix + o`
- Jumps to the next blocked or completed agent with `prefix + n`
- Uses lifecycle events instead of polling processes
- Stores state in tmux pane options; no daemon or database
- Supports Claude Code, Codex, Pi, and custom scripts

[`fzf`](https://github.com/junegunn/fzf) is optional but recommended. Without it, the dashboard falls back to tmux `choose-tree`.

## Requirements

- tmux 3.2+ (currently tested with 3.6)
- POSIX `/bin/sh`
- [`fzf`](https://github.com/junegunn/fzf) — optional, but recommended

## Install

### TPM

Add this to `.tmux.conf`:

```tmux
set -g @plugin 'vhryniuk/tmux-agent-inbox'
```

Then press `prefix + I` to install it.

For a local checkout:

```tmux
run-shell /absolute/path/to/tmux-agent-inbox/tmux-agent-inbox.tmux
```

Reload your tmux configuration after changing the setup.

## Configuration

The plugin works without configuration. These are the built-in defaults:

```tmux
set -g @agent-inbox-dashboard-key "o"
set -g @agent-inbox-next-key "n"
set -g @agent-inbox-dashboard "auto" # auto | fzf | native
set -g @agent-inbox-status "on"
set -g @agent-inbox-status-style "badges" # badges | plain
set -g @agent-inbox-ascii "on"
set -g @agent-inbox-mark-visible-done-seen "on"
set -g @agent-inbox-notify "off" # off | bell | desktop | both | smart
```

Use an empty dashboard or next key to disable that binding. Set `@agent-inbox-ascii` to `off` for Unicode symbols.

The default status segment looks like this:

```text
agents  ! 2  + 1  * 3
```

`!` is blocked, `+` is completed and unseen, and `*` is working. The segment is hidden when there is nothing to show.

The plugin appends this segment to `status-right` automatically, so no extra status-line entry is needed in `.tmux.conf`. Keep `@agent-inbox-status` set to `on` and load the plugin after any configuration that replaces `status-right`.

### Shortcuts

```text
prefix + o   open the agent dashboard
prefix + n   jump to the next agent needing attention
prefix + (   switch to the previous tmux session
prefix + )   switch to the next tmux session
```

The plugin adds the first two bindings. `prefix + (` and `prefix + )` are built into tmux and continue to work normally.

### Dashboard

With `fzf`, `prefix + o` opens a grouped list with pane previews.

```text
1-9       jump to an agent
Up/Down   move the selection
f         search
Ctrl-G    leave search
Enter     jump or toggle a group
Tab       collapse/expand a group
s         create a tmux session
w         create a window
x         kill the selected agent pane (with confirmation)
Esc       close
```

Without `fzf`, the plugin opens tmux `choose-tree`. Its standard controls include Up/Down to navigate, Enter to switch, `+`/`-` to expand or collapse, `C-s` to search, `v` to toggle the preview, and `q` to close. Session and window creation are available only in the fzf dashboard.

A completed pane becomes seen when focused. By default, completion in a pane already visible in an attached session is considered seen immediately. To keep every completion in the inbox:

```tmux
set -g @agent-inbox-mark-visible-done-seen "off"
```

### Notifications

Notifications are off by default. They fire once when an agent becomes blocked or finishes in the background.

![tmux-agent-inbox desktop notification for a finished agent](assets/tmux-agent-inbox-notification.png)

`smart` uses a terminal bell for focused clients and an OSC 777 desktop notification for unfocused clients. It requires tmux `focus-events`.

## Agent integrations

Every integration eventually calls `scripts/agent-event.sh` from inside the agent's tmux pane.

### Generic API

```sh
/path/to/tmux-agent-inbox/scripts/agent-event.sh working my-agent
/path/to/tmux-agent-inbox/scripts/agent-event.sh blocked my-agent "approval required"
/path/to/tmux-agent-inbox/scripts/agent-event.sh done my-agent "tests complete"
/path/to/tmux-agent-inbox/scripts/agent-event.sh idle my-agent
/path/to/tmux-agent-inbox/scripts/agent-event.sh clear
```

Commands are `working`, `blocked`, `done`, `idle`, `seen`, and `clear`. The pane defaults to `$TMUX_PANE`; automation can pass `--pane %12` before the command.

### Claude Code

Point Claude Code hooks at `hooks/claude.sh`, passing the event name as the first argument. For example:

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/absolute/path/to/tmux-agent-inbox/hooks/claude.sh Stop"
          }
        ]
      }
    ]
  }
}
```

Configure the events available in your Claude Code version:

| Events | Command argument |
| --- | --- |
| `SessionStart` | `SessionStart` |
| `UserPromptSubmit` | `UserPromptSubmit` |
| `PreToolUse` | `PreToolUse` |
| `PostToolUse` | `PostToolUse` |
| `PostToolUseFailure` | `PostToolUseFailure` |
| `PermissionRequest` | `PermissionRequest` |
| `Notification` | `Notification` |
| `Stop` | `Stop` |
| `SessionEnd` | `SessionEnd` |

`PermissionRequest` and permission notifications mark the pane as blocked. Claude does not emit an event immediately after every permission dialog, so the state clears on the next tool lifecycle event.

### Codex CLI

If your Codex version supports hooks, use `hooks/codex.sh` in the same way. The adapter recognizes `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `Stop`, and `SessionEnd`.

### Pi

Add the included extension to `~/.pi/agent/settings.json`:

```json
{
  "extensions": [
    "/absolute/path/to/tmux-agent-inbox/integrations/pi.ts"
  ]
}
```

Run `/reload` or restart Pi. The extension reports idle, working, done, and clear states. Pi does not expose a generic blocked event for arbitrary extension UI.

## Checks

Run the test suite on an isolated tmux socket:

```sh
./tests/run.sh
```

Check an installation against the active tmux server:

```sh
./scripts/doctor.sh
```

If the dashboard does not open, run `fzf --version` or force the native version:

```tmux
set -g @agent-inbox-dashboard "native"
```

See [`PLAN.md`](PLAN.md) for known limitations and current work.

## Uninstall

1. Remove the plugin or `run-shell` line from `.tmux.conf`.
2. Remove its Claude Code, Codex, and Pi hook or extension entries.
3. If you use TPM, press `prefix + Alt + u` to remove plugins no longer listed.

Reloading `.tmux.conf` does not remove bindings, hooks, status content, or pane state already installed in the running tmux server. The cleanest way to remove them is to restart tmux after saving your work:

```sh
tmux kill-server
```

This closes all tmux sessions. You can delete the plugin checkout after tmux has stopped.

## Acknowledgments

Inspired by [`tmux-agent-status`](https://github.com/samleeney/tmux-agent-status).

## License

MIT
