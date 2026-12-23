#!/usr/bin/env bash
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Time one suite in parallel and serially on the same runner, and compare their results.
#
# Usage: measure_parallel_specs.sh <contract|system> [serial]
#
# Runs the parallel task with one worker per processor, then the serial task when asked,
# then the parallel task with half as many workers again. The serial run sits between the
# others so that neither always meets the warmer cache. Every run happens whatever the
# others do. Exits 1 if any run failed or the results differ.

set -uo pipefail

suite=$1
with_serial=${2:-}
case "$suite" in
  contract) serial_task=specs:contract ;;
  system)   serial_task=specs:system:debug ;;
  *) echo "Unknown suite: $suite" >&2; exit 2 ;;
esac

root=tmp/ci/$suite
mkdir -p "$root"
status=0

run() {
  local name=$1 task=$2 began=$SECONDS code=0
  echo "::group::$name"
  CI_RESULTS_DIR="$root/$name" rake "$task" || code=$?
  echo "::endgroup::"
  echo "$suite $name $((SECONDS - began)) s exit $code" | tee -a "$root/times.txt"
  cp "tmp/parallel_specs/$suite/runtimes.log" "$root/$name/" 2> /dev/null
  [ "$code" -eq 0 ] || status=1
}

cores=$(ruby -retc -e 'print Etc.nprocessors')
more=$((cores + (cores + 1) / 2))
echo "$suite cores $cores" >> "$root/times.txt"

export CEEDLING_SPEC_PROCESSES=$cores
run "parallel-$cores" "specs:$suite:parallel"
[ -z "$with_serial" ] || run serial "$serial_task"
export CEEDLING_SPEC_PROCESSES=$more
run "parallel-$more" "specs:$suite:parallel"

ruby .github/workflows/compare_results.rb "$root"/*/"$suite.json" || status=1
{ echo '```'; cat "$root/times.txt"; echo '```'; } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
exit "$status"
