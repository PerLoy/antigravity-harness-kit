---
name: agent-teams
description: >-
  Orchestration playbook for parallel multi-agent work in Antigravity. Use when fanning out
  genuinely parallel, independent work — N independent modules, multi-repo or multi-branch
  changes, multi-lens review, competing-hypothesis debugging, backend+frontend that must agree on
  a contract. Supports three mechanisms: background subagents via invoke_subagent (with
  Workspace: "share" isolation for single-repo pairs), Swarm (swarm tool) for multi-repo,
  multi-branch, 3+ units, or live cross-service coordination, and run_workflow for large fan-outs.
  Covers the lead's pipeline (plan → parallel execute → review → merge → codex), per-role models,
  isolated workspace/worktree flow, and the plan-approval gate.
---

# Parallel multi-agent playbook (lead-side)

This skill is the lead/orchestrator's reference for fanning out parallel work in Antigravity.
Only the lead orchestrates and spawns — workers implement and report back.

## 1. Fan out only when work is genuinely parallel

Parallel subagents cost significantly more tokens than one session. Reach for fan-out only when parts are **independent and run at the same time**:

- N independent modules/files with no shared edits
- multi-lens review (security / performance / tests) at once
- debugging with competing hypotheses
- backend + frontend that must agree on a contract

For **sequential** work (plan → build → ship), a dependency chain, or same-file edits, do NOT fan out — run it through `dev-pipeline:feature-workflow`, whose delegated execute spawns one `step-executor` per step on the session's own branch (`Workspace: "inherit"`). The value here is the parallel **execution** phase only.

## 2. Pick the mechanism

| Mechanism | Use when | Coordination | Cost / overhead |
|-----------|----------|--------------|-----------------|
| **Background subagents (`invoke_subagent`)** *(DEFAULT for single-repo pairs)* | 2 independent units in one repo; contracts known up front | none — contract pre-specified in each prompt | low; reactive wakeup, no setup |
| **Swarm (`swarm` tool)** *(DEFAULT for multi-repo / multi-branch)* | 2+ repositories (multi-repo), 2+ product branches of one repo (e.g. via `git worktree`), 3+ parallel units, cross-service contract coordination on a shared board, or explicit `/swarm` | shared message board (`@mentions`) + Swarm UI | medium–high (live board, switchable models) |
| **Workflows (`run_workflow`)** | large fan-out (10s+), deterministic/repeatable orchestration, cross-checking/voting, resumable runs | Python script variables | medium; write/run a workflow script |

Selection rule:
- Single repo, 2 independent units with a fixed up-front contract → `invoke_subagent` (`team-executor`, `Workspace: "share"`). Every `invoke_subagent` call runs asynchronously in the background and wakes the lead automatically when done (no polling!).
- Multi-repo, multi-branch, 3+ units, live cross-service contract negotiation, or explicit `/swarm` → **Swarm (`swarm` tool)**.
- 10+ repetitive or resumable units → **`run_workflow`** (read the built-in `run-workflow` skill first). Only the lead runs `run_workflow` — worker roles' `tools` lists omit subagent and workflow tools so they cannot fan out on their own.

**Explicit `swarm` invocation rule:** when an approved plan specifies `Parallel: swarm (...)` OR the user explicitly invoked `/swarm`, the lead/coordinator **MUST** use the `swarm` tool (`title`, `add`, `status`, `model`, `kill`) per Section 3b below. Never call `swarm` unless the approved plan specifies `Parallel: swarm (...)` or the user explicitly invoked `/swarm`.

## 3. Isolated workspaces: every concurrent writer gets one

You're in this skill because the fan-out decision already came back "parallel". Within a fan-out the rule is simple:

- **Concurrent writers get `Workspace: "share"` on `invoke_subagent`** — even if the plan says their files are disjoint. `Workspace: "share"` creates an isolated working copy sharing the parent repository's git storage. Each `team-executor` creates and commits on a unique local branch (e.g. `parallel/<feature>-<unit>`) in its isolated workspace and reports that branch name + commit SHA back to the lead.
- **Read-only fan-out** (review, research, multi-lens analysis) uses `Workspace: "inherit"` — nothing is written, so isolation is pure overhead.
- **If you have only one writer, this is not an `agent-teams` run.** Hand it to `dev-pipeline:feature-workflow`'s sequential execute (`step-executor` with `Workspace: "inherit"`).

**Critical lifecycle rule for `Workspace: "share"`:** `manage_subagents(Action: "kill")` deletes a subagent's shared/branched workspace. Therefore:
1. Keep `team-executor` subagents alive (idle costs zero tokens) until `team-reviewer` has verified their branches AND `team-merger` has merged their commits into the session branch!
2. Once `team-merger` confirms each branch is merged and tests pass, call `manage_subagents(Action: "kill", ConversationIds: [...])` to delete the isolated workspaces cleanly, and verify `git branch -d` + `git worktree list` show zero leftovers.

