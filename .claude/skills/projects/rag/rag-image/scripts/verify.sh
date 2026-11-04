#!/usr/bin/env bash
# Run docker/verify-ingest-offline.py inside a rag-ingest image with networking
# disabled: the parser must start, hash real model files, OCR through the baked
# tessdata and run the Docling fallback without downloading anything.
#   verify.sh [tag]      (default rag-ingest:local)
set -euo pipefail

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "run inside the RAG repo"; exit 2; }
cd "$ROOT"
tag=${1:-rag-ingest:local}

docker run --rm --network none \
  -v "$ROOT/rag/tests/data:/data:ro" \
  -v "$ROOT/docker/verify-ingest-offline.py:/verify.py:ro" \
  "$tag" python /verify.py 2>&1 | grep -v -E '^\s*$|Loading weights|FutureWarning|UserWarning|warnings.warn|return F.conv2d|^\[transformers\]'
