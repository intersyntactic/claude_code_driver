#!/bin/zsh
# run.sh <case> <tag> [ENV=VALUE ...]: replays raw/<case>.json once against a
# fresh stand-in API on port 18756. The request bodies go to <out>/<tag>.api.jsonl
# and claude's stdout to <out>/<tag>.out.jsonl, where <out> is OUT or a folder
# in the system temp directory; raw/ is the recorded evidence and is never
# written. The working folder is <out>/work, outside any git repository, as
# in the recorded runs. CLAUDE names the claude binary (default: the one on PATH).
set -u
here=${0:A:h}
probes=$here/../probes
out=${OUT:-${TMPDIR:-/tmp}/claude_code_note_placement}
case=$1; tag=$2; shift 2
mkdir -p $out/work
rm -f $out/$tag.api.jsonl
(cd $probes && dart run bin/stand_in_anthropic_api.dart 18756 $out/$tag.api.jsonl read_note plain) > $out/$tag.api.stdout 2>&1 &
api=$!
sleep 4
names=()
for kv in "$@"; do export "$kv"; names+=(${kv%%=*}); done
(cd $probes && PASS_ENV=${(j:,:)names} PORT=18756 STEP=1 WORK=$out/work \
  dart run bin/replay_scenario.dart $here/raw/$case.json $out/$tag.out.jsonl ${CLAUDE:-$(whence -p claude)})
echo "replay exit $? -> $out/$tag.api.jsonl"
kill $api
wait $api
