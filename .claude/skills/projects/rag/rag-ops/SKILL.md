---
name: rag-ops
description: >-
  Operating the deployed RAG jobs on GCP (sbf-prod-506920, us-central1): running
  rag-poll and rag-ingest executions by hand (dry run, single file, canary with
  --limit, pending, reparse), cancelling one, reading their logs in Loki and Cloud
  Logging, checking the result in the database, the scheduler state, rag-embed cold
  starts, and what a healthy run looks like. Use when the user wants to run, test,
  watch, verify or debug an ingest or poll in production, asks "what should I run",
  "did it work", "why is it slow", "is it stuck", or pastes a gcloud execution
  output. Deploying code is rag-release, reading data is rag-db, logs are loki-logs.
---

# rag-ops

Three Cloud Run pieces: `rag-poll` (job, 1 vCPU/1Gi, Scheduler every 15 min,
currently PAUSED), `rag-ingest` (job, 4 vCPU/16Gi, CPU, started by rag-poll or by
hand), `rag-embed` (service, TEI bge-m3 on CPU, scales to zero, cold start about
100 s, batch capped at 8). Cloud SQL `rag-postgres`. Everything below is run by the
user from their own shell; this side watches and reads.

```bash
P="--region us-central1 --project sbf-prod-506920"
gcloud run jobs execute rag-poll   $P --args=--dry-run --wait          # list the tree, write nothing
gcloud run jobs execute rag-poll   $P --wait                           # real poll: queue changes, start ingest
gcloud run jobs execute rag-ingest $P --args=file,<drive_file_id> --wait   # one file, whole path, queue untouched
gcloud run jobs execute rag-ingest $P --args=pending,--limit,20 --wait     # canary: 20 files, rest stay queued
gcloud run jobs execute rag-ingest $P --args=pending --wait            # everything queued (migrate + grants first)
gcloud run jobs execute rag-ingest $P --args=reparse,--file,<id> --wait    # re-parse one lineage
gcloud run jobs executions list --job rag-ingest $P --limit 3
gcloud run jobs executions cancel <execution> $P                       # safe mid-file: partial work rolls back
gcloud scheduler jobs describe rag-poll --location us-central1 --project sbf-prod-506920 --format='value(state)'
```

Pause or unpause is a cloud-infra change (`poll_paused`, rag-release), never the
console: the next apply would revert it.

## What each run does

- **Every rag-ingest start**: IAM login, `embedder.check()` (GET /info, pays the
  cold start), migrate, grant `RAG_DB_ROLE_MEMBERS`, then the command. An empty
  `pending` is therefore a safe "apply migrations and grants" run.
- **Dry run**: Drive only, no database. Prints every file as `<path> / <name>
  (<kind>)`, then `N files, M folders in the tree`, then one line per
  `source.exclude_folders` id, `found` or `not found`. Pass: exit 0, every
  exclusion `found`, no listed path under an excluded folder.
- **Real poll, first time**: walks the tree, queues every file in `drive_pending`,
  saves the change token, starts rag-ingest. Later polls read the change feed
  and queue only changes; a file quiet for the quiet period is due.
- **Ingest**: per file two transactions (extraction + chunks, then embeddings);
  a failure counts an attempt, two attempts and it stays in `drive_pending` with
  `last_error`. Ends with `sync_index`, `active_index switched (...)` or in_sync,
  and `done: N added, ...`. `--limit` logs `limit reached: N processed, M still
  pending` and still syncs the index.
- **One ingest at a time**: `INGEST_LOCK`. A second start logs `another ingest run
  holds the lock; exiting` and exits 0.

## Reading a run

Loki (`loki-logs` skill): jobs share one stream, filter by name or execution:

```bash
H=~/.claude/skills/loki-logs/scripts/loki.py
python3 $H query '{job="gcp-cloud-run", service_name="gcp-cloud-run"} | json | labels_run_googleapis_com_execution_name="<execution>"' --since 3h
python3 $H query '{job="gcp-cloud-run", service_name="gcp-cloud-run"} | json | resource_labels_job_name="rag-ingest" |~ "failed \\(attempt|limit reached|done:|holds the lock"' --since 1d
python3 $H query '{job="gcp-cloud-run", service_name="rag-embed"}' --since 1h     # cold starts, /embed timings
```

Fallback when Loki lags: `gcloud logging read 'resource.type="cloud_run_job" AND
labels."run.googleapis.com/execution_name"="<execution>"' --order asc
--format='value(textPayload)'`.

Then the data (`rag-db` skill): `ragdb.py status` (counts, queue, last events),
`ragdb.py doc <id>` (parsers that won per page, segments, embedded),
`ragdb.py pending` (what is left and why).

Known shapes of the log:

- Nothing for the first two to three minutes: the embed cold start inside
  `check()`. Not a hang.
- Docling lines (`Initializing pipeline for StandardPdfPipeline`, `Accelerator
  device: 'cpu'`, `Finished converting document ... in N sec`): the LiteParse
  result was judged poor and the fallback ran. Normal for scans and slides.
- `AcceleratorDeviceNotAvailableError`: `RAG_DOCLING_DEVICE` says cuda on a CPU
  shape; cloud-infra `ingest_accelerator` and the env disagree.
- `Container called exit(0)` with `done:` before it: clean. Exit non-zero with a
  traceback: the file's error is also in `drive_pending.last_error`.

## First ingest sequence (A4), for reference

dry run, then one `file` run to prove the path, then real poll, cancel the
auto-started ingest, canary `pending --limit 20`, review with rag-db, full
`pending`, measure peak memory before trimming the shape, unpause by PR, done
criterion: edit a doc, it appears in `search_segment` within about 20 minutes.
