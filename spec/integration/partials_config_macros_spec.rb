# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Integration coverage for how ceedling.h's Partial config macros compile.
#
# A project may hold its test files to strict C99, where `...` must take at least one
# argument. Each example compiles one config macro under those flags, with a warning
# failing the compile. PARTIALS_GENERATION_CC chooses the compiler.

require 'spec_helper'
require 'open3'
require 'file_tree_helper'
require 'partials_generation_integration_helper'

describe 'Partial config macros (integration)' do
  include FileTreeHelper
  include PartialsGenerationHelpers

  CONFIG_MACRO_HEADER_DIR = File.expand_path( '../../lib/ceedling', __dir__ )

  STRICT_C99 = ['-std=c99', '-pedantic', '-Werror'].freeze

  # What the compiler prints for a test file holding `directive`, and whether it compiled.
  # The function keeps the translation unit from being empty, which C99 also forbids.
  def compile(root, directive)
    File.write( File.join( root, 'test_a.c' ), "#include \"ceedling.h\"\n#{directive}\nint main(void) { return 0; }\n" )
    command = [partials_compiler, *STRICT_C99, "-I#{CONFIG_MACRO_HEADER_DIR}", '-c', 'test_a.c', '-o', 'test_a.o']
    return Open3.capture2e( *command, chdir: root )
  end

  {
    'TEST_PARTIAL_CONFIG'    => 'calc',
    'MOCK_PARTIAL_CONFIG'    => 'calc',
    'TEST_PARTIAL_CONFIG_AT' => 'drivers/uart, calc',
    'MOCK_PARTIAL_CONFIG_AT' => 'drivers/uart, calc',
  }.each do |macro, leading|
    {
      'one function'           => 'twice',
      'two functions'          => 'twice, -once',
      'an empty last argument' => 'twice, ',
    }.each do |description, functions|
      it "compiles #{macro}() naming #{description}" do
        with_tree_root do |root|
          output, status = compile( root, "#{macro}(#{leading}, #{functions})" )

          expect( status.success? ).to be( true ), output
          expect( output ).to eq( '' )
        end
      end
    end
  end
end
