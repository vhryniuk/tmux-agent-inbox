# Roadmap

`tmux-agent-inbox` is in a very early stage. This file only tracks the main work before the first stable release.

## Before v0.1

- Test the full suite on Linux and macOS
- Confirm the minimum supported tmux version
- Test installation through TPM
- Add uninstall instructions
- Validate Claude Code, Codex, and Pi integrations in real sessions
- Keep the dashboard and state model stable through regular use

## Known limitations

- Agent state depends on lifecycle hooks provided by each agent.
- Claude Code may not report the exact moment a permission dialog closes. The blocked state clears on the next lifecycle event.
- Pi does not expose a generic blocked event for arbitrary extension UI.
- Tmux can tell whether a pane is visible, but not always whether the terminal application has operating-system focus.
- The richer dashboard needs `fzf`; tmux `choose-tree` is used as the fallback.

## Possible later work

These are ideas, not commitments:

- More agent integrations
- Dashboard usability improvements based on real usage
- Better installation helpers and diagnostics
- Additional notification options
