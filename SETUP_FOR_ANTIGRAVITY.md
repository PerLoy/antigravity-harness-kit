# Antigravity Harness Kit — Setup & Adaptation

This kit turns Google Antigravity into a structured engineering environment: planning before non-trivial work, delegating implementation to clean subagents without bloating the main chat, mandatory cross-review before `git push`, macOS side notifications, and organized project context.

---

## Part 1. For Humans (1 Minute)

### What's Inside

- `plugins/dev-pipeline/` — core workflow (`v1.3.0`): engineering principles, hard gates (`git push` only with your explicit approval, plan review, whole-range diff review), thin native Project Orchestrator (`orchestrator` + `task-lead`, max 2–3 concurrent tracks, compact `orch-state.md`), `feature-workflow`, `agent-teams`, and `stack-update` skills, plus 12 specialized subagents (including optional `codex-executor`).
- `plugins/project-kit/` — interactive project setup (`project-init`), context hygiene rules (`context/00-index.md`, immutable `sources/`, no `rm -rf`, `.prev.md` → `trash/` versioning), and the `live-text` skill for writing natural messages to teammates.
- `plugins/claude-diff-review/` — optional dual-review plugin pairing built-in Antigravity Claude Opus with Codex.
- `plugins/sound-notifications/` (`v2.2.0`) — macOS side notifications (`AntigravityAlerts.app` / `terminal-notifier`, click focuses Antigravity), system sounds, and the `[ORCH] 🧹` context-overload beacon (`300K`/`400K` tokens).
- `scripts/install-alerts-app.sh` — optional macOS helper that wraps `terminal-notifier` into `~/Applications/AntigravityAlerts.app` with the Antigravity app icon.
- `templates/` — ready-to-use skeletons for new and existing projects (`workspace-wrapper/` and `single-repo/`).
- `GUIDE_FOR_BEGINNERS.md` — plain-English handbook on daily habits and starter prompts (read this right after setup).

### What You Need to Do (2 Steps)

1. Clone this repository (`git clone https://github.com/PerLoy/antigravity-harness-kit.git`) or unpack `antigravity-harness-kit.zip` into any folder (for example, `~/antigravity-harness-kit`).
2. Open Antigravity in a fresh chat and paste this prompt (replacing `/ABS/PATH/TO/` with your actual path):

```text
Read /ABS/PATH/TO/antigravity-harness-kit/SETUP_FOR_ANTIGRAVITY.md and execute Part 2 step by step, adapting this harness to my computer and workflow.
```

Antigravity will ask a few multiple-choice setup questions and handle the installation automatically.

---

## Part 2. Executable Instructions for the Antigravity Agent

> **Agent instructions:** The user gave you this kit to install and adapt the harness on their machine. Follow the steps below strictly. Never edit `~/.gemini/config/config.json` manually, and never invent personal or workspace-specific paths. Keep explanations clear, concise, and beginner-friendly (respond in the language the user picks in Step 1).

### Step 1. Locate the Kit Root and Run the Adaptation Interview

1. Determine the absolute path `KIT_DIR` where this `SETUP_FOR_ANTIGRAVITY.md` lives and verify that `plugins/` and `templates/` exist inside it.
2. Ask the user **one** batch of questions via `ask_question` (at most 5 questions):
   - **What OS are you on?**
     - `macOS`
     - `Linux`
     - `Windows (WSL / Git Bash)`
   - **Which language should the agent respond in by default?**
     - `(Recommended) English`
     - `Russian (Русский)`
   - **Do you have OpenAI Codex CLI (`codex`) with an active login/subscription?**
     - `(Recommended) Check automatically on this machine (Antigravity executes code; Codex reviews if available)`
     - `Codex CLI for cross-review only (Antigravity executes code — standard default)`
     - `Hybrid mode (optional): Codex CLI for BOTH execution (codex-executor, requires high Codex quota / Pro) and review`
     - `No Codex — Antigravity-only mode (Antigravity executes + built-in fallback reviewers)`
   - **Which optional modules do you want alongside `dev-pipeline`?** (`is_multi_select: true`)
     - `(Recommended) project-kit — project structure setup, context hygiene, and live-text`
     - `(Recommended) sound-notifications — macOS side banners (AntigravityAlerts.app / terminal-notifier), sounds, and [ORCH] 🧹 beacon`
     - `claude-diff-review — pairs built-in Claude Opus with Codex for dual review (uses Claude quota)`
   - **Starter style:**
     - `(Recommended) Full harness with plain explanations (one-shot for small edits, pipeline for features)`
     - `Strict engineering mode without extra explanations`

Wait for the user's answers before installing anything!

### Step 2. Inspect the Environment (Read-Only)

Run one read-only diagnostic command:
- Check availability of `git`, `jq`, `python3`, `gtimeout` / `timeout`, `afplay`, and `terminal-notifier` (on macOS).
- Check whether anything already exists under `~/.gemini/config/plugins/`.
- If the user chose auto-check, cross-review, or Hybrid mode: check `command -v codex` (as well as `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`) and `codex login status`.

