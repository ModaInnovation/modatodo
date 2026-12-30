#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Scripts/infra.sh

export MODA_BUILD_MODE=swiftpm
export MODA_EXTRA_RESOURCES=modaTodo-menu.svg
export MODA_DEFAULT_OUTPUT_DIR="$PWD/.build"
exec bash "$MODA_INFRA_DIR/scripts/macos/build.sh" "$@"
