---
name: stack-update
description: >-
  Check for and review upstream updates in PerLoy/antigravity-harness-kit against the baseline SHA
  recorded by the dev-pipeline plugin, summarize what changed, and sync approved updates into the
  user's installed plugins under ~/.gemini/config/plugins/. Invoke on "update the stack",
  "upgrade the kit", "update dev-pipeline", "is there an update", or the SessionStart update
  notice.
---

# Stack update (for Antigravity harness kit)

The installed harness (`~/.gemini/config/plugins/{dev-pipeline,project-kit,sound-notifications,claude-diff-review}`)
is tracked against `https://github.com/PerLoy/antigravity-harness-kit.git` (default branch **`master`**,
originally ported from `TurboKach/claude-code-setup`). Because users customize language, Codex vs
fallback review mode, and per-project opt-ins after install, updates should never blindly overwrite
local plugins — instead, this skill fetches the repo, summarizes what changed since our recorded SHA,
gates on user approval, and applies the selected updates cleanly.

State dir: `~/.gemini/config/plugins/dev-pipeline/.upstream-state/`:
- `installed` — `PerLoy/antigravity-harness-kit` commit SHA currently installed on this machine
- `last-check` — epoch of last SessionStart poll
- `remote` — `<installed> <remote> <count>` cache from last poll
- `disabled` — presence silences the SessionStart update check (`touch` to opt out)

## Procedure

Steps 1–3 are read-only reconnaissance — nothing inside `~/.gemini/config/plugins/` or `.upstream-state/`
is modified until the approval gate in step 4 passes.

1. **Read state.** Read `~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed` to get `<installed>`.

2. **Clone upstream into scratchpad.** Run a full `git clone https://github.com/PerLoy/antigravity-harness-kit.git <Artifact Directory Path>/scratch/antigravity-harness-kit` (needs network access).

3. **Summarize what's new, grouped by surface.** Check `git merge-base --is-ancestor <installed> HEAD`:
   - **Ancestor (normal case):** derive a concise user-facing summary from `git log --oneline <installed>..HEAD` and `git diff --stat <installed>..HEAD` (not a raw commit dump).
   - **Divergent history:** label as divergent history and compare `git diff <installed>..HEAD`.
   - **Unknown/unreachable `<installed>`:** state plainly there is no base to diff against and show the current HEAD SHA + last 10 commits as context.

   Group bullets by surface in the user's language (Russian):
   - `plugins/dev-pipeline/` — always-on `rules/AGENTS.md`, `feature-workflow` / `agent-teams` / `orchestrator` / `stack-update` skills, subagent prompts, and review scripts
   - `plugins/project-kit/` — `project-init`, `context-hygiene.md`, `live-text`
   - `plugins/sound-notifications/` — macOS banners, `attention-bus.py`, `[ORCH] 🧹` compact beacon
   - `plugins/claude-diff-review/` — dual Codex + Claude review scripts and `dual-triage`
   - `templates/` & `scripts/` — workspace/single-repo skeletons and `install-alerts-app.sh`

4. **Approval gate — apply these updates?** Call `ask_question` summarizing the diff since `<installed>` with options:
   - *Apply applicable updates to installed plugins* (Recommended)
   - *Show the full diff first* (show diff, then re-ask)
   - *Cancel* (stop immediately, touch nothing in `.upstream-state/`)

   Never modify `~/.gemini/config/plugins/` without an explicit answer.

5. **Apply approved updates into `~/.gemini/config/plugins/`.**
   - Sync updated files for plugins the user actually has installed under `~/.gemini/config/plugins/`.
   - Preserve user personalizations made during `SETUP_FOR_ANTIGRAVITY.md` setup:
     - Chosen response language in `dev-pipeline/rules/AGENTS.md`
     - Codex CLI vs Antigravity fallback review mode (`plan-reviewer` / `team-reviewer`) and custom `CODEX_REVIEW_MODEL` / `CODEX_REVIEW_EFFORT`
     - Executor routing preference in `dev-pipeline/agents/task-lead.md` (Antigravity `step-executor` default vs optional Hybrid `codex-executor` default)
     - `claude-diff-review/projects.json` allowlist/denylist
     - Custom sound paths in `sound-notifications/hooks/attention-bus.py`
     - No `Co-Authored-By` / AI attribution rules
   - Verify `dev-pipeline/rules/AGENTS.md` stays under the 24,000-byte per-file limit (`wc -c`).
   - Verify `bash -n` on any updated `.sh` scripts, `python3 -m py_compile` on any updated `.py` scripts, and executable bits (`chmod +x`) remain set.

6. **Update state.** Only after all edits succeed and pass verification:
   - Ensure `~/.gemini/config/plugins/dev-pipeline/.upstream-state/` exists and write the clone's HEAD SHA to `installed`.
   - Remove `~/.gemini/config/plugins/dev-pipeline/.upstream-state/last-check` and `remote` so the next session polls fresh.

7. **Verify and report.** Run JSON syntax checks on updated `plugin.json` / `hooks.json` files, summarize what changed, and note that updated skills/rules take effect from the next turn / new session.

## Opt-out

To silence the SessionStart update check permanently:
`touch ~/.gemini/config/plugins/dev-pipeline/.upstream-state/disabled`
(delete the file to re-enable).
