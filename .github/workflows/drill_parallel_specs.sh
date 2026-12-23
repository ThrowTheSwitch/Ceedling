#!/usr/bin/env bash
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Check that a parallel run fails when it should.
#
# Usage: drill_parallel_specs.sh
#
# Leaves two quick system spec files in place, then adds one that fails, and then one that
# kills its worker. Exits 1 if either run passes, or leaves out what a reader would need.

set -uo pipefail

find spec/system -maxdepth 1 -name '*_spec.rb' ! -name 'shuffle_tests_spec.rb' ! -name 'conditional_mock_includes_spec.rb' -delete
export CEEDLING_SPEC_PROCESSES=3
missed=0

expect_failure() {
  local name=$1 text=$2 log=drill-$1.log
  echo "::group::$name"
  if rake specs:system:parallel 2>&1 | tee "$log"; then echo "MISSED: $name passed"; missed=1; fi
  echo "::endgroup::"
  if grep -qF "$text" "$log"; then echo "ok: $name reports '$text'"; else echo "MISSED: $name never reports '$text'"; missed=1; fi
}

drill=spec/system/zz_drill_spec.rb

cat > "$drill" << 'RUBY'
require 'spec_system_helper'

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "drill"

  it "fails on purpose" do
    in_project do
      @c.ceedling_build_exec( 'test:no_such_test' )
      expect( @c.last_exit_status ).to eq( 0 )
    end
  end
end
RUBY
expect_failure failing-example ', 1 failures,'
if ls specout/fail.*.log && [ -d specout/proj/fail ]; then echo "ok: the failure's log and project were kept"; else echo "MISSED: no artifacts"; missed=1; fi

cat > "$drill" << 'RUBY'
require 'spec_system_helper'

ceedling_system_tests do
  it "kills its worker" do
    Process.kill( :KILL, Process.pid )
    sleep 5
  end
end
RUBY
expect_failure killed-worker 'zz_drill_spec.rb never ran'
grep -F 'left no results' drill-killed-worker.log || { echo "MISSED: no worker is named"; missed=1; }

rm "$drill"
echo "::group::clean"
rake specs:system:parallel || { echo "MISSED: a clean run failed"; missed=1; }
echo "::endgroup::"
exit "$missed"
