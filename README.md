# Antigravity Harness Kit

> Engineering harness for **Google Antigravity** (ported from [`TurboKach/claude-code-setup`](https://github.com/TurboKach/claude-code-setup)): structured feature pipeline, thin Project Orchestrator + `task-lead` delegation, Codex/Claude cross-review gates, macOS side notifications, and project context templates.

## What's Inside

- **`plugins/dev-pipeline/`** — core workflow plugin:
  - Six-stage `feature-workflow` (discuss → plan artifact → `plan-review.sh` + `plan-triage` → delegated `step-executor` / `team-executor` / `team-merger` → whole-range `codex-challenge.sh` + `codex-triage` + `spec-reviewer` → `fixer` → user-gated `git push`).
  - Thin native Project Orchestrator (`dev-pipeline:orchestrator`) + autonomous `task-lead` subagents, compact `orch-state.md` live state table, `2–3` parallel `task-lead` cap, and `Workspace: "share"` vs `git worktree` isolation.
  - Strict engineering principles (`AGENTS.md`): never bypass gates, never write product code in master during a pipeline, never read raw Codex output in master, and keep `TODOS.md` one-line-per-item.
- **`plugins/project-kit/`** — interactive project setup (`project-init`), context hygiene (`context/00-index.md`, immutable `sources/`, `.prev.md` + `trash/` versioning, no `rm -rf`), and `live-text` skill.
- **`plugins/claude-diff-review/`** — optional dual-model review plugin (Codex + built-in Antigravity Claude Opus, opt-in per project via `projects.json`).
- **`plugins/sound-notifications/`** (`v2.2.0`) — macOS side banners (`AntigravityAlerts.app` / `terminal-notifier`, click activates Antigravity), system sounds (`afplay`), `PreToolUse` (`ask_question` / `RequestFeedback`) & `Stop` alerts, and `[ORCH] 🧹` context-compact beacon (`300K`/`400K` tokens).
- **`templates/`** — ready-to-use `workspace-wrapper/` (multi-repo / clean git repo) and `single-repo/` project skeletons.
- **`scripts/install-alerts-app.sh`** — optional macOS helper that wraps `terminal-notifier` into `~/Applications/AntigravityAlerts.app` with the Antigravity app icon.

## Quick Start (2 Steps)

1. Clone this repository anywhere (or unpack `antigravity-harness-kit.zip`):

   ```bash
   git clone https://github.com/PerLoy/antigravity-harness-kit.git
   ```

2. Open Antigravity and send this prompt in a fresh chat (replace `/ABS/PATH/TO/` with your path):

   ```text
   Прочитай файл /ABS/PATH/TO/antigravity-harness-kit/SETUP_FOR_ANTIGRAVITY.md и выполни Part 2 шаг за шагом, адаптировав этот харнес под мой компьютер и мой стиль работы.
   ```

   Antigravity will ask a few setup questions, check your CLI tools (`git`, `jq`, `gtimeout`, `codex`, `terminal-notifier`), install the selected plugins under `~/.gemini/config/plugins/`, and optionally initialize your first project.

## Guides

- [SETUP_FOR_ANTIGRAVITY.md](./SETUP_FOR_ANTIGRAVITY.md) — full interactive setup & adaptation guide (human quickstart + executable agent instructions).
- [GUIDE_FOR_BEGINNERS.md](./GUIDE_FOR_BEGINNERS.md) — plain-language handbook on how the pipeline, subagents, `orch-state.md`, and project context work day-to-day.

## Attribution & License

Ported and adapted for Google Antigravity from [`TurboKach/claude-code-setup`](https://github.com/TurboKach/claude-code-setup). Licensed under the terms in [LICENSE](./LICENSE).
