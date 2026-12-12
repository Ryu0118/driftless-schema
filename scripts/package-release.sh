#!/bin/bash
# Build a universal (arm64 + x86_64) macOS release binary and package it as
#   driftless-<version>-darwin-universal.tar.gz(.sha256)
#   driftless-<version>.artifactbundle.zip(.sha256)
# Usage: scripts/package-release.sh <version> <output-dir>
set -euo pipefail

VERSION="${1:?usage: package-release.sh <version> <output-dir>}"
OUT_DIR="${2:?usage: package-release.sh <version> <output-dir>}"
NAME="driftless"

if ! echo "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "error: version must be semver (e.g. 0.1.0), got '$VERSION'" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

cd "$ROOT"
BUILD_ARGS=(-c release --product "$NAME" --arch arm64 --arch x86_64)
swift build "${BUILD_ARGS[@]}"
# The output location differs between SwiftPM versions; ask SwiftPM for it.
BINARY="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/$NAME"
[ -x "$BINARY" ] || { echo "error: $BINARY not found" >&2; exit 1; }

# tar.gz
tar -czf "$OUT_DIR/$NAME-$VERSION-darwin-universal.tar.gz" -C "$(dirname "$BINARY")" "$NAME"

# artifactbundle
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
BUNDLE="$STAGE/$NAME.artifactbundle"
mkdir -p "$BUNDLE/$NAME-macos/bin"
cp "$BINARY" "$BUNDLE/$NAME-macos/bin/$NAME"
chmod +x "$BUNDLE/$NAME-macos/bin/$NAME"
cat > "$BUNDLE/info.json" <<JSON
{
  "schemaVersion": "1.0",
  "artifacts": {
    "$NAME": {
      "version": "$VERSION",
      "type": "executable",
      "variants": [
        {
          "path": "$NAME-macos/bin/$NAME",
          "supportedTriples": ["x86_64-apple-macosx", "arm64-apple-macosx"]
        }
      ]
    }
  }
}
JSON
(cd "$STAGE" && zip -qr "$OUT_DIR/$NAME-$VERSION.artifactbundle.zip" "$NAME.artifactbundle")

# checksums
(
    cd "$OUT_DIR"
    for f in "$NAME-$VERSION-darwin-universal.tar.gz" "$NAME-$VERSION.artifactbundle.zip"; do
        shasum -a 256 "$f" > "$f.sha256"
    done
)
echo "Packaged release assets in $OUT_DIR"
