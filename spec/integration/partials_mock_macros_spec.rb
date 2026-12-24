# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Integration coverage for the names ceedling.h's Mock Partial macros expand to.
#
# A test names a mocked Partial by macro, and the compiler opens whatever file the macro
# expands to. CMock names that file by the project's own mock prefix and suffix, so the
# two must agree exactly. Each example writes the file CMock would, then lets a real
# preprocessor find it through the macro.

require 'spec_helper'
require 'open3'
require 'file_tree_helper'
require 'partials_generation_integration_helper'

describe 'Mock Partial macros (integration)' do
  include FileTreeHelper
  include PartialsGenerationHelpers

  CEEDLING_H_DIR = File.expand_path( '../../lib/ceedling', __dir__ )

  # What the preprocessor writes for a test that includes a mocked Partial by `directive`
  def preprocess(root, directive, suffix)
    File.write( File.join( root, 'test_a.c' ), "#include \"ceedling.h\"\n#include #{directive}\n" )
    defines = ['CEEDLING_PARTIALS_PREFIX=ceedling_partial_', 'CMOCK_MOCK_PREFIX=mock_', "CMOCK_MOCK_SUFFIX=#{suffix}"]
    command = [partials_compiler, '-E', "-I#{CEEDLING_H_DIR}", '-I.', *defines.map { |define| "-D#{define}" }, 'test_a.c']
    return Open3.capture2e( *command, chdir: root ).first
  end

  # A suffix need not be part of a C identifier, so the macros can't paste it as one
  ['', '_sfx', '-x', '.mock', '2'].each do |suffix|
    context "with the mock suffix #{suffix.inspect}" do
      before(:each) { pending 'the macros leave the suffix out' unless suffix.empty? }

      it 'names the mock CMock writes for a module named alone' do
        with_tree_root do |root|
          write( "#{root}/mock_ceedling_partial_b_interface#{suffix}.h", "int the_mock;\n" )

          expect( preprocess( root, 'MOCK_PARTIAL_PUBLIC_MODULE(b)', suffix ) ).to include( 'int the_mock;' )
        end
      end

      it 'names the mock CMock writes for a module named by directory' do
        with_tree_root do |root|
          write( "#{root}/drivers/uart/mock_ceedling_partial_b_interface#{suffix}.h", "int the_mock;\n" )

          expect( preprocess( root, 'MOCK_PARTIAL_PUBLIC_MODULE_AT(drivers/uart, b)', suffix ) ).to include( 'int the_mock;' )
        end
      end
    end
  end
end
