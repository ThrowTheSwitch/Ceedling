# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The unit spec renders the plugin's report through a one-line template like the one the
# plugin ships. This renders the shipped asset itself, read from disk, through the real
# PluginReportinator pipeline.

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/reportinator'
require 'ceedling/plugins/plugin_reportinator'
require 'ceedling/templateinator'
require 'ceedling/plugins/plugin'

$: << File.expand_path('../../../../plugins/report_tests_gtestlike_stdout/lib', __FILE__)
$: << File.expand_path('../../../../lib/ceedling/plugins', __FILE__)
require 'report_tests_gtestlike_stdout'

describe "report_tests_gtestlike_stdout template (integration)" do
  before(:each) do
    @loginator = double('loginator')
    allow(@loginator).to receive(:decorate) { |str, _label| str }

    @plugin_reportinator = PluginReportinator.new(
      {
        plugin_reportinator_helper: nil, plugin_manager: nil,
        reportinator: Reportinator.new, loginator: @loginator,
        templateinator: Templateinator.new
      }
    )
    plugin = ReportTestsGtestlikeStdout.allocate
    plugin.instance_variable_set( :@ignored_as_skipped, true )
    @plugin_reportinator.set_system_objects( { plugin_reportinator: @plugin_reportinator, report_tests_gtestlike_stdout: plugin } )

    template = File.read(File.expand_path('../../../../plugins/report_tests_gtestlike_stdout/assets/test_results.template', __FILE__))
    @plugin_reportinator.register_test_results_template(template)
  end

  def render(results)
    captured = nil
    allow(@loginator).to receive(:log) { |output, *_| captured = output }
    @plugin_reportinator.run_test_results_report({ context: TEST_SYM, results: results })
    captured
  end

  it 'renders the report the plugin writes through the template it ships' do
    output = render(
      {
        times: { 'test/TestFoo.c' => 0.5 },
        counts: { total: 2, passed: 1, failed: 1, ignored: 0, stdout: 0 },
        successes: [ { source: { file: 'test/TestFoo.c' }, collection: [ { test: 'test_a', line: 5, message: '' } ] } ],
        failures:  [ { source: { file: 'test/TestFoo.c' },
                       collection: [ { test: 'test_b', line: 10, message: 'Expected 1 Was 2.' } ] } ],
        ignores: []
      }
    )

    expect(output).to include('Running 2 tests from 1 test suite.')
    expect(output).to include('[       OK ] test/TestFoo.c.test_a (0 ms)')
    expect(output).to include('[  FAILED  ] test/TestFoo.c.test_b (0 ms)')
    expect(output).to include('[  PASSED  ] 1 test.')
    expect(output).to include('[  FAILED  ] 1 test, listed below:')
  end
end
