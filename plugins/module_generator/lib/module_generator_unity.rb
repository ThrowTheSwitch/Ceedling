# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'generate_module'
require 'ceedling/framework_logging'
require 'ceedling/paths/mock_naminator'

# Unity's module generator prints a line for each file it writes with its own `puts`. Until
# it takes the logging hook, those lines reach Ceedling's logger this way.
FrameworkLogging.route( UnityModuleGenerator )

# Unity's module generator with two things Ceedling configures: the mock suffix, and the test
# guard style. Unity wraps each test file in `#ifdef <test define>`; the `if` guard wraps it
# in `#if` instead, which coding standards that forbid `#ifdef` require.
class ModuleGeneratorUnity < UnityModuleGenerator

  TEMPLATE_TST_IF = TEMPLATE_TST.sub( '#ifdef ', '#if ' ).freeze

  # The suffix and the project's own test #includes are added here alone. Unity gets an empty
  # suffix, so a version that reads the option can't add it a second time. It gets no
  # #includes for tests, since it would drop a mock it names the same as one of them before
  # the suffix tells the two apart.
  def initialize(options)
    includes      = options[:includes] || {}
    @mock_suffix  = options[:mock_suffix].to_s
    @own_includes = includes[:tst] || []
    super( options.merge( mock_suffix: '', includes: includes.merge( tst: [] ) ) )
  end

  def files_to_operate_on(module_name, pattern = nil)
    return super.map do |file|
      # Only test files include mocks and carry a guard
      next file unless file[:template].equal?( TEMPLATE_TST )

      file.merge(
        includes: @own_includes | suffixed( file[:includes] ),
        template: @options[:test_guard] == 'if' ? TEMPLATE_TST_IF : TEMPLATE_TST
      )
    end
  end

  private

  # The mocks Unity named by prefix, with the suffix too. Whether a name already ends in it
  # says nothing, since the mocked header's own name may.
  def suffixed(mocks)
    return mocks.map { |name| MockNaminator.mock_name( name, prefix: '', suffix: @mock_suffix ) }
  end

end
