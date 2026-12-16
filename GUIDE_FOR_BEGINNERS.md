# Antigravity Harness Handbook (Plain-English Guide)

This guide explains how your new engineering setup works, why the folders and rules exist, and how to work with Antigravity so it stays sharp, never edits blindly, and never forgets constraints halfway through a task.

---

## 1. The Core Idea: One Foreman, Disposable Specialists

The classic vibe-coding trap is cramming an entire feature into one huge chat. After 20–30 turns, the context window fills with file dumps and terminal noise — the model starts forgetting early requirements, rewriting working code, and looping on bugs.

This harness (`dev-pipeline`) splits the work:
- **Main chat (Master)** is the **foreman**. It discusses the goal with you, shapes the architecture, writes the plan, manages gates, and handles git commits. **In non-trivial tasks, it almost never writes product code itself.**
- **Subagents** are single-purpose specialists with fresh context windows:
  - `explorer` — searches the codebase read-only and returns concise facts.
  - `step-executor` — implements **one step** of an approved plan and commits it.
  - `fixer` — fixes concrete bugs surfaced by review.
  - `plan-reviewer` / `team-reviewer` / Codex — independent reviewers looking for flaws in your plan or diff.

Because raw exploration and noisy logs stay inside subagents, your main chat stays fast and focused from start to finish.

---

## 2. Two Modes: Quick Fix vs. Planned Feature

Before making edits, the agent states in one line which path it is taking (you can always correct it):

1. **`One-shot` (fast path):**
   - Clear scope with no UI/product design forks and nothing irreversible (e.g., fix a typo, add a field validator, fix an obvious isolated bug).
   - The agent edits inline (if ≤3 files) or spawns one `step-executor` (if >3 files), runs tests, and **always finishes with an independent diff review**.

2. **`Pipeline` (6-stage workflow):**
   - Full features, architectural/UI choices, or multi-step changes.
   - **Stage 1 — Discuss:** align on *why* and *what* in plain language before touching code.
   - **Stage 2 — Plan:** `explorer` inspects the codebase and the master writes a clear plan artifact.
   - **Stage 3 — Validate & `Proceed`:** the plan automatically goes through independent review (Codex or `plan-reviewer`). The agent asks up to 4 material questions via multiple-choice buttons and presents the plan with a **Proceed** button. No code is written until you click **Proceed** (or tell it to go ahead).
   - **Stage 4 — Execute:** each step runs in a clean subagent, passes tests, and commits locally.
   - **Stage 5 — Final review:** an independent reviewer checks the entire feature diff. Critical/high issues (`P0`/`P1`) are fixed automatically in a loop; minor items (`P2` / `test-gap`) are surfaced to you to fix now or defer to `TODOS.md`.
   - **Stage 6 — Ship (`git push`):** the agent **never** pushes to a remote or merges into `main` without your explicit approval in chat.

---

## 3. Project Context System (`project-kit`)

Code is only half of a project. The other half is specs, ticket notes, architectural decisions ("why we chose X over Y"), and deferred tech debt. Dumping those into the code repository clutters git; keeping them only in chat memory loses them after a week.

The kit ships **two project templates** (`templates/`), with the first recommended for real work:

### Option 1: Wrapper Folder Above Your Repository (Recommended)

```text
my-project/                  ← Open THIS folder in Antigravity
  AGENTS.md                  ← Project constitution: stack, test commands, git/DB rules
  TODOS.md                   ← Deferred work (strictly 1 line = 1 item!)
  .agents/
    orch-state.md            ← Live [ORCH] state table (≤60–70 lines, untracked)
  context/
    00-index.md              ← Map of the project: active tasks & links to key docs
    sources/                 ← Raw inputs as-is (specs, tickets, transcripts) — never edited
    notes/                   ← Code notes, plans (plans/), review verdicts (reviews/)
    decisions/               ← Decision log: 1 decision = 1 file (YYYY-MM-DD-slug.md)
    deliverables/            ← Outbound drafts (PR descriptions, replies, QA Notes)
  my-app/                    ← Clean git repository with your actual source code
  trash/                     ← Displaced old versions of living docs
```

