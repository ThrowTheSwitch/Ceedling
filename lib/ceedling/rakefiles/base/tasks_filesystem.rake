# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/rake_app/clean_list'

# These stand in for the lists and tasks of 'rake/clean'. Each list reads the disk when its
# task runs, so `ceedling test:all clean` removes what that build made.
CLEAN   = CleanList.new( @ceedling[:file_wrapper] )
CLOBBER = CleanList.new( @ceedling[:file_wrapper] )

CLEAN.include( FilePathUtils.glob( PROJECT_TEST_BUILD_OUTPUT_PATH, '*' ) )
CLEAN.include( FilePathUtils.glob( PROJECT_TEST_RESULTS_PATH, '*' ) )
CLEAN.include( FilePathUtils.glob( PROJECT_TEST_DEPENDENCIES_PATH, '*' ) )
CLEAN.include( FilePathUtils.glob( PROJECT_BUILD_RELEASE_ROOT, '*.*' ) )
CLEAN.include( FilePathUtils.glob( PROJECT_RELEASE_BUILD_OUTPUT_PATH, '*' ) )
CLEAN.include( FilePathUtils.glob( PROJECT_RELEASE_DEPENDENCIES_PATH, '*' ) )

CLOBBER.include( FilePathUtils.glob( PROJECT_BUILD_ARTIFACTS_ROOT, '**/*' ) )
CLOBBER.include( FilePathUtils.glob( PROJECT_BUILD_TESTS_ROOT, '**/*' ) )
CLOBBER.include( FilePathUtils.glob( PROJECT_BUILD_RELEASE_ROOT, '**/*' ) )
CLOBBER.include( FilePathUtils.glob( PROJECT_LOG_PATH, '**/*' ) )
CLOBBER.include( FilePathUtils.glob( PROJECT_BUILD_DEPENDENCIES_CACHE_PATH, '**/*' ) )
# A `*` never matches a dotfile, and each dependency cache is one
CLOBBER.include( FilePathUtils.glob( PROJECT_BUILD_DEPENDENCIES_CACHE_PATH, ".*.#{Dependinator::CACHE_FILENAME}" ) )

# just in case they're using git, let's make sure we allow them to preserved the build directory if desired.
CLOBBER.exclude(File.join(TESTS_BASE_PATH), '**/.gitkeep')

# A path outside the build root, as the mock path can be, may hold files of the user's own. These
# are version control records, editor backups, and a file (never a directory) named core.
CLOBBER.exclude( %r{(?:\A|[/\\])(?:CVS|\.svn)(?:[/\\]|\z)}, /(?:\.bak|~)\z/ ) { |fn| File.basename(fn) == 'core' && !File.directory?(fn) }

# because of cmock config, mock path can optionally exist apart from standard test build paths
CLOBBER.include( FilePathUtils.glob( CMOCK_MOCK_PATH, '*' ) ) if PROJECT_USE_MOCKS

REMOVE_FILE_PROC = Proc.new { |fn| rm_r fn rescue nil }

# redefine clean so we can override how it advertises itself
desc "Delete all build artifacts and temporary products."
task(:clean) do
  # because :clean is a prerequisite for :clobber, intelligently display the progress message
  if (not @ceedling[:rake_invocation_tracker].invoked?(/^clobber$/))
    @ceedling[:loginator].console(
      "\nCleaning build artifacts...\n" +
      "(For large projects, this task may take a long time to complete)\n\n",
      LogLabels::NOTICE
    )
  end
  CLEAN.each { |fn| REMOVE_FILE_PROC.call(fn) }
end

# redefine clobber so we can override how it advertises itself
desc "Delete all generated files (and build artifacts)."
task(:clobber => [:clean]) do
  @ceedling[:loginator].console(
    "\nClobbering all generated files...\n" +
    "(For large projects, this task may take a long time to complete)\n\n",
    LogLabels::NOTICE
  )
  CLOBBER.each { |fn| REMOVE_FILE_PROC.call(fn) }
end

# create a directory task for each of the paths, so we know how to build them
PROJECT_BUILD_PATHS.each { |path| directory(path) }

# create a single prepare task which collects all release and test prerequisites
task :prepare => [:directories]

# create a single directory task which verifies all the others get built
task :directories => PROJECT_BUILD_PATHS

# list paths discovered at load time
namespace :paths do
  standard_paths = ['test', 'source', 'include', 'support']

  paths = @ceedling[:setupinator].config_hash[:paths].keys.map{|n| n.to_s.downcase}
  
  paths.each do |name|
    desc "List all collected #{name} paths." if standard_paths.include?(name)
    task(name.to_sym) do
      loginator = @ceedling[:loginator]
      path_list = Object.const_get("COLLECTION_PATHS_#{name.upcase}")
      loginator.console( "\n#{name.capitalize} paths:#{' None' if path_list.size == 0}", LogLabels::TITLE )
      if path_list.size > 0
        path_list.sort.each {|path| loginator.console(" • #{path}") }
        loginator.console("Path count: #{path_list.size}\n\n")
      end
    end
  end
end


# list files & file counts discovered at load time
namespace :files do
  categories = ['tests', 'source', 'assembly', 'headers', 'support']

  categories.each do |category|
    desc "List all collected #{category.chomp('s')} files."
    task(category.chomp('s').to_sym) do
      loginator = @ceedling[:loginator]
      files_list = Object.const_get("COLLECTION_ALL_#{category.upcase}")
      loginator.console( "\n#{category.chomp('s').capitalize} files:#{' None' if files_list.size == 0}", LogLabels::TITLE )
      if files_list.size > 0
        files_list.sort.each { |filepath| loginator.console(" • #{filepath}") }
        loginator.console("File count: #{files_list.size}")
        loginator.console("\nThis list sourced only from your project file, not from any build directive macros in test files.\n\n", LogLabels::NOTICE)
      end
    end
  end

end