Diagnostic rules:
- On macOS, `dev-pipeline` bash scripts need `gtimeout` (`coreutils`) and work best with `jq`. If `gtimeout` is missing and the user wants Codex CLI, suggest `brew install coreutils jq` (or install it after their confirmation).
- If the user chose "Check automatically" and `codex` is missing or not logged in, state that clearly and switch installation to **Antigravity-only fallback mode** (Step 4).

### Step 3. Install the Selected Plugins

1. Create `~/.gemini/config/plugins/` if it does not exist.
2. If matching plugin folders (`dev-pipeline`, `project-kit`, `claude-diff-review`, `sound-notifications`) already exist in `~/.gemini/config/plugins/`, ask the user first (via `ask_question` or plain text) whether to back them up to `~/.gemini/config/plugins-backup-<YYYYMMDD-HHMM>/` or overwrite in place.
3. Copy from `$KIT_DIR/plugins/`:
   - Always: `dev-pipeline` → `~/.gemini/config/plugins/dev-pipeline/`
   - If selected: `project-kit` → `~/.gemini/config/plugins/project-kit/`
   - If selected (and OS = macOS): `sound-notifications` → `~/.gemini/config/plugins/sound-notifications/`
     - Clickable macOS side banners require `terminal-notifier`: if missing, tell the user to install it (`brew install terminal-notifier`).
     - **Optional (recommended for the branded Antigravity app icon on banners):** offer to build `~/Applications/AntigravityAlerts.app` via `bash "$KIT_DIR/scripts/install-alerts-app.sh"`.
     - **CRITICAL:** Do **NOT** execute `~/Applications/AntigravityAlerts.app/Contents/MacOS/terminal-notifier` or `terminal-notifier` directly from an agent shell/sandbox! macOS may silently record a permission denial before the user grants permission interactively. Instead, ask the user to run the one-line command printed by `install-alerts-app.sh` (or `terminal-notifier -title "Antigravity" -message "Notifications enabled" -activate com.google.antigravity`) once in their GUI **Terminal.app**.
   - If selected: `claude-diff-review` → `~/.gemini/config/plugins/claude-diff-review/`
4. Set executable permissions on all scripts:
   ```bash
   find ~/.gemini/config/plugins -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} +
   ```
5. Record the baseline commit SHA for update checks (`stack-update-check.sh`):
   - Create `~/.gemini/config/plugins/dev-pipeline/.upstream-state/`.
   - If `$KIT_DIR/.git` exists:
     `git -C "$KIT_DIR" rev-parse HEAD > ~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed`
   - Otherwise (unpacked from `.zip`), fetch the current `master` SHA if online:
     `curl -sfm 3 -H 'Accept: application/vnd.github.sha' https://api.github.com/repos/PerLoy/antigravity-harness-kit/commits/master > ~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed || true`
6. **Important:** Never hand-edit `~/.gemini/config/config.json`! Antigravity discovers plugins in `~/.gemini/config/plugins/` automatically (and users toggle them under **Customizations → Plugins**).

### Step 4. Adapt Installed Plugins to the User's Answers

Edit only the installed copies under `~/.gemini/config/plugins/` (leave `$KIT_DIR` untouched):

1. **Response language:**
   - If `English` was chosen: in `~/.gemini/config/plugins/dev-pipeline/rules/AGENTS.md`, update the `## Language` rule to `Always respond in English (or match the user's language if they write in another language).`, and replace the Russian co-author line in `## Git` with an English equivalent (keeping the `Co-Authored-By` ban intact).
   - If `Russian (Русский)` was chosen: keep `Always respond in Russian, regardless of the language of my message or of the codebase.` as-is.

