---
name: claude-diff-review
description: >-
  Run parallel Codex + Claude (Antigravity built-in Opus) diff review on enabled projects and
  interactively offer Claude plan review (--with-claude) at stage 3, replacing Codex-only
  defaults while enabled and honoring per-project rules in projects.json.
---

# Claude Review (Diff & Plan)

While the `claude-diff-review` plugin is enabled (and the target project is enabled in `projects.json`):
- **Stage 3 (plan review):** interactively asks via `ask_question` whether to include Claude (`--with-claude`) alongside Codex for the current plan, so weekly Claude limits are never spent on plans without explicit confirmation.
- **Diff reviews (stage 4 per-step, stage 5 whole-range, one-shot):** uses [dual-challenge.sh](./scripts/dual-challenge.sh) + `dual-triage` (`Model: "flash"`) instead of Codex-only `codex-challenge.sh` + `codex-triage`.

Disabling the plugin in Customizations — [Claude Review (Diff & Plan)](customization://claude-diff-review) — immediately restores Codex-only plan review and diff review for all projects.

## Per-Project Enable / Disable (`projects.json`)

Per-project filtering is configured in `~/.gemini/config/plugins/claude-diff-review/projects.json` and managed via [project-toggle.sh](./scripts/project-toggle.sh):

```json
{
  "default": "disabled",
  "enabled": [
    "/path/to/your-project"
  ],
  "disabled": []
}
```

- **Denylist mode (`"default": "enabled"`):** active everywhere except paths in `disabled`.
- **Allowlist mode (`"default": "disabled"`):** inactive everywhere except paths in `enabled`.
- **Longest directory prefix wins** (on exact tie, `disabled` wins).
- **CLI management (`project-toggle.sh`):**
  - `project-toggle.sh status [DIR]` — show effective rule and config
  - `project-toggle.sh check [DIR]` — exit `0` if enabled, `10` if disabled
  - `project-toggle.sh enable <DIR>` / `disable <DIR>` / `reset <DIR>`
  - `project-toggle.sh mode <allowlist|denylist>` — switch `default` between `"disabled"` and `"enabled"`
- **`--force`:** overrides a disabled entry in `projects.json` for a single `dual-challenge.sh` run.

## Plan Review (`plan-review.sh --with-claude`)

When the project is enabled in `projects.json`, ask the user once via `ask_question` before running stage-3 plan review (unless the user already answered in this session or delegated plan approval):

- **Только Codex (default):**
  ```bash
  ~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/plan-review.sh <plan-artifact> --repo <repo-or-workspace> --out-dir <Artifact Directory Path>/scratch --round <N>
  ```
  Pass `plan-review-round<N>-codex.md` to `plan-triage`.
- **Codex + Claude (Opus):**
  ```bash
  ~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/plan-review.sh <plan-artifact> --repo <repo-or-workspace> --out-dir <Artifact Directory Path>/scratch --round <N> --with-claude
  ```
  Pass both `plan-review-round<N>-codex.md` and `plan-review-round<N>-claude.md` to `plan-triage`.

On round-2 re-review of the same plan, reuse round 1's choice unless the user asks to change it.

## Diff Review Command Templates (`dual-challenge.sh`)

Launch as one background `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 1800`; run directly without an artificial sandboxed pre-flight, retrying with `BypassSandbox: true` using the exact same `toolSummary` only if terminal sandbox is actually enabled and blocks execution):

- **Stage 4 per-step (`--pin`):**
  ```bash
  ~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/dual-challenge.sh <base>..<head> --pin --trace --out <Artifact Directory Path>/scratch/dual-step<N>.md
  ```
- **Stage 5 whole-range (no `--pin`):**
  ```bash
  ~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/dual-challenge.sh <feature-base-sha>..HEAD --trace --out <Artifact Directory Path>/scratch/dual-whole-round<N>.md
  ```
- **One-shot (`<pre-change-sha>..HEAD`):**
  ```bash
  ~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/dual-challenge.sh <pre-change-sha>..HEAD --trace --out <Artifact Directory Path>/scratch/dual-oneshot-round<N>.md
  ```
- **Split slices (stage 5 oversized range):** run one unpinned `dual-challenge.sh <slice-base>..<slice-head> --trace --out <Artifact Directory Path>/scratch/dual-whole-round<N>-slice<K>.md` per contiguous sub-range, then hand all `*-codex.md` and `*-claude.md` slice outputs to one `dual-triage` spawn.

Pass `--repo <dir>` when the master's shell is not inside the target repository, and `--force` only when the user explicitly asked for Claude review on a disabled project.

## Output & Exit Code Handling

`dual-challenge.sh` writes `<stem>-codex.md`, `<stem>-claude.md`, and the combined `<out>` file, and prints their paths to stdout.

- **Exit `0` (both ok) or `2` (partial success — one ok, one failed/skipped):** invoke `dual-triage` (`Model: "flash"`, read-only) with both `*-codex.md` and `*-claude.md` paths (all slice pairs for split rounds), target repository root (`repo`), `<base>..<head>`, and `<head>`. The master NEVER reads raw output files (`$out`, `*-codex.md`, `*-claude.md`, `.log`, `.msg`). On exit `2`, report the failed/skipped reviewer's reason verbatim alongside the surviving verdict (do not block on Claude quota/outage/skip when Codex succeeded, or vice versa).
- **Exit `1`, `67`, or `124` (both failed / unavailable / timed out):** follow `dev-pipeline:feature-workflow`'s existing failure paths (relaunch once on `124` / split if oversized; stage 4 skip + note; stage 5 park or `team-reviewer` `pro` fallback).
- **Exit `66` (`--pin` refused, <2 GB free on `/tmp`):** stop and report; never retry unpinned while writers are active.

## Environment Overrides

- `CLAUDE_DIFF_REVIEW_MODEL` / `CLAUDE_PLAN_REVIEW_MODEL` (default: `claude-opus-5-5-high`)
- `CLAUDE_DIFF_REVIEW_TIMEOUT_SEC` / `PLAN_REVIEW_TIMEOUT_SEC`
- `CLAUDE_DIFF_REVIEW_BACKEND` / `CLAUDE_PLAN_REVIEW_BACKEND` (default: `antigravity`; set `cli` to force `claude` CLI)
- `CLAUDE_CLI_DIFF_REVIEW_MODEL` (default: `opus`), `CLAUDE_CLI_DIFF_REVIEW_EFFORT` (default: `high`)
- `CODEX_REVIEW_MODEL` (default: `gpt-6-luna`), `CODEX_REVIEW_EFFORT` (default: `high`)
- `CLAUDE_DIFF_REVIEW_PROJECTS_FILE` (default: `~/.gemini/config/plugins/claude-diff-review/projects.json`)

## Toggling Off

When Claude usage limits run low or whenever Codex-only review is preferred everywhere, open [Claude Review (Diff & Plan)](customization://claude-diff-review) and disable the plugin. No restart or edits to `dev-pipeline` are needed.
