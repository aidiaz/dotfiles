-- Vera read-only mirror: SAFE overview (catalog-only, no full-table scans).
-- Run: scripts/db.sh -f queries/assess.sql
-- Everything here reads pg_catalog/statistics, so it is fast and cannot error
-- on unknown application columns. Use the recipes in SKILL.md for deeper hunts.

\pset pager off

\echo '== identity =='
select current_database()            as db,
       current_user                  as role,
       inet_server_addr()            as server_ip,
       current_setting('server_version') as pg_version,
       current_setting('transaction_read_only') as read_only_session;

\echo ''
\echo '== migration head (alembic_version) =='
select * from alembic_version;

\echo ''
\echo '== tables by size, with estimated row counts =='
select n.nspname                                   as schema,
       c.relname                                   as table,
       pg_size_pretty(pg_total_relation_size(c.oid)) as total_size,
       c.reltuples::bigint                         as est_rows
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where c.relkind = 'r'
  and n.nspname not in ('pg_catalog', 'information_schema')
order by pg_total_relation_size(c.oid) desc
limit 60;

\echo ''
\echo '== live/dead tuples + vacuum freshness (top tables) =='
select relname            as table,
       n_live_tup         as live_rows,
       n_dead_tup         as dead_rows,
       last_autovacuum,
       last_autoanalyze
from pg_stat_user_tables
order by n_live_tup desc
limit 30;

\echo ''
\echo '== invalid indexes / constraints (should be empty) =='
select c.relname as index, i.indisvalid, i.indisready
from pg_index i
join pg_class c on c.oid = i.indexrelid
where not i.indisvalid or not i.indisready;