2. **Execution & review mode (Standard Antigravity vs Optional Hybrid Codex):**
   - **Standard Antigravity execution (default):**
     - Leave `step-executor` / `team-executor` as default in `~/.gemini/config/plugins/dev-pipeline/agents/task-lead.md`.
     - If Codex CLI is available and authenticated, keep `codex-challenge.sh` + `plan-review.sh` as default for cross-review (`codex-executor` stays available on demand when explicitly requested).
     - Note that review scripts default to `gpt-6-luna` (`high`) and can be overridden via `CODEX_REVIEW_MODEL` / `CODEX_REVIEW_EFFORT` in `~/.zshrc` if the user's Codex account uses a different model.
   - **Optional Hybrid Codex execution (ONLY if the user explicitly picked Hybrid mode AND Codex CLI is authenticated):**
     - Edit installed `~/.gemini/config/plugins/dev-pipeline/agents/task-lead.md` under `Executor routing` so `codex-explore.sh` (`--mode explore` / `--mode spec-review`) and direct `codex-exec.sh` (`gpt-6.3-astra`, `--effort high` default with built-in self-audit / `--effort medium` for trivial edits) are the default for non-MCP codebase discovery, spec review, coding, fixes, and tests, keeping `explorer` (`Gemini Helium (High)`) for MCP discovery, `step-executor` for MCP/IDE/docs steps, `codex-executor` only for parallel isolated-workspace fan-outs, and Antigravity flagship `team-reviewer` pinned to `Model: "Gemini Neon (High)"` (fallback `"inherit"`) for mirror cross-review of Codex-authored code.
   - **Antigravity-only mode (Codex CLI unavailable or declined):**
     - Update `~/.gemini/config/plugins/dev-pipeline/rules/AGENTS.md` and `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/SKILL.md` so the agent does not waste turns hitting `exit 67`:
       - In `rules/AGENTS.md` (`The plan-review gate`): state that Codex CLI is not used on this machine, so plan review goes straight to `plan-reviewer` (`Model: "inherit"`, read-only) — or paired with Claude if `claude-diff-review` is enabled.
       - In `rules/AGENTS.md` (`The review gate`): state that Codex CLI is not used on this machine, so diff review goes straight to `team-reviewer` (`Model: "Gemini Neon (High)"`, fallback `"inherit"`, read-only) over the same commit range, saving its verdict to `<Artifact Directory Path>/scratch/review-round<N>.md`.
       - In `skills/feature-workflow/SKILL.md` (stages 3 and 5): add a note at the top of both stages to run the built-in fallback (`plan-reviewer` / `team-reviewer`) directly without calling `plan-review.sh` / `codex-challenge.sh`.
     - Also, if `sound-notifications` was installed on macOS, verify that `/System/Library/Sounds/Funk.aiff`, `Glass.aiff`, `Ping.aiff`, and `Basso.aiff` exist on the machine (adjust to existing `.aiff` files if needed).

3. **If `claude-diff-review` is installed:**
   - Verify `~/.gemini/config/plugins/claude-diff-review/projects.json` is `{"default": "disabled", "enabled": [], "disabled": []}` (allowlist-only by default so Claude quota is spent only on opted-in projects).
   - Tell the user how to enable it for a specific repo via `project-toggle.sh enable /path/to/project`.

### Step 5. Recommend UI Settings in Antigravity

Ask the user to verify three settings in Antigravity's UI (**Settings / Customizations**):
1. **Plugins:** open **Customizations → Plugins** and ensure `dev-pipeline` (and `project-kit` / `sound-notifications` if selected) are enabled; enable `swarm` when needed for multi-repo parallelism.
2. **Command execution policy (Auto-execution):** for newcomers, avoid full unconditional auto-execution — keep confirmation enabled for destructive/unknown shell commands.
3. **Default model & Orchestrator Executor:** for `[ORCH]` chats, select standalone **`Gemini Neon (High)`** (not two-phase `Orchestrator` mode) so `task-lead` and mirror `team-reviewer` stay predictable (`[ORCH]` prints a one-time startup warning if started in `Orchestrator` mode). For regular single-thread chats where you use two-phase `Orchestrator`, set **Settings → Models → Orchestrator Settings → Executor Model** to **`Gemini Helium (High)`**. Subagents pin automatically (`Gemini Neon (High)` for `team-reviewer`; 2-tier `task-lead` on `inherit`/`Neon High` for red-flag tasks and `Gemini Helium (High)` for routine tasks; `Gemini Helium (High)` / `(Medium)` for discovery/triage/parallel wrappers, falling back to `flash` if unavailable; `inherit` for execution).
4. **Pure-dispatcher hook (`orch-guard.py`):** `dev-pipeline/hooks.json` includes a `PreToolUse` hook (`hooks/orch-guard.py`) that mechanically blocks forbidden tools inside top-level `[ORCH]` chats while leaving subagents and normal conversations untouched.

### Step 6. Self-Check & First Project Offer

1. Validate the installation:
   - Parse-check every `plugin.json` and `hooks.json` in `~/.gemini/config/plugins/`.
   - Confirm all `.sh` and `.py` scripts have `+x`.
   - Present an honest summary (only reporting what was actually checked):
     - installed plugins and active execution & review mode (Standard Antigravity + Codex review / Standard Antigravity-only / Optional Hybrid Codex executor + Antigravity mirror review / Dual with Claude);
     - link to `GUIDE_FOR_BEGINNERS.md` inside `$KIT_DIR`;
     - 3 starter prompts to try first.
2. Ask via `ask_question`:
   - `Set up my first project now (run project-init)`
   - `Finish setup — I'll read GUIDE_FOR_BEGINNERS.md and try it myself`

If the user chooses to set up a project, ask for the path to an existing folder (or name for a new project) and walk them through `~/.gemini/config/plugins/project-kit/skills/project-init/SKILL.md` using `$KIT_DIR/templates/`.
