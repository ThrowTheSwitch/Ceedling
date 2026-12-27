# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Rake Test Task Path Disambiguation
## ===================================
##
## A project may have two test files with the same basename in different test
## directories (e.g. test/unit/test_foo.c and test/integration/test_foo.c). Contract
## rows CLI-001 to CLI-006 cover how a task names such a test, which tests `test:all`
## and `gcov:all` run, and what the `summary` task reports. The rows run gcov's
## summaries but no coverage report, so the `gcov:all` test here covers report
## generation for same-named tests, with the project's gcovr report on.
##
## Test assets: assets/fixtures/tests_with_duplicate_test_names/
##   - test_foo.c: one passing test case
##   - unit/test_foo.c: one passing test case, same filename
##   - integration/test_foo.c: a different passing test case, same filename
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "dup_test_name"

  describe "Deployed as a gem" do

    # =========================================================================
    describe "A test at its root beside same-named tests below it" do
    # =========================================================================
      include_context "requires gcovr"

      before do
        in_project do
          copy_fixture("tests_with_duplicate_test_names/test_foo.c", 'test')
          copy_fixture("tests_with_duplicate_test_names/unit/test_foo.c", 'test/unit')
          copy_fixture("tests_with_duplicate_test_names/integration/test_foo.c", 'test/integration')
        end
      end

      it "runs all three under gcov:all" do
        in_project do
          @c.merge_project_yml_for_test({ :plugins => { :enabled => ['gcov'] } })

          output = @c.ceedling_build_exec("gcov:all")
          expect(@c.last_exit_status).to eq(0)
          expect(output).to_not match(/Ambiguous/)
          expect(output).to match(/TESTED:\s+3/)
          expect(output).to match(/PASSED:\s+3/)
        end
      end

    end

  end

end
