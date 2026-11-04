---
name: rag-image
description: >-
  Build and verify the RAG Docker images (rag-poll, rag-ingest) from
  docker/Dockerfile the way release.yml does, report size and layers, catch the
  known regressions (uv cache inside a layer, unreadable baked models, models
  downloaded at runtime), and run the offline verification of rag-ingest with
  networking disabled. Use this whenever docker/Dockerfile, uv.lock, the
  `parse`/`ingest` extras, the baked models (Docling, RapidOCR, tessdata), or
  anything in rag/src/rag/ingest/ changes, when someone asks "does the image
  build", "how big is the image", "verify rag-ingest", or before merging a change
  that the release workflow will have to build.
---

# rag-image

`docker/Dockerfile` has two targets built from one file: `rag-poll` (core
dependencies, about 350 MB) and `rag-ingest` (LiteParse, PyMuPDF, Docling, CUDA
torch, plus the models, about 13.6 GB). The release workflow builds both on every
merge to main, so a Dockerfile mistake surfaces late and costs a release cycle.
These scripts surface it in minutes instead.

```bash
.claude/skills/rag-image/scripts/build.sh rag-poll     # build + smoke test, ~1 min
.claude/skills/rag-image/scripts/build.sh rag-ingest   # build, ~5 min cached, ~15 min cold
.claude/skills/rag-image/scripts/verify.sh             # offline check of rag-ingest:local
```

`build.sh` prints the image size, the layers over 100 MB, warns when the size is
more than 15% over the known value, and checks that `/root/.cache/uv` is not inside
the image. For `rag-poll` it then runs `rag-poll --help`; for `rag-ingest` run
`verify.sh`, which executes `docker/verify-ingest-offline.py` inside the image with
`--network none`: the parser must start, hash real model files, OCR a scanned page
through the baked tessdata, and run the Docling fallback (layout, tables, RapidOCR)
without any download. CPU only, so the Docling step takes about 40 s per page; on
the L4 it is seconds.

## How the Dockerfile is built, and the mistakes it guards against

Read `docker/Dockerfile` before changing it; these are the reasons behind its shape.

- **Layer order.** Dependency layers come from the lock and pyprojects only
  (`--no-install-workspace`), the model layers come next, and `COPY rag/src` is
  last. A code change then reuses the 7 GB venv and the 1.4 GB of models. Putting a
  download after the source COPY makes every commit re-download it.
- **uv cache mount.** Every `uv sync` runs with `--mount=type=cache,target=/root/.cache/uv`.
  Without it uv leaves the unpacked wheel archives inside the layer: the first
  rag-ingest build was 20.9 GB, 6 GB of which was that cache. `build.sh` measures it.
- **Baked models.** Docling's come from `docling-tools models download` into
  `RAG_DOCLING_ARTIFACTS_PATH`; the code passes it as `artifacts_path`, which is
  Docling's fully-offline mode (RapidOCR checkpoints under `<path>/RapidOcr`).
  `HF_HUB_OFFLINE=1` makes a missing model fail loudly instead of downloading.
  Tesseract data for LiteParse comes from a pinned `tessdata_best` commit into
  `RAG_TESSDATA_PATH`; LiteParse embeds Tesseract and would otherwise download
  `~/.tesseract-rs/tessdata/<lang>.traineddata` on every job run.
- **File modes.** The job runs as `app`, the build as root. `ADD` from a URL gives
  mode 600, so the tessdata lines use `--chmod=644`, and the target directories are
  created with `mkdir` first because `--chmod` would also apply to a directory
  `ADD` creates (644 on a directory: nobody can list it). `docling-tools` leaves
  `.cache/huggingface` bookkeeping that is not world-readable; the Dockerfile deletes
  it in the same `RUN`, which also keeps those files out of the model hash.
- **No `chmod -R` on the model folder** after the fact: in overlay layers it copies
  every file up and doubles the layer.
- **Model hashes.** `extractor_version` hashes the tessdata and RapidOCR files
  (`ocr_models`) and the whole Docling folder (`docling.models`). Changing any baked
  file changes the version, so new and edited documents get re-extracted; that is
  intended (PLAN item 51).

## Changing what is baked in

- Another Tesseract language: one more `ADD` line with the same `TESSDATA_REF`.
  Then make LiteParse use it (`ocr_language`), or it stays unused.
- Newer tessdata: bump `TESSDATA_REF` to a commit SHA, never `main`.
- Docling models: the download line names the model sets (`layout tableformer
  code_formula rapidocr`). RapidOCR's PP-OCRv6 recognizer is one multilingual
  checkpoint (52 languages, `en` and `es` included), so `torch:ch` covers all of
  them; a non-v6 language needs its own `--rapidocr-backend-lang torch:<lang>`.
- Docling version bump: rebuild and run `verify.sh`; the artifacts folder names
  (`docling-project--...`) come from Docling and may change between versions.

## Reporting

Give the sizes and the verification output verbatim, say what was and was not
verified (CPU only, one page), and if the image grew, which layer did. Keep the
known sizes in `build.sh` current when a change legitimately moves them.
