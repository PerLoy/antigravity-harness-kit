# Antigravity Harness Kit

> Engineering harness for **Google Antigravity** (ported from [`TurboKach/claude-code-setup`](https://github.com/TurboKach/claude-code-setup)): a 6-stage feature pipeline, a thin native Project Orchestrator (`[ORCH]` + `task-lead`), mandatory cross-review gates (Codex + optional Claude Opus or built-in fallback), macOS side banners, and structured project context without 500K-token "god sessions".

---

## Why This Kit Exists

In ad-hoc vibe coding, a long thread fills up with raw file dumps, command logs, and half-finished attempts within 20–30 turns. The model loses track of earlier constraints, edits code without a plan, and breaks working parts.

**Antigravity Harness Kit** prevents this with rules, skills, specialized subagents, and lifecycle hooks:

- **Pipeline over improvisation:** discuss → plan artifact → independent plan review → explicit `Proceed` gate → step-by-step execution in fresh subagents → whole-range diff review → `git push` only after your explicit approval.
- **No bloated "god sessions":** inside a pipeline or `[ORCH]` thread, the master never reads source files directly or writes product code — exploration, edits, fixes, and review triage run in dedicated subagents.
- **Thin Project Orchestrator & instant recovery:** `[ORCH]` keeps a compact live state table (`orch-state.md`, ≤60–70 lines), caps parallelism at 2–3 concurrent `task-lead`s, and flashes a ` 🧹` sidebar beacon at 300K tokens.
- **Works with or without Codex CLI:** Antigravity (`step-executor`) is the default executor out of the box (no Codex subscription required for coding). If you have `codex`, it runs independent cross-reviews — and if you also have a high-quota Codex subscription, you can optionally enable Hybrid Codex execution (`codex-executor`) during setup; if not, setup configures Antigravity's built-in fallback reviewers (`plan-reviewer` / `team-reviewer`).

---

## What's Inside

### 1. Plugins (`plugins/`)

| Path | Purpose |
|---|---|
| [`plugins/dev-pipeline/`](./plugins/dev-pipeline) | Core workflow plugin (`v1.3.0`): always-on principles & hard gates (`rules/AGENTS.md`, `rules/todos-backlog.md`), `feature-workflow`, `agent-teams`, `orchestrator`, and `stack-update` skills, `plan-review.sh` / `codex-challenge.sh` / `codex-explore.sh` / `codex-exec.sh` scripts, `stack-update-check.sh` + `orch-guard.py` (`PreToolUse`) hooks, and 12 specialized subagents. |
| [`plugins/project-kit/`](./plugins/project-kit) | Interactive project setup (`project-init`), context hygiene rules (`rules/context-hygiene.md`: `00-index.md`, immutable `sources/`, `.prev.md` → `trash/` versioning, no `rm -rf`), and the `live-text` skill for crisp messages to teammates. |
| [`plugins/claude-diff-review/`](./plugins/claude-diff-review) | Optional dual-model review plugin (`v1.1.0`): pairs Antigravity's built-in Claude Opus with Codex for diff reviews (`dual-challenge.sh` + `dual-triage`) and `--with-claude` plan reviews. Disabled by default (`default: "disabled"`); opt in per project via `project-toggle.sh`. |
| [`plugins/sound-notifications/`](./plugins/sound-notifications) | macOS attention & sound hooks (`v2.2.0`): native side banners (`AntigravityAlerts.app` / `terminal-notifier`, click activates Antigravity), system sounds (`afplay`), 25s dedup, `PreToolUse` question/plan-name parsing (`ask_question` / `RequestFeedback`), and the `[ORCH] 🧹` compact beacon at `300K`/`400K` tokens. |

### 2. Subagents (13 Roles)

| Agent | Model Tier | Responsibility |
|---|---|---|
| `task-lead` | `inherit` (red-flag) / `Gemini Helium (High)` (routine) | Autonomous per-task lead under `[ORCH]`: 2-tier routing (`Neon High` for money/auth/security, new architecture/migrations, >2 SP multi-repo, conflicting specs, or complex incidents; `Helium High` for one-shot ≤2 SP, sibling-branch ports, ops/templates, lookups/QA; auto-escalates via `ESCALATE TO NEON:`). |
| `explorer` | `Gemini Helium (High)` *(fallback `flash`)* | Read-only codebase search for files, symbols, call sites, and facts before planning. |
| `step-executor` | `inherit` | Implements one sequential step of an approved plan directly on the session branch (and any `one-shot` touching > 3 product files). |
| `codex-executor` | `Gemini Helium (Medium)` *(fallback `flash`)* | *(Optional)* Thin wrapper (max 3–4 tool calls) for parallel isolated-workspace Codex execution (`gpt-6.3-astra` at `high` default / `medium` trivial). Sequential Hybrid Codex runs call `codex-exec.sh` directly. |
| `team-executor` | `inherit` | Implements one independent unit of a parallel fan-out in an isolated workspace (`Workspace: "share"`). |
| `fixer` | `inherit` | Fixes one review round's findings (`P0`/`P1` plus adjacent `P2`s) test-first (red → green). |
| `plan-triage` | `Gemini Helium (High)` *(fallback `flash`)* | Reads raw `plan-review.sh` output (Codex and optional Claude), verifies against the plan & code, and returns a ≤2,500-char summary. |
| `codex-triage` | `Gemini Helium (High)` *(fallback `flash`)* | Reads raw `codex-challenge.sh` output (resolving `repo_root`), verifies each finding against `git show`/`git diff`, and returns a deduped ≤2,000-char verdict. |
| `dual-triage` | `Gemini Helium (High)` *(fallback `flash`)* | Same triage role for dual Codex + Claude diff reviews in `claude-diff-review` (tagged `[both]`, `[codex]`, `[claude]`). |
| `spec-reviewer` | `Gemini Helium (High)` *(fallback `flash`)* | Runs at the final gate to verify the whole diff against the approved plan for missing requirements or scope creep. |
| `team-reviewer` | `Gemini Neon (High)` *(fallback `inherit`)* | Adversarial diff reviewer for parallel `agent-teams` units, **mirror cross-reviewer (always flagship Neon High, even inside a Helium `task-lead`) for Codex-authored code**, and strict fallback reviewer when Codex CLI is unavailable. |
| `team-merger` | `Gemini Helium (High)` *(fallback `flash`)* | Merges approved unit branches back into the session branch, resolves conflicts, runs build/tests, and cleans up temporary branches. |
| `plan-reviewer` | `inherit` | Fallback plan validator against the actual codebase when both Codex and Claude are unavailable. |

### 3. Templates, Scripts & Guides

- [`templates/workspace-wrapper/`](./templates/workspace-wrapper) — recommended "wrapper folder above 1..N git repos" layout (notes, plans, and `TODOS.md` stay out of git repositories).
- [`templates/single-repo/`](./templates/single-repo) — lightweight single-repository layout (`AGENTS.md`, `docs/tech-debt.md`).
- [`scripts/install-alerts-app.sh`](./scripts/install-alerts-app.sh) — macOS helper that wraps `terminal-notifier` into `~/Applications/AntigravityAlerts.app` with the Antigravity app icon.
- [`SETUP_FOR_ANTIGRAVITY.md`](./SETUP_FOR_ANTIGRAVITY.md) — interactive setup wizard (human quickstart + executable instructions for the Antigravity agent).
- [`GUIDE_FOR_BEGINNERS.md`](./GUIDE_FOR_BEGINNERS.md) — plain-English handbook covering daily habits, context layout, and copy-paste starter prompts.

---

## Development Workflow (`dev-pipeline`)

Before the first edit, the agent states its path in one line (`One-shot` or `Pipeline`):

1. **`One-shot`** — clear scope with no product/UI choices and nothing irreversible:
   - ≤3 product files in a single repo/branch may be edited inline;
   - **>3 product files or >1 branch/repo** MUST go to a single `step-executor` spawn;
   - always ends with a whole-range cross-review (`codex-challenge.sh <pre-change-sha>..HEAD` + `codex-triage`).
2. **`Pipeline` (`feature-workflow`, 6 stages)** — features, architecture/UI choices, plans, or parallel fan-outs:
   - **Stage 1 (Discuss):** clarify *why* and *what* before touching code.
   - **Stage 2 (Plan):** read-only `explorer` discovery (the master reads zero product files during planning) → plan artifact naming `step-executor` / `team-executor` / `swarm` per step.
   - **Stage 3 (Validate + `Proceed`):** automatic `plan-review.sh` + `plan-triage` (up to 2 passes), then at most 4 divergent choices via `ask_question` and the **Proceed** button (`RequestFeedback: true`). *(Overnight runs support explicit `"approve the plan yourself"`.)*
   - **Stage 4 (Delegated Execution):** `step-executor` sequentially (or parallel `team-executor` + `team-merger`, or `swarm` for 3+ branches / multi-repo), plus `browser` subagent verification for web UI.
   - **Stage 5 (Final Review — Golden Rule Mirror Cross-Review):** `spec-reviewer` + opposite-family review: Antigravity-authored code is reviewed by **Codex** (`codex-challenge.sh` + `codex-triage`), while **Codex-authored code (`codex-executor`) is reviewed by Antigravity flagship (`team-reviewer` with `Model: "inherit"`)** → `fixer` / `codex-executor` loop until zero open `P0`/`P1` findings; standalone `P2` / `test-gap` items are fixed or logged as one line in `TODOS.md` / `docs/tech-debt.md`.
   - **Stage 6 (Ship):** `git push` and merges into `main` run only after your explicit approval in chat.

### Hard Gates (Always On)

- **User-approved `git push`:** local commits and branches are allowed; `git push` and history-destroying commands (`reset --hard`, `push --force`, branch deletion) require explicit approval.
- **Zero product-code edits in master inside a pipeline:** once a plan exists or `feature-workflow` loads, only subagents touch product files.
- **Never read raw review logs in master:** `codex-*.md` / `plan-review-*.md` files are read only by `codex-triage` / `plan-triage` / `dual-triage`.
- **AFK ≠ approval:** gates block via `ask_question` or `RequestFeedback: true`.
- **Live status checks & no AI co-authorship:** verify `git`/CI/issue state live before reporting; never add `Co-Authored-By` or AI session links to commits or PRs.

---

## Thin Project Orchestrator (`[ORCH]`) & Anti-God-Session Rules

For multi-task project work, pin one **`[ORCH] <Project>`** thread (`dev-pipeline:orchestrator`):

- **Pure dispatcher only (enforced by `orch-guard.py`):** `[ORCH]` performs **zero substantive work itself** — neither product code nor non-code tasks (no scripts, Google Docs/briefs, direct `browser` or `explorer` spawns, transcript/log parsing, issue drafting, or Docker/SSH/test probes). A `PreToolUse` hook (`plugins/dev-pipeline/hooks/orch-guard.py`) mechanically denies forbidden tool calls in any top-level `[ORCH]` chat (subagents and normal chats are untouched). Every substantive request and domain/ticket/code question goes straight to a dedicated `task-lead`, keeping only compact Summary Cards (`SC`, 1–5 lines) and active `task-lead` IDs in context.
- **Strict output budget (≤8 lines):** `[ORCH]` replies stay **≤8 lines (target ≤600–800 chars)** — status tables excepted. Detailed ticket breakdowns, teammate message drafts, and review lists are written to files by `task-lead` and surfaced in `[ORCH]` as a 2–4 line summary plus a clickable `file://` link.
- **Unified live state table (`.agents/orch-state.md`):** always stored at **`.agents/orch-state.md`** at the workspace root (avoids `context/` approval conflicts in wrapper workspaces, and stays untracked via `.git/info/exclude` in single-repo workspaces), hard-capped at **≤60–70 lines** (`Active WAIT/RUN`, `Paused/Queue`, `Last 10 DONE`). Updated in the same turn as task transitions.
- **Mandatory post-`/compact` reload:** right after `/compact` or a server restart, `[ORCH]`'s first action is re-reading `dev-pipeline:orchestrator` (`SKILL.md`) and `.agents/orch-state.md` (instead of loading a 100 KB `00-index.md` or drifting back into doing tasks directly).
- **Parallelism & isolation:** max **2–3 concurrent `task-lead`s** (avoids 429 quota stalls). Uses `Workspace: "share"` for single-repo workspaces, `Workspace: "inherit"` + dedicated `git worktree` per sub-repo for wrapper/multi-repo workspaces, and `/swarm` for 3+ cross-branch/service tasks.
- **Single decision hub & direct-entry task threads:** any `task-lead` pausing at a gate sends `DECISION NEEDED:` + `Plan file:`; `[ORCH]` surfaces a clickable plan link, a clickable `conversation://<task-lead-id>` link, and native `ask_question` in chat, routing your answer back via `send_message`. For deep discussion on complex tasks, click the `conversation://` link (or open **Overview → Subagents**) to chat directly inside the `task-lead` thread without bloating `[ORCH]`, while `task-lead` pushes compact `SC` milestone updates back to `[ORCH]` via `send_message`.

---

## Model Tiers & Cross-Reviewers

`dev-pipeline` pins subagents to Antigravity's built-in tiers so routine discovery and triage never burn flagship quota:

| `invoke_subagent` Tier | Subagents | Practical Mapping |
|---|---|---|
| `Gemini Neon (High)` *(fallback `inherit`)* | `team-reviewer` | Always flagship Neon for mirror cross-review and Codex-outage fallback (never downgraded inside a Helium `task-lead`). |
| `inherit` (red-flag) / `Gemini Helium (High)` (routine) | `task-lead` | 2-tier routing per `orchestrator/SKILL.md`: `Neon High` for money/security, new architecture/migrations, >2 SP multi-repo, conflicting specs, complex incidents; `Helium High` for routine/one-shot/ports/ops. |
| `Gemini Helium (High)` *(fallback `flash`)* | `explorer`, `plan-triage`, `codex-triage`, `dual-triage`, `spec-reviewer`, `team-merger`, `browser` | Fast, disciplined tier (Gemini Helium) for MCP search, spec checks, review triage, merging, and browser UI checks. |
| `Gemini Helium (Medium)` *(fallback `flash`)* | `codex-executor` | Parallel isolated-workspace wrapper only (max 3–4 calls); sequential Hybrid Codex runs `codex-explore.sh` / `codex-exec.sh` directly. |
| `inherit` | `step-executor`, `team-executor`, `fixer`, `plan-reviewer` | Inherits the parent chat's flagship model (e.g., Gemini 4 Neon / Orchestrator) for execution and fallback plan review. |

*(Model selector: run `[ORCH]` chats on standalone **`Gemini Neon (High)`** rather than two-phase `Orchestrator` mode, so `inherit` subagents like `task-lead` and `team-reviewer` do not drop to the executor model after `exit_plan_mode` — `[ORCH]` prints a one-time startup warning if started in `Orchestrator` mode. For regular single-thread non-`[ORCH]` chats where you use two-phase `Orchestrator`, set **Settings → Models → Orchestrator Settings → Executor Model** to **`Gemini Helium (High)`**.)*

- **Option 1 — Antigravity-native (Default):** Antigravity (`Gemini 4 Neon` / `step-executor` / `team-executor`) runs orchestration and code execution (no high-quota Codex subscription required). Codex CLI (`plan-review.sh` / `codex-challenge.sh`, `high` for adversarial review) runs cross-reviews when installed, or built-in `plan-reviewer` / `team-reviewer` runs when Codex is absent.
- **Option 2 — Optional Hybrid Codex Execution (`codex-explore.sh` + `codex-exec.sh`):** opt-in during setup (or requested per task) for users with a high-quota OpenAI Codex subscription. `codex-exec.sh` defaults to `gpt-6.3-astra` at **`high`** with a built-in `git diff` self-audit (`medium` only for trivial edits; auto-detecting `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex` `0.178+` when present). `codex-explore.sh` offloads read-only codebase discovery (`--mode explore`) and spec conformance (`--mode spec-review`) to Codex directly, avoiding wrapper subagent bloat. Codex handles non-MCP discovery, spec review, coding, **post-review code fixes, and targeted test runs**; Antigravity keeps `[ORCH]`, MCP discovery (`explorer` on `Gemini Helium (High)`), `browser` UI verification, and strictly **one** mirror cross-review pass (`team-reviewer` pinned to **`Gemini Neon (High)`**, never double-reviewed with `codex-challenge.sh`). All agent frontmatter uses `model: inherit` so explicit `Model` pins are never overridden back to legacy Hydrogen.
- **Optional Claude Opus (`claude-diff-review`):** pairs built-in Antigravity Claude Opus with Codex on opted-in projects (`project-toggle.sh enable /path/to/project`) or `--with-claude`.

---

## macOS Side Banners & Context Beacon ` 🧹`

`plugins/sound-notifications/` (`v2.2.0`) handles attention routing and `[ORCH]` context hygiene:

1. **Non-intrusive macOS side banners:**
   - Fires only for top-level chats (subagents stay silent), with a 25-second dedup window between `PreToolUse` and `Stop`.
   - Formats `<emoji> <project>` (`💬` question, `📝` plan awaiting `Proceed`, `⛔` error, `✅` done), clean thread subtitle, and 1–2 plain-text lines. Clicking the banner focuses Antigravity; replying in chat dismisses the prior banner.
   - [`scripts/install-alerts-app.sh`](./scripts/install-alerts-app.sh) wraps `terminal-notifier` into `~/Applications/AntigravityAlerts.app` with the Antigravity icon.
2. **`[ORCH]` context-overload beacon (` 🧹`):**
   - On `PreInvocation` (`invocationNum == 0`), reads the tail of `transcript.jsonl` for `[ORCH]` threads only.
   - At **`300K`** (and again at **`400K`**) tokens, injects a one-shot reminder instructing `[ORCH]` to refresh `.agents/orch-state.md`, append ` 🧹` to its sidebar title via `ConversationService/UpdateConversation`, and remind you to run `/compact`.
   - Once compacted below **`200K`**, it injects a one-shot reminder instructing `[ORCH]` to remove ` 🧹` and reload `dev-pipeline:orchestrator` (`SKILL.md`) + `.agents/orch-state.md`. Regular feature chats are never nagged.

---

## Project Context System (`project-kit` + `templates/`)

Recommended layout for every non-trivial project — a **wrapper folder above your git repositories** (`templates/workspace-wrapper/`):

```text
my-project/                        ← Open THIS folder in Antigravity
  AGENTS.md                        ← Project constitution (stack, tests, git/DB rules)
  TODOS.md                         ← Deferred items (strictly 1 line = 1 item)
  .agents/
    orch-state.md                  ← Live [ORCH] state table (≤60–70 lines, outside git)
  context/
    00-index.md                    ← Project map & active links
    sources/                       ← Immutable raw inputs (specs, tickets, transcripts)
    notes/                         ← Code analysis, plans (plans/), review verdicts (reviews/)
    decisions/                     ← Decision log (YYYY-MM-DD-<slug>.md)
    deliverables/                  ← Outbound docs (PR/MR drafts, QA Notes, replies)
  my-app/                          ← Clean git repository (code only, no scratch notes)
  trash/                           ← Displaced .prev.md backups
```

Key hygiene rules in `project-kit`: never delete directories (`rm -rf` is forbidden), never edit `sources/`, keep `.prev.md` + `trash/` version history on living notes, cite `file:line` for code facts vs "hypothesis", and use `live-text` for natural messages to colleagues.

---

## Install (Interactive Setup Wizard)

### Step 1. Get the kit

Clone this repository (or download and unpack `.zip`):

```bash
git clone https://github.com/PerLoy/antigravity-harness-kit.git
```

### Step 2. Open Antigravity and run the setup wizard

Open a fresh chat in Antigravity and send this prompt (replace `/ABS/PATH/TO/` with your local path):

```text
Read /ABS/PATH/TO/antigravity-harness-kit/SETUP_FOR_ANTIGRAVITY.md and execute Part 2 step by step, adapting this harness to my computer and workflow.
```

Antigravity will run a short interview (OS, language, Codex CLI availability, plugin selection), inspect CLI dependencies (`git`, `jq`, `gtimeout`, `codex`, `terminal-notifier`), install plugins into `~/.gemini/config/plugins/`, record the baseline SHA in `.upstream-state/installed`, optionally build `AntigravityAlerts.app`, and offer to initialize your first project via `project-init`.

After setup, check [`GUIDE_FOR_BEGINNERS.md`](./GUIDE_FOR_BEGINNERS.md) for daily habits and copy-paste starter prompts.

---

## Staying Up to Date (`stack-update`)

A `SessionStart` hook (`stack-update-check.sh`) checks once every 24 hours whether `PerLoy/antigravity-harness-kit` (`master`) has newer commits than your recorded SHA in `~/.gemini/config/plugins/dev-pipeline/.upstream-state/installed` (a single cached `curl` with a 3s timeout, silent offline).

When updates are available, Antigravity notifies you at session start; ask it to **`update the stack`** (`dev-pipeline:stack-update`):

1. Clones `PerLoy/antigravity-harness-kit` into a scratchpad and summarizes changes across plugins, templates, and scripts.
2. Asks your approval before writing anything to `~/.gemini/config/plugins/`.
3. Syncs approved updates while **preserving** your chosen language in `AGENTS.md`, executor routing preference (Antigravity default vs optional Hybrid Codex), Codex vs fallback mode, `claude-diff-review/projects.json` allowlist, and sound paths.

Opt out anytime with:

```bash
touch ~/.gemini/config/plugins/dev-pipeline/.upstream-state/disabled
```

*(Delete that file to re-enable update checks.)*

---

## Attribution & License

Ported and adapted for **Google Antigravity** from [`TurboKach/claude-code-setup`](https://github.com/TurboKach/claude-code-setup). Licensed under the terms in [`LICENSE`](./LICENSE).
