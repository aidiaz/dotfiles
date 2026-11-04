#!/usr/bin/env bash
# Build one docker/Dockerfile target the way release.yml does and report on it:
# size, big layers, uv cache left inside the image, size regression.
#   build.sh rag-poll|rag-ingest [tag]      (default tag <target>:local)
set -euo pipefail

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "run inside the RAG repo"; exit 2; }
cd "$ROOT"
target=${1:?usage: build.sh rag-poll|rag-ingest [tag]}
tag=${2:-$target:local}
sha=$(git rev-parse HEAD)

# Known good sizes in MB (update when a change legitimately moves them).
case "$target" in
  rag-poll)   expect=354 ;;
  rag-ingest) expect=13600 ;;
  *) echo "unknown target $target"; exit 2 ;;
esac

log=$(mktemp -t rag-build-"$target".XXXX.log)
echo "building $target -> $tag (full log: $log)"
start=$(date +%s)
if ! docker build -f docker/Dockerfile --target "$target" --build-arg GIT_SHA="$sha" -t "$tag" . >"$log" 2>&1; then
  echo "BUILD FAILED, last lines:"; tail -40 "$log"; exit 1
fi
echo "built in $(( $(date +%s) - start ))s"

size=$(docker image inspect "$tag" --format '{{.Size}}')
mb=$(( size / 1000000 ))
echo "size: $mb MB (known: $expect MB)"
echo "layers over 100 MB:"
docker history "$tag" --format '{{.Size}}\t{{.CreatedBy}}' \
  | grep -E '^([0-9.]+GB|[1-9][0-9]{2,}MB)' | cut -c1-120 | sed 's/^/  /' \
  | grep . || echo "  (none; the biggest is $(docker history "$tag" --format '{{.Size}}' | sort -h | tail -1))"

warn=0
uvcache=$(docker run --rm --user root "$tag" sh -c 'du -sm /root/.cache/uv 2>/dev/null | cut -f1' || echo 0)
if [ "${uvcache:-0}" -gt 50 ]; then
  echo "WARNING: $uvcache MB of uv cache inside the image (RUN uv sync needs --mount=type=cache,target=/root/.cache/uv)"
  warn=1
fi
if [ "$mb" -gt $(( expect * 115 / 100 )) ]; then
  echo "WARNING: $mb MB is more than 15% over the known $expect MB; check the layers above"
  warn=1
fi

case "$target" in
  rag-poll)
    echo "smoke test: rag-poll --help"
    docker run --rm "$tag" rag-poll --help | head -2 | sed 's/^/  /'
    ;;
  rag-ingest)
    echo "next: $(dirname "$0")/verify.sh $tag   (offline verification, ~2 min on CPU)"
    ;;
esac
exit $warn
