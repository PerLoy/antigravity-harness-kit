## Claude Review Override (`claude-diff-review` plugin active — Diff & Plan)

While this plugin is enabled, Claude (`claude-opus-5-5-high`) participates in diff reviews and is interactively offered for plan reviews, **subject to per-project filtering**:

0. **Per-project gate (applies to BOTH plan review and diff review):** read `~/.gemini/config/plugins/claude-diff-review/projects.json` via `read_file` and match the target repo/workspace path (longest matching directory prefix between `enabled` and `disabled` wins; on exact tie `disabled` wins; otherwise `default`, or `enabled` if missing):
   - If **disabled** for this project (and the user did not explicitly ask for Claude on this run): skip BOTH overrides below and use `dev-pipeline`'s default Codex-only `plan-review.sh` and `codex-challenge.sh` without asking.
   - If **enabled** (or explicitly forced by the user): apply Stage 3 (plan review) and Diff review rules below.
   - When the user asks to enable/disable Claude review for a project or switch between allowlist and denylist mode, update `~/.gemini/config/plugins/claude-diff-review/projects.json` (or run `~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/project-toggle.sh`).

### Stage 3 — Plan Review (interactive opt-in on enabled projects)

Before launching `plan-review.sh`:
- If the user did NOT already state in this session whether to include Claude for the plan, and approval is NOT delegated ("approve the plan yourself"), call `ask_question` ONCE:
  - Question: `Подключить Claude (Opus) к ревью этого плана вместе с Codex?`
  - Options: `["(Recommended) Только Codex (без расхода лимита Claude)", "Codex + Claude (Opus)"]`
- If the user picks **Codex + Claude (Opus)** (or explicitly asked to check the plan with Claude): run `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/plan-review.sh <plan-artifact> --repo <repo-or-workspace> --out-dir <Artifact Directory Path>/scratch --round <N> --with-claude` and pass both `plan-review-round<N>-codex.md` and `plan-review-round<N>-claude.md` to `plan-triage` (`Model: "flash"`).
- If the user picks **Только Codex** (or approval is delegated): run `plan-review.sh` without `--with-claude` and pass only `plan-review-round<N>-codex.md` to `plan-triage`.
- On round-2 re-review of the same plan, reuse round 1's choice without re-asking unless the user asks to change it.

### Diff Review (stage 4 per-step `--pin`, stage 5 whole-range & split slices, one-shot)

1. Launch `~/.gemini/config/plugins/claude-diff-review/skills/claude-diff-review/scripts/dual-challenge.sh <base>..<head> [--pin] [--trace] [--force] --out <Artifact Directory Path>/scratch/dual-<label>.md` as one background `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 1800`; run directly without an artificial sandboxed pre-flight, retrying with `BypassSandbox: true` using the identical `toolSummary` only if terminal sandbox is actually enabled in the environment and blocks execution). Pass `--repo <dir>` if not running inside the target repo root, and `--force` when explicitly overriding a disabled project at the user's request.
2. On completion:
   - **Exit `0` or `2` (partial success):** invoke `dual-triage` (`Model: "flash"`, read-only) with both `*-codex.md` and `*-claude.md` paths (all slice pairs for split rounds), target repository root (`repo`), range, and head SHA. The master NEVER reads raw output files (`$out`, `*-codex.md`, `*-claude.md`, `.log`, `.msg`). On exit `2`, report the failed/skipped reviewer's reason verbatim alongside the surviving verdict (do not block on Claude quota/outage/skip when Codex succeeded, or vice versa).
   - **Exit `1`, `67`, or `124` (both failed / unavailable / timed out):** follow `dev-pipeline:feature-workflow`'s existing failure paths (relaunch once on `124` / split; stage 4 skip + note; stage 5 park or `team-reviewer` `pro` fallback).
   - **Exit `66` (pin refused, <2 GB free on `/tmp`):** stop and report; no unpinned retry while writers are active.
3. Downstream rules are unchanged: master recomputes per-class counts from finding lines; P0/P1 fix loop via `fixer`; convergence rules; standalone P2/`test-gap`/`theoretical` fix-or-defer (the combined `$out` file is what gets copied to `docs/reviews/...` or the project's review dir when deferring).

Disabling this plugin in Customizations immediately restores Codex-only plan review and diff review everywhere.
