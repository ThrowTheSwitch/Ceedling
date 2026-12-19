# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'fileutils'

# The Unity test file opening that defines an empty setUp() and tearDown()
UNITY_TEST_PREAMBLE = "#include \"unity.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n".freeze

# The Partials test file opening, whose test defines its own setUp() and tearDown() or none
PARTIALS_TEST_PREAMBLE = "#include \"unity.h\"\n#include \"ceedling.h\"\n".freeze

# The steps system specs repeat while they set up a project and build it, written for
# examples that hold a SystemContext in @c and run in the project's directory.
module SystemSpecProjectHelpers
  # Writes a file, first making any directories above it
  def write(path, content)
    FileUtils.mkdir_p( File.dirname( path ) )
    File.write( path, content )
  end

  # Builds every test and expects it to succeed with `tests` of them passing. A failure
  # names the count expected and the count found, then holds the whole output.
  def build_passing(tests = 1)
    output = @c.ceedling_build_exec( "test:all" )
    expect(@c.last_exit_status).to eq(0), output

    found = output.to_s.scan( /\bPASSED:\s+(\d+)/ ).flatten.map( &:to_i )
    expect(found).to include( tests ), "Expected PASSED: #{tests}, found PASSED: #{found.empty? ? 'none' : found.join( ', ' )}\n#{output}"

    return output
  end

  # Replaces the project file's include paths, as merging alone adds to the ones it holds
  def configure_include_paths(*paths)
    @c.remove_project_yml_option_for_test( :paths, :include )
    @c.merge_project_yml_for_test( { :paths => { :include => paths } } )
  end
end
