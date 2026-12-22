---
name: feature-workflow
description: >-
  Six-stage feature pipeline for Antigravity (discuss → plan artifact → validate + approve →
  delegated execute → one codex challenge per feature → ship), parallel multi-agent mechanism
  picker, and token-discipline rules. Invoke BEFORE starting any non-trivial feature — multiple
  steps, design/UI/architectural choices, or work that benefits from a formal review cycle — and
  before any parallel/multi-agent fan-out. One-shot edits and small fixes outside an active
  pipeline skip it.
---

# Feature workflow

For pipeline-path work (global `dev-pipeline` `AGENTS.md` → Feature workflow): a design/product/UI choice, irreversible, or a real multi-step arc. One-shot work (no design choice, reversible, no plan needed — any file count) skips this skill entirely — but not the codex cross-review: it still runs one `codex-challenge.sh <pre-change-sha>..HEAD` run on its diff under the stage-5 rules before the change counts as done.

One **master session** owns the feature end-to-end. It stays thin by running every token-heavy stage **out of main context** — in a subagent via `invoke_subagent`. The master coordinates, authors the plan, and ingests summaries; it does not implement. Default plan path in a repo is `docs/prompts/<feature>-plan.md` unless the project's `AGENTS.md` / `GEMINI.md` specifies another path (follow the project rule when present).

Scripts path:
- Plan review (Codex default; optional `--with-claude`): `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/plan-review.sh`
- Diff review (Codex): `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/codex-challenge.sh`
- Read-only discovery & spec-review (Codex, Hybrid mode): `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/codex-explore.sh`
- Code execution / fixes / tests (Codex, Hybrid mode, `high` default): `~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/codex-exec.sh`
Scratchpad path: `<Artifact Directory Path>/scratch/`

## Six stages

1. **Discuss approach.** Explore the problem space, surface constraints, decide what's worth building. No code.

2. **Plan artifact** → the master authors the plan directly in `<Artifact Directory Path>/<feature>-plan.md` (using `write_file` with `ArtifactMetadata: {UserFacing: true, RequestFeedback: false, Summary: "..."}` while drafting and validating). Write it once; every later change is an `edit_file` of the section that changed, never a whole-file rewrite — each rewrite re-enters the full plan into the master's context. Codebase discovery goes to `codex-explore.sh --mode explore` (reading only `<out>.msg`, default in Hybrid Codex mode) or `explorer` subagents (`Model: "Gemini Helium (High)"`, MCP discovery / fallback), which return summaries; the master reads no product file itself during planning unless the owner's own message in the session names it — a hard line in global `AGENTS.md`, because exploration done in the master's own context is re-paid by every later turn of the arc. Revisions — reviewer blocking findings, user answers, plan feedback — are the master's own `edit_file` edits of the plan artifact, not a fresh spawn.

   **Plan shape.** The plan states:
   - the goal;
   - the ordered steps;
   - the parallel decision (below);
   - every execution step names the subagent that executes it (`step-executor` for a sequential step, `team-executor` for a subagent pair, or `swarm` worker for a Swarm unit) — never the master;
   - steps sized so an executor finishes in roughly ≤100 tool calls — a step that edits or creates 7+ files, or sweeps existing call sites while adding behavior, is over it — split otherwise;
   - each arc sized to one review gate and one master session — more than 5 execution steps, or steps that together touch 40+ files, is two arcs, split along feature blocks, each with its own session, its own stage 5 and a device/client pass between, and the plan names the checkpoint;
   - acceptance criteria stated once per step;
   - edge cases;
   - for every existing identifier whose meaning or scope the plan changes, the `explorer`-produced list of its call sites (`file:line`) inside the step that changes it — the executor works a checklist, not a search, because a sweep run from search misses sites and each miss is a stage-5 finding;
   - for every new mechanism (a parser, a cache, a transform, an undo basis), one line naming the invariant that must hold and its bound — max size, count, or memory, and what happens past it — because a fix loop never converges on a mechanism the plan left unbounded;
   - a verification step that drives the positive path through the real client (the built-in `browser` subagent for web UI, a simulator or device render for mobile, the built routes for a web build) — curl and unit suites prove only the negative path;
   - per-step verification is the build plus the targeted suites the step touches, with the full suite run once as its own final step — unless the project's instructions set their own full-suite cadence, in which case the plan schedules the full suite only where that rule calls for one;
   - any step marked `pro` carries a one-line reason (a design call left to the executor, work spanning several subsystems or that no single test or build can check, or a hard class — concurrency, security, data migration, structural refactor);
   - a taste/open-decisions list, each item with a recommended option and the simplest option, never decided silently.

   **Parallel decision.** Once the steps are drafted, weigh whether units should run at the same time, and write the result as one line in the plan: `Parallel: none — <reason>`, `Parallel: subagents (Steps <a> + <b>) — <gain; costs>` (2 independent units in one repo, fixed contract), or `Parallel: swarm (<units / repos / branches>) — <gain; costs>` (2+ repos, 2+ product branches via worktrees, 3+ independent units, or cross-service contract coordination on a shared board). Sequential is the default. Hard limits: for `Parallel: subagents`, at most two executors at once unless the owner asks for more (for `Parallel: swarm`, scale across independent repos/branches/units as the task requires); concurrent writers in the same repo share no file, hub files included (a registry, router, barrel export, project file, entrypoint); neither step consumes the other's uncoordinated output (a type, API, schema or migration the other creates — unless coordinated on the Swarm board per `dev-pipeline:agent-teams`). Within those, weigh the time saved — worth it only when parallel units are substantial — against what concurrency costs in this project: a build or test runtime both steps need exclusively (one device or simulator, one container stack, fixed ports, a shared local database) makes them queue or corrupt each other's state; an isolated workspace (`Workspace: "share"`) or worktree builds cold and may miss gitignored files (`.env`, local config); and same-repo pairs add one merge. The discovery brief asks `explorer` for those runtime facts unless the project's `AGENTS.md` already records them.

