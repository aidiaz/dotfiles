# Brief template

Every subagent starts with only this brief. Write it so an engineer new to the repo could do the unit without asking.

```
UNIT      <id>: <one line behaviour>
REPO      <absolute path>   BRANCH <name>
GOAL      <why this matters, two sentences at most>

ACCEPTANCE CRITERIA
  C1  given ... when ... then ...            [user visible: yes/no]
  C2  ...

SCOPE
  in:   <modules, endpoints, doctypes, templates>
  out:  <things that look related but must not change>

FENCE (do not edit, format, stage or delete)
  <every path from git status --short at the start>

GATES (scoped to the unit's paths, always including its test folders)
  tests: <exact command and working dir>
  lint:  <exact command>
  types: <exact command, over src AND tests>
  baseline failures: <ids, or none>

EVIDENCE
  <real artefacts to build fakes and expectations from: captures, logs, recordings,
   exports, official headers, the incumbent system's outputs. Where none exist, say so.>
  numbers: <each numeric target and its source>
  risky: <yes/no, and why: invented semantics, safety, hardware>  (yes means contract review before build)

CONTEXT
  <decisions already made, assumptions, links to plan file, prior agent reports (red evidence, gate NEW block, reviewer BLOCKING block)>

DATA
  run marker: <text>   snapshot: <name or not needed>

RETURN
  the report format your agent file defines
```

Per role, add:
• test-author: the EVIDENCE block. Its fakes model the real counterpart from that evidence, and every number it asserts cites a source.
• diff-reviewer in contract review mode (risky units, before the build): the contract file, the test paths, the test author's QUESTIONS with your decisions, and the EVIDENCE block.
• builder: the test paths and the red evidence from test-author.
• test-and-lint-guardian: the changed file list from the builder.
• ui-verifier: base URL, roles and how to log in, the checks (from user visible criteria and the builder's UI checks), screenshot folder.
• diff-reviewer: the diff range (working tree vs HEAD, or base..head).
