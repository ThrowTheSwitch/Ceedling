# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/file_finder'
require 'ceedling/filesystem/file_finder_helper'

# Builds a real FileFinder over a real FileFinderHelper, wired to the configurator, file
# wrapper, file path utilities and test build layout a spec passes in.
#
# Nothing in FileFinder reads its yaml_wrapper, so it defaults to nil.
module FileFinderFactory
  def self.build(configurator:, loginator:, file_wrapper:, file_path_utils:, test_build_layout:, yaml_wrapper: nil)
    return FileFinder.new(
      configurator: configurator, file_finder_helper: FileFinderHelper.new( loginator: loginator ),
      file_path_utils: file_path_utils, file_wrapper: file_wrapper, yaml_wrapper: yaml_wrapper, test_build_layout: test_build_layout
    )
  end
end
