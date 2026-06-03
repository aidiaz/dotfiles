---
name: vera-db-inspect
description: Inspect and assess Vera's PRODUCTION read-only database mirror (Railway Postgres) using psql. Use when the user wants to investigate production data, hunt anomalies ("something strange in prod", "check the prod db", "why does X look wrong"), verify migration/schema state, check row counts or data integrity, or run ad-hoc read-only SQL against the live mirror. Read-only by construction — it never writes.
---

# Vera DB Inspect (read-only production mirror)

Investigate Vera's **production read-only mirror** (a Railway Postgres replica) without any risk of
mutating data. Use it to answer "something looks strange in prod" questions: migration state, row
counts, integrity/consistency checks, and targeted anomaly hunts.

## Connection & safety model

- The connection URL is **not stored in this repo**. It lives at `~/.config/vera/readonly-db.env`
  (outside every git repo, `chmod 600`), or can be passed via `export VERA_READONLY_DB_URL=...`.
  The skill dir's `.gitignore` also blocks any `*.env` so a credential can never be committed here.
- All access goes through `scripts/db.sh`, which forces a **read-only session**
  (`default_transaction_read_only=on`) plus a 30s statement timeout. Any `INSERT/UPDATE/DELETE/DDL`
  fails with *"cannot execute … in a read-only transaction"*. The mirror is itself read-only as a
  second layer. **You cannot harm production with this skill.**
- Keep output bounded: prefer `count(*)`, `group by`, and `LIMIT` over dumping rows. Never paste the
  credential into chat or into committed files; redact connection strings in any output you show.

## Running queries

```bash
# from the repo root
.claude/skills/vera-db-inspect/scripts/db.sh                       # identity banner
.claude/skills/vera-db-inspect/scripts/db.sh "select count(*) from part"
.claude/skills/vera-db-inspect/scripts/db.sh '\d+ process_record'  # psql meta-commands work
.claude/skills/vera-db-inspect/scripts/db.sh -f .claude/skills/vera-db-inspect/queries/assess.sql
```

Start every investigation with the safe overview:

```bash
.claude/skills/vera-db-inspect/scripts/db.sh -f .claude/skills/vera-db-inspect/queries/assess.sql
```

It reports DB identity, the `read_only_session` flag (should be `on`), the alembic migration head,
tables by size with estimated rows, vacuum freshness, and any invalid indexes — all catalog-only, so
it is fast and cannot error on application columns.

## Investigation workflow

1. **Run `assess.sql`** for the lay of the land (migration head, biggest tables, anything obviously off).
2. **Confirm shape before querying columns.** Names below are from the app models but verify against the
   live schema first — the mirror is the source of truth:
   ```bash
   db.sh "select table_name from information_schema.tables where table_schema='public' order by 1"
   db.sh '\d+ <table>'          # columns, types, indexes, FKs for one table
   ```
3. **Then run targeted recipes** (below), one at a time, so a wrong name fails only that query.
4. **Report findings with the evidence** (the query + the rows), and propose a hypothesis. Cross-check
   against the codebase (models in `app/models/`, handlers in `app/services/`) when something looks wrong.

## Vera schema cheat-sheet (verify with `\d+`)

Core tables seen in the codebase (Postgres; note `"user"` is reserved and must be quoted):
`"user"`, `part`, `process_record`, `mold`, `mold_slot`, `press`, `part_type`, `surface_pattern`,
`material_library`, `stock_movement`, `part_hold_audit`, `generation_type`, container tables
(packages/crates/storage bays), and `alembic_version`.

Useful enums/fields: `"user".role` (admin/operator/qc_operator/monitor), `part.status` (incl. `ON_HOLD`),
`process_record` has `operator_id`, `start_time`, `end_time`, `data` (JSON), and a stage/process name.

## Recipe library (read-only)

Run via `db.sh "<sql>"`. Confirm table/column names first.

**Exact counts for the tables you care about**
```sql
select 'user' t, count(*) c from "user"
union all select 'part', count(*) from part
union all select 'process_record', count(*) from process_record
union all select 'mold', count(*) from mold
union all select 'stock_movement', count(*) from stock_movement
order by c desc;
```

**Migration state vs codebase** — compare against the highest `NNN_*.py` in `alembic/versions/`:
```sql
select * from alembic_version;
```

**Parts by status (spot a pile-up, e.g. too many ON_HOLD)**
```sql
select status, count(*) from part group by status order by count(*) desc;
```

**Process records by stage and completeness (stuck/unfinished work)**
```sql
select data->>'process_name' as stage,
       count(*)                                          as total,
       count(*) filter (where end_time is null)          as open,
       count(*) filter (where start_time is null)        as never_started
from process_record
group by 1 order by total desc;
```

**ON_HOLD parts with no matching hold-audit trail** (the hold lifecycle is known-fragile — see project
memory): every held part should have a `to_status='ON_HOLD'` audit row.
```sql
select p.id, p.status
from part p
left join part_hold_audit a
  on a.part_id = p.id and a.to_status = 'ON_HOLD'
where p.status = 'ON_HOLD' and a.id is null
limit 100;
```

**Recent activity timeline (is the line actually producing?)**
```sql
select date_trunc('day', coalesce(end_time, start_time)) as day, count(*)
from process_record
where coalesce(end_time, start_time) > now() - interval '14 days'
group by 1 order by 1 desc;
```

**Negative or suspicious stock** (current stock per SKU from movements):
```sql
select sku, sum(quantity) as on_hand
from stock_movement
group by sku
having sum(quantity) < 0
order by on_hand asc;
```

**Generic orphaned-FK hunt** (pick a child/parent pair from `\d+`):
```sql
-- example: mold_slot rows pointing at a non-existent mold
select s.* from mold_slot s
left join mold m on m.id = s.mold_id
where m.id is null limit 100;
```

**Duplicate detection** (unique-looking column with dupes):
```sql
select name, count(*) from mold group by name having count(*) > 1;
```

**Prove the safety guard** (should ERROR, not succeed):
```bash
db.sh "create temp table _probe(x int)"   # expect: read-only transaction error
```

## Notes

- If a query needs to scan a huge table, add `LIMIT` or aggregate; the 30s timeout will otherwise abort it.
- `db.sh -f -` reads SQL from stdin if you want to pipe a generated query.
- To point at a different mirror temporarily: `VERA_READONLY_DB_URL='...' db.sh "select 1"`.