3. **Validate + approve** → run cross-model plan review (Codex by default; Codex + Antigravity's built-in Claude in parallel only when `--with-claude` is passed) against the real codebase:
   - The master launches `plan-review.sh` as one background `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 900`, `toolSummary: "Plan review round <N>"`):
     ```bash
     ~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/plan-review.sh <Artifact Directory Path>/<feature>-plan.md --repo <repo-or-workspace> --out-dir <Artifact Directory Path>/scratch --round <N>
     ```
     (Runs Codex CLI `gpt-6-luna/high` read-only; pass `--with-claude` only when explicitly requested by the user or opted into via `claude-diff-review`. Run directly via `run_command` without an artificial sandboxed pre-flight; retry with `BypassSandbox: true` using the exact same `toolSummary` only if terminal sandbox is actually enabled in the environment and blocks execution.)
   - On completion notification:
     - Exit `0` (ok) or `2` (`--with-claude` partial success: one ok, one failed) → invoke `plan-triage` (`Model: "Gemini Helium (High)"`, read-only) with the plan artifact path and the produced output file path(s) (`plan-review-round<N>-codex.md`, plus `plan-review-round<N>-claude.md` when `--with-claude` was used). The master NEVER reads the raw reviewer output files directly. `plan-triage` verifies findings against the codebase, drops false positives, dedupes overlapping findings across reviewers, and returns one compact verdict (≤2,500 chars) tagged `[both]`, `[codex]`, or `[claude]`. If one reviewer failed (exit `2`), report its failure explicitly alongside the surviving verdict.
     - Exit `1` or `67` (Codex failed/unavailable, or BOTH failed/unavailable with `--with-claude`) → fallback to one internal `plan-reviewer` (`Model: "inherit"`, read-only) with the plan artifact path and feature request, and state explicitly in the gate report why cross-model review fell back to `plan-reviewer`.
   - Blocking findings → the master revises the plan artifact with `edit_file` → done (no re-review unless the revision changed the plan materially; never more than two review passes, using `--round 2` on a second pass so round-1 outputs are preserved). Advisory findings → reported to the user at the gate (with their `[both]`/`[codex]`/`[claude]` source tags), never looped on.

   Then resolve the plan's taste/open decisions with **one** `ask_question` call (at most 4 questions; every item includes the simplest option), edit the answers into the plan artifact, and request final approval by updating the plan artifact with `ArtifactMetadata: {UserFacing: true, RequestFeedback: true, Summary: "..."}` (giving the user the native **Proceed** button) and ending the turn.

   Delegated approval (the owner explicitly said "approve it yourself" before planning): skip `RequestFeedback: true`, the plan-review gate (`plan-review.sh` + `plan-triage`) still runs, taste items take the simplest option, record the delegation in the plan, and proceed directly to copying the plan.

   If the user asks for plan revisions, edit the plan artifact and present it again with `RequestFeedback: true`.

   On approval:
   - copy the plan to `docs/prompts/<feature>-plan.md` (or the project's `AGENTS.md` plan path) and commit it where the project tracks plans;
   - record the feature-base sha (`git rev-parse HEAD`) for the stage-5 range;
   - mirror the plan into `update_steps`: one step per execution step plus the fixed tail (codex review loop clean, standalone P2/test-gap/theoretical fix-or-defer resolved, full tests passing, handoff & cleanup with zero live subagents/worktrees).
   - Start stage 4 unprompted in the same turn.

4. **Execute** → delegate each step to a subagent via `invoke_subagent`; commit per step.
   - Sequential steps go to `step-executor` (`Model: "inherit"`, `Workspace: "inherit"` — it's the only writer in flight, directly on the session's branch, no worktree).
   - A pair from the plan's `Parallel: subagents` (or `Parallel: Steps ...`) line spawns as two `team-executor`s in one turn (`Model: "inherit"`, `Workspace: "share"` — each gets an isolated working copy sharing the parent repo's git storage) — and no other writer runs until it lands. Each `team-executor` creates and commits on a unique local branch (e.g. `parallel/<feature>-step<N>`) in its shared workspace and reports the branch name and commit SHA. Because `Workspace: "share"` shares the repo's git storage, do NOT kill the `team-executor` subagents until `team-merger` has merged their commits into the session branch! When both report done, invoke one `team-merger` (`Model: "Gemini Helium (High)"`, `Workspace: "inherit"`) briefed with both branch names/SHAs and each step's build and targeted suites — it merges both branches with `git merge --no-ff`, runs those checks, and reports landed. Only after `team-merger` reports landed, kill the finished `team-executor` subagents via `manage_subagents` (which cleans up their shared workspaces) and delete any leftover temporary branches. Then launch the per-step codex round on the merged range — no `team-reviewer`.
   - For `Parallel: swarm (...)` (multi-repo, multi-branch, 3+ units, or live cross-service coordination), after plan approval the master explicitly invokes `swarm` (`title` + `add`) following `dev-pipeline:agent-teams` Section 3b (creating per-branch git worktrees up front when multiple branches of one repo run concurrently), coordinates on the shared board, kills finished workers via `swarm(action: "kill")` after merging (same-repo) or verifying commits (separate-MR multi-repo/multi-branch), and proceeds to stage 5 (`codex-challenge.sh` on the merged branch or per touched repo/branch).
   - A unit that stops short (a blocker, an API error, a second cap) is salvaged/committed as `WIP:` and a `step-executor` finishes it on the session branch before the round launches. A conflict `team-merger` doesn't resolve, or a red build/suite after merge, goes to one `fixer` before the round launches.

   State each step's acceptance criteria once and stop there — no "re-verify", "double-check", or per-round verification rituals in spawn prompts. Size and split spawns in the plan, not later; every spawn carries exactly one concern — one step, or one finding set. Never bundle several playtest fixes, regressions, or finding sets into a single spawn; a `fixer` gets the plan section, the diff range, and the one finding set it is fixing.

   **Fixing reported-broken behavior is red-then-green, test-first:** the test is written and run red *before* the fix is applied — one red run, then the fix, one green run, both shown. Reverting a finished fix to show the test red is the fallback, not the default. This applies to `fixer`s and to any step whose job is a stated bug.

   **Test cadence:** a step's acceptance criteria name the build and the targeted suites that cover it; the whole test suite runs once after the last step lands (scheduled as the final execution step) and again after the fix loop — never per step (unless the project's own full-suite cadence rule overrides this).

   Test evidence from any agent — executor, fixer, or merger — must show the runner's executed/skipped/failed counts, never just the absence of failures: a suite whose environment gate skips silently reads green.

   **Per-step review:** round N launches in the same turn step N's commit lands, range `<previous round's head>..<HEAD now>` (round 1's base = the feature base) — contiguous by construction; the last step gets no per-step round, stage 5 covers it. Always `--pin` (a later executor may be writing) — the script creates and removes its own detached worktree, the master never adds or removes review worktrees itself. Verbatim call via `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 1800`, `toolSummary: "Codex challenge step <N>"`):
   ```bash
   ~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/codex-challenge.sh <base>..<head> --pin --trace --out <Artifact Directory Path>/scratch/codex-step<N>.md
   ```
   (Run directly via `run_command` without an artificial sandboxed pre-flight; retry with `BypassSandbox: true` using the exact same `toolSummary` only if terminal sandbox is actually enabled and blocks execution.) After launching, end the turn or start work that does not depend on the verdict.

   On completion notification: invoke one `codex-triage` (`Model: "Gemini Helium (High)"`, read-only) with the output file path(s), repo root (`<repo>`), range, and head sha — verified against `git -C <repo> show <head>:<path>` / `git -C <repo> diff <base> <head>`. P0/P1 findings go to one `fixer` before any next executor that depends on the reviewed step spawns (fixer and executor are both single-writer).

   The step boundary is dependency-aware: an executor spawns only when every step it depends on has its per-step verdict in and its P0/P1 fixed; an independent step spawns as soon as the writer in flight lands (a pair counts as one writer), and its round launches in the same turn; concurrent read-only pinned runs are fine.

   Stage 5 launches only when no per-step round is in flight and no fixer is pending — a fixer commit after the whole-range launch invalidates it.

   Per-step rounds flag correctness and requirement gaps only — no style, no speculative hardening — and they are bug-catching, not the gate: stage 5's whole-range challenge still decides clean.

   **Model:** follow the global subagent model-tier rule (`Gemini Neon (High)` [fallback `inherit`] for `team-reviewer`, `inherit` for `step-executor`/`team-executor`/`fixer`, `Gemini Helium (High)` for `explorer`/`plan-triage`/`codex-triage`/`spec-reviewer`/`team-merger`/`browser`, `Gemini Helium (Medium)` for `codex-executor`, falling back to `flash` only if explicit Helium options are unavailable). Fixers always spawn as `fixer`, not `step-executor`.

   **A returned report's open question is the owner's, not yours to resolve.** When an agent's report asks something, surface that question verbatim at the next gate via `ask_question`, never silently resolved by the master.

   **Checklist (`update_steps`):** mark a step `in_progress` when its executor spawns and `done` when its commit lands and acceptance criteria are shown — never `done` with failing tests or a partial fix; a blocker becomes a new step, not a silent skip.

5. **Independent review per feature** → after the last step is committed, ONE opposite-family review on the feature's whole diff, where `<feature-base-sha>` is the commit the first step started from (recorded at plan approval).
   - **If `codex-exec.sh` / `codex-executor` authored the code (Hybrid Codex mode):** run **ONLY** Antigravity flagship `team-reviewer` (pinned explicitly to **`Model: "Gemini Neon (High)"`**, fallback `"inherit"`, Mode B, saved verbatim to `<Artifact Directory Path>/scratch/review-round<N>.md`) + `codex-explore.sh --mode spec-review --repo <repo> --plan <plan> --range <base>..<head> --out <scratch>/spec-review` (fallback: Gemini `spec-reviewer` on `Gemini Helium (High)`), and route post-review code fixes & test runs directly to `codex-exec.sh` (`high` default, NOT `fixer`/`step-executor` on flagship). **NEVER** also run `codex-challenge.sh` + `codex-triage` on Codex-authored commits! (When porting identical changes across multiple product branches, pass all branches to one `team-reviewer` pass.)
   - **If Antigravity (`step-executor` / `team-executor`) authored the code:** for multi-repo or multi-product tasks with separate feature branches for separate MRs, launch one whole-range `codex-challenge.sh <base>..HEAD` + `codex-triage` per touched repo/branch from that repo's or worktree's directory. The master launches via `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 1800`, `toolSummary: "Codex challenge whole range round <N>"`):
   ```bash
   ~/.gemini/config/plugins/dev-pipeline/skills/feature-workflow/scripts/codex-challenge.sh <feature-base-sha>..HEAD --trace --out <Artifact Directory Path>/scratch/codex-whole-round<N>.md
   ```
   No `--pin` (nothing writes during the gate; the fix loop is serial: challenge → fixer → re-challenge on the same command with the new HEAD, each round under its own `--out` name `-round<N>`, never reusing a prior round's file because the script truncates `--out` on each run and standalone findings from earlier rounds would be lost). On completion notification, invoke `codex-triage` (`Model: "Gemini Helium (High)"`) passing the output file path(s), repo root (`<repo>`), range, and head sha. Never run `codex-challenge.sh` inside a subagent. Stage-4 per-step rounds and fixer-commit deltas never satisfy this gate — the gate is the whole range at a single HEAD.

   In parallel with the whole-range run, invoke one `spec-reviewer` (`Model: "Gemini Helium (High)"`, read-only) to check `<feature-base-sha>...HEAD` against the approved plan file — unimplemented or incomplete requirements, scope creep, wrong-logic-vs-spec; gaps only, no style. A missing requirement routes into the P0/P1 lane; scope creep is reported at the gate.

   Triage into `real` / `regression` / `test-gap` / `theoretical`, and give every real/regression finding a priority:
   - **P0** = crash, data loss, security, or a regression breaking a core flow — fixed immediately, and always blocks ship;
   - **P1** = wrong behavior reachable in normal use (any other regression is at least P1, never P2);
   - **P2** = real but reachable only through unusual or pathological input;
   - `test-gap` and `theoretical` carry no priority — priority exists to route the fix loop, and neither class ever enters it.
   Every finding carries confidence `0–1` (e.g. `conf:0.8`).

   **Clean = zero P0/P1.** Fix loop: runs on P0/P1 only — one fresh `fixer` per finding set → re-challenge — and each set also picks up any P2 sharing a file or mechanism with its P0/P1s.

   **Loop until clean, with no round cap:** each round's P0/P1 go to fixers — a set whose findings are instances of one mechanism goes to one mechanism-fixer (see Token discipline), never per-path patches — and the next round re-challenges the resulting HEAD. A P0/P1 leaves the loop when a round no longer reports it, or when the owner takes it out (at the contract gate, structural-fix question, or 5th-round check-in); a finding the owner took out does not count against clean when a later round reports it again.

   When round 5 — and every fifth round after it — still has P0/P1 in the loop, ask ONE `ask_question` — continue the loop, or take the remaining P0/P1 out of it (defer to its own arc: a P0 blocks ship until that arc lands; a P1 ships with its index line) — and run no further round without the owner's answer.

   **A contract the plan did not change never changes from the fix loop**, whatever the finding's priority: a wire schema version, an API field, a persisted data model, anything a server or a second client must also honor. That gate's options via `ask_question` are *defer to its own arc* (a P0 blocks ship until that arc lands; a P1 ships with its index line) or *ship as-is* — never *fix here*.

   A P0/P1 the owner takes out of the loop follows the terms of the gate that took it out; a deferred P1 gets an index line and is named at the push gate; nothing goes silently to stage 6.

   Standalone P2, `test-gap`, and `theoretical` findings are never looped on: once the loop has ended, ask ONE `ask_question` listing the union of standalone findings across every round's verdict file — *fix now* (one fixer spawn for the set) / *defer to the project's tech-debt file* / *let me pick* — where deferring copies that round's verdict file from scratchpad to `docs/reviews/<feature>/<round>.md` (or the project's review dir from its `AGENTS.md`), writes one index line per deferred finding (`[P2 conf:0.6] file:line — summary → docs/reviews/<feature>/<round>.md #finding-N`) to the project's index (`TODOS.md` or `docs/tech-debt.md`), and commits both with the feature; a round with nothing deferred leaves no verdict file in the repo.

   A feature with no repo diff needs no verdict.

   **Tell the runner to trace out of the diff.** Already baked into `codex-challenge.sh` — do not pre-enumerate files for codex.

   **A range too big for one prompt is split, and the slices are still one gate.** Trigger is behavioral (timeout, truncation, or runner reports it could not read the whole range), not a byte threshold. Split into contiguous commit sub-ranges covering the whole range with no gap, run one `codex-challenge.sh` call per slice concurrently and **unpinned** (no writer at stage 5, so out-of-diff tracing sees the finished tree), and hand ALL slice output files to a single `codex-triage` spawn, which merges and dedupes them into one verdict. Record the reviewed range `<base-sha>..<head-sha>` in the verdict.

   **Failure paths:**
   - Exit 124 → relaunch once with the same arguments under a different `--out` name (e.g. `-r2` suffix). A second 124 → range is too big: split it (above) or, in a stage-4 per-step round, skip that round and note it in your next status update (stage 5 still covers it).
   - Exit 67 (binary missing), `codex login status` not logged in, or non-zero after all 3 attempts on outage/auth error → in stage 4, skip that per-step round and note it; in stage 5, either park (report verbatim, optionally schedule a one-shot `schedule` timer if the error names a reset time) or use the `team-reviewer` (`Model: "Gemini Neon (High)"`, fallback `"inherit"`) fallback strictly as specified in global `AGENTS.md`.
   - Exit 0 in under 60s with no findings text in verdict body (auth or usage limit — triage reports it verbatim) → treat as outage/auth failure above.
   - Exit 66 (pin refused, under 2 GB free space) → stop and report; no unpinned retry while writers are active.

   **Brief the defect and the invariant, never the patch.** A fixer's spawn prompt carries what is broken and what must hold afterward. If the master has a fix in mind, label it as a hypothesis to verify and overrule. Any trap an earlier agent reported (deadlock, serializing mock, flaky fixture) goes verbatim into every later brief touching that surface.

