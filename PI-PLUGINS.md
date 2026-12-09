# Pi Plugins / Extensions Reference

Candidate Pi (`pi-coding-agent`) npm extensions spotted during dotfiles surveys.

## From `chenxin-yan/nix-dotfiles`

| Package | Description |
| --- | --- |
| `pi-subagents` | Built-in subagent roles and orchestration with per-role model routing. |
| `pi-intercom` | Direct messaging between independently running Pi sessions. |
| `pi-web-access` | Web search and page-fetch tool (e.g. backed by Firecrawl). |
| `@juicesharp/rpiv-todo` | Todo list tracking with a live overlay above the editor (`todo` tool, `/todos` command, `blockedBy` dependency tracking with cycle detection). |
| `@juicesharp/rpiv-btw` | Side conversation channel: `/btw <question>` opens a panel where a tool-less clone of the primary model answers from a read-only snapshot of the main transcript without polluting the session. |
| `@juicesharp/rpiv-ask-user-question` | Structured clarifying-question tool (`ask_user_question`): tabbed dialog with single/multi-select questions, option previews, per-option notes, and a Submit-tab review step. |
| `@aliou/pi-processes` | Background process manager (`process` tool, `/ps`, `/ps:logs`) for dev servers, test watchers, builds, and log tails, with `logWatches` for runtime stdout/stderr alerts. |
| `@tmustier/pi-usage-extension` | Aggregated token/cost usage stats across sessions (`/usage` table view, `/usage --insights` dashboard). |
| `pi-interactive-shell` | Runs interactive CLIs (`vim`, `psql`, `ssh`, dev servers, sub-agent CLIs) in a TUI overlay with 4 modes (`interactive`, `hands-free`, `dispatch`, `monitor`; `/spawn`, `/attach`, `/dismiss`). Uses prebuilt `zigpty` PTY binaries. |
| `@hypabolic/pi-hypa` | Local deterministic compression for noisy Pi tool output (`/hypa` diagnostics plus `hypa_shell`, `read`, `grep`, `find`, `ls` tools). |
| `@diegopetrucci/pi-fast` | `/fast` command toggling provider fast mode (Claude `speed: fast`, Codex `service_tier: priority`) for the selected model. |
| `@injaneity/pi-computer-use` | *(macOS only)* Desktop app observation and GUI control on Darwin. |

## From `chan-mai/dotfiles`

| Package | Description |
| --- | --- |
| `@gotgenes/pi-permission-system` | Fine-grained permission rules for Pi tool calls. |
| `pi-permission-classifier` | Classifier-based permission gating for Pi tool calls. |
| `@narumitw/pi-lsp` | LSP integration for Pi. |
| `@ayulab/pi-rewind` | Session/file rewind support for Pi. |
| `pi-open-tui` | Open external TUI tools from Pi. |
| `pi-goal-x` | Goal tracking extension for Pi. |
