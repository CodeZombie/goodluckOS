#!/usr/bin/env bash
set -euo pipefail

# Without a GPU render node (macOS, VMs) the emulator renders in software.
if [ ! -e /dev/dri/renderD128 ]; then
    export COMPOSE_FILE="docker-compose.yml:docker-compose.nogpu.yml"
fi

if command -v podman &> /dev/null; then
    exec podman compose run --rm --build --service-ports emulator "$@"
elif command -v docker &> /dev/null; then
    exec docker compose run --rm --build --service-ports emulator "$@"
else
    echo "Error: Neither podman nor docker was found in your PATH." >&2
    exit 1
fi
