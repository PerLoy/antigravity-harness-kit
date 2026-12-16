---
name: stack-update
description: >-
  Check for and review upstream updates in TurboKach/claude-code-setup against the baseline SHA
  recorded by the dev-pipeline plugin, summarize what changed, and port approved doctrine
  improvements into ~/.gemini/config/plugins/dev-pipeline/. Invoke on "update the stack",
  "upgrade the kit", "update dev-pipeline", "is there an update", or the SessionStart update
  notice.
---

# Stack update (for Antigravity `dev-pipeline` plugin)

This plugin (`~/.gemini/config/plugins/dev-pipeline/`) is an Antigravity-native adaptation of
`https://github.com/TurboKach/claude-code-setup.git` (default branch **`master`**). Because
Antigravity uses its own tools, subagent frontmatter, hooks schema, and plugin layout, upstream
changes cannot be blindly copied via Claude's `install.sh` — instead, this skill fetches upstream,
summarizes what changed since our last ported SHA, gates on user approval, and ports the approved
doctrine changes cleanly into the plugin.

State dir: `~/.gemini/config/plugins/dev-pipeline/.upstream-state/`:
- `installed` — upstream `TurboKach/claude-code-setup` commit SHA currently ported into `dev-pipeline`
- `last-check` — epoch of last SessionStart poll
- `remote` — `<installed> <remote> <count>` cache from last poll
- `disabled` — presence silences the SessionStart update check (`touch` to opt out)

## Procedure

Steps 1–3 are read-only reconnaissance — nothing inside the plugin or state dir is modified until
the approval gate in step 4 passes.

1. **Read state.** Read `~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed` to get `<installed>`.

2. **Clone upstream into scratchpad.** Run a full `git clone https://github.com/TurboKach/claude-code-setup.git <Artifact Directory Path>/scratch/claude-code-setup` (needs network access; try sandboxed first, then `BypassSandbox: true` if blocked).

3. **Summarize what's new, grouped by surface.** Check `git merge-base --is-ancestor <installed> HEAD`:
   - **Ancestor (normal case):** derive a concise user-facing summary from `git log --oneline <installed>..HEAD` and `git diff --stat <installed>..HEAD` (not a raw commit dump).
   - **Divergent history:** label as divergent history and compare `git diff <installed>..HEAD`.
   - **Unknown/unreachable `<installed>`:** state plainly there is no base to diff against and show the current HEAD SHA + last 10 commits as context.

   Group bullets by surface in the user's language (Russian):
   - `global/CLAUDE.md` → changes to always-on principles/hard gates/operations (`rules/AGENTS.md`)
   - `global/rules/*` → changes to glob-triggered rules (`rules/todos-backlog.md`)
   - `skills/feature-workflow/` & `skills/agent-teams/` → pipeline / codex-challenge script changes
   - `agents/*` → subagent role prompt changes
   - Claude-only changes (`install.sh`, `settings.example.json`, Claude-specific hooks, `analyze-arcs`) → note briefly as N/A for Antigravity unless relevant.

4. **Approval gate — port these updates?** Call `ask_question` summarizing the upstream diff since `<installed>` with options:
   - *Port applicable updates into `dev-pipeline`* (Recommended)
   - *Show the full upstream diff first* (show diff, then re-ask)
   - *Cancel* (stop immediately, touch nothing in `.upstream-state/`)

   Never modify the plugin without an explicit answer.

5. **Port approved changes into `~/.gemini/config/plugins/dev-pipeline/`.**
   - Translate any Claude-specific tool/primitive names to Antigravity equivalents (`ask_question`, plan artifact `RequestFeedback: true`, `invoke_subagent`, `Workspace: "share"`, `update_steps`, `run_command`, `schedule`, `browser` subagent).
   - Preserve the user's personalizations:
     - Russian response language (`AGENTS.md`)
     - Balanced subagent model mapping (`inherit` / `pro` / `flash`)
     - Codex review defaults (`CODEX_REVIEW_MODEL:-gpt-6-luna`, `CODEX_REVIEW_EFFORT:-high`) unless the user explicitly asks to switch to upstream's new default
     - No `Co-Authored-By` / AI attribution rules
   - Verify `rules/AGENTS.md` stays under the 24,000-byte per-file limit (`wc -c`).
   - If `codex-challenge.sh` or `hooks/stack-update-check.sh` changed, verify `bash -n` passes and executable bits (`chmod +x`) remain set.

6. **Update state.** Only after all edits succeed and pass verification:
   - Write the clone's HEAD SHA to `~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed`.
   - Remove `~/.gemini/config/plugins/dev-pipeline/.upstream-state/last-check` and `remote` so the next session polls fresh.

7. **Verify and report.** Re-check plugin discovery (`GetAllPlugins` or JSON parse check on `plugin.json` / `hooks.json`), summarize what changed in `dev-pipeline`, and note that updated skills/rules take effect from the next turn / new session.

## Opt-out

To silence the SessionStart update check permanently:
`touch ~/.gemini/config/plugins/dev-pipeline/.upstream-state/disabled`
(delete the file to re-enable).