6. **Ship** → push (owner-approved) → PR/MR → merge + deploy → post-deploy verify.

## Rules

- The always-on hard gates in global `dev-pipeline` `AGENTS.md` apply throughout: push approval, the codex gate, verified-claims, live-status check, AFK-is-not-approval.
- **The master never touches product code unless the owner's own message in the session waives it for a named change** — in force from the moment this skill loads.
- **A missing report is a read-the-transcript signal, never a wait.** If a subagent goes quiet past its expected window or fails with an error, read its transcript under `<appDataDir>/brain/<subagent-id>/.system_generated/logs/transcript.jsonl`: the work is often already complete. Salvage it, commit dirty edits as `WIP:` if needed, and respawn a fresh agent for only the remainder. The `schedule` watchdog in global `AGENTS.md` makes this check mechanical.
- **Interactive gates never go to subagents.** Subagents cannot call `ask_question` or present a Proceed plan artifact to the user. Gates run in the master session; only headless work (discovery, reviewing, executing, fixing, merging) is delegated.
- **Plan-approval is the trigger, not a suggestion.** The moment approval lands, transition unprompted into the delegated tail — spawn the first executor in the same turn and run stages 4–6 to completion without returning to the user except at the real gates (structural fix exceeding the plan's design contract, stage-5 gates, push approval).
- **A new arc gets a new master.** When an arc completes and a next one is queued, write the next arc's brief to `docs/prompts/<feature>-handoff.md` (or the project's plan dir) — goal, plan path and which arc runs next, feature-base sha, what landed and what was deferred, owner's standing instructions verbatim, never push — commit it where tracked, and hand off. End the turn with the brief's path and next steps so the user can start a fresh conversation from it; never offer to start the next arc in the same session.
- **Clean up before declaring done.** Verify live: `manage_subagents(Action: "list")` shows zero active subagents (kill finished shared-workspace subagents only AFTER their changes are merged!), `swarm(action: "status")` shows zero live workers if a swarm was used (kill workers only after merge or commit verification!), `manage_task(Action: "list")` shows zero lingering background tasks or watchdogs, and `git worktree list` shows zero leftover feature/review worktrees.
- Make handoff artifacts cold-start-ready *without being asked*.
- If work is interrupted mid-step, commit `WIP:` so a resume is clean.

