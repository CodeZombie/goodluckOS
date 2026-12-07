#!/usr/bin/env bash
# Usage: ./start.sh [pytest args...]   e.g. ./start.sh -k app_cache -s
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results
if command -v podman &> /dev/null; then
    exec podman compose run --rm --build tests "$@"
elif command -v docker &> /dev/null; then
    exec docker compose run --rm --build tests "$@"
else
    echo "Error: Neither podman nor docker was found in your PATH." >&2
    exit 1
fi
