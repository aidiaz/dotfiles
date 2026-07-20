# Pi agent team — install flow

Source of truth for the **personal, cross-project** Pi agent team. Runtime
locations are symlinks back into this directory, so the whole team lives in
one version-controlled place and is reproducible on any machine via
`setup.sh`.

These agents are **methodology-shaped, not project-shaped**. They read each
project's `AGENTS.md` / `CLAUDE.md` and skills to learn that project's stack,
conventions, and quality gates, then apply your workflow on top. Define the
team once here; drop into any project; it just works.

## Layout

    agents/   -> symlinked to ~/.pi/agent/agents   (loaded by the subagent extension, user scope)
    prompts/  -> symlinked to ~/.pi/agent/prompts  (workflow chains, invoked as /idea, /ship, ...)
    install.sh

The subagent extension itself is symlinked from the globally-installed pi
package (`@earendil-works/pi-coding-agent/examples/extensions/subagent`) so it
tracks pi updates — no fork. Its sample agents/prompts are **not** installed;
this repo ships its own team.

## Install / re-sync

    ~/dotfiles/.pi/install.sh

Idempotent — re-run any time. An already-correct symlink is left alone; a real
file/dir at a target is backed up to `<target>.bak.<timestamp>` first.
`setup.sh` calls it automatically.

## The team

**Engineering** (project-agnostic; defers to each repo's AGENTS.md):
- `eng-scout` — fast recon, compressed context for handoff (Haiku)
- `eng-planner` — concrete plans citing exact files; read-only
- `eng-implementer` — writes code; runs the project's own gates
- `eng-reviewer` — enforces the project's rules + general quality; read-only
- `eng-test-author` — tests + characterization before refactors

**Product:**
- `product-analyst` — users, jobs, value prop, gaps, market context
- `prd-writer` — structured PRD as a markdown file
- `user-research-synth` — themes + quoted evidence from raw research (Haiku)
- `roadmap-planner` — Now/Next/Later with dependencies

**Business:**
- `business-analyst` — market, competitors, positioning, business model
- `financial-modeler` — unit economics + pricing as CSV models + sensitivity
- `strategy-coach` — options + "what must be true" stress-tests

**Operations:**
- `ops-analyst` — process map, bottlenecks, failure modes, tribal knowledge
- `runbook-author` — SOPs / runbooks / checklists (Haiku)
- `metrics-designer` — KPIs (leading/lagging) + dashboard + instrumentation (Haiku)
- `incident-reviewer` — blameless postmortem; read-only

**Orchestration:**
- `synthesizer` — merges parallel outputs into one doc (Haiku)
- `critic` — red-team / devil's advocate; high-reasoning
- `mentor` — teaching mode (use when you want to *learn*, not ship)

## Workflow chains (`/name` in pi)

| Prompt | Chain |
|--------|-------|
| `/idea <thought>` | product-analyst → critic → prd-writer |
| `/spec <idea>` | product-analyst → prd-writer → eng-planner |
| `/ship <feature>` | eng-scout → eng-planner → eng-implementer → eng-reviewer |
| `/refactor <target>` | eng-scout → eng-test-author → eng-implementer → eng-reviewer |
| `/strategy <question>` | business-analyst → strategy-coach → critic |
| `/process-map <area>` | ops-analyst → critic → runbook-author |
| `/postmortem <incident>` | incident-reviewer → critic → runbook-author |
| `/research <topic>` | mentor (teach) |
| `/learn <topic>` | mentor (guided session) |

## Coach vs doer

You're gathering experience in product/business/ops, so the domain agents
**narrate key trade-offs and alternatives** inline — you learn by watching
them work. `mentor` is the dedicated teaching agent for when you want a
lesson, not a deliverable.

## Model pins

Only the cheap-fast agents are pinned (Haiku): `eng-scout`,
`user-research-synth`, `runbook-author`, `metrics-designer`, `synthesizer`.
Everything else inherits your `~/.pi/agent/settings.json` default
(`defaultModel`), so you control cost/strength globally. To pin a stronger
model for a reasoning-heavy agent (e.g. `critic`, `strategy-coach`,
`eng-reviewer`), add `model: claude-opus-4-1` (or `claude-fable-5`) to its
frontmatter. Available models live in `~/.pi/agent/models-store.json`.

## Safety

Engineering agents will **not** push, create PRs, or add AI attribution to
commits unless a project's `AGENTS.md` explicitly says to — and even then,
only when explicitly asked. `eng-reviewer` and `eng-reviewer`-style gates
enforce the project's documented hard rules.

The subagent extension's default scope is `user` (this team). Project-local
agents (`.pi/agents/` in a repo) are **not** loaded unless you opt in via
`agentScope: "both"` and confirm — keeping repo-controlled agents from
running without your say-so.

## Adding an agent

1. Create `agents/<name>.md` with frontmatter (`name`, `description`, `tools`,
   optional `model`) + system prompt.
2. (Optional) add a workflow prompt in `prompts/` that chains it.
3. Re-run `install.sh` (or just restart pi — agents are discovered fresh on
   each invocation, so a symlinked dir needs no re-link for new files).

Decide scope by reach: these are personal agents, so everything here loads in
every project. Keep project-specific agents in the *project's* `.pi/agents/`,
not here.