#!/bin/sh
# tools/runshell.sh <ref> <cmd> [tail]: run a command in the cloud shell workflow, print its output
G=~/.local/bin/gh
$G workflow run shell.yml --ref "$1" -f cmd="$2" >/dev/null; sleep 7
id=$($G run list -w shell -L 1 --json databaseId -q '.[0].databaseId')
$G run watch $id >/dev/null 2>&1
J=$($G run view $id --json jobs -q '.jobs[0].databaseId')
"$(dirname "$0")/joblog.sh" $J 4000 | awk '/^shell: \/usr\/bin\/bash/{on=1;next} on' | grep -v "^##\[\|git \|safe.directory\|HOME=\|orphan\|Post job\|extraheader\|Node.js" | cut -c1-${COLS:-240} | tail -${3:-120}
