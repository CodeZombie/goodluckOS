#!/bin/bash

# macOS shares host folders case-insensitively, and Buildroot's output tree has
# files whose names differ only by case (e.g. the kernel's netfilter headers).
if [ "$(uname)" = "Darwin" ]; then
    mkdir -p out/images
    export COMPOSE_FILE="docker-compose.yml:docker-compose.macos.yml"
fi

if command -v podman &> /dev/null; then
    podman compose run --build --rm goodluck-builder bash --init-file /src/scripts/configure.sh
elif command -v docker &> /dev/null; then
    docker compose run --build --rm goodluck-builder bash --init-file /src/scripts/configure.sh
else
    echo "Error: Neither podman nor docker was found in your PATH." >&2
    exit 1
fi
echo "Done"
