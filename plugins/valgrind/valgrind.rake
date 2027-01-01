# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

##
## This Rakefile plugin runs test executables under Valgrind via the test
## fixture plugin hook. It calls the test invoker directly (same as gcov.rake)
## to avoid marking test: tasks as invoked.
##

# The plugin's own build context, kept apart from test builds
CLEAN.include( FilePathUtils.glob( VALGRIND_BUILD_PATH, BUILD_OUT_DIR, '*' ) )
CLEAN.include( FilePathUtils.glob( VALGRIND_BUILD_PATH, BUILD_RESULTS_DIR, '*' ) )
CLEAN.include( FilePathUtils.glob( VALGRIND_BUILD_PATH, BUILD_DEPENDENCIES_DIR, '*' ) )
CLEAN.include( FilePathUtils.glob( VALGRIND_ARTIFACTS_PATH, '**/*' ) )

CLOBBER.include( FilePathUtils.glob( VALGRIND_BUILD_PATH, '**/*' ) )

# Declares the artifacts path as a Rake directory task so the `directories`
# prerequisite below can actually resolve it. Without this the prerequisite only
# resolved because the directory already happened to exist on disk.
directory(VALGRIND_ARTIFACTS_PATH)

task directories: [VALGRIND_ARTIFACTS_PATH]

# Every valgrind: task depends on this. It is the one place the Valgrind executable
# and the host platform are checked, so a build that never runs a valgrind: task
# never requires Valgrind to be installed. See Valgrind#validate_environment!.
task :valgrind_deps do
  @ceedling[VALGRIND_SYM].validate_environment!
end

task :valgrind => [:prepare, :valgrind_deps] do
  Rake.application['valgrind:all'].invoke
end

namespace VALGRIND_SYM do

  desc "Run all unit tests under Valgrind (also just 'valgrind' works)."
  task :all => [:prepare, :valgrind_deps] do
    @ceedling[:test_invoker].setup_and_invoke(
      tests: COLLECTION_ALL_TESTS,
      context: VALGRIND_SYM,
      options: []
    )
  end

  desc "Run single Valgrind test ([*] test or source file name, with optional path)."
  task :* do
    message = "Oops! '#{VALGRIND_ROOT_NAME}:*' isn't a real task. " +
              "Use a real test or source file name in place of the wildcard, " +
              "adding as much of its path as needed to identify one file among any same-named tests.\n" +
              "Example: `ceedling #{VALGRIND_ROOT_NAME}:foo.c` or `ceedling #{VALGRIND_ROOT_NAME}:unit/foo.c`"
    @ceedling[:loginator].log( message, Verbosity::ERRORS )
  end

  desc "Run Valgrind tests by matching regular expression pattern."
  task :pattern, [:regex] => [:prepare, :valgrind_deps] do |_t, args|
    matches = []
    # Compile the user's pattern once rather than once per test in the collection
    pattern = Regexp.new( args.regex )
    COLLECTION_ALL_TESTS.each { |test| matches << test if test.match?( pattern ) }
    if !matches.empty?
      @ceedling[:test_invoker].setup_and_invoke(
        tests: matches,
        context: VALGRIND_SYM,
        options: []
      )
    else
      @ceedling[:loginator].log( "Found no tests matching pattern /#{args.regex}/", Verbosity::ERRORS )
    end
  end

  desc "Run Valgrind tests whose test path contains [dir] or [dir] substring."
  task :path, [:dir] => [:prepare, :valgrind_deps] do |_t, args|
    matches = []
    COLLECTION_ALL_TESTS.each { |test| matches << test if File.dirname(test).include?(args.dir.tr('\\', '/')) }
    if !matches.empty?
      @ceedling[:test_invoker].setup_and_invoke(
        tests: matches,
        context: VALGRIND_SYM,
        options: []
      )
    else
      @ceedling[:loginator].log( "Found no tests including the given path or path component", Verbosity::ERRORS )
    end
  end

end

# Use a rule to handle dynamic per-file tasks: valgrind:foo → build and run foo under Valgrind
rule(/^#{VALGRIND_TASK_ROOT}\S+$/ => [
  proc do |task_name|
    # Any directory typed ahead of the name is kept. See TestTaskName.
    test = TestTaskName.test_name( task_name, root: VALGRIND_TASK_ROOT )
    @ceedling[:file_finder].find_test_file_from_name(test)
  end
]) do |test|
  @ceedling[:rake_wrapper][:prepare].invoke
  @ceedling[:rake_wrapper][:valgrind_deps].invoke
  @ceedling[:test_invoker].setup_and_invoke(
    tests: [test.source],
    context: VALGRIND_SYM,
    options: []
  )
end
