#!/usr/bin/env bash
# Wrapper to the single canonical interactive hardware check script.
exec "$(cd "$(dirname "$0")" && pwd)/../../lib/pc-lights/tools/preview-measure" "$@"
