# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The Sanitize plugin wraps the test fixture tool, the real ToolExecutor builds the command
# line from it, and the real SystemWrapper runs that line in a real shell. The unit spec
# checks the quoting the plugin writes. This checks that a shell given it passes each option
# value through as written.

require 'spec_helper'
require 'spec_integration_helper'
require 'tool_executor_integration_helper'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/plugins/plugin'

PROJECT_BUILD_ROOT           = 'build'           unless defined?(PROJECT_BUILD_ROOT)
PROJECT_BUILD_ARTIFACTS_ROOT = 'build/artifacts' unless defined?(PROJECT_BUILD_ARTIFACTS_ROOT)
EXTENSION_ASSEMBLY           = /\.s\z/           unless defined?(EXTENSION_ASSEMBLY)

TOOLS_SANITIZE_FIXTURE = {
  :executable => 'env',
  :name       => 'default_sanitize_fixture',
  :optional   => true,
  :arguments  => []
}.freeze unless defined?(TOOLS_SANITIZE_FIXTURE)

$: << File.expand_path('../../../../plugins/sanitize/lib', __FILE__)
require 'sanitize'

describe 'Sanitize fixture command (integration)' do
  def build(runtime_options)
    settings = { sanitizers: ['address', 'undefined'], recover: false, detect_leaks: true, test_builds: false, fail_build: true,
                 reports: [], runtime_options: runtime_options, flags: {} }
    system_objects = {
      configurator: double( 'configurator', plugins_display_raw_test_results: true ),
      setupinator: double( 'setupinator', config_hash: { sanitize: settings } ),
      loginator: double( 'loginator', log: nil ), dependinator: double( 'dependinator', register: nil ),
      file_wrapper: double( 'file_wrapper' ), plugin_manager: double( 'plugin_manager' ),
      rake_invocation_tracker: double( 'rake_invocation_tracker' ), tool_validator: double( 'tool_validator', validate: nil ),
      system_wrapper: double( 'system_wrapper', windows?: false, macos?: false ),
      plugin_reportinator: double( 'plugin_reportinator' ), reportinator: double( 'reportinator' )
    }
    return Sanitize.new( system_objects, 'sanitize', '/plugins/sanitize' )
  end

  # The plugin, like this example, needs a POSIX shell, which Windows lacks
  it 'quotes each option so a shell passes its value through as written',
     skip: (RUBY_PLATFORM.match?( /mswin|mingw/ ) ? 'needs a POSIX shell, as the plugin does' : false) do
    value = "suppressions=/my dir/$HOME/it's \"ok\"`date`"
    arg_hash = { context: SANITIZE_SYM, tool: { name: 'default_test_fixture', executable: '${1}', arguments: [] },
                 target: 'build/test_a.out', test_name: 'test_a' }
    build( { asan: [value] } ).pre_test_fixture_register( arg_hash )

    # Stands in for the test executable, printing the options it runs with
    with_source_tree( { 'test_a.out' => "#!/bin/sh\nprintf %s \"$ASAN_OPTIONS\"\n" } ) do |dir|
      executable = File.join( dir, 'test_a.out' )
      File.chmod( 0o755, executable )

      executor = real_tool_executor
      result   = executor.exec( executor.build_command_line( arg_hash[:tool], [], executable ) )

      expect(result[:stdout]).to eq( "halt_on_error=1:exitcode=0:detect_leaks=1:#{value}" )
    end
  end
end
