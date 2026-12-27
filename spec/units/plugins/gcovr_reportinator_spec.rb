# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/reportinator'

PROJECT_BUILD_ROOT           = 'build'     unless defined?(PROJECT_BUILD_ROOT)
PROJECT_BUILD_ARTIFACTS_ROOT = 'artifacts' unless defined?(PROJECT_BUILD_ARTIFACTS_ROOT)

$: << File.expand_path('../../../../plugins/gcov/lib', __FILE__)

require 'gcov_constants'
require 'gcov_types'
require 'gcov_reportinator'
require 'gcovr_reportinator'

# Dummy tool-config identifiers -- real values are only ever opaque hashes
# ToolExecutor#build_command_line consumes; every spec below stubs
# @tool_executor directly, so these just need to exist.
TOOLS_GCOV_GCOVR_REPORT  = { name: 'gcov_gcovr_report' }.freeze  unless defined?(TOOLS_GCOV_GCOVR_REPORT)
TOOLS_GCOV_GCOVR_VERSION = { name: 'gcov_gcovr_version' }.freeze unless defined?(TOOLS_GCOV_GCOVR_VERSION)

describe GcovrReportinator do
  let(:loginator)       { double('loginator', log: nil, lazy: nil) }
  let(:reportinator_obj) { double('reportinator', generate_heading: '', generate_progress: '') }
  let(:tool_validator)   { double('tool_validator', validate: nil) }
  let(:tool_executor)    { double('tool_executor') }
  let(:configurator) do
    double('configurator',
      gcov_mcdc: false,
      collection_paths_test:    ['test'],
      collection_paths_support: ['support'],
      project_test_file_prefix: 'test_',
      cmock_mock_prefix:        'Mock',
      cmock_mock_suffix:        '',
      project_build_root:       'build',
      extension_source:         ['.c']
    )
  end
  let(:system_objects) do
    {
      tool_validator: tool_validator,
      loginator:      loginator,
      reportinator:   reportinator_obj,
      tool_executor:  tool_executor,
      configurator:   configurator,
    }
  end

  # Every spec below stubs gcovr's own detected version directly rather than
  # faking a build_command_line/exec round-trip -- the one seam
  # GcovReportinator#detect_tool_version exists to make stubbable.
  def build_reportinator(config = {}, gcovr_version: ToolVersion.new(8, 3))
    allow_any_instance_of(GcovrReportinator).to receive(:get_gcovr_version).and_return(gcovr_version)
    GcovrReportinator.new(system_objects, config)
  end

  describe '#initialize version gating' do
    it 'does not raise when nothing gated is configured' do
      expect { build_reportinator({}) }.to_not raise_error
    end

    it 'raises when :mcdc is configured against gcovr older than 8.0' do
      config = {}
      allow(configurator).to receive(:gcov_mcdc).and_return(true)
      expect {
        build_reportinator(config, gcovr_version: ToolVersion.new(7, 9))
      }.to raise_error(CeedlingException, /:mcdc.*requires gcovr 8\.0 or higher \(found 7\.9\)/)
    end

    it 'does not raise when :mcdc is configured against gcovr 8.0+' do
      allow(configurator).to receive(:gcov_mcdc).and_return(true)
      expect {
        build_reportinator({}, gcovr_version: ToolVersion.new(8, 0))
      }.to_not raise_error
    end

    it 'raises when :fail_under_decision is configured against gcovr older than 7.0' do
      config = { gcov_gcovr: { fail_under_decision: 90 } }
      expect {
        build_reportinator(config, gcovr_version: ToolVersion.new(6, 9))
      }.to raise_error(CeedlingException, /:fail_under_decision.*requires gcovr 7\.0 or higher \(found 6\.9\)/)
    end

    it 'does not raise when :fail_under_decision is configured against gcovr 7.0+' do
      config = { gcov_gcovr: { fail_under_decision: 90 } }
      expect { build_reportinator(config, gcovr_version: ToolVersion.new(7, 0)) }.to_not raise_error
    end

    # Corrected floor (finding A.1): --decisions was introduced in gcovr 5.1, not 6.0.
    it 'raises when bare :decisions is configured against gcovr older than 5.1' do
      config = { gcov_gcovr: { decisions: true } }
      expect {
        build_reportinator(config, gcovr_version: ToolVersion.new(5, 0))
      }.to raise_error(CeedlingException, /:decisions.*requires gcovr 5\.1 or higher \(found 5\.0\)/)
    end

    it 'does not raise when bare :decisions is configured against gcovr 5.1+' do
      config = { gcov_gcovr: { decisions: true } }
      expect { build_reportinator(config, gcovr_version: ToolVersion.new(5, 1)) }.to_not raise_error
    end
    # JaCoCo XML output arrived in gcovr 7.0, so a JaCoCo report stops the build on anything older
    it 'raises when a JaCoCo report is configured against gcovr older than 7.0' do
      config = { gcov_reports: ['JaCoCo'] }
      expect {
        build_reportinator(config, gcovr_version: ToolVersion.new(6, 9))
      }.to raise_error(CeedlingException, /:reports.*JaCoCo reports require gcovr 7\.0 or higher \(found 6\.9\)/)
    end

    it 'matches the JaCoCo report name case-insensitively when gating it' do
      config = { gcov_reports: ['jacoco'] }
      expect { build_reportinator(config, gcovr_version: ToolVersion.new(6, 9)) }.to raise_error(CeedlingException, /JaCoCo/)
    end

    it 'does not raise when a JaCoCo report is configured against gcovr 7.0+' do
      config = { gcov_reports: ['JaCoCo'] }
      expect { build_reportinator(config, gcovr_version: ToolVersion.new(7, 0)) }.to_not raise_error
    end
    # LCOV output arrived in gcovr 7.0. ReportGenerator also writes lcov, so an older gcovr
    # stops the build only when it is lcov's sole utility.
    it 'raises when lcov is configured for gcovr alone against gcovr older than 7.0' do
      config = { gcov_reports: ['lcov'], gcov_utilities: ['gcovr'] }
      expect {
        build_reportinator(config, gcovr_version: ToolVersion.new(6, 9))
      }.to raise_error(CeedlingException, /:reports.*LCOV reports require gcovr 7\.0 or higher \(found 6\.9\)/)
    end

    it 'warns and leaves lcov to ReportGenerator when gcovr is older than 7.0' do
      config = { gcov_reports: ['lcov'], gcov_utilities: ['gcovr', 'ReportGenerator'] }
      expect(loginator).to receive(:log).with(/LCOV.*require gcovr 7\.0 or higher \(found 6\.9\).*ReportGenerator/, Verbosity::COMPLAIN)

      reportinator = build_reportinator(config, gcovr_version: ToolVersion.new(6, 9))

      expect( reportinator.send(:args_builder_lcov, { gcov_reports: ['lcov'] }) ).to eq('')
    end

    it 'does not raise when lcov is configured against gcovr 7.0+' do
      config = { gcov_reports: ['lcov'], gcov_utilities: ['gcovr'] }
      expect { build_reportinator(config, gcovr_version: ToolVersion.new(7, 0)) }.to_not raise_error
    end
  end

  describe '#args_builder_common' do
    let(:reportinator) { build_reportinator({}) }

    it 'quotes :object_directory and :source_encoding values' do
      gcovr_opts = { object_directory: 'my dir', source_encoding: 'utf 8' }
      args = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(8, 3))
      expect(args).to include('--object-directory "my dir"')
      expect(args).to include('--source-encoding "utf 8"')
    end

    it 'rejects a :fail_under_line value of 0 (the documented range is 1-100)' do
      gcovr_opts = { fail_under_line: 0 }
      expect {
        reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(8, 3))
      }.to raise_error(CeedlingException, /must be an integer percentage/)
    end

    it 'accepts a :fail_under_line value of 1' do
      gcovr_opts = { fail_under_line: 1 }
      args = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(8, 3))
      expect(args).to include('--fail-under-line 1')
    end

    it 'implies --decisions when :fail_under_decision is set, even without :decisions' do
      gcovr_opts = { fail_under_decision: 50 }
      args = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(8, 3))
      expect(args).to include('--decisions')
      expect(args).to include('--fail-under-decision 50')
    end

    it 'emits --branches below gcovr 7.0 and --txt-metric branch at 7.0+' do
      gcovr_opts = { branches: true }
      old = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(6, 9))
      new = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(7, 0))
      expect(old).to include('--branches ')
      expect(old).to_not include('--txt-metric')
      expect(new).to include('--txt-metric branch ')
      expect(new).to_not include('--branches ')
    end

    it 'emits --sort-uncovered/--sort-percentage below 7.0 and their replacements at 7.0+' do
      gcovr_opts = { sort_uncovered: true, sort_percentage: true }
      old = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(6, 9))
      new = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(7, 0))
      expect(old).to include('--sort-uncovered ').and include('--sort-percentage ')
      expect(new).to include('--sort uncovered-number ').and include('--sort uncovered-percent ')
    end

    it 'omits --merge-mode-functions below gcovr 6.0 and includes it at 6.0+' do
      gcovr_opts = { merge_mode_function: 'strict' }
      old = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(5, 9))
      new = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(6, 0))
      expect(old).to_not include('--merge-mode-functions')
      expect(new).to include('--merge-mode-functions "strict"')
    end

    it 'applies only --config and :custom_args when a config file is in use' do
      gcovr_opts = { config_file: 'gcovr.cfg', custom_args: ['--verbose'], branches: true }
      args = reportinator.send(:args_builder_common, gcovr_opts, ToolVersion.new(8, 3))
      expect(args).to include('--config "gcovr.cfg"')
      expect(args).to include('"--verbose"')
      expect(args).to_not include('--branches')
      expect(args).to_not include('--txt-metric')
    end
  end

  describe '#check_config_options' do
    it 'logs a COMPLAIN-level warning listing options ignored due to :config_file' do
      config = { gcov_gcovr: { config_file: 'gcovr.cfg', branches: true, decisions: true } }
      expect(loginator).to receive(:log).with(/:branches.*:decisions/, Verbosity::COMPLAIN)
      build_reportinator(config)
    end

    it 'lists :jacoco_pretty among the options a config file overrides' do
      config = { gcov_gcovr: { config_file: 'gcovr.cfg', jacoco_pretty: true } }
      expect(loginator).to receive(:log).with(/:jacoco_pretty/, Verbosity::COMPLAIN)
      build_reportinator(config)
    end

    it 'lists :lcov_comment and :lcov_test_name among the options a config file overrides' do
      config = { gcov_gcovr: { config_file: 'gcovr.cfg', lcov_comment: 'c', lcov_test_name: 't' } }
      expect(loginator).to receive(:log).with(/:lcov_comment.*:lcov_test_name/, Verbosity::COMPLAIN)
      build_reportinator(config)
    end

    it 'does not warn when no ignored option is configured alongside :config_file' do
      config = { gcov_gcovr: { config_file: 'gcovr.cfg' } }
      expect(loginator).to_not receive(:log).with(any_args, Verbosity::COMPLAIN)
      build_reportinator(config)
    end
  end

  describe '#build_report_exclusions' do
    it 'escapes regex metacharacters in test_prefix and build_root' do
      allow(configurator).to receive(:project_test_file_prefix).and_return('test.')
      allow(configurator).to receive(:project_build_root).and_return('build.out')
      reportinator = build_reportinator({})

      patterns = reportinator.send(:build_report_exclusions)
      combined = patterns.join('|')
      expect(combined).to include('test\\.')
      expect(combined).to include('build\\.out')
      expect(combined).to_not include('test.+')  # unescaped '.' would let literal 'testX' match too
    end

    # A configured directory name must match as a real path segment, not merely appear
    # as a substring somewhere else in the path.
    context 'path-segment anchoring for configured directories' do
      it 'does not treat a configured test path as matching inside a longer path segment' do
        allow(configurator).to receive(:collection_paths_test).and_return(['test'])
        reportinator = build_reportinator({})
        regex = Regexp.union(reportinator.send(:build_report_exclusions).map { |p| Regexp.new(p) })
        expect('latest/test_bar.c').to_not match(regex)
        expect('contest_results/test_bar.c').to_not match(regex)
      end

      it 'still excludes a legitimate test file under the configured test path' do
        allow(configurator).to receive(:collection_paths_test).and_return(['test'])
        reportinator = build_reportinator({})
        regex = Regexp.union(reportinator.send(:build_report_exclusions).map { |p| Regexp.new(p) })
        expect('test/test_foo.c').to match(regex)
        expect('test/sub/test_foo.c').to match(regex)
      end

      it 'does not treat a configured build_root as matching inside a longer path segment' do
        allow(configurator).to receive(:project_build_root).and_return('build')
        reportinator = build_reportinator({})
        regex = Regexp.new(reportinator.send(:build_report_exclusions).last)
        expect('unbuild/thing/foo.c').to_not match(regex)
        expect('build/thing/foo.c').to match(regex)
      end

      it 'does not treat a configured support path as matching inside a longer path segment' do
        allow(configurator).to receive(:collection_paths_support).and_return(['test/support'])
        reportinator = build_reportinator({})
        support_pattern = reportinator.send(:build_report_exclusions).find { |p| p.include?('support') }
        regex = Regexp.new(support_pattern)
        expect('old_test/support/helper.c').to_not match(regex)
        expect('test/support/helper.c').to match(regex)
      end

      it 'excludes files under every configured test path when more than one is given' do
        allow(configurator).to receive(:collection_paths_test).and_return(['test', 'more_tests'])
        reportinator = build_reportinator({})
        regex = Regexp.union(reportinator.send(:build_report_exclusions).map { |p| Regexp.new(p) })
        expect('test/test_foo.c').to match(regex)
        expect('more_tests/test_bar.c').to match(regex)
      end

      it 'excludes files under build_root the same way whether or not it is configured with a leading "./"' do
        allow(configurator).to receive(:project_build_root).and_return('./build')
        reportinator = build_reportinator({})
        regex = Regexp.new(reportinator.send(:build_report_exclusions).last)
        expect('build/thing/foo.c').to match(regex)
      end
    end

    # The file's own basename, not merely an earlier path segment, must start with
    # test_prefix.
    context 'basename-only test_prefix matching' do
      it "does not match a file whose own basename does not start with test_prefix, even under a test_prefix-named subdirectory" do
        allow(configurator).to receive(:collection_paths_test).and_return(['test'])
        reportinator = build_reportinator({})
        regex = Regexp.new(reportinator.send(:build_report_exclusions).first)
        expect('test/test_helpers/utility.c').to_not match(regex)
        expect('test/sub/test_only_dir/notatest.c').to_not match(regex)
      end

      it 'still matches a genuine test file nested under an intermediate directory' do
        allow(configurator).to receive(:collection_paths_test).and_return(['test'])
        reportinator = build_reportinator({})
        regex = Regexp.new(reportinator.send(:build_report_exclusions).first)
        expect('test/test_helpers/test_utility.c').to match(regex)
      end
    end

    # #1476 -- With sources beside the project, gcovr's root climbs above it, and gcovr matches
    # these patterns against paths relative to the working directory, so they begin with `../`.
    context 'paths outside the project directory' do
      # gcovr applies each --exclude with Python's re.match, which anchors at the start of
      # the path, so these match the same way rather than anywhere within it.
      def gcovr_excludes(reportinator)
        return Regexp.union( reportinator.send(:build_report_exclusions).map { |p| Regexp.new( "\\A(?:#{p})" ) } )
      end

      it 'excludes test files under a test path beside the project' do
        allow(configurator).to receive(:collection_paths_test).and_return(['../shared/test'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('../shared/test/test_x.c').to match(regex)
        expect('../shared/test/sub/test_x.c').to match(regex)
      end

      it 'reads the dots of a `..` test path literally, not as any character' do
        allow(configurator).to receive(:collection_paths_test).and_return(['../shared/test'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('xy/shared/test/test_x.c').to_not match(regex)
      end

      it 'keeps a source beside the project whose path merely contains a test path name' do
        allow(configurator).to receive(:collection_paths_test).and_return(['test'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('../latest/src/test_x.c').to_not match(regex)
        expect('../shared/src/calc.c').to_not match(regex)
      end

      it 'excludes test files in a project test path as seen from a sibling working directory' do
        allow(configurator).to receive(:collection_paths_test).and_return(['test'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('../app/test/test_x.c').to match(regex)
      end

      it 'excludes support files under a support path beside the project' do
        allow(configurator).to receive(:collection_paths_support).and_return(['../shared/support'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('../shared/support/helper.c').to match(regex)
        expect('../shared/supportive/helper.c').to_not match(regex)
      end

      it 'reads the dots of a `..` support path literally, not as any character' do
        allow(configurator).to receive(:collection_paths_support).and_return(['../shared/support'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('xy/shared/support/helper.c').to_not match(regex)
      end

      it 'excludes support files in a project support path as seen from a sibling working directory' do
        allow(configurator).to receive(:collection_paths_support).and_return(['test/support'])
        reportinator = build_reportinator({})
        regex = gcovr_excludes(reportinator)
        expect('../app/test/support/helper.c').to match(regex)
      end
    end

    it 'alternates every configured source extension, not just the first' do
      allow(configurator).to receive(:extension_source).and_return(['.c', '.cpp'])
      allow(configurator).to receive(:collection_paths_support).and_return(['support'])
      reportinator = build_reportinator({})
      support_pattern = reportinator.send(:build_report_exclusions).find { |p| p.include?('support') }
      regex = Regexp.new(support_pattern)
      expect('support/helper.c').to match(regex)
      expect('support/helper.cpp').to match(regex)
      expect('support/helper.h').to_not match(regex)
    end
  end

  describe '#gcovr_exec_exception?' do
    let(:reportinator) { build_reportinator({}) }

    LINE_AND_CONDITION_STDERR = "(ERROR) Failed minimum line coverage (got 76.7%, minimum 100.0%)\n" +
                                "(ERROR) Failed minimum condition coverage (got 92.9%, minimum 100.0%)\n"

    # GH #1366: a run failing line and condition coverage reported the line message twice
    it 'raises one error carrying every violated threshold, each with its own gcovr message' do
      opts = { fail_under_line: 100, fail_under_decision: 100 }
      # exit code 10 = bit 2 (line) | bit 8 (condition or decision)
      expect {
        reportinator.send(:gcovr_exec_exception?, opts, 10, true, { stderr: LINE_AND_CONDITION_STDERR })
      }.to raise_error(GcovrThresholdError) { |ex|
        expect(ex.violations).to eq( [
          'Gcovr ⏩️ Failed minimum line coverage (got 76.7%, minimum 100.0%)',
          'Gcovr ⏩️ Failed minimum condition coverage (got 92.9%, minimum 100.0%)'
        ] )
      }
    end

    it 'logs (not raises) every violation once, clearing their bits, when boom is false' do
      opts = { fail_under_line: 100, fail_under_decision: 100 }
      expect(loginator).to receive(:log).with(/Failed minimum line coverage/, Verbosity::COMPLAIN).once
      expect(loginator).to receive(:log).with(/Failed minimum condition coverage/, Verbosity::COMPLAIN).once
      # Both bits are explained by the two configured thresholds, leaving no unexplained problem
      expect(
        reportinator.send(:gcovr_exec_exception?, opts, 10, false, { stderr: LINE_AND_CONDITION_STDERR })
      ).to eq(false)
    end

    it 'still reports true when boom is false but the exit code has an unexplained bit left over' do
      opts = { fail_under_line: 90 }
      expect(loginator).to receive(:log).with(/Line coverage/, Verbosity::COMPLAIN)
      # bit 32 has no corresponding :fail_under_* option, so it's never cleared/explained.
      expect(
        reportinator.send(:gcovr_exec_exception?, opts, 2 | 32, false, { stderr: '' })
      ).to eq(true)
    end

    it 'returns false for a plain zero exit code' do
      expect( reportinator.send(:gcovr_exec_exception?, {}, 0, true, { stderr: '' }) ).to eq(false)
    end
  end

  describe '#args_builder_cobertura' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string when Cobertura is not an enabled report type' do
      expect( reportinator.send(:args_builder_cobertura, { gcov_reports: ['HtmlBasic'] }) ).to eq('')
    end

    it 'uses the default artifact filename when none is configured' do
      args = reportinator.send(:args_builder_cobertura, { gcov_reports: ['Cobertura'] })
      expect(args).to include(GCOV_GCOVR_ARTIFACTS_FILE_COBERTURA)
    end

    it 'joins a custom filename under the gcovr artifacts path' do
      args = reportinator.send(:args_builder_cobertura, { gcov_reports: ['Cobertura'], cobertura_artifact_filename: 'Custom.xml' })
      expect(args).to include(File.join(GCOV_GCOVR_ARTIFACTS_PATH, 'Custom.xml'))
    end

    it 'includes --xml-pretty only when cobertura_pretty is set and no config file is in use' do
      with_pretty = { gcov_reports: ['Cobertura'], cobertura_pretty: true }
      expect( reportinator.send(:args_builder_cobertura, with_pretty) ).to include('--xml-pretty')

      with_pretty_and_config = with_pretty.merge(config_file: 'gcovr.cfg')
      expect( reportinator.send(:args_builder_cobertura, with_pretty_and_config) ).to_not include('--xml-pretty')
    end

    it 'adds --output only when use_output_option is true' do
      gcovr_opts = { gcov_reports: ['Cobertura'] }
      expect( reportinator.send(:args_builder_cobertura, gcovr_opts, true) ).to include('--output')
      expect( reportinator.send(:args_builder_cobertura, gcovr_opts, false) ).to_not include('--output')
    end
  end

  describe '#args_builder_sonarqube' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string when SonarQube is not enabled, and the default filename when it is' do
      expect( reportinator.send(:args_builder_sonarqube, { gcov_reports: [] }) ).to eq('')
      args = reportinator.send(:args_builder_sonarqube, { gcov_reports: ['SonarQube'] })
      expect(args).to include(GCOV_GCOVR_ARTIFACTS_FILE_SONARQUBE)
    end

    it 'joins a custom filename under the gcovr artifacts path' do
      args = reportinator.send(:args_builder_sonarqube, { gcov_reports: ['SonarQube'], sonarqube_artifact_filename: 'Custom.xml' })
      expect(args).to include(File.join(GCOV_GCOVR_ARTIFACTS_PATH, 'Custom.xml'))
    end
  end

  describe '#args_builder_json' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string when JSON is not enabled, and the default filename when it is' do
      expect( reportinator.send(:args_builder_json, { gcov_reports: [] }) ).to eq('')
      args = reportinator.send(:args_builder_json, { gcov_reports: ['JSON'] })
      expect(args).to include(GCOV_GCOVR_ARTIFACTS_FILE_JSON)
    end

    it 'includes --json-pretty only when json_pretty is set and no config file is in use' do
      with_pretty = { gcov_reports: ['JSON'], json_pretty: true }
      expect( reportinator.send(:args_builder_json, with_pretty) ).to include('--json-pretty')

      with_pretty_and_config = with_pretty.merge(config_file: 'gcovr.cfg')
      expect( reportinator.send(:args_builder_json, with_pretty_and_config) ).to_not include('--json-pretty')
    end
  end

  describe '#args_builder_jacoco' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string when JaCoCo is not an enabled report type' do
      expect( reportinator.send(:args_builder_jacoco, { gcov_reports: ['HtmlBasic'] }) ).to eq('')
    end

    it 'writes the default artifact, quoted, when no filename is configured' do
      args = reportinator.send(:args_builder_jacoco, { gcov_reports: ['JaCoCo'] })
      expect(args).to include( "--jacoco \"#{GCOV_GCOVR_ARTIFACTS_FILE_JACOCO}\"" )
    end

    it 'joins a custom filename under the gcovr artifacts path' do
      args = reportinator.send(:args_builder_jacoco, { gcov_reports: ['JaCoCo'], jacoco_artifact_filename: 'Custom.xml' })
      expect(args).to include( File.join(GCOV_GCOVR_ARTIFACTS_PATH, 'Custom.xml') )
    end

    it 'includes --jacoco-pretty only when jacoco_pretty is set and no config file is in use' do
      with_pretty = { gcov_reports: ['JaCoCo'], jacoco_pretty: true }
      expect( reportinator.send(:args_builder_jacoco, with_pretty) ).to include('--jacoco-pretty')

      with_pretty_and_config = with_pretty.merge(config_file: 'gcovr.cfg')
      expect( reportinator.send(:args_builder_jacoco, with_pretty_and_config) ).to_not include('--jacoco-pretty')
    end
  end

  describe '#args_builder_lcov' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string when lcov is not an enabled report type' do
      expect( reportinator.send(:args_builder_lcov, { gcov_reports: ['HtmlBasic'] }) ).to eq('')
    end

    it 'writes the default artifact, quoted, when no filename is configured' do
      args = reportinator.send(:args_builder_lcov, { gcov_reports: ['lcov'] })
      expect(args).to include( "--lcov \"#{GCOV_GCOVR_ARTIFACTS_FILE_LCOV}\"" )
    end

    it 'joins a custom filename under the gcovr artifacts path' do
      args = reportinator.send(:args_builder_lcov, { gcov_reports: ['lcov'], lcov_artifact_filename: 'Custom.info' })
      expect(args).to include( File.join(GCOV_GCOVR_ARTIFACTS_PATH, 'Custom.info') )
    end

    it 'passes a quoted comment and test name' do
      args = reportinator.send(:args_builder_lcov, { gcov_reports: ['lcov'], lcov_comment: 'Nightly run', lcov_test_name: 'unit_tests' })
      expect(args).to include( '--lcov-comment "Nightly run"' )
      expect(args).to include( '--lcov-test-name "unit_tests"' )
    end

    it 'withholds the comment and test name when a config file is in use' do
      args = reportinator.send(:args_builder_lcov,
        { gcov_reports: ['lcov'], config_file: 'gcovr.cfg', lcov_comment: 'Nightly run', lcov_test_name: 'unit_tests' }
      )
      expect(args).to_not include('--lcov-comment')
      expect(args).to_not include('--lcov-test-name')
      expect(args).to include('--lcov ')
    end
  end

  describe '#args_builder_html' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string when neither HTML report type is enabled' do
      expect( reportinator.send(:args_builder_html, { gcov_reports: [] }) ).to eq('')
    end

    it 'is enabled by either HtmlBasic or HtmlDetailed' do
      expect( reportinator.send(:args_builder_html, { gcov_reports: ['HtmlBasic'] }) ).to include('--html ')
      expect( reportinator.send(:args_builder_html, { gcov_reports: ['HtmlDetailed'] }) ).to include('--html ')
    end

    it 'adds --html-details via the HtmlDetailed report type' do
      args = reportinator.send(:args_builder_html, { gcov_reports: ['HtmlDetailed'] })
      expect(args).to include('--html-details')
    end

    it 'adds --html-details via the case-insensitive :gcov_html_report_type string, independent of report type' do
      args = reportinator.send(:args_builder_html, { gcov_reports: ['HtmlBasic'], gcov_html_report_type: 'Detailed' })
      expect(args).to include('--html-details')
    end

    it 'withholds title/absolute-paths/encoding/thresholds when a config file is in use' do
      gcovr_opts = {
        gcov_reports: ['HtmlBasic'], config_file: 'gcovr.cfg',
        html_title: 'T', html_absolute_paths: true, html_encoding: 'UTF-8',
        html_medium_threshold: 75, html_high_threshold: 90
      }
      args = reportinator.send(:args_builder_html, gcovr_opts)
      expect(args).to_not include('--html-title')
      expect(args).to_not include('--html-absolute-paths')
      expect(args).to_not include('--html-encoding')
      expect(args).to_not include('--html-medium-threshold')
      expect(args).to_not include('--html-high-threshold')
      expect(args).to include('--html ')
    end

    it 'joins a custom filename under the gcovr artifacts path' do
      args = reportinator.send(:args_builder_html, { gcov_reports: ['HtmlBasic'], html_artifact_filename: 'Custom.html' })
      expect(args).to include(File.join(GCOV_GCOVR_ARTIFACTS_PATH, 'Custom.html'))
    end
  end

  describe '#generate_reports_modern' do
    let(:reportinator) { build_reportinator({}) }

    it 'never invokes gcovr when no format contributed any arguments' do
      expect(reportinator).to_not receive(:run_gcovr)
      reportinator.send(:generate_reports_modern, { gcov_reports: [] }, '--root x ', false)
    end

    it 'invokes gcovr once when at least one format is enabled' do
      expect(reportinator).to receive(:run_gcovr).once
      reportinator.send(:generate_reports_modern, { gcov_reports: ['HtmlBasic'] }, '--root x ', false)
    end

    # gcovr 4.2 only honors --html as the last report argument, so every other format precedes it
    it 'places every report format\'s arguments ahead of the HTML arguments' do
      captured = nil
      allow(reportinator).to receive(:run_gcovr) { |_opts, args, _boom| captured = args }

      reportinator.send(:generate_reports_modern, { gcov_reports: %w[HtmlBasic Cobertura SonarQube JSON JaCoCo lcov] }, '--root x ', false)

      positions = ['--xml ', '--sonarqube ', '--json ', '--jacoco ', '--lcov ', '--html '].map { |flag| captured.index(flag) }
      expect( positions ).to eq( positions.sort )
      expect( captured.index('--html ') ).to eq( positions.max )
    end

    it 'logs one progress line naming each enabled report format' do
      allow(reportinator).to receive(:run_gcovr)
      allow(reportinator_obj).to receive(:generate_progress) { |msg| msg }

      reportinator.send(:generate_reports_modern, { gcov_reports: %w[HtmlBasic Cobertura SonarQube JSON JaCoCo lcov] }, '--root x ', false)

      ['Cobertura XML', 'SonarQube', 'JSON', 'JaCoCo XML', 'LCOV', 'HTML'].each do |name|
        expect(loginator).to have_received(:log).with( /Generating #{name} coverage report/, Verbosity::NORMAL, LogLabels::NOTICE )
      end
    end
  end

  describe '#generate_text_report' do
    let(:reportinator) { build_reportinator({}) }

    def text_args(gcovr_opts)
      captured = nil
      allow(reportinator).to receive(:run_gcovr) { |_opts, args, _boom| captured = args }
      reportinator.send(:generate_text_report, gcovr_opts, '', false)

      return captured
    end

    it 'writes to the default text artifact under the gcovr artifacts path' do
      expect( text_args( {} ) ).to include( File.join(GCOV_GCOVR_ARTIFACTS_PATH, GCOV_GCOVR_DEFAULT_TEXT_ARTIFACT_FILENAME) )
    end

    it 'joins a custom filename under the gcovr artifacts path' do
      expect( text_args( { text_artifact_filename: 'Custom.txt' } ) ).to include( File.join(GCOV_GCOVR_ARTIFACTS_PATH, 'Custom.txt') )
    end
  end

  describe '#generate_reports_legacy' do
    let(:reportinator) { build_reportinator({}) }

    it 'invokes gcovr separately for HTML and Cobertura, each only when its args are non-empty' do
      allow(reportinator).to receive(:args_builder_html).and_return('')
      allow(reportinator).to receive(:args_builder_cobertura).and_return('--xml x ')
      expect(reportinator).to receive(:run_gcovr).once
      reportinator.send(:generate_reports_legacy, { gcov_reports: [] }, '', false)
    end
  end

  describe '#collect_gcovr_opts' do
    let(:reportinator) { build_reportinator({}) }

    it 'forces :report_exclude to [] (not nil) when a config file is in use' do
      result = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { config_file: 'gcovr.cfg' } })
      expect(result[:report_exclude]).to eq([])
    end

    it 'prepends user-supplied :report_exclude ahead of the generated exclusions' do
      result = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { report_exclude: 'user-pattern' } })
      expect(result[:report_exclude].first).to eq('user-pattern')
      expect(result[:report_exclude].length).to be > 1
    end

    it 'accepts an Array for user-supplied :report_exclude without nesting it' do
      result = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { report_exclude: ['a', 'b'] } })
      expect(result[:report_exclude][0..1]).to eq(['a', 'b'])
    end

    # Confirmed directly (Docker, gcovr 8.6): --decisions has zero effect on GCC's own
    # condition/MC-DC data in either JSON or HTML output -- byte-identical Condition
    # content with and without it, only an additive, separate Decision column changes.
    # collect_gcovr_opts has nothing :mcdc-specific to do; :gcov_mcdc never appears on
    # its returned opts at all.
    it 'never sets :mcdc on the returned opts, regardless of :gcov_mcdc' do
      with_mcdc    = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: {}, gcov_mcdc: true })
      without_mcdc = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: {}, gcov_mcdc: false })
      expect(with_mcdc).to_not have_key(:mcdc)
      expect(without_mcdc).to_not have_key(:mcdc)
    end

    it 'places every user-supplied :report_exclude entry ahead of every generated exclusion, preserving order of both' do
      result = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { report_exclude: ['user-a', 'user-b'] } })
      generated = reportinator.send(:build_report_exclusions)
      expect(result[:report_exclude]).to eq(['user-a', 'user-b'] + generated)
    end

    it 'passes gcov_reports and gcov_html_report_type through onto the returned opts' do
      result = reportinator.send(
        :collect_gcovr_opts,
        { gcov_gcovr: {}, gcov_reports: ['html'], gcov_html_report_type: 'detailed' }
      )
      expect(result[:gcov_reports]).to eq(['html'])
      expect(result[:gcov_html_report_type]).to eq('detailed')
    end
  end

  # #1476 -- gcovr reports only files beneath --root, and from 8.9 stops outright on one outside it
  describe '#resolve_report_root' do
    let(:reportinator) { build_reportinator({}) }
    let(:resolve) { ->(root, sources) { reportinator.send(:resolve_report_root, root, sources) } }

    context 'with :auto' do
      it 'keeps `.` when every source lies within the project' do
        expect(resolve.(:auto, ['src', 'lib/core'])).to eq('.')
      end

      it 'keeps `.` when there are no sources' do
        expect(resolve.(:auto, [])).to eq('.')
        expect(resolve.(:auto, nil)).to eq('.')
      end

      it 'climbs to the directory holding a source beside the project' do
        expect(resolve.(:auto, ['src', '../shared/src'])).to eq('..')
      end

      it 'climbs as far as the farthest source and no farther' do
        expect(resolve.(:auto, ['src', '../../far/src'])).to eq('../..')
        expect(resolve.(:auto, ['../shared/a', '../shared/b'])).to eq('..')
      end

      it 'says where gcovr reports from when it climbs' do
        expect(loginator).to receive(:log).with(/:report_root ➡️ `:auto` chose '\.\.\/'.*relative to '\.\.\/'/, Verbosity::COMPLAIN, LogLabels::NOTICE)
        resolve.(:auto, ['../shared/src'])
      end

      it 'says nothing when it keeps `.`' do
        expect(loginator).to_not receive(:log).with(/:report_root/, any_args)
        resolve.(:auto, ['src'])
      end
    end

    it 'reads the string "auto", in any case and with surrounding space, as :auto' do
      expect(resolve.('auto', ['../shared/src'])).to eq('..')
      expect(resolve.(' AUTO ', ['../shared/src'])).to eq('..')
    end

    it 'reads a missing setting as :auto' do
      expect(resolve.(nil, ['../shared/src'])).to eq('..')
    end

    context 'with an explicit root' do
      it 'passes `.` through when it holds every source' do
        expect(resolve.('.', ['src', 'lib'])).to eq('.')
      end

      it 'passes a wider root through as written, rather than narrowing it' do
        expect(resolve.('../..', ['src'])).to eq('../..')
        expect(resolve.('..', ['src', '../shared/src'])).to eq('..')
      end

      it 'stops the build when a source lies outside it, naming the source and a root that holds it' do
        expect {
          resolve.('.', ['src', '../shared/src'])
        }.to raise_error(CeedlingException, /:report_root ➡️ '\.' leaves source directories outside it.*SOURCE DIRECTORIES OUTSIDE IT.*'\.\.\/shared\/src'.*:report_root to '\.\.', which holds every source directory/m)
      end

      it 'does not list sources the root holds' do
        expect {
          resolve.('.', ['src', '../shared/src'])
        }.to raise_error(CeedlingException) { |e| expect(e.message).to_not include("'src'") }
      end

      it 'offers removing the setting as a second option' do
        expect {
          resolve.('.', ['../shared/src'])
        }.to raise_error(CeedlingException, /OPTIONS:\n1\. Set .*\n2\. Remove :gcov ↳ :gcovr ↳ :report_root/)
      end

      it 'compares whole directories, so a sibling sharing a prefix lies outside' do
        expect {
          resolve.('../shared', ['../shared-src'])
        }.to raise_error(CeedlingException, /'\.\.\/shared-src'/)
      end

      it 'treats a Symbol other than :auto as a path' do
        expect(resolve.(:src, ['src/a'])).to eq('src')
      end
    end
  end

  describe '#collect_gcovr_opts report root' do
    let(:reportinator) { build_reportinator({}) }

    it 'resolves :auto from the project source paths' do
      result = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { report_root: :auto }, collection_paths_source: ['src', '../shared/src'] })
      expect(result[:report_root]).to eq('..')
    end

    it 'resolves the root even when a gcovr config file is in use, since --root is always passed' do
      result = reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { report_root: :auto, config_file: 'gcovr.cfg' }, collection_paths_source: ['../shared/src'] })
      expect(result[:report_root]).to eq('..')
    end

    it 'checks an explicit root even when a gcovr config file is in use' do
      expect {
        reportinator.send(:collect_gcovr_opts, { gcov_gcovr: { report_root: '.', config_file: 'gcovr.cfg' }, collection_paths_source: ['../shared/src'] })
      }.to raise_error(CeedlingException, /:report_root/)
    end

    it 'leaves the caller\'s :gcov_gcovr hash holding :auto' do
      gcovr = { report_root: :auto }
      reportinator.send(:collect_gcovr_opts, { gcov_gcovr: gcovr, collection_paths_source: ['../shared/src'] })
      expect(gcovr[:report_root]).to eq(:auto)
    end
  end

  describe '#generate_reports report root' do
    it 'hands gcovr the resolved root as its --root argument' do
      reportinator = build_reportinator({}, gcovr_version: ToolVersion.new(8, 9))
      expect(tool_executor).to receive(:build_command_line)
        .with(TOOLS_GCOV_GCOVR_REPORT, [], '..', anything, anything).and_return({})
      allow(tool_executor).to receive(:exec).and_return({ exit_code: 0, time: 0.1, stdout: '', stderr: '' })
      reportinator.generate_reports({ gcov_gcovr: { report_root: :auto }, gcov_reports: ['JSON'], collection_paths_source: ['../shared/src'] })
    end

    it 'never runs gcovr when an explicit root leaves a source outside' do
      reportinator = build_reportinator({}, gcovr_version: ToolVersion.new(8, 9))
      expect(tool_executor).to_not receive(:exec)
      expect {
        reportinator.generate_reports({ gcov_gcovr: { report_root: '.' }, gcov_reports: ['JSON'], collection_paths_source: ['../shared/src'] })
      }.to raise_error(CeedlingException, /:report_root/)
    end
  end

  describe '#run_gcovr' do
    let(:reportinator) { build_reportinator({}) }

    it 'sets @summary only when :print_summary is enabled' do
      allow(tool_executor).to receive(:build_command_line).and_return({})
      allow(tool_executor).to receive(:exec).and_return({ exit_code: 0, time: 0.1, stdout: "lines: 90.0% (9 out of 10)\n", stderr: '' })

      reportinator.send(:run_gcovr, { print_summary: true, report_root: '.', report_exclude: [] }, '', false)
      expect(reportinator.summary).to include('90.0%')
    end

    it 'leaves @summary untouched when :print_summary is disabled' do
      allow(tool_executor).to receive(:build_command_line).and_return({})
      allow(tool_executor).to receive(:exec).and_return({ exit_code: 0, time: 0.1, stdout: "lines: 90.0% (9 out of 10)\n", stderr: '' })

      reportinator.send(:run_gcovr, { print_summary: false, report_root: '.', report_exclude: [] }, '', false)
      expect(reportinator.summary).to eq('')
    end

    it 'raises when gcovr_exec_exception? says the failure is real (its own CeedlingException, not the original ShellException)' do
      allow(tool_executor).to receive(:build_command_line).and_return({})
      shell_result = { exit_code: 2, time: 0.1, output: '', stdout: '', stderr: '' }
      allow(tool_executor).to receive(:exec)
        .and_raise(ShellException.new(name: 'gcovr', message: 'failed', shell_result: shell_result))

      # gcovr_exec_exception? itself raises (boom: true) before run_gcovr's own `raise(exception)`
      # line is ever reached -- the surfaced error is its CeedlingException, describing which
      # threshold failed, not a re-raise of the original ShellException.
      expect {
        reportinator.send(:run_gcovr, { fail_under_line: 90, report_root: '.', report_exclude: [] }, '', true)
      }.to raise_error(CeedlingException, /Line coverage/)
    end

    it 'swallows the ShellException and returns its shell_result when gcovr_exec_exception? says the exit code is fine' do
      allow(tool_executor).to receive(:build_command_line).and_return({})
      shell_result = { exit_code: 0, time: 0.1, output: '', stdout: '', stderr: '' }
      allow(tool_executor).to receive(:exec)
        .and_raise(ShellException.new(name: 'gcovr', message: 'failed', shell_result: shell_result))

      result = reportinator.send(:run_gcovr, { report_root: '.', report_exclude: [] }, '', true)
      expect(result).to eq(shell_result)
    end
  end

  describe '#extract_gcovr_summary' do
    let(:reportinator) { build_reportinator({}) }

    it 'returns an empty string for nil or empty output' do
      expect( reportinator.send(:extract_gcovr_summary, nil) ).to eq('')
      expect( reportinator.send(:extract_gcovr_summary, '') ).to eq('')
    end

    it 'returns an empty string when no line contains a percent sign' do
      expect( reportinator.send(:extract_gcovr_summary, "no percentages here\n") ).to eq('')
    end

    it 'extracts a single contiguous block of percent-containing lines' do
      output = "some header\nlines: 90.0% (9 out of 10)\nbranches: 80.0% (8 out of 10)\nfooter\n"
      result = reportinator.send(:extract_gcovr_summary, output)
      expect(result).to eq("lines: 90.0% (9 out of 10)\nbranches: 80.0% (8 out of 10)\n")
    end

    it 'returns only the last block when multiple separate percent blocks exist' do
      output = "lines: 10.0% (old)\n\nlines: 90.0% (9 out of 10)\nbranches: 80.0% (8 out of 10)\n"
      result = reportinator.send(:extract_gcovr_summary, output)
      expect(result).to eq("lines: 90.0% (9 out of 10)\nbranches: 80.0% (8 out of 10)\n")
      expect(result).to_not include('10.0%')
    end

    it 'does not underflow when the matching block reaches the very first line' do
      output = "lines: 90.0% (9 out of 10)\nbranches: 80.0% (8 out of 10)\n"
      result = reportinator.send(:extract_gcovr_summary, output)
      expect(result).to eq(output)
    end
  end

  describe '#generate_reports' do
    it 'dispatches to generate_reports_modern for gcovr >= 4.2' do
      reportinator = build_reportinator({}, gcovr_version: ToolVersion.new(8, 3))
      expect(reportinator).to receive(:generate_reports_modern)
      expect(reportinator).to_not receive(:generate_reports_legacy)
      reportinator.generate_reports({ gcov_gcovr: {}, gcov_reports: [] })
    end

    it 'dispatches to generate_reports_legacy below gcovr 4.2' do
      reportinator = build_reportinator({}, gcovr_version: ToolVersion.new(4, 1))
      expect(reportinator).to receive(:generate_reports_legacy)
      expect(reportinator).to_not receive(:generate_reports_modern)
      reportinator.generate_reports({ gcov_gcovr: {}, gcov_reports: [] })
    end

    it 'skips the text report when Text is not an enabled report type' do
      reportinator = build_reportinator({}, gcovr_version: ToolVersion.new(8, 3))
      allow(reportinator).to receive(:generate_reports_modern)
      expect(reportinator).to_not receive(:generate_text_report)
      reportinator.generate_reports({ gcov_gcovr: {}, gcov_reports: ['HtmlBasic'] })
    end

    it 'invokes the text report when Text is an enabled report type' do
      reportinator = build_reportinator({}, gcovr_version: ToolVersion.new(8, 3))
      allow(reportinator).to receive(:generate_reports_modern)
      expect(reportinator).to receive(:generate_text_report)
      reportinator.generate_reports({ gcov_gcovr: {}, gcov_reports: ['Text'] })
    end
  end
end
