---
name: rag-change
description: >-
  The development loop for the RAG monorepo (StrongbyForm/RAG): how a change goes
  from an idea to a merged PR, with the repo's own rules baked in: fetch main over
  HTTPS, one feature branch per concern, one feature at a time with gates between,
  PR body written to a file and the push left to the user, and the fact that
  merging to main is a production release. Use at the start of any code change in
  this repo ("add", "fix", "implement", "refactor", "let's continue with"), when
  opening or preparing a PR, and when deciding which track a change belongs to.
  Pairs with rag-gates (checks), rag-migration (schema), rag-image (Docker),
  rag-release (deploy) and rag-ops (production runs).
---

# rag-change

Merging to `main` builds images and opens a deploy PR (rag-release), so every PR
here is a release candidate. The loop below keeps each one small and verified.

## Before writing code

- Nothing is built without an explicit go from the user. Questions ("how would
  we...") get an answer and a plan, not a branch.
- Read `AGENTS.md` (invariants, track split) and the relevant PLAN.md items. Do
  not reopen decisions recorded there; raise it first.
- Stay in the track's paths (AGENTS.md, Tracks and ownership). A change the other
  track needs is a request to them, not an edit.
- Refresh and query the code graph before claiming something does not exist or
  before a change that crosses modules (`graphs/rag`, see AGENTS.md).

## Branch

The shell has no SSH agent. Fetch and branch without touching `origin`:

```bash
GIT_TERMINAL_PROMPT=0 git -c credential.helper='!gh auth git-credential' \
  fetch https://github.com/StrongbyForm/RAG main
git checkout -B feature/<concern> FETCH_HEAD
```

One concern per branch. Docs that describe the change (README, PLAN.md status,
AGENTS.md state line) travel in the same PR.

## Build

- One feature at a time: implement, then `rag-gates`, then the next. Never
  batch features before the gates.
- Heavy implementation goes to `python-backend-engineer` with the acceptance
  criteria and the file paths; review its diff before the gates.
- Tests follow the existing patterns: `FakeDrive`, the `MarkdownParser`, the fake
  embedder; SQL tests need the throwaway Postgres that `rag-gates` starts. Never
  the network, never Drive.
- Parser or chunker source files are version keys: editing one changes
  `extractor_version` or the chunk profile for new files. That is intended, say so
  in the PR.
- Anything under `rag/src/rag/db/migrations/` is `rag-migration`.
- Anything in `docker/`, `uv.lock`, the `parse`/`ingest` extras or baked models is
  `rag-image`: build and verify before the PR.

## Commit and PR

- Commit messages: `<area>: <what>` in one line, no attribution trailers, no
  emojis, no dashes as punctuation.
- Write the PR body to the scratchpad (`pr-<concern>.md`): What, Why, Tests,
  Docs, Release note (what the deploy changes, and anything that must happen in
  cloud-infra before or after). Hand the user the push and `gh pr create
  --body-file` commands. Never push, never merge.
- `gh pr checks <n> --watch` for CI. CI is the definition of done; a local gate
  pass is the same thing by construction.

## After merge

Release runs and the bump PR appears in cloud-infra (`bump/rag-<sha7>`). Watch
it and read its plan before saying it is safe to merge (rag-release). If the
change needs a cloud-infra change that depends on it (a new role, a new env), the
bump merges first, then that PR.
