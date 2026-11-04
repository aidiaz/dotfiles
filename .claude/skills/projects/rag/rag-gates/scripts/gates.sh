#!/usr/bin/env bash
# Reproduce .github/workflows/ci.yml locally: lint, format, types and tests for
# rag/ and mcp/, plus the LiteParse job with the `parse` extra. Keeps going after
# a failure, prints a summary, exits 1 if anything failed. Never edits files.
set -u

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "run inside the RAG repo"; exit 2; }
cd "$ROOT"
COMPOSE="docker compose -f docker/compose.yml"

PARSE=1
ONLY_PARSE=0
for a in "$@"; do
  case "$a" in
    --no-parse) PARSE=0 ;;
    --parse-only) ONLY_PARSE=1 ;;
    -h|--help) sed -n 2,5p "$0"; exit 0 ;;
    *) echo "unknown option $a"; exit 2 ;;
  esac
done

NAMES=(); RESULTS=()
gate() {
  local name=$1; shift
  printf '\n== %s\n   %s\n' "$name" "$*"
  if "$@"; then NAMES+=("$name"); RESULTS+=(PASS); else NAMES+=("$name"); RESULTS+=(FAIL); fi
}

# --- database for the SQL tests --------------------------------------------
started=0
port=$($COMPOSE port postgres 5432 2>/dev/null | sed 's/.*://')
if [ "$ONLY_PARSE" = 0 ]; then
  if [ -z "$port" ]; then
    for p in 5434 5435 5436 5437 5438; do
      if ! ss -ltn 2>/dev/null | grep -q ":$p "; then port=$p; break; fi
    done
    echo "starting compose postgres on 127.0.0.1:$port"
    if RAG_DB_PORT=$port $COMPOSE up -d --wait postgres >/dev/null 2>&1; then
      started=1
    else
      echo "could not start postgres; SQL tests will be skipped"
      port=""
    fi
  else
    echo "using the running compose postgres on 127.0.0.1:$port"
  fi
  if [ -n "$port" ]; then
    export RAG_TEST_DATABASE_URL="postgresql://rag:${RAG_DB_PASSWORD:-rag}@127.0.0.1:$port/rag"
  fi
fi

# --- the gates ----------------------------------------------------------------
if [ "$ONLY_PARSE" = 0 ]; then
  gate "sync" uv sync --all-packages --frozen
  for pkg in rag mcp; do
    gate "$pkg ruff check"   uv run --no-sync ruff check "$pkg"
    gate "$pkg ruff format"  uv run --no-sync ruff format --check "$pkg"
    gate "$pkg basedpyright" uv run --no-sync basedpyright "$pkg"
    gate "$pkg pytest"       uv run --no-sync --directory "$pkg" pytest -q
  done
fi

if [ "$PARSE" = 1 ]; then
  # Single-package sync drops the root dev group (pytest): --group dev brings it back.
  gate "parse sync"   uv sync --package rag --extra parse --group dev --frozen
  gate "parse pytest" uv run --no-sync --directory rag pytest -q tests/test_parse_liteparse.py
  gate "restore venv" uv sync --all-packages --frozen
fi

if [ "$started" = 1 ]; then $COMPOSE stop postgres >/dev/null 2>&1; fi

# --- summary ------------------------------------------------------------------
printf '\n%-18s %s\n' "GATE" "RESULT"
failed=0
for i in "${!NAMES[@]}"; do
  printf '%-18s %s\n' "${NAMES[$i]}" "${RESULTS[$i]}"
  [ "${RESULTS[$i]}" = FAIL ] && failed=1
done
exit $failed
