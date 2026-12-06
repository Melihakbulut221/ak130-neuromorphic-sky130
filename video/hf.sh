#!/bin/bash
# Wrapper: local Node.js, HyperFrames, headless Chrome, ffmpeg (from dc_power/hf_tools); telemetry off.
# Run render and snapshot outside a command sandbox: headless Chrome cannot load the page from inside one.
set -e
HEREDIR="$(cd "$(dirname "$0")" && pwd)"
source "$HEREDIR/../../dc_power/hf_tools/env.sh"
exec hyperframes "$@"
