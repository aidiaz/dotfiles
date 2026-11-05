---
name: rag-release
description: >-
  Runbook for getting RAG code into production on GCP: preflight of the repo
  settings and cloud-infra state, the merge-to-main release workflow, the
  cloud-infra bump PR, pausing and unpausing the poller, rollback, and the checks
  after an apply. Use this whenever the user talks about releasing, deploying or
  shipping rag-poll or rag-ingest, the bump PR, image_tag, poll_paused, the first
  ingest, the L4 quota, rollback, "is it deployed", "what is blocking the release",
  or any edit to cloud-infra's rag/variables.tf, even if they do not say "release".
  Also use it before merging anything into RAG main, because that merge is the
  release trigger.
---

# rag-release

Merging to `main` in StrongbyForm/RAG is a release: `release.yml` runs CI, builds
and pushes `rag-poll:<sha>` and `rag-ingest:<sha>` to Artifact Registry as `rag-ci`,
and opens a PR in StrongbyForm/cloud-infra that bumps `image_tag` in
`rag/variables.tf`. A human reviews the Terraform plan there and merges;
cloud-infra applies and the Cloud Run jobs run the new images. Nothing in this
flow merges on its own, and nothing here should: never merge a bump PR, never
push without the user's go.

```bash
.claude/skills/rag-release/scripts/preflight.sh                 # what is in place, what blocks
.claude/skills/rag-release/scripts/infra-var.py poll_paused true  # cloud-infra branch + commit
```

## Preflight first

`preflight.sh` checks, read-only: `gh` auth, the four repo settings the workflow
needs (vars `WIF_PROVIDER`, `CI_SA`, `CLOUD_INFRA_APP_ID`, secret
`CLOUD_INFRA_APP_PRIVATE_KEY`; Discord secrets optional), the current `image_tag`
and `poll_paused` defaults on cloud-infra `main`, open bump PRs, the last release
runs, CI on the current branch, and (if `gcloud` is logged in) whether the jobs
exist. Run it before promising anything about a release: the settings can only be
added by a repo admin in the GitHub UI, and without them the first release fails at
the GCP login.

## The order that matters

1. **Settings in place** (preflight all OK).
2. **`poll_paused = true` in cloud-infra before the first bump PR merges.** The
   jobs and the Scheduler are created by the first apply with a non-empty
   `image_tag`. If the schedule is live, rag-poll runs every 15 minutes and tries
   to start rag-ingest, which fails while the Cloud Run L4 quota is 0 (requested,
   Google answers to adiaz). `infra-var.py` makes that branch and commit; the user
   pushes and opens the PR. Pausing by hand in the console does not stick: CI
   applies the defaults, so the next apply would unpause it.
3. **Release**: merge to RAG `main` (or `Run workflow` on main). Watch it with
   `gh run watch --repo StrongbyForm/RAG`. The rag-ingest build is 13.6 GB; the
   first one on a cold registry cache takes 15 to 20 minutes, later ones minutes.
4. **Bump PR**: find it with `gh pr list --repo StrongbyForm/cloud-infra`
   (branch `bump/rag-<sha7>`). The user reviews the plan comment and merges.
   Expected on the first one: two Cloud Run jobs, one Scheduler job (paused).
5. **After the apply**: `gcloud run jobs list --region us-central1` shows
   `rag-poll` and `rag-ingest`. There is no `/health` and no automatic verify, so
   check the next execution by hand: `gcloud run jobs executions list --job
   rag-poll --region us-central1` and its logs. A manual `gcloud run jobs execute
   rag-poll` is a safe smoke test even with the quota at 0: it polls Drive, queues
   files and fails only at starting rag-ingest.
6. **Unpause** once the first ingest is through (rag-ops has that sequence):
   `infra-var.py poll_paused false`, PR, merge. The L4 quota was denied
   (2026-11-03); `ingest_accelerator = cpu` until it is granted, and
   `RAG_DOCLING_DEVICE` follows it.
7. **Done criterion (A4)**: edit a doc in W-CORE; it appears in `search_segment`
   within one poll interval plus the quiet period (15 + 5 minutes).

Schema: `0001_init.sql` is deployed and frozen; changes are new migration files
(rag-migration) and apply at the next rag-ingest start, not at the Terraform apply.

**Two cloud-infra PRs at once**: when a cloud-infra change depends on code in
the bump (a role the image creates, an env the code reads), the bump merges and
applies first, then the dependent PR. Merged the other way round, every
rag-ingest start fails until the bump is applied; harmless only while the
scheduler is paused and nobody executes the job.

## Rollback and redeploy

`Run workflow` on `release.yml` with `image_tag` set to an older image SHA (40
hex). CI and build are skipped; only the bump PR is opened. Or revert the bump PR
in cloud-infra. Images are never deleted from the registry, so any past SHA works.

## cloud-infra edits

Only `rag/variables.tf` defaults are edited from this side (`image_tag`,
`poll_paused`, `poll_interval_minutes`, `embed_accelerator`, ...), through
`infra-var.py`: it fetches `main`, makes a branch `rag/<var>-<value>`, changes the
one default, commits, and prints the push command without running it. Anything
under `foundation/` is its own PR, one concern each, never mixed with `rag/`
(PLAN item 48). The Terraform plan is posted on the PR by cloud-infra's CI; read it
before telling the user it is safe to merge.

## What to tell the user

The state as preflight prints it, the next step in the order above, and what is
blocked outside the code (settings: repo admin; quota: Google). Say plainly when
something was not checked, for example when `gcloud` is not logged in.
