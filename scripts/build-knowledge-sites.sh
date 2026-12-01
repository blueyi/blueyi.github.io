#!/usr/bin/env bash
# Build the knowledge-base static sites from blueyi/hexoblog and copy them
# into this GitHub Pages repo.
#
# Source (private):
#   docs/ai-infra-docs      ->  ./ai-infra-docs/
#   docs/embodied-ai-docs   ->  ./embodied-ai-docs/
#
# Production deploys still run in hexoblog GitHub Actions. This script is the
# local / Cloud Agent path: edit the docs, build, then commit the static output
# in blueyi.github.io.
#
# Usage:
#   scripts/build-knowledge-sites.sh              # build both and sync into this repo
#   scripts/build-knowledge-sites.sh --no-sync    # build only
#   SITES=ai-infra-docs scripts/build-knowledge-sites.sh
#   DEST_DIR=/tmp/preview scripts/build-knowledge-sites.sh
#
# HEXOBLOG_DIR overrides the checkout. Defaults, in order:
#   /agent/repos/hexoblog, /opt/hexoblog, then a sparse clone into /opt/hexoblog.
# SKIP_BUILD=1 reuses an existing build/ when index.html is already there.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${DEST_DIR:-$ROOT}"
SYNC=1
SKIP_BUILD="${SKIP_BUILD:-0}"
SITES="${SITES:-ai-infra-docs embodied-ai-docs}"

for arg in "$@"; do
  case "$arg" in
    --no-sync) SYNC=0 ;;
    -h|--help)
      sed -n '2,20p' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    *)
      echo "unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

command -v node >/dev/null || { echo "node is required (CI uses Node 22)" >&2; exit 1; }
command -v npm >/dev/null || { echo "npm is required" >&2; exit 1; }
if [ "$SYNC" -eq 1 ]; then
  command -v rsync >/dev/null || { echo "rsync is required to sync built sites" >&2; exit 1; }
fi

ensure_hexoblog() {
  if [ -n "${HEXOBLOG_DIR:-}" ]; then
    [ -f "$HEXOBLOG_DIR/docs/ai-infra-docs/package.json" ] || {
      echo "HEXOBLOG_DIR does not contain docs/ai-infra-docs: $HEXOBLOG_DIR" >&2
      exit 1
    }
    return 0
  fi
  for candidate in /agent/repos/hexoblog /opt/hexoblog; do
    if [ -f "$candidate/docs/ai-infra-docs/package.json" ]; then
      HEXOBLOG_DIR="$candidate"
      return 0
    fi
  done
  HEXOBLOG_DIR=/opt/hexoblog
  echo "cloning blueyi/hexoblog (sparse) into $HEXOBLOG_DIR"
  rm -rf "$HEXOBLOG_DIR"
  git clone --depth 1 --filter=blob:none --sparse https://github.com/blueyi/hexoblog.git "$HEXOBLOG_DIR"
  git -C "$HEXOBLOG_DIR" sparse-checkout set docs/ai-infra-docs docs/embodied-ai-docs
}

build_site() {
  local name="$1"
  local dir="$HEXOBLOG_DIR/docs/$name"
  [ -f "$dir/package.json" ] || { echo "missing site: $dir" >&2; exit 1; }
  echo "==> $name"
  if [ ! -d "$dir/node_modules" ]; then
    npm install --no-audit --no-fund --prefix "$dir"
  fi
  if [ "$SKIP_BUILD" = "1" ] && [ -f "$dir/build/index.html" ]; then
    echo "SKIP_BUILD=1, using existing $dir/build/"
  else
    npm run build --prefix "$dir"
  fi
  if [ "$SYNC" -eq 1 ]; then
    mkdir -p "$DEST/$name"
    rsync -a --delete "$dir/build/" "$DEST/$name/"
    echo "synced $dir/build/ -> $DEST/$name/"
  else
    echo "built $dir/build/ (not synced)"
  fi
}

ensure_hexoblog
echo "hexoblog: $HEXOBLOG_DIR ($(git -C "$HEXOBLOG_DIR" rev-parse --short HEAD 2>/dev/null || echo no-git))"
for site in $SITES; do
  build_site "$site"
done
echo "done"
