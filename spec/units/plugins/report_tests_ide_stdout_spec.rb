# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/plugins/plugin'

$: << File.expand_path('../../../../plugins/report_tests_ide_stdout/lib', __FILE__)
$: << File.expand_path('../../../../lib/ceedling/plugins', __FILE__)
require 'report_tests_ide_stdout'

# The plugin with its template and configuration given in memory. Rendering its shipped
# template, defaults and golden fixtures is covered by
# spec/integration/plugins/report_tests_ide_stdout_spec.rb.
describe ReportTestsIdeStdout do
  let(:template_path) { '/plugins/report_tests_ide_stdout/assets/test_results.template' }
  let(:config)        { { format: :gcc } }

  before(:each) do
    @reportinator = double('plugin_reportinator', register_test_results_template: nil)

    @file_wrapper = double('file_wrapper')
    allow(@file_wrapper).to receive(:exist?).with( template_path ).and_return( true )
    allow(@file_wrapper).to receive(:read).with( template_path ).and_return( 'ide template' )

    setupinator = double( 'setupinator', config_hash: { report_tests_ide_stdout: config } )

    @system_objects = { plugin_reportinator: @reportinator, file_wrapper: @file_wrapper, setupinator: setupinator,
                        configurator: nil, file_path_utils: nil, rake_invocation_tracker: nil }
  end

  def plugin
    return described_class.new( @system_objects, 'report_tests_ide_stdout', '/plugins/report_tests_ide_stdout' )
  end

  it 'registers the template in its own assets directory' do
    expect(@reportinator).to receive(:register_test_results_template).with( 'ide template' )
    plugin
  end

  it 'rejects a configuration it cannot report with' do
    config[:format] = :msvc
    expect { plugin }.to raise_error( CeedlingException, /:report_tests_ide_stdout ↳ :format/ )
  end
end
