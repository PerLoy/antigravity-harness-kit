# Claude Review (Diff & Plan)

Toggleable Antigravity plugin (`claude-diff-review`) that adds Antigravity's built-in Claude (`claude-opus-5-5-high`) on top of `dev-pipeline`'s Codex-only default:

- **Diff reviews** (stage 4 per-step `--pin`, stage 5 whole-range & split slices, one-shot): automatically runs Codex + Claude in parallel on projects enabled in `projects.json`.
- **Plan reviews** (stage 3): interactively asks (`ask_question`) whether to include Claude (`--with-claude`) alongside Codex for the current plan, so weekly Claude quota is never spent on plans without confirmation.

When disabled in Customizations (or when a project is disabled in `projects.json`), both plan review and diff review run Codex-only with zero Claude usage.

## Components

- `skills/claude-diff-review/SKILL.md` — runbook and CLI reference
- `skills/claude-diff-review/scripts/dual-challenge.sh` — parallel Codex + Claude diff-review runner
- `skills/claude-diff-review/scripts/project-toggle.sh` — per-project allowlist/denylist CLI
- `projects.json` — per-project configuration (`default`, `enabled`, `disabled`)
- `agents/dual-triage.md` — `dual-triage` subagent (`flash`) that verifies and deduplicates diff findings into a single verdict tagged `[both]`, `[codex]`, or `[claude]`
- `rules/AGENTS.md` — always-on override while this plugin is enabled (respecting `projects.json`)

## Per-Project Control

Because Antigravity's plugin toggle is global, per-project rules live in `projects.json`:

- **Denylist mode (`"default": "enabled"`):** runs everywhere except paths in `disabled`.
- **Allowlist mode (`"default": "disabled"`):** runs ONLY in paths listed in `enabled` (e.g. `"/path/to/your-project"` covers all sub-repos inside `your-project`).
- **Longest prefix wins** (and on an exact tie, `disabled` wins).

Examples using `project-toggle.sh`:

```bash
# Switch to allowlist mode and enable only your project (and all sub-repos under it)
~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/project-toggle.sh mode allowlist
~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/project-toggle.sh enable /path/to/your-project

# Or keep default enabled and disable a specific project
~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/project-toggle.sh disable /path/to/other-project

# Check effective state for a directory
~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/project-toggle.sh status /path/to/repo
```

Pass `--force` to `dual-challenge.sh` to run Claude diff review once on a disabled project without editing `projects.json`.

## Global Toggle On / Off

Open **Plugins** in Antigravity (or click `[Claude Review (Diff & Plan)](customization://claude-diff-review)` in chat) → `⋮` → **Disable** when Claude limits run low. Disabling takes effect live without restarting and restores Codex-only plan review and diff review everywhere.

## Environment Overrides

- `CLAUDE_DIFF_REVIEW_MODEL` (default: `claude-opus-5-5-high`) — Antigravity Claude model for diff review
- `CLAUDE_DIFF_REVIEW_TIMEOUT_SEC` (default: `900`) — timeout per Claude diff review run in seconds
- `CLAUDE_DIFF_REVIEW_BACKEND` (default: `antigravity`, set `cli` to force `claude` CLI)
- `CLAUDE_CLI_DIFF_REVIEW_MODEL` (default: `opus`), `CLAUDE_CLI_DIFF_REVIEW_EFFORT` (default: `high`)
- `CODEX_REVIEW_MODEL` (default: `gpt-6-luna`), `CODEX_REVIEW_EFFORT` (default: `high`) — forwarded to `codex-challenge.sh`
- `CLAUDE_DIFF_REVIEW_PROJECTS_FILE` — override path to `projects.json`
