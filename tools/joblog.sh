#!/bin/sh
# tools/joblog.sh <job-id> [tail-lines]: print a CI job log without timestamps/colours
~/.local/bin/gh api --allow-escape-sequences repos/Melihakbulut221/ak130-neuromorphic-sky130/actions/jobs/$1/logs 2>&1 \
  | cut -c30- | sed 's/\x1b\[[0-9;]*m//g' | grep -v "^\s*$" | tail -${2:-60}
