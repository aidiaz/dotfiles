#!/usr/bin/env bash
# Read-only release preflight for StrongbyForm/RAG: repo settings, cloud-infra
# state, open bump PRs, recent runs, and (if gcloud is logged in) the jobs.
set -u

RAG_REPO=${RAG_REPO:-StrongbyForm/RAG}
INFRA_REPO=${INFRA_REPO:-StrongbyForm/cloud-infra}
REGION=us-central1

ok()   { printf '  OK       %s\n' "$*"; }
miss() { printf '  MISSING  %s\n' "$*"; MISSING=$((MISSING + 1)); }
info() { printf '  INFO     %s\n' "$*"; }
MISSING=0

echo "GitHub"
if gh auth status >/dev/null 2>&1; then ok "gh is logged in"; else miss "gh is not logged in (gh auth login)"; echo; exit 1; fi

echo "Repo settings ($RAG_REPO, Settings > Secrets and variables > Actions)"
vars=$(gh variable list --repo "$RAG_REPO" 2>/dev/null | awk '{print $1}')
secrets=$(gh secret list --repo "$RAG_REPO" 2>/dev/null | awk '{print $1}')
for v in WIF_PROVIDER CI_SA CLOUD_INFRA_APP_ID; do
  if grep -qx "$v" <<<"$vars"; then ok "var $v"; else miss "var $v"; fi
done
if grep -qx CLOUD_INFRA_APP_PRIVATE_KEY <<<"$secrets"; then ok "secret CLOUD_INFRA_APP_PRIVATE_KEY"
else miss "secret CLOUD_INFRA_APP_PRIVATE_KEY (the org GitHub App's key, same as discrawl-mcp)"; fi
if grep -qx DISCORD_WEBHOOK_URL <<<"$secrets"; then ok "secret DISCORD_WEBHOOK_URL (failure alerts)"
else info "secret DISCORD_WEBHOOK_URL unset: failure alerts skipped (optional)"; fi

echo "cloud-infra main ($INFRA_REPO rag/variables.tf)"
tf=$(gh api "repos/$INFRA_REPO/contents/rag/variables.tf" -H "Accept: application/vnd.github.raw" 2>/dev/null)
if [ -z "$tf" ]; then
  miss "could not read rag/variables.tf"
else
  # Anchored: the descriptions also contain the word "default".
  image_tag=$(awk '/variable "image_tag"/,/^}/' <<<"$tf" | grep -E '^\s*default\s*=' | sed 's/.*= *"\(.*\)".*/\1/')
  poll_paused=$(awk '/variable "poll_paused"/,/^}/' <<<"$tf" | grep -E '^\s*default\s*=' | awk '{print $3}')
  if [ -z "$image_tag" ]; then info "image_tag is empty: jobs not created yet, the first bump PR creates them"
  else ok "image_tag = ${image_tag:0:7}"; fi
  if [ "$poll_paused" = "true" ]; then ok "poll_paused = true (scheduler paused)"
  elif [ -z "$image_tag" ]; then miss "poll_paused = false with no jobs yet: set it to true before the first bump PR merges (PLAN item 55)"
  else info "poll_paused = false (scheduler live)"; fi
fi

echo "Bump PRs ($INFRA_REPO)"
bumps=$(gh pr list --repo "$INFRA_REPO" --state open --json headRefName,title,url \
  --jq '.[] | select(.headRefName | startswith("bump/rag")) | "\(.headRefName)  \(.url)"' 2>/dev/null)
if [ -n "$bumps" ]; then while read -r l; do info "open: $l"; done <<<"$bumps"; else info "no open bump PR"; fi

echo "Release runs ($RAG_REPO)"
runs=$(gh run list --repo "$RAG_REPO" --workflow Release --limit 3 2>/dev/null | awk -F'\t' '{print $2"  "$3"  "$7"  "$8}')
if [ -n "$runs" ]; then while read -r l; do info "$l"; done <<<"$runs"; else info "no release has run yet"; fi

branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
if [ -n "$branch" ]; then
  echo "CI on $branch"
  ci=$(gh run list --repo "$RAG_REPO" --workflow CI --branch "$branch" --limit 1 2>/dev/null | awk -F'\t' '{print $1"  "$2"  "$3}')
  if [ -n "$ci" ]; then info "$ci"; else info "no CI run for this branch (not pushed?)"; fi
  prs=$(gh pr list --repo "$RAG_REPO" --head "$branch" --json number,url,isDraft --jq '.[] | "#\(.number) \(.url)\(if .isDraft then " (draft)" else "" end)"' 2>/dev/null)
  if [ -n "$prs" ]; then info "PR $prs"; else info "no PR for this branch"; fi
fi

echo "GCP (optional, needs gcloud login)"
if command -v gcloud >/dev/null 2>&1 && timeout 20 gcloud auth print-access-token >/dev/null 2>&1; then
  jobs=$(timeout 30 gcloud run jobs list --region "$REGION" --format='value(name)' 2>/dev/null | grep -E '^rag-' | tr '\n' ' ')
  if [ -n "$jobs" ]; then ok "Cloud Run jobs: $jobs"; else info "no rag-* Cloud Run jobs yet"; fi
else
  info "gcloud not logged in: jobs and quota not checked"
fi

echo
if [ "$MISSING" = 0 ]; then echo "preflight: nothing missing"; else echo "preflight: $MISSING item(s) missing"; fi
exit 0
