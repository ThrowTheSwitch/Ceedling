# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Parent Directory (..) References
## =================================
##
## A `ceedling test:` task name is relative to the working directory, so a ".."
## in it names a place outside the project. Contract rows cover a ".." in an
## #include and in TEST_SOURCE_FILE().
##
## Test assets: assets/fixtures/parent_directory_references/
##   - common/helper.h, common/helper.c: declares/defines helper_value() returning 111
##   - unit/test_dotdot_include.c: #include "../common/helper.h", asserts 111
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "dotdot"

  describe "Deployed as a gem" do
    def copy_dotdot_include_assets
      in_project do
        copy_fixture("parent_directory_references/common/helper.h", 'test/common')
        copy_fixture("parent_directory_references/common/helper.c", 'test/common')
        copy_fixture("parent_directory_references/unit/test_dotdot_include.c", 'test/unit')
      end
    end

    # =========================================================================
    describe "A `ceedling test:` task name containing .." do
    # =========================================================================

      before { copy_dotdot_include_assets }

      # GH #1370 audit (G9): a task name is relative to the working directory, as every
      # collected path is, so `..` names a place outside the project, where no test exists here
      it "looks for the test outside the project, and names it when none is there" do
        in_project do
          output = @c.ceedling_build_exec("test:../unit/test_dotdot_include")
          expect(@c.last_exit_status).to_not eq(0)
          expect(output).to include("../unit/test_dotdot_include")
          expect(output).to_not match(/no file context/i)
        end
      end

    end

  end

end
