---
name: rag-gates
description: >-
  Run the RAG repo's definition of done locally, exactly as .github/workflows/ci.yml
  does: ruff check and format, basedpyright, pytest for rag/ and mcp/ against a
  throwaway Postgres, and the LiteParse job with the `parse` extra. Use this after
  every code change in the RAG repo, before every commit, and whenever someone
  asks "run the tests", "run the gates", "lint this", "is CI green", "check the
  branch", or hands work to test-and-lint-guardian. Use it even for a one-line
  change: the parse job and the database tests are the ones people skip, and they
  are the ones that have broken CI here.
---

# rag-gates

One command that reproduces CI for the RAG monorepo (`rag/` and `mcp/`), so "it
passes locally" means the same thing as "CI is green".

```bash
.claude/skills/rag-gates/scripts/gates.sh            # everything (what CI runs)
.claude/skills/rag-gates/scripts/gates.sh --no-parse # skip the LiteParse job
.claude/skills/rag-gates/scripts/gates.sh --parse-only
```

Run it from anywhere inside the repo. It prints one line per gate and a summary,
keeps going after a failure so the report is complete, and exits non-zero if any
gate failed. It never edits files: formatting is checked, not applied (run
`uv run ruff format rag mcp` yourself when the format gate fails).

## What it does, and why each step is the way it is

1. **Postgres.** The SQL tests need `RAG_TEST_DATABASE_URL` pointing at a server
   where the user may `CREATE DATABASE`; without it they are silently skipped, which
   is how a schema change can pass locally and fail in CI. The script reuses the
   compose `postgres` service if it is running, otherwise starts it on the first
   free port from 5434 up (5434 is taken by another project's container on some
   machines) and stops it again at the end. The dev data in the `pgdata` volume is
   untouched: tests create and drop their own databases.
2. **`uv sync --all-packages --frozen`**, then per package `ruff check`,
   `ruff format --check`, `basedpyright`, `pytest`. Pytest runs with
   `--directory <package>`: from the repo root the `rag/` folder shadows the `rag`
   package and imports resolve to the wrong thing.
3. **The LiteParse job**: `uv sync --package rag --extra parse --group dev --frozen`
   and `tests/test_parse_liteparse.py`. `--group dev` matters: syncing a single
   package drops the root dev group where pytest lives (this exact omission kept
   CI red for a week). Afterwards the venv is restored with `--all-packages`, so
   the editor and the next run see the normal environment.

Torch and Docling are never installed: CI doesn't, and the fallback is tested with
fakes. If a change needs the real Docling path, that is `rag-image`'s offline
verification, not a gate.

## Reading a failure

- `ruff format` fails: run `uv run ruff format rag mcp` and re-run the gates.
- `basedpyright` on a lazily imported optional package (`liteparse`, `docling`,
  `torch`): the import needs `# pyright: ignore[reportMissingImports]`, as the
  existing ones have, because the core venv doesn't contain those packages.
- Database tests fail with connection errors: look at the first lines of the
  output, the script says which port it used and whether it started the container.
- Parse tests fail with `could not import 'liteparse'`: the parse sync step failed
  earlier (network, or the lock changed without `uv lock`).
- A test that passes alone and fails in the run usually shares a database name;
  the fixtures in `rag/tests/conftest.py` show how databases are created per test.

Report results as they are: which gates passed, the failing output for the ones that
did not, and whether the failure is new to the change or already on `main`
(`git stash` and re-run, or check the branch's last CI run with
`gh run list --branch <branch>`).
