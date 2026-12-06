#!/bin/bash
# Build and render both cuts. Run outside a command sandbox (headless Chrome).
set -e
cd "$(dirname "$0")"
PY=../../pll_sky130/.venv/bin/python
$PY build.py
(cd film && ../hf.sh render -o ../ak130_video.mp4 --browser-gpu --crf 21)
$PY build.py short
(cd film_short && ../hf.sh render -o ../ak130_short.mp4 --browser-gpu --crf 21)
