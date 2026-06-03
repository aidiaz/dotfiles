#!/usr/bin/env bash
# Read-only psql wrapper for Vera's PRODUCTION read-only mirror.
#
# Connection URL is resolved, in order, from:
#   1. $VERA_READONLY_DB_URL
#   2. $VERA_DB_CRED_FILE  (defaults to ~/.config/vera/readonly-db.env)
# The credential lives OUTSIDE every git repo on purpose. Never hardcode it here.
#
# Safety (defense in depth — the mirror is itself read-only):
#   * forces a read-only session   (default_transaction_read_only=on)
#   * 30s statement timeout + idle-in-transaction timeout
#   * any INSERT/UPDATE/DELETE/DDL fails with "cannot execute ... in a
#     read-only transaction", so writes are impossible even if attempted.
#
# Usage:
#   db.sh "SELECT ..."             run one SQL statement (convenience)
#   db.sh '\d+ part'               psql meta-commands work too
#   db.sh -f queries/assess.sql    run a SQL file
#   db.sh                          connection sanity banner
#   db.sh -c "SELECT ..." [flags]  raw psql passthrough
#
# Output stays terminal-friendly (pager off, ON_ERROR_STOP). Keep results
# bounded: prefer aggregates and LIMIT over dumping production rows.
set -euo pipefail

# --- resolve connection URL -------------------------------------------------
if [[ -z "${VERA_READONLY_DB_URL:-}" ]]; then
  cred="${VERA_DB_CRED_FILE:-$HOME/.config/vera/readonly-db.env}"
  if [[ -f "$cred" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$cred"
    set +a
  fi
fi

if [[ -z "${VERA_READONLY_DB_URL:-}" ]]; then
  cat >&2 <<'EOF'
ERROR: no connection URL found.
Provide it one of two ways:
  export VERA_READONLY_DB_URL='postgresql://.../railway?sslmode=require'
or create ~/.config/vera/readonly-db.env containing:
  VERA_READONLY_DB_URL='postgresql://.../railway?sslmode=require'
EOF
  exit 2
fi

# --- defense in depth: read-only session + timeouts -------------------------
export PGOPTIONS="-c default_transaction_read_only=on -c statement_timeout=${VERA_DB_TIMEOUT_MS:-30000} -c idle_in_transaction_session_timeout=30000"
export PGCONNECT_TIMEOUT="${PGCONNECT_TIMEOUT:-15}"

psql_base=(psql "$VERA_READONLY_DB_URL" --no-psqlrc --pset pager=off --set ON_ERROR_STOP=1)

# No args -> a quick "who am I / where am I" banner.
if [[ $# -eq 0 ]]; then
  exec "${psql_base[@]}" -c \
    "select current_database() as db, current_user as role, version();"
fi

# A bare argument that is not a flag -> treat it as a SQL/meta command.
if [[ "${1:0:1}" != "-" ]]; then
  exec "${psql_base[@]}" -c "$1"
fi

# Otherwise pass everything straight through to psql (-f file, -c "...", etc.).
exec "${psql_base[@]}" "$@"