**Why "disjoint files" isn't a safe reason to skip isolation with 2+ writers:** a new unit often needs to touch a hub file (router, registry, barrel export, config). Give any hub file to **one** unit in the plan rather than letting multiple writers collide on it.

**Why review needs a separable diff:** `team-reviewer` verifies each unit's branch diff (`git diff <base>..<unit-branch>`) before `team-merger` lands it. Without per-unit branches, a rejected unit cannot be dropped cleanly.

## 3b. Swarm execution mode (multi-repo, multi-branch, and cross-service)

Use this mode when the approved plan specifies `Parallel: swarm (...)` or when the user invokes `/swarm`.

### Workspace isolation rules
- **Single-repo workspace** (workspace root is a git repository): concurrent writers use `workspace: "share"` in `swarm(action: "add")` and create/commit on a unique branch (`parallel/<feature>-<unit>`); readers and verifiers keep `workspace: "inherit"`.
- **Multi-repo workspace** (workspace root is NOT a git repository, e.g. a parent folder over multiple git clones): all workers use `workspace: "inherit"`:
  - **Different repos** (e.g. `cdp-broadcast` + `back-bot`): each worker owns strictly its assigned repo subdirectory and feature branch; never edits sibling repos.
  - **Multiple branches of the same repo** (e.g. `JT`/`TP`/`WG`): the coordinator creates one `git worktree` per branch **before** `swarm(action: "add")` (following the project's `AGENTS.md` worktree convention) and pins each worker's `brief` to its exact worktree path and branch.

### Mandatory worker `brief` contract
Swarm workers do not inherit `agents/*.md` tool allowlists, so every `brief` posted via `swarm(action: "add")` must state:
1. **Exact ownership:** repo or worktree path, branch name, files/modules owned, and what must NOT be touched.
2. **Cross-unit contract & board protocol:** the shared API/schema/message contract and an explicit instruction to coordinate any contract changes openly on the board (`@<sibling>`, `@coordinator`) rather than diverging silently.
3. **Hard rules:** local commits only (named `git add`, never `git add .`/`-A`/`-u`, never `Co-Authored-By`, never `git push`, no destructive git ops); return a concise completion report with branch name, head SHA, files touched, test `executed/skipped/failed` counts, and an `Environment:` line.

### Live operations & cleanup
- Name the swarm via `swarm(action: "title", ...)` before adding workers; optionally load the built-in `swarm_pane` skill while the swarm is active to populate the Swarm UI Overview.
- **Quota / capacity fallback:** if a worker hits a quota or capacity limit, switch its model via `swarm(action: "model", ...)` (which keeps its conversation history) — never `kill` and re-`add` for a model switch.
- **Cleanup:** for `workspace: "share"` or `"branch"` workers, call `swarm(action: "kill", ...)` only AFTER `team-merger` confirms their branch has landed. For multi-repo or separate-MR branches (`workspace: "inherit"`), call `swarm(action: "kill", ...)` once each worker's commits are verified and ready for stage 5; remove temporary worktrees only after stage 5 passes and the target branch is checked out per project rules.

### Stage 5 Codex gate in Swarm mode
- **Same-repo parallel units** → `team-reviewer` (`Gemini Neon (High)`, fallback `inherit`) → `team-merger` (`Gemini Helium (High)`) → one `codex-challenge.sh <feature-base-sha>..HEAD` on the merged feature branch.
- **Multi-repo or separate product branches** (separate MRs, not merged into each other) → skip `team-merger`; run `codex-challenge.sh <base>..HEAD` + `codex-triage` (and `spec-reviewer` against the plan) **for each touched repo/branch** from that repo's or worktree's directory. P0/P1 findings go to a fresh `fixer` (preferred when a worker's context is heavy) or back to the owning worker if its context is still small.

## The pipeline

```
1. PLAN      (LEAD authors plan artifact; explorer discovers; plan-reviewer validates)
   → codebase discovery goes to explorer subagents (Gemini Helium (High), read-only), which
     return summaries; the lead reads no product file itself during planning
     unless the owner's own message in the session names it
   → lead authors the plan artifact (<Artifact Directory Path>/<feature>-plan.md)
     with units, file boundaries, shared contracts, open decisions, per
     feature-workflow's Plan shape block
   → lead launches plan-review.sh (Codex + Claude in parallel, read-only) via
     background run_command, then invokes plan-triage (Gemini Helium (High), read-only) to
     verify and dedupe findings (falling back to plan-reviewer only if both
     CLIs fail), revises the plan artifact for any blocking finding, resolves
     open decisions with one ask_question, then presents the plan artifact with
     RequestFeedback: true (Proceed button).   ← only gate
   → on approval: copy plan to docs/prompts/<feature>-plan.md (or project's
     AGENTS.md plan path), commit, record <feature-base-sha>, and mirror
     units + REVIEW/MERGE/CODEX/CLEANUP into update_steps
2. EXECUTE   (invoke_subagent: team-executor OR swarm: add)   ← parallel
   → single-repo pair: lead spawns one team-executor per unit (Workspace: "share");
     each creates a unique branch (parallel/<feature>-<unit>) and commits there
   → multi-repo / multi-branch / cross-service (`Parallel: swarm`): lead prepares any
     needed git worktrees, titles the swarm, and adds named workers per Section 3b
3. REVIEW    (invoke_subagent: team-reviewer, Model: "Gemini Neon (High)" [fallback "inherit"], Workspace: "inherit")
   → adversarially verifies each same-repo unit's branch diff before it lands
     (for separate-MR multi-repo/multi-branch units, skip directly to step 5 per repo)
4. MERGE     (invoke_subagent: team-merger, Model: "Gemini Helium (High)", Workspace: "inherit")
   → same-repo units: merges each approved unit branch into the session branch
     (git merge --no-ff), runs build + targeted tests, deletes merged branches,
     reports evidence; lead then kills finished workers via manage_subagents / swarm(kill)
   → separate-MR multi-repo/multi-branch units: merge skipped; kill workers via
     swarm(action: "kill") after verifying their commits and head SHAs
5. CODEX     (lead runs codex-challenge.sh via background run_command; codex-triage triages)
   → ONE codex-challenge.sh <feature-base-sha>..HEAD on the merged feature diff —
     or one run per touched repo/branch for separate-MR multi-repo/multi-branch runs —
     full output to scratchpad, triaged verdict shown; stage-5 fix loop, stop
     rule, and standalone-finding question from feature-workflow apply verbatim
```

Every step delegates to a subagent except the lead's own plan authoring, gates, and launching the background codex run. If the lead starts implementing, stop and delegate.

**Subagents are headless — they never prompt the user.** Gates (`ask_question`, plan artifact with `RequestFeedback: true`) run only in the lead.

## Approval gate: PLAN ONLY

The lead must get the **user's** approval on the plan (step 1) before any fan-out. Resolve open taste decisions with one `ask_question` first, then present the plan artifact with `RequestFeedback: true` and wait. Delegated approval ("approve it yourself") follows the rule in global `AGENTS.md`.

After approval, the tail (`EXECUTE → REVIEW → MERGE → CODEX`) runs unprompted except at the real gates (stage-5 gates and push approval).

## Models per role

| Role | `invoke_subagent` `Model` | `Workspace` | Rationale |
|------|---------------------------|-------------|-----------|
| Orchestrator (lead) | session model | main workspace | coordination, authoring, gates |
| `plan-triage` | `Gemini Helium (High)` *(fallback `flash`)* | `inherit` | verifies & dedupes Codex + Claude `plan-review.sh` outputs; read-only |
| `plan-reviewer` | `inherit` | `inherit` | fallback plan validator if both Codex & Claude CLIs are unavailable; read-only |
| `team-executor` | `inherit` (`pro` only if plan marks unit with a reason) | `share` | writes code in an isolated working copy |
| `swarm` worker | coordinator's model (unset) or `pro` if plan marks unit with a reason | `share` (single-repo) / `inherit` + repo or worktree (multi-repo) | writes code & coordinates on shared board |
| `team-reviewer` | `Gemini Neon (High)` *(fallback `inherit`)* | `inherit` | adversarial bug-hunting on bounded unit diffs and Codex mirror cross-review |
| `team-merger` | `Gemini Helium (High)` *(fallback `flash`)* | `inherit` | mechanical merge, test verification, branch cleanup |
| `explorer` | `Gemini Helium (High)` *(fallback `flash`)* | `inherit` | fast read-only codebase search |
| `codex-triage` | `Gemini Helium (High)` *(fallback `flash`)* | `inherit` | read-only triage of codex challenge output |
| `spec-reviewer` | `Gemini Helium (High)` *(fallback `flash`)* | `inherit` | read-only plan-vs-diff conformance check |

## Spawn prompt contract (the lead writes these inline)

Each `team-executor` starts with a fresh context — it never sees this conversation or its siblings. Every spawn prompt must stand alone and state **goal and boundaries** (not micromanaged step-by-step procedures):

- **Scope + ownership** — what the unit is for, the files it owns, and the files it must not touch (hub files belong to one unit only).
- **The full cross-unit contract** (API shapes, types, names) baked into the prompt.
- **Branch name** to create from current `HEAD` (e.g. `parallel/<feature>-<unit>`) and commit onto.
- **Acceptance criteria and verification commands** stated once — with executed/skipped/failed counts required.
- **Model tier** set via `invoke_subagent`'s `Model` parameter (`inherit`, or `pro` only when marked in the approved plan with a reason).

One concern per prompt, sized so the executor finishes in roughly ≤100 tool calls. Nothing in a prompt goes beyond the approved plan.

## Relationship to `feature-workflow`

This is the parallel-execution variant of `dev-pipeline:feature-workflow`; its stage-5 codex gate rules apply verbatim. A 2-step `Parallel:` pair inside a `feature-workflow` plan doesn't need `team-reviewer` — `feature-workflow` stage 4 spawns two `team-executor`s (`Workspace: "share"`) + one `team-merger`, and the per-step codex round on the merged range stands in for `team-reviewer`.
