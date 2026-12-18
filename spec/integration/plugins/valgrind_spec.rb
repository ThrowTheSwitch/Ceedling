# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The Valgrind plugin reading the reports captured from a real Valgrind 3.24 run, whole,
# from spec/support/fixtures/valgrind_reports/. The unit spec reads them trimmed, held in
# memory. spec/integration/analysis_tool_output_spec.rb runs Valgrind itself where present.

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/plugins/plugin'

# Ceedling runtime path constants that valgrind_constants.rb needs at require time.
PROJECT_BUILD_ROOT           = 'build'     unless defined?(PROJECT_BUILD_ROOT)
PROJECT_BUILD_ARTIFACTS_ROOT = 'artifacts' unless defined?(PROJECT_BUILD_ARTIFACTS_ROOT)
PROJECT_TEST_RESULTS_PATH    = 'build/test/results' unless defined?(PROJECT_TEST_RESULTS_PATH)

TOOLS_VALGRIND = {
  :executable => 'valgrind',
  :name       => 'default_valgrind',
  :optional   => true,
  :arguments  => []
}.freeze unless defined?(TOOLS_VALGRIND)

$: << File.expand_path('../../../../plugins/valgrind/lib', __FILE__)

require 'valgrind_constants'
require 'valgrind'

describe 'Valgrind on captured reports (integration)' do
  let(:loginator) { double('loginator', log: nil) }

  def fixture(name)
    File.read( File.expand_path( "../../../support/fixtures/valgrind_reports/#{name}", __FILE__ ) )
  end

  # Bypasses Plugin#initialize, as the unit spec does, setting what the report reading uses
  def build_valgrind(report, xml: false)
    instance = Valgrind.allocate
    {
      configurator: double('configurator', project_config_hash: { valgrind_xml_report: xml }),
      loginator:    loginator,
      file_wrapper: double('file_wrapper', exist_with_retry?: true, read: report),
      mutex:        Mutex.new,
      result_list:  [],
      memory_errors: 0,
      reports_read:  0,
      explained:     []
    }.each { |key, value| instance.instance_variable_set(:"@#{key}", value) }
    instance
  end

  def explain(valgrind)
    arg_hash = { context: VALGRIND_SYM, test_name: 'test_thing', crash_notice: true, explanation: nil }
    valgrind.explain_test_crash( arg_hash )
    arg_hash
  end

  def count(valgrind)
    valgrind.post_test_fixture_execute( { context: VALGRIND_SYM, test_name: 'test_thing', result_file: 'build/valgrind/results/test_thing.pass' } )
    valgrind.instance_variable_get(:@memory_errors)
  end

  it 'names the first memory error from the captured text log' do
    arg_hash = explain( build_valgrind( fixture( 'sigsegv.log' ) ) )

    expect(arg_hash[:explanation]).to eq( 'Invalid read of size 4 at test_nosanitize_crash_sigsegv.c:32' )
    expect(arg_hash[:explanation_details]).to eq( ["Boom log: #{File.join( VALGRIND_ARTIFACTS_PATH, 'test_thing.log' )}"] )
  end

  it 'names the first memory error from the captured XML report' do
    arg_hash = explain( build_valgrind( fixture( 'sigsegv.xml' ), xml: true ) )

    expect(arg_hash[:explanation]).to eq( 'Invalid read of size 4 at test_nosanitize_crash_sigsegv.c:32' )
    expect(arg_hash[:explanation_details]).to eq( ["Boom log: #{File.join( VALGRIND_ARTIFACTS_PATH, 'test_thing.xml' )}"] )
  end

  # Both reports of the run count the same two errors, the invalid read and the reachable block
  it 'counts the same memory errors in the captured text log and XML report' do
    expect(count( build_valgrind( fixture( 'sigsegv.log' ) ) )).to eq( 2 )
    expect(count( build_valgrind( fixture( 'sigsegv.xml' ), xml: true ) )).to eq( 2 )
  end
end
