# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'reportgenerator_reportinator'
require 'gcovr_reportinator'

directory(GCOV_BUILD_OUTPUT_PATH)
directory(GCOV_RESULTS_PATH)
directory(GCOV_ARTIFACTS_PATH)
directory(GCOV_DEPENDENCIES_PATH)

CLEAN.include( FilePathUtils.glob( GCOV_BUILD_OUTPUT_PATH, '*' ) )
CLEAN.include( FilePathUtils.glob( GCOV_RESULTS_PATH, '*' ) )
CLEAN.include( FilePathUtils.glob( GCOV_ARTIFACTS_PATH, '**/*' ) )
CLEAN.include( FilePathUtils.glob( GCOV_DEPENDENCIES_PATH, '*' ) )

CLOBBER.include( FilePathUtils.glob( GCOV_BUILD_PATH, '**/*' ) )

task directories: [GCOV_BUILD_OUTPUT_PATH, GCOV_RESULTS_PATH, GCOV_DEPENDENCIES_PATH, GCOV_ARTIFACTS_PATH]

namespace GCOV_SYM do

  desc 'Run code coverage for all tests'
  task all: [:prepare] do
    # Run tests with coverage
    @ceedling[:test_invoker].setup_and_invoke( tests:COLLECTION_ALL_TESTS, context:GCOV_SYM, options:[:partial_originals] )

    # Optionally compile untested sources with coverage for complete source coverage results in the final report.
    # This comes after the tests because it depends on the accrued knowledge of which source files have associated tests.
    # From that knowledge we can filter all source files to compile with coverage only those without tests.
    # Untested source files will appear in the final coverage results with 0% coverage.
    # Because of how tests are executed and test suite results reported, the compilation happens after the former
    # but before the latter.
    @ceedling[:gcov].process_untested_sources( sources:COLLECTION_ALL_SOURCE )
  end

  desc 'Run single test w/ coverage ([*] test or source file name, with optional path).'
  task :* do
    message = "Oops! '#{GCOV_ROOT_NAME}:*' isn't a real task. " \
              "Use a real test or source file name in place of the wildcard, " \
              "adding as much of its path as needed to identify one file among any same-named tests.\n" \
              "Example: `ceedling #{GCOV_ROOT_NAME}:foo.c` or `ceedling #{GCOV_ROOT_NAME}:unit/foo.c`"

    @ceedling[:loginator].log( message, Verbosity::ERRORS )
  end

  desc 'Run tests by matching regular expression pattern.'
  task :pattern, [:regex] => [:prepare] do |_t, args|
    matches = []

    # Compile the user's pattern once rather than once per test in the collection
    pattern = Regexp.new( args.regex )

    COLLECTION_ALL_TESTS.each do |test|
      matches << test if test.match?( pattern )
    end

    if !matches.empty?
      @ceedling[:test_invoker].setup_and_invoke( tests:matches, context:GCOV_SYM, options:[:partial_originals] )
    else
      @ceedling[:loginator].log("\nFound no tests matching pattern /#{args.regex}/.")
    end
  end

  desc 'Run tests whose test path contains [dir] or [dir] substring.'
  task :path, [:dir] => [:prepare] do |_t, args|
    matches = []

    COLLECTION_ALL_TESTS.each do |test|
      matches << test if File.dirname(test).include?(args.dir.tr('\\', '/'))
    end

    if !matches.empty?
      @ceedling[:test_invoker].setup_and_invoke( tests:matches, context:GCOV_SYM, options:[:partial_originals] )
    else
      @ceedling[:loginator].log( 'Found no tests including the given path or path component', Verbosity::ERRORS )
    end
  end

  # Use a rule to increase efficiency for large projects
  rule(/^#{GCOV_TASK_ROOT}\S+$/ => [ # gcov test tasks by regex
     proc do |task_name|
        # Any directory typed ahead of the name is kept. See TestTaskName.
        test = TestTaskName.test_name( task_name, root: GCOV_TASK_ROOT )

        # Provide the filepath for the target test task back to the Rake task
        @ceedling[:file_finder].find_test_file_from_name( test )
     end
   ]) do |test|
    @ceedling[:rake_wrapper][:prepare].invoke
    @ceedling[:test_invoker].setup_and_invoke( tests:[test.source], context:GCOV_SYM, options:[:partial_originals] )
  end
end

# If gcov config enables dedicated report generation task, create the task
if not @ceedling[GCOV_SYM].automatic_reporting_enabled?
namespace GCOV_REPORT_NAMESPACE_SYM do

  desc "Generate reports from coverage results (Note: a #{GCOV_SYM}: task must be executed first)"
  task GCOV_SYM do
    @ceedling[:gcov].generate_coverage_reports()
  end

end
end

# Only defined when :untested_sources is ':compile' — lets a user iterate on getting
# untested-source coverage compilation working (symbols/flags/platform stand-ins, per
# the setup docs) without paying for or triggering a full gcov: test suite run each time.
if @ceedling[GCOV_SYM].untested_sources_compile_enabled?
namespace GCOV_SYM do

  desc 'Compile all untested source files with coverage'
  task :untested_sources => [:prepare] do
    # :sources_only populates the tested-sources mapping (which sources each test
    # references) without compiling, linking, or executing any test.
    @ceedling[:test_invoker].setup_and_invoke(
      tests: COLLECTION_ALL_TESTS,
      context: GCOV_SYM,
      options: [:sources_only, :partial_originals]
    )
    @ceedling[:gcov].process_untested_sources( sources: COLLECTION_ALL_SOURCE, guidance: false )
  end

end
end

