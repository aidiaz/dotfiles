---
name: planning
description: Plan code changes the rigorous way — research the codebase read-only, draft an implementation plan, then harden it with a thermo-nuclear design review and a relentless interview before any code is written, and hand the approved plan to the orchestrate skill to build with the agent team. Use for any code/implementation planning session, design discussion, or "let's plan" / "how should we build X" request.
---

# Planning (hardened)

This is the planning workflow for any code-related design or implementation session. It mirrors Claude Code's plan mode (research-only, plan-before-build) and complements it with two personal skills — `grilling` and `thermo-nuclear-code-quality-review` — so a plan is structurally reviewed and then interrogated **before** a single line is written. The approved plan is then handed to the `orchestrate` skill, which builds it with the agent team.

Do not skip steps. Do not write or edit code during planning. Building happens only after explicit approval, and is delegated.

## Pipeline

### 1. Research (read-only)
- Explore the codebase to understand the relevant code, conventions, and constraints. Read, search, trace — do **not** edit, write, or run mutating commands.
- Identify the real problem, the affected modules, existing canonical helpers/abstractions to reuse, and the seams a change would touch.
- Draft a concrete implementation plan: what changes, where, in what order, and why.

### 2. Thermo-nuclear design review (pre-grill)
- Review the **proposed design and implementation approach** (not a diff yet — there is no code) **before** grilling: a structural simplification here can delete whole forks before you spend the grill resolving them, so you grill the simplest shape rather than one the review would have collapsed.
- `/thermo-nuclear-code-quality-review` is **user-invoked** (`disable-model-invocation`) — the model cannot auto-run it mid-pipeline. So apply its lens to the plan directly, and/or pause and ask the user to run it for the authoritative pass. Either way, hold the design to its full standard:
  - ambitious structural simplification and "code-judo" moves that delete whole branches/layers,
  - file-size and decomposition limits (no file crossing ~1k lines without a strong reason),
  - spaghetti / ad-hoc branching avoidance,
  - abstraction and type-boundary cleanliness, canonical-layer ownership, atomicity.
- Rework the plan to the simplest, cleanest shape that survives before moving on to the grill.

### 3. Grill the plan
- Run `/grilling`. Interview relentlessly, **one question at a time**, walking each branch of the design tree and resolving dependencies between decisions one-by-one.
- For each question, provide a recommended answer.
- When a question can be answered by exploring the codebase, explore instead of asking.
- Revise the plan as answers land. If the grill reopens a structural question, re-apply the review lens from step 2. Continue until you and the user reach a shared understanding with no unresolved forks.

### 4. Approve
- Present the hardened plan for **explicit user approval** before any building. If in plan mode, use the plan-approval exit. Do not proceed to build without it.

### 5. Build (delegate)
- Hand the approved plan to the `orchestrate` skill. It turns the plan into units with acceptance criteria and runs the agent team: `test-author` (red), the builder (`schema-steward` for stored data, `frappe-engineer` for Frappe apps, `python-backend-engineer` for Python services), `test-and-lint-guardian` (gates, read-only), `ui-verifier` for user visible changes and `diff-reviewer`, looping on failures and escalating only real decisions.
