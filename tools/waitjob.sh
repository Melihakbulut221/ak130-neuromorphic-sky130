#!/bin/sh
# tools/waitjob.sh <run-id> <job-name-prefix> [tail-lines]: wait for one job of a run, print its log tail
R=Melihakbulut221/ak130-neuromorphic-sky130
while :; do
  line=$(~/.local/bin/gh run view $1 -R $R --json jobs -q ".jobs[] | select(.name|startswith(\"$2\")) | \"\(.status) \(.conclusion) \(.databaseId)\"" 2>/dev/null | head -1)
  case "$line" in completed*) break;; esac
  sleep 20
done
echo "$line"
"$(dirname "$0")/joblog.sh" "${line##* }" "${3:-40}"