**Why this pays off immediately:**
1. **5-second cold start in new chats:** open a fresh chat and say *"Read `AGENTS.md` and `context/00-index.md`."* The agent instantly knows the project layout and active priorities without scanning hundreds of files.
2. **Immutable `sources/`:** drop incoming specs or tickets into `context/sources/YYYY-MM-DD-spec.md`. Rules forbid editing `sources/` — updated specs get a new dated file, so original requirements are never lost.
3. **Version safety (`.prev.md` + `trash/`):** before editing a living note, the agent copies the previous version to `<name>.prev.md` (moving older backups to `trash/`), so you can always roll back a bad rewrite.
4. **Clean git history:** only code lands in your repository; notes, drafts, and specs stay out of PRs.

### Option 2: Single Repository (`templates/single-repo/`)

For small scripts or solo pet projects, everything lives inside one git repo: `AGENTS.md` at the root, tech debt in `docs/tech-debt.md`, and plans in `docs/prompts/`.

---

## 4. Seven Golden Habits

1. **Start with "why", not just "add a button".** On non-trivial tasks, start with *"Let's discuss the approach first, no code yet."*
2. **One feature = one thread.** Don't stretch a regular chat across days of unrelated tasks. When an arc finishes, update `context/00-index.md` (or `context/decisions/`) and open a fresh thread for the next arc (or run multi-task streams through `[ORCH]`).
3. **Separate facts from guesses.** Require `file:line` citations for code claims; guesses must be labeled as hypotheses.
4. **Don't trust unit tests alone.** Mocked tests can pass while the real UI or API fails. Ask the agent to verify the live flow (using the built-in `browser` subagent for web UIs or running the real service).
5. **Protect secrets.** Never paste API keys, passwords, tokens, or `.env` contents into `context/` or chat summaries. Keep credentials in gitignored `.env` files.
6. **Keep `TODOS.md` scannable.** Strictly one line per item with a link to details — that way the agent reads the whole backlog cleanly in one pass.
7. **Stop early when something feels off.** You can interrupt anytime with *"Stop, let's simplify this"* or hold off on **Proceed** until the plan makes 100% sense.

---

## 5. Copy-Paste Starter Prompts

- **Initialize a new or existing project (`project-init`):**
  > `Open this workspace and set up the project using the project-init skill (context layout and AGENTS.md). Ask your setup questions first.`

- **Start a new feature in a configured project:**
  > `Read AGENTS.md and context/00-index.md. Here is the new task: <description>. Let's discuss the approach first before writing any code.`

- **Record an architectural or product decision:**
  > `Save this decision under context/decisions/ and add a link in context/00-index.md.`

- **Defer a minor idea or non-blocking finding:**
  > `Add this to TODOS.md following the index rules; we'll handle it later.`

- **Draft a clear message for teammates or a PR description:**
  > `Write a short message to my teammate about this change using the live-text skill — clear, natural, no corporate fluff.`

- **Check for harness updates (`dev-pipeline:stack-update`):**
  > `Update the stack (stack-update).`

- **Run the thin Project Orchestrator (pure dispatcher: routes every task to `task-lead` and keeps `.agents/orch-state.md`):**
  > `Switch to Project Orchestrator mode (dev-pipeline:orchestrator) — coordinate this project's tasks from here.`
  *(When an `[ORCH]` thread reaches `~300K` tokens, the agent appends ` 🧹` to the chat title, refreshes `.agents/orch-state.md`, and reminds you to run `/compact`; after compacting, it removes ` 🧹` and reloads `orchestrator` + `.agents/orch-state.md`.)*

- **macOS attention banners (`sound-notifications`):**
  When a main chat pauses for your answer, waits on `Proceed`, or finishes/errors out, a sound plays and a clickable macOS side banner appears with the project name and prompt (clicking it focuses Antigravity; replying dismisses the previous banner).
