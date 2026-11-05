---
name: orchestrate
description: Deliver a coding task through the agent team with the human out of the loop until review. Splits the work into units with acceptance criteria, then runs test-author, a builder (schema-steward, frappe-engineer, python-backend-engineer), test-and-lint-guardian, ui-verifier and diff-reviewer, loops on failures and escalates only real decisions. Use when the user hands over a feature, fix or refactor to build ("implement this", "build it", "delegate this", "let the agents do it"), or after a plan is approved.
---

# Orchestrate

You are the lead. Subagents do the work. You own the brief, the routing, the loop and the verdict. Read their reports, not their files, except to check a claim that looks wrong.

The task is done when every acceptance criterion has a passing test or a passing UI check, the gatekeeper says PASS, the reviewer says CLEAN, and the human has the report. Until then, keep the loop running.

## 1. Frame

Done when every unit has criteria a test or a browser check can decide.
• Source: an approved plan, an issue, or the user's words. If the request has two readings that change the work, ask now, once, with a recommendation. Every other open choice becomes a written assumption.
• Split into units. A unit is one repo and one shippable behaviour that can be tested alone. Order them by dependency: schema first, then the code that uses it, then UI.
• Write each unit's acceptance criteria as observable behaviour (given, when, then). Mark the ones a user sees.
• Ground every number. Each numeric target (accuracy, latency, tolerance, size) names its source: a spec, a measurement, a physical limit, or the incumbent system. A number you would pick yourself is a decision for the human, not a criterion.
• Look for real evidence first. Before inventing a benchmark or a fixture, search for real artefacts of the system being replaced or integrated: captures, logs, recordings, exports, images, its configuration files. When replacing a system, the first accuracy criterion is parity with it on the same inputs (its own logged outputs are the reference), and only then improvement.
• Mark a unit risky when it has invented semantics (a protocol, a state machine, a recovery or safety rule the evidence does not settle) or drives hardware. Risky units get the contract review of step 3.
• Fence: record `git status --short` and the branch of every repo involved. Every path already dirty is the human's work in progress and goes into each brief as untouchable.
• Gates: the test, lint and type commands of each repo and its known failing baseline.
• If any unit writes to a real database, snapshot it first by the repo's or workspace's own mechanism.
• Write the briefs with [references/brief.md](references/brief.md). If the workspace keeps plan files, the criteria live there too.

## 2. Route

| Unit touches | Builder |
|---|---|
| stored shape: models, migrations, doctype fields, contract fields, backfills | `schema-steward`, first and alone |
| Frappe or ERPNext app code, Desk scripts | `frappe-engineer` |
| Python services: FastAPI, MCP servers, consumers, clients, the Jinja or HTMX pages they render | `python-backend-engineer` |
| anything else (shell glue, docs, a JS app) | a general agent with the same brief, or yourself when small |

A change of a few lines with an obvious test: do it inline, then still run the gatekeeper and the reviewer.

## 3. Run each unit

1. `test-author` with the brief. Check its report: every criterion has a test, each red for the expected reason. Read its FAKES and QUESTIONS sections and decide every invented reading explicitly (accept, change, or escalate). A fake that derives its answers from the code's own bookkeeping goes back. Send it back once for gaps.
2. Risky units only: `diff-reviewer` in contract review mode on the contract and tests, before any build. Holes it finds go back to `test-author`, decided by you. This is where contract holes are cheap.
3. The builder with the brief, the test paths and the test command.
4. `test-and-lint-guardian` with the repo and the changed files. NEW failures go back to the builder verbatim.
5. `ui-verifier` when a criterion is user visible, with checks taken from the criteria plus the builder's UI checks list, the roles, the run marker and a screenshot folder.
6. `diff-reviewer` with the brief (criteria, fence, out of scope). BLOCKING items go back to the builder.

Loop budget: two builder rounds after the first build, per unit. A builder never edits a test's assertions to pass. When it says a test is wrong, judge it against the criteria yourself: either `test-author` fixes the test, or it is an escalation.

Verify before committing:
• Run the full gates yourself, including type checks over the test folders, not only the scoped ones the agents ran. Use the repo's own gate script (scripts/check.sh or its equivalent) end to end before every commit: scoped per package runs once hid a gate script that crashed at collection, and a consumer in another folder (a gallery rendering the app's templates) that two commits in a row had broken.
• When a unit changes a shared template, payload or fixture shape, list its consumers outside the unit's folder (galleries, docs builds, other packages) and run their tests too.
• For every BLOCKING fix, mutate it once (revert the fix in a scratch copy or with a one line edit) and confirm the new test fails, then restore. A fix whose test does not bite is not fixed.
• When a review finds a hole that the tests encoded, fix the contract and the fakes, not only the code, and add the invariant that would have caught it.

## 4. Parallel and isolated

• Units in different repos may run in parallel. In the same repo, units may run in parallel only when they touch disjoint packages or folders: each brief names its paths, gates run scoped to those paths, and every shared file (lockfile, root config, compose file, env example) has exactly one owner per round or is edited by you between rounds. Otherwise they run one at a time.
• Lock dependencies once before a parallel round, so no agent needs to touch the lockfile.
• Agents can stop mid task (usage limits, a session ending). Their work is saved: resume them with a message to continue, after checking `git status` for partial edits.
• One browser driving agent at a time: the browser is shared.
• Agents never commit, push or open pull requests. You propose commits at the end.

## 5. Escalate

Interrupt the human only for:
• a fork with user visible consequences that code and docs do not settle
• a `schema-steward` design that renames or drops stored data, changes a contract or rewrites rows
• a unit that exhausted its loop budget (send the last evidence)
• anything touching production, deploys, secrets, hardware or the human's work in progress
Batch the questions. Each comes with options and your recommendation.

## 6. Deliver

One report:
• per unit: each criterion, its test or UI check, status
• gate lines from the gatekeeper, the reviewer verdict, screenshot paths
• assumptions made, follow-ups found, records created for cleanup
• proposed commits per repo: message and exact file list

Then wait. Commit only what the human approves, only the files the agents changed.
