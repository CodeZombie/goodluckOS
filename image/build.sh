#!/bin/bash
set -euo pipefail

mkdir -p ./staging ./out

cp ../kernel/out/android_boot_a23_panel1.img ./staging/
cp ../kernel/out/android_boot_a23_panel2.img ./staging/
cp ../kernel/out/android_boot_a33_panel1.img ./staging/
cp ../kernel/out/android_boot_a33_panel2.img ./staging/
cp ../rootfs/out/images/rootfs.tar ./staging/
cp ../home/out/home.tar ./staging/

if command -v podman &> /dev/null; then
    RUNTIME="podman"
elif command -v docker &> /dev/null; then
    RUNTIME="docker"
else
    echo "Error: Neither podman nor docker was found in your PATH." >&2
    exit 1
fi

$RUNTIME build -t goodluck-builder .

for VARIANT in a23_panel1 a23_panel2 a33_panel1 a33_panel2; do
    echo "Building $VARIANT..."
    $RUNTIME run --rm \
        -v "$(pwd)/staging:/staging:ro,Z" \
        -v "$(pwd)/out:/out:Z" \
        goodluck-builder "$VARIANT"
done

echo "Done"