## Parallel multi-agent

For genuinely **parallel, independent** work only; sequential pipelines belong to the feature workflow above. Pick the mechanism by need:

- **Background subagents via `invoke_subagent` (DEFAULT for single-repo pairs):** 2 independent units in one repo, contracts known up front. Concurrent writers each get `Workspace: "share"` (`team-executor`) so they have isolated working copies sharing the repo's git storage. Read-only fan-out uses `Workspace: "inherit"`.
- **Swarm (`swarm` tool):** 2+ repos, 2+ product branches of one repo (via `git worktree`), 3+ units, live cross-service contract coordination on a shared board, or explicit `/swarm`. When the approved plan specifies `Parallel: swarm (...)` or the user invoked `/swarm`, explicitly use `swarm` per `dev-pipeline:agent-teams` Section 3b.
- **Workflows via `run_workflow`:** large (10s+), deterministic/repeatable/resumable fan-outs with cross-checking (read the built-in `run-workflow` skill before writing a script).
- **Kill delegated subagents the moment their unit closes** (after merging any edits from `share`/`branch` workspaces!).
- **When to offer:** inside a pipeline, the plan's `Parallel:` line settles it and plan approval approves it. Outside one, if a task has independent parallel parts AND the user hasn't specified the approach AND the project's `AGENTS.md` hasn't set a preference → ask whether to fan out before starting.
- **How:** read `dev-pipeline:agent-teams` for the full parallel playbook.

