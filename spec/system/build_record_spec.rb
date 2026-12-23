# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Version Reporting from Files in Ceedling's Root
## ===============================================
##
## Ceedling reads `build_info.yml` and `GIT_COMMIT_SHA` from its own root, so these
## examples write both there. Every Ceedling running from this checkout sees them. The
## examples have a file to themselves because no other system spec can run beside them.
##

ceedling_system_tests do
  include CommonSystemTestCases

  include_context "a deployed ceedling gem"

  describe "Deployed as a gem" do
    before { @proj_name = unique_proj_name("gem") }

    describe "Version reporting" do
      before { FileUtils.rm_rf( 'GIT_COMMIT_SHA' ) }
      after  { FileUtils.rm_rf( 'GIT_COMMIT_SHA' ) }

      test_case :can_report_version_no_git_commit_sha
      test_case :can_report_version_with_git_commit_sha
      test_case :can_report_version_from_build_record
      test_case :can_report_version_despite_unknown_build_record
    end
  end

  describe "Deployed in a project's `vendor` directory" do
    before { @proj_name = unique_proj_name("vendor") }

    describe "Project creation" do
      test_case :vendored_copy_carries_build_record
    end
  end
end
