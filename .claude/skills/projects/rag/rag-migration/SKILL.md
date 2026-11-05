---
name: rag-migration
description: >-
  How to change the RAG database schema: a new numbered SQL file in
  rag/src/rag/db/migrations/, the grants, roles, tests and docs it must carry, the
  contract-view rule, the local rebuild, and the rollout order against cloud-infra
  (the migration applies at the next rag-ingest start). Use for any change to
  tables, views, roles, grants, triggers, extensions or indexes, for "add a column",
  "new table", "new role", "grant", "migration", and before editing anything under
  rag/src/rag/db/.
---

# rag-migration

`0001_init.sql` is deployed and frozen. Every schema change is a new file
`NNNN_<name>.sql`, applied in order by `rag.db.migrate` (one transaction each,
recorded in `schema_migration`) at the start of every `rag-ingest` execution,
under the `MIGRATE_LOCK` advisory lock. The poller never migrates.

## Writing the file

- Idempotent where Postgres lets you (`IF NOT EXISTS`, the `DO $$ ... $$` guard
  for roles as 0001 and 0002 do). The file still runs once.
- **New table**: grants in the same file. `rag_writer` SELECT/INSERT/UPDATE/DELETE
  (and USAGE on its sequence), `rag_poller` only if the poller uses it,
  `rag_inspector` SELECT (0002 granted the tables that existed then, not future
  ones). `rag_reader` never gets a table.
- **New role**: NOLOGIN group role, add it to `GROUP_ROLES` in
  `rag/src/rag/db/migrate.py` so `RAG_DB_ROLE_MEMBERS` can grant it; the members
  themselves are set in cloud-infra (`rag/jobs.tf`).
- **Views**: adding a column is fine. Renaming, removing or changing a column's
  meaning is a new view (`search_segment_v2`) next to the old one until Track B
  has moved. `rag_reader` gets SELECT on the new view.
- **Data rules** (AGENTS.md invariants, PLAN.md 5.4): `event` stays append-only,
  nothing is deleted, `normalize_segment_text()` in SQL mirrors
  `rag.ingest.text.normalize` (change both together).
- Fixtures (`fixtures.py`) are dev data: a column with no default needs them
  updated, migrations never load them.

## Tests and docs

- `rag/tests/test_db.py`: new table into `TABLES` (the reader-cannot-read and
  inspector-can-read tests run per table), a test for any new grant or rule, the
  views test if a view changed. `test_grant_role_members` for a new group role.
- `rag-gates` runs them against a throwaway Postgres; without
  `RAG_TEST_DATABASE_URL` they are skipped silently, so use the gates, not bare
  pytest.
- AGENTS.md invariants if a rule changed; PLAN.md if a design item moved.

## Local

`docker compose -f docker/compose.yml up db-init` applies new files to the
compose database and reseeds (idempotent). To start over: drop and recreate the
`rag` database as the README says, then `db-init`. Check with the `rag-db` skill:
`ragdb.py --url postgresql://rag:rag@127.0.0.1:<port>/rag sql "select * from schema_migration"`.

## Rollout

1. PR in RAG (rag-change), merge, bump PR in cloud-infra, merge, apply.
2. The migration runs at the next rag-ingest start. With the scheduler paused
   that is a manual execution: `rag-ingest --args=pending` on an empty queue is
   a migrate-and-exit.
3. Only then merge a cloud-infra change that depends on the migration (a role in
   `RAG_DB_ROLE_MEMBERS`, an env the code reads). The other order makes every
   rag-ingest start fail until the image catches up.
4. Verify: `ragdb.py status` and `ragdb.py sql "select * from schema_migration"`
   in production, Loki for the execution (rag-ops).

No down migrations. A mistake is a new file that corrects it.