## Token discipline

Cost ≈ turn-count × context size: every turn re-pays its entire context, so burn grows quadratically in a long-lived agent. Agent *lifetime* is the lever — not output verbosity.

- **Keep subagents scoped and disposable.** One step per `step-executor`/`team-executor`, one finding set per `fixer`, one round per `codex-triage`. If a subagent stops partially done, commit any dirty edits as `WIP:` and resume it via `send_message` so it keeps history; respawn fresh only if resuming stops again.
- **The codex run lives in the master, backgrounded; a fresh `codex-triage` subagent per round.** A challenge on a real feature range can take up to 15 minutes (`gtimeout 900` inside `codex-challenge.sh`, up to 3 attempts). Launch `codex-challenge.sh` via `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 1800`) in the master, then stop calling tools (or do independent work) and wait for the reactive completion notification. Triage is a fresh `codex-triage` (`Model: "flash"`) spawn per round: it reads the round's output file(s), verifies each finding against `git show <head>:<path>`, and returns the ≤2,000-char verdict. Post-review fixes go to a fresh `fixer` agent, never back to the original executor at peak context.
- **Long runs are backgrounded with an explicit `gtimeout`, never unbounded.** A full test suite runs as one background `run_command` (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 3600`) with `gtimeout 3600` ahead of the command.
- **Build and download logs are pre-filtered before `tail`.** Pipe progress output through `tr '\r' '\n' | tail -n 20 | cut -c1-300`, or `grep` for the lines that matter.
- **An unpinned challenge is coupled to the working tree — pin it or serialize.** `--pin` runs free-space check (`df`, ≥2 GB), stale-worktree sweep, detached worktree, and automatic removal on exit. Stage-4 per-step rounds always pass `--pin`; stage-5 whole-range runs with no writer in flight stay unpinned.
- **Fixers stay serial by default.** `fixer` is single-writer on the session branch (`Workspace: "inherit"`). Only use a parallel pair under stage 4's rules if finding sets are genuinely disjoint in files and semantics.
- **Same mechanism twice = stop patching paths.** If a round's findings are instances of one mechanism, or hit the mechanism the previous round just fixed, name the invariant to establish and the now-redundant per-path patches to remove in the fixer's brief, and escalate the fixer to `Model: "pro"` with a one-line reason. If the structural fix is materially larger than the plan's design contract anticipated, ask via `ask_question` (*structural fix* / *patch this path and carry the rest*).
- **Verdict size contract.** Full challenge output is written to `<Artifact Directory Path>/scratch/` (never bare `/tmp/codex-*.md`); it enters the repo only when a finding is deferred (stage 5), and the master shows only the triaged verdict ≤2,000 chars plus that file path. Verdict shape: counts per class on the first line, then findings **grouped by class in priority order — `real`, `regression`, `test-gap`, `theoretical`** — one `### <class>` header per non-empty class, one `file:line — summary` line per finding beneath it, prefixed `[P0 conf:0.9]`/`[P1 conf:0.8]`/`[P2 conf:0.4]` on `real` and `regression` lines and `[conf:0.5]` alone on `test-gap` and `theoretical` ones. **One line per finding, always.** The master **recomputes the per-class counts from the finding lines** and uses its own numbers (reporting any mismatch with triage's first line). If the ≤2,000-char cap forces drops, drop only `test-gap` and `theoretical` lines and note it inline (`test-gap: 7 (2 dropped)`); `real` and `regression` lines are never dropped. **The master NEVER reads challenge-output files** (`$out`, `$out.log`, `$out.msg`) — not with `read_file` and not via `run_command`; `codex-triage`'s report is the only channel. The `.log`/`.msg` sidecars are scratch and never enter the repo.
