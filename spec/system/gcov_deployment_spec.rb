# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'
require_relative 'support/gcov_common_test_cases'
require_relative 'support/gcov_partials_test_cases'

ceedling_system_tests do
  describe "Gcov" do
    include CommonSystemTestCases
    include GcovCommonTestCases
    include GcovPartialsTestCases

    # Coverage instrumentation alongside exact line- and branch-count
    # assertions. See the shared context for why opting out is mandatory --
    # :test flags reach the :gcov context whether or not that was intended.
    include_context "cannot be sanitized"
    before :all do
      determine_reports_to_test
      @c = SystemContext.new
      @c.deploy_gem
    end

    after :all do
      @c.done!
    end

    before { @proj_name = unique_proj_name("gcov") }

    describe "Operations without a report" do
      include_context "requires gcov"

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :project_with_gcov_enabled_test_all_does_not_require_gcovr
      test_case :project_with_gcov_compile_error
      test_case :help_tasks_include_gcov
    end

    describe "Basic operations" do
      include_context "requires gcovr"

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :project_with_gcov_success
      test_case :project_with_gcov_fail
      test_case :gcov_console_report_with_system_header
      test_case :gcov_console_report_with_partial
      # TODO: Restore these tests when the :abort_on_uncovered option is restored in the Gcov plugin
      # test_case :project_with_gcov_fail_because_of_uncovered_files
      # test_case :project_with_gcov_success_because_of_ignore_uncovered_list
      # test_case :project_with_gcov_success_because_of_ignore_uncovered_list_with_globs
      test_case :project_with_gcov_untested_sources_ignore
      test_case :project_with_gcov_untested_sources_list
      test_case :project_with_gcov_untested_sources_compile_failure
      test_case :project_with_gcov_untested_sources_standalone_task
      test_case :project_with_gcov_untested_sources_compiled_with_matched_defines
      test_case :project_with_gcov_untested_sources_sharing_a_name
      test_case :create_html_report
      test_case :create_html_report_with_gcovr_custom_args
      test_case :create_html_report_100_coverage_excluding_crashing_test_case
    end

    # Version-gated gcov features, each in its own group so one unavailable tool version
    # skips only the cases that actually need it.
    describe "Decision coverage thresholds" do
      # :fail_under_decision passes --fail-under-decision to gcovr, which rejects it
      # outright before 7.0. The plugin gates the option and breaks the build by design on
      # an older gcovr, so this asserts a successful build only where the option exists.
      include_context "requires gcovr", [7, 0]

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :project_with_gcov_fail_under_decision
    end

    describe "JaCoCo and LCOV reports" do
      # gcovr gained JaCoCo XML and LCOV output in 7.0. The plugin stops the build when either
      # report is configured against an older gcovr, so these assert generation only where it exists.
      include_context "requires gcovr", [7, 0]

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :create_gcovr_jacoco_report
      test_case :create_gcovr_lcov_report
    end

    describe "Function merge mode" do
      # Ceedling injects --merge-mode-functions, which gcovr gained in 6.0. Below that the
      # plugin omits the flag silently rather than breaking the build, so these cases would
      # pass on an older gcovr while proving nothing about the behavior they name.
      include_context "requires gcovr", [6, 0]

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :create_html_report_with_gcovr_config_file_overrides_default
      test_case :gcovr_merge_mode_functions_reaches_the_command_line
    end

    describe "Modified condition/decision coverage" do
      # Gated on both tools, each raising on its own account: gcovr reports MC/DC from 8.0,
      # GCC emits it from 14.0. Most toolchains satisfy neither, which is why this skips far
      # more often than it runs.
      include_context "requires gcovr", [8, 0]
      include_context "requires gcc", [14, 0]

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :project_with_gcov_mcdc_coverage
    end

    describe "Coverage reporting with Partials" do
      include_context "requires gcovr"

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :gcov_partials_coverage_blank_lines_in_function_body
      test_case :gcov_partials_coverage_decorators_on_own_lines
      test_case :gcov_partials_coverage_macro_hidden_static
      test_case :gcov_partials_coverage_function_scope_static_promotion
      test_case :gcov_partials_coverage_promoted_type
      test_case :gcov_partials_coverage_skipped_lines
      test_case :gcov_partials_coverage_same_named_modules
    end

    describe "Backtrace with GDB" do
      include_context "requires gdb"
      include_context "requires gcovr"

      before do
        @c.with_context do
          @c.ceedling_appcmd_exec("new --local #{@proj_name}")
        end
      end

      test_case :create_html_report_from_crashing_test_with_backtrace_enabled
      test_case :create_html_report_with_zero_coverage_after_crashing_test_and_backtrace
    end


    describe "Command: `ceedling example temp_sensor`" do
      describe "temp_sensor" do
        include_context "requires gcovr"

        before do
          @c.with_context do
            # Remove any previous temp_sensor directory to prevent stale build
            # artifacts (especially .gcda files) from polluting subsequent tests.
            # `ceedling example` only restores src/test/mixin/project.yml and
            # leaves build/ intact, so recompiling with different defines (e.g.
            # UNITY_USE_COMMAND_LINE_ARGS added by --test-case) produces .gcno
            # files whose checksums no longer match the stale .gcda files.
            # On macOS/Clang the gcov runtime aborts on checksum mismatch rather
            # than resetting, crashing the test executable before Unity can print
            # its statistics line.
            FileUtils.rm_rf('temp_sensor')
            output = @c.ceedling_appcmd_exec("example temp_sensor")
            expect(output).to match(/created/)
          end
        end

        it "should be testable" do
          @c.with_context do
            Dir.chdir "temp_sensor" do
              @output = @c.ceedling_build_exec("gcov:all --mixin=add_gcov")
              # Validate full test suite results
              expect(@output).to match(/TESTED:\s+86/)
              expect(@output).to match(/PASSED:\s+86/)

              # Incomplete (i.e. spot check) coverage reporting validation
              expect(@output).to match(/AdcConductor\.c \| Lines executed:/i)
              expect(@output).to match(/AdcHardware\.c \| Lines executed:/i)
              expect(@output).to match(/AdcModel\.c \| Lines executed:/i)
              expect(@output).to match(/Executor\.c \| Lines executed:/i)
              expect(@output).to match(/Main\.c \| Lines executed:/i)
              expect(@output).to match(/Model\.c \| Lines executed:/i)

              expect(File.exist?('build/artifacts/gcov/gcovr/GcovCoverageResults.html')).to eq true
            end
          end
        end

        it "should be able to test a single module (it should INHERIT file-specific flags)" do
          @c.with_context do
            Dir.chdir "temp_sensor" do
              @output = @c.ceedling_build_exec("gcov:TemperatureCalculator --mixin=add_gcov")
              expect(@output).to match(/TESTED:\s+2/)
              expect(@output).to match(/PASSED:\s+2/)

              expect(@output).to match(/TemperatureCalculator\.c \| Lines executed:/i)
            end
          end
        end

        it "should be able to test multiple files matching a pattern" do
          @c.with_context do
            Dir.chdir "temp_sensor" do
              @output = @c.ceedling_build_exec("gcov:pattern[Temp] --mixin=add_gcov")
              expect(@output).to match(/TESTED:\s+6/)
              expect(@output).to match(/PASSED:\s+6/)

              expect(@output).to match(/TemperatureCalculator\.c \| Lines executed:/i)
              expect(@output).to match(/TemperatureFilter\.c \| Lines executed:/i)
            end
          end
        end

        it "should be able to test all files matching in a path" do
          @c.with_context do
            Dir.chdir "temp_sensor" do
              @output = @c.ceedling_build_exec("gcov:path[adc] --mixin=add_gcov")
              expect(@output).to match(/TESTED:\s+24/)
              expect(@output).to match(/PASSED:\s+24/)

              expect(@output).to match(/AdcConductor\.c \| Lines executed:/i)
              expect(@output).to match(/AdcHardware\.c \| Lines executed:/i)
              expect(@output).to match(/AdcModel\.c \| Lines executed:/i)
              expect(@output).to match(/AdcPlatformStandin\.out/i)
            end
          end
        end

        it "should be able to test specific test cases in a file" do
          @c.with_context do
            Dir.chdir "temp_sensor" do
              @output = @c.ceedling_build_exec('gcov:path[adc] --mixin=add_gcov --test-case="RunShouldNot"')
              expect(@output).to match(/TESTED:\s+2/)
              expect(@output).to match(/PASSED:\s+2/)

              expect(@output).to match(/AdcConductor\.c \| Lines executed:/i)
              expect(@output).to match(/AdcHardware\.c \| Lines executed:/i)
              expect(@output).to match(/AdcModel\.c \| Lines executed:/i)
            end
          end
        end

      end
    end
  end
end
