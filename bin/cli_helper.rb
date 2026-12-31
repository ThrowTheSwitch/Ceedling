# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'app_cfg'

# From Ceedling application
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/rake_app/rakefile_component_resolver'
require 'ceedling/filesystem/project_paths'
require 'ceedling/config/build_root_policy'
require 'versionator' # Outside DIY context
require 'build_info'
require 'docs_reference'

class CliHelper

  # Where a documentation export writes the HTML bundle, within a project's docs/
  DOCS_BUNDLE_DIR = 'ceedling'

  # The documentation's Markdown source, which only a repository checkout holds
  DOCS_SOURCE_PATH = File.join( 'docs', 'mkdocs' )

  # Directories a documentation export writes into a project's docs/, beside Ceedling's license
  EXPORTED_DOCS_DIRS = [DOCS_BUNDLE_DIR, 'unity', 'cmock', 'c_exception'].freeze

  # What a 1.0.x export also wrote into docs/: Ceedling's own pages, and its plugins' pages
  LEGACY_EXPORTED_DOCS = %w[
    BreakingChanges.md CODE_OF_CONDUCT.md CONTRIBUTING.md CeedlingPacket.md CeedlingUpgrade.md
    Changelog.md PluginDevelopmentGuide.md ReleaseNotes.md ThrowTheSwitchCodingStandard.md plugins
  ].freeze

  constructor :file_wrapper, :actionator, :config_walkinator, :path_validator, :rake_task_registry, :loginator, :reportinator, :system_wrapper, :ruby_expandinator

  def setup
    # Aliases
    @actions = @actionator
    @registry = @rake_task_registry
  end

  # For simple CLI commands needing immediate logging with no verbosity management
  def console_project_name(config)
    banner = project_name_banner( config )
    @loginator.console( banner ) if banner
  end

  
  # For CLI commands needing logging with verbosity management
  def log_project_name(config)
    banner = project_name_banner( config )
    @loginator.log( "\n" + banner ) if banner
  end

  def manufacture_app_version(app_cfg)
    return Versionator.new(
      app_cfg[:ceedling_root_path],
      app_cfg[:ceedling_vendor_path]
    )
  end


  # The documentation is Ceedling's, so it is named Ceedling's in any product packaging it
  def help_footer(docs)
    @loginator.console() # Blank line for spacing

    @loginator.console( "Ceedling Packet (#{docs.label}) ➡️ #{docs.url}", LogLabels::DOCUMENTATION )
    offline = docs.offline
    @loginator.console( offline, LogLabels::NOTICE ) unless offline.nil?
    @loginator.console() # Blank line for spacing

    # Ceedling Suite
    msg = "Ceedling Suite can help you do more ➡️ https://www.thingamabyte.com/ceedling\n\n"
    @loginator.console( msg, LogLabels::COMMERCIAL )

    # GitHub Sponsors
    msg = "Please consider supporting this work ➡️ https://github.com/sponsors/throwtheswitch\n\n"
    @loginator.console( msg, LogLabels::REQUEST )
  end


  def project_exists?(path, op, *components)
    exists = []

    components.each do |f|
      _path = File.join( path, f )
      exists << (@file_wrapper.exist?( _path ) or @file_wrapper.directory?( _path ))
    end

    return exists.reduce(op)
  end


  # #1250 -- `ceedling_yml:` names the generated file ALTERNATE_PROJECT_FILENAME
  # (ceedling.yml) instead of the default DEFAULT_PROJECT_FILENAME (project.yml). Only
  # the destination filename changes -- both are cloned from the same one template
  # asset; no second template file exists or is needed.
  def create_project_file(dest, local, ceedling_tag, ceedling_yml: false)
    filename = ceedling_yml ? ALTERNATE_PROJECT_FILENAME : DEFAULT_PROJECT_FILENAME
    project_filepath = File.join( dest, filename )
    source_filepath = File.join( 'assets', 'features', DEFAULT_PROJECT_FILENAME )

    # Clone the project file
    @actions.copy_file( source_filepath, project_filepath, force: true)

    # Silently update internal version
    @actions.gsub_file(
      project_filepath,
      /:ceedling_version:\s+'\?'/,
      ":ceedling_version: #{ceedling_tag}",
      verbose: false
    )

    # Silently path to point at local install
    if local
      @actions.gsub_file(
        project_filepath,
        /:which_ceedling:\s+gem/,
        ":which_ceedling: vendor/ceedling",
        verbose: false
      )
    end
  end


  def build_rake_task_registry(config:)
    paths = RakefileComponentResolver.resolve(
      config,
      CEEDLING_APPCFG[:ceedling_lib_path],
      CEEDLING_APPCFG[:ceedling_plugins_path],
      expand: ->(path) { @ruby_expandinator.expand( path, source: ":plugins ↳ :load_paths" ) }
    )

    @registry.register_test_tasks( paths )
    @registry.register_release_tasks( paths )
  end


  def load_ceedling(config:, rakefile_path:, default_tasks:[])
    # Set default tasks
    Rake::Task.define_task(:default => default_tasks) if !default_tasks.empty?

    # Load Ceedling application from Rakefile path
    require( rakefile_path )

    # Loading the Rakefile manipulates the config hash, return it as a convenience
    return config
  end


  def process_testcase_filters(config:, include:, exclude:, tasks:, default_tasks:)
    # Do nothing if no test case filters
    return if (include.nil? || include.empty?) && (exclude.nil? || exclude.empty?)

    unless test_task?( tasks: (tasks.empty? ? default_tasks : tasks ) )
      raise CeedlingException.new( "Test case filters are only applicable to test tasks. No test tasks were specified." )
    end

    already_enabled = false

    # Add test runner configuration setting necessary to use test case filters
    value, _ = @config_walkinator.fetch_value( :test_runner, hash:config )
    if value.nil?
      # If no :test_runner section, create the whole thing
      config[:test_runner] = {:cmdline_args => true}
      already_enabled = false
    else
      # If a :test_runner section, just set :cmdline_args
      already_enabled = (value[:cmdline_args] == true)
      value[:cmdline_args] = true
    end

    # Only log if we actually changed something.
    # No need to notify the user that we enabled a setting that was already enabled.
    unless already_enabled
      @loginator.log( "Enabled :test_runner ↳ :cmdline_args because test case filters are in use.", Verbosity::COMPLAIN, LogLabels::NOTICE )
    end
  end


  def process_force_test_rerun(force_test_rerun:, tasks:, default_tasks:)
    # Do nothing if the flag wasn't set
    return if !force_test_rerun

    unless test_task?( tasks: (tasks.empty? ? default_tasks : tasks ) )
      raise CeedlingException.new( "The force test rerun option is only applicable to test tasks. No test tasks were specified." )
    end
  end


  def process_graceful_fail(config:, cmdline_graceful_fail:, tasks:, default_tasks:)
    # Precedence
    #  1. Command line option
    #  2. Configuration entry

    # If command line option was set, use it
    if !cmdline_graceful_fail.nil?

      if cmdline_graceful_fail && !test_task?( tasks: (tasks.empty? ? default_tasks : tasks ) )
        raise CeedlingException.new( "The graceful fail option is only applicable to test tasks. No test tasks were specified." )
      end

      return cmdline_graceful_fail
    end

    # If configuration contains :graceful_fail, use it
    value, _ = @config_walkinator.fetch_value( :test_build, :graceful_fail, hash:config )
    return value if value.nil?

    return false
  end


  def process_mixin_filepaths(mixins)
    mixins.reject {|m| m.start_with?(MIXIN_SIGIL_INLINE_YAML)}
  end


  def process_logging_path(config)
    build_root, _ = @config_walkinator.fetch_value( :project, :build_root, hash:config )

    return '' if build_root.nil?

    # Read as configuration reads it, after inline Ruby string expansion. One that expands to
    # nothing would put the logs at the filesystem root, so it is refused here already.
    build_root = ProjectPaths.standardize( @ruby_expandinator.expand( build_root.to_s, source: ':project ↳ :build_root' ) )
    raise CeedlingException.new( BuildRootPolicy.message( build_root, 'names no directory' ) ) if build_root.empty?

    return File.join( build_root, DEFAULT_BUILD_LOGS_PATH )
  end


  def process_log_filepath(logging_path, log, logfile)
    filepath = nil

    # --log => nil (default / not set), false (explicitly disabled), true (explicitly enabled)
    if log == false
      return ''
    end

    # --logfile => '' default or a path
    if not logfile.empty?
      filepath = logfile
    # If logging is enabled without a filepath in --logfile, then set up the default path
    elsif log
      filepath = File.join( logging_path, DEFAULT_CEEDLING_LOGFILE )
    else
      return ''
    end

    filepath = File.expand_path( filepath )

    dir = File.dirname( filepath )

    # Ensure logging directory path exists
    if !@file_wrapper.exist?( dir )
      @file_wrapper.mkdir( dir )
    end

    # Return filename/filepath
    return filepath
  end


  # Enables inline Ruby string expansion (security-sensitive) if requested at the command
  # line. One-directional: never disables an already-enabled feature.
  def set_ruby_replacement(enabled)
    @ruby_expandinator.enable! if enabled
  end


  def test_task?(tasks:)
    return tasks.any? { |task| @registry.task_is?( task, RakeTaskRegistry::TAG_TEST ) }
  end


  def build_task?(tasks:)
    return tasks.any? { |task| @registry.task_is?( task, RakeTaskRegistry::TAG_BUILD ) }
  end


  def release_task?(tasks:)
    return tasks.any? { |task| @registry.task_is?( task, RakeTaskRegistry::TAG_RELEASE ) }
  end


  def print_rake_tasks()
    # This all required digging into Rake internals a bit.

    # Monkey patch Rake::Application class to prevent writing to $stdout directly
    require 'rake_patches'
    Rake::Application.include( CaptureHelpOutput )

    Rake.application.define_singleton_method(:name=) {|n| @name = n}
    Rake.application.name = 'ceedling'
    Rake.application.options.show_tasks = :tasks
    Rake.application.options.show_task_pattern = /^(?!.*build).*$/

    # Use our monkey patched help string accessor instead of Rake's `display_tasks_and_comments()`
    rake_tasks = Rake.application.capture_display_tasks()
    # Indent task help to match Thow
    indentation = ' ' * 2
    rake_tasks.gsub!(/^/, indentation)

    # Print Rake task list directly to the console
    @loginator.console( rake_tasks )
  end


  def run_rake_tasks(tasks)
    Rake.application.collect_command_line_tasks( tasks )
    
    # Replace Rake's exception message to reduce any confusion
    begin
      Rake.application.top_level()

    rescue RuntimeError => ex
      # Check if exception contains an unknown Rake task message
      matches = ex.message.match( /how to build task '(.+)'/i )

      # If it does, replacing the message with our own
      if !matches.nil? and matches.size == 2
        message = "Unrecognized build task '#{matches[1]}'. List available build tasks with `ceedling help`."
        raise CeedlingException.new( message )
      
      # Otherwise, just re-raise
      else
        raise
      end
    end

  end


  # Sets global PROJECT_VERBOSITY and PROJECT_DEBUG constants used throughout
  # the Ceedling application. Once set, subsequent calls are no-ops — the method
  # returns the already-established verbosity — unless `override:` is true.
  #
  # `verbosity` accepts:
  #   - nil            → defaults to Verbosity::NORMAL
  #   - Integer        → used directly as a Verbosity level (e.g. Verbosity::OBNOXIOUS)
  #   - numeric string → parsed as an integer verbosity level (e.g. '4')
  #   - named string   → looked up in VERBOSITY_OPTIONS hash (e.g. 'debug', 'normal')
  def set_verbosity(verbosity=nil, override: true)
    # Idempotency guard: if verbosity is already established, return it as-is.
    # `override: true` bypasses this to allow forced re-configuration (check command).
    return PROJECT_VERBOSITY if !override && @system_wrapper.constants_include?('PROJECT_VERBOSITY')

    verbosity = 
      if verbosity.nil?
        Verbosity::NORMAL

      # Integer Verbosity constants (e.g. Verbosity::OBNOXIOUS) pass through directly
      elsif verbosity.is_a?( Integer )
        verbosity

      # Numeric string (e.g. '4') — convert to integer
      elsif verbosity.to_i.to_s == verbosity
        verbosity.to_i

      # Named string (e.g. 'debug', 'normal') — look up integer value
      elsif VERBOSITY_OPTIONS.include? verbosity.to_sym
        VERBOSITY_OPTIONS[verbosity.to_sym]

      else
        raise "Unkown Verbosity '#{verbosity}' specified"
      end

    # Create global constant PROJECT_VERBOSITY
    Object.send(:remove_const, 'PROJECT_VERBOSITY') if Object.const_defined?('PROJECT_VERBOSITY')
    Object.module_eval("PROJECT_VERBOSITY = verbosity")
    PROJECT_VERBOSITY.freeze()

    # Create global constant PROJECT_DEBUG
    #
    # `debug` is read by the module_eval string below, which RuboCop cannot see into.
    # The cop reads the assignment as useless and offers to delete it. Accepting that
    # leaves the eval referencing a local that was never assigned, so PROJECT_DEBUG
    # raises NameError. Do not autocorrect this line.
    debug = (verbosity == Verbosity::DEBUG) # rubocop:disable Lint/UselessAssignment
    Object.send(:remove_const, 'PROJECT_DEBUG') if Object.const_defined?('PROJECT_DEBUG')
    Object.module_eval("PROJECT_DEBUG = debug")
    PROJECT_DEBUG.freeze()

    return verbosity
  end


  def dump_yaml(config, filepath, sections)
    # Default to dumping entire configuration
    _config = config

    # If sections were provided, process them
    if !sections.empty?
      # Symbolify section names
      _sections = sections.map {|section| section.to_sym}
      
      # Try to extract subconfig from section path
      value, _ = @config_walkinator.fetch_value( *_sections, hash:config )

      # If we fail to find the section path, blow up
      if value.nil?
        # Reformat list of symbols to list of :<section>s
        _sections.map! {|section| ":#{section}"}
        msg = "Cound not find configuration section #{_sections.join(' ↳ ')}"
        raise(msg)
      end

      # Update _config to subconfig with final sections path element as container
      _config = { _sections.last => value }
    end

    # A nil filepath is the --stdout signal threaded down from the CLI layer --
    # write the YAML directly to standard output instead of a file.
    if filepath.nil?
      YAML.dump( _config, $stdout )
    else
      File.open( filepath, 'w' ) {|out| YAML.dump( _config, out )}
    end
  end


  def lookup_example_projects(examples_path)
    examples = []

    # Examples directory listing glob
    glob = File.join( examples_path, '*' )

    @file_wrapper.directory_listing(glob).each do |path|
      # Skip anything that's not a directory
      next if !@file_wrapper.directory?( path )

      # A listing's entry is named by its last path segment
      examples << File.basename( path )
    end

    return examples
  end


  def copy_docs(ceedling_root, dest)
    docs_path_ceedling = File.join( dest, DOCS_BUNDLE_DIR )

    # Hash that will hold documentation copy paths
    #  - Key: (modified) destination documentation path
    #  - Value: source path
    doc_files = {}

    # Add docs to list from Ceedling (docs/) and supporting projects (docs/<project>)
    { # Source path => docs/ destination path
      'vendor/unity/docs'       => 'unity',
      'vendor/cmock/docs'       => 'cmock',
      'vendor/c_exception/docs' => 'c_exception'
    }.each do |src, dest|
      # Form glob to collect all markdown files
      glob = File.join( ceedling_root, src, '*.md' )
      # Look up markdown files
      listing = @file_wrapper.directory_listing( glob )
      # For each markdown filepath, add to hash
      listing.each do |filepath|
        # Reassign destination
        _dest = File.join( dest, File.basename(filepath) )
        doc_files[ _dest ] = filepath
      end
    end

    # Add licenses from Ceedling (docs/) and supporting projects (docs/<project>)
    { # Destination path => Source path
      '.'           => '.', # Ceedling
      'unity'       => 'vendor/unity',
      'cmock'       => 'vendor/cmock',
      'c_exception' => 'vendor/c_exception',
    }.each do |dest, src|
      filepath = license_filepath( File.join( ceedling_root, src ) )
      next if filepath.nil?

      # Reassign dest
      dest = File.join( dest, File.basename( filepath ) )
      doc_files[ dest ] = filepath
    end

    # Copy all individual documentation files gathered up
    doc_files.each_pair do |_dest, src|
      @actions.copy_file(src, File.join( dest, _dest ), force: true )
    end

    # If present copy internl HTML documentation bundle (site-local/) to docs/ceedling/
    if docs_bundle?( ceedling_root )
      @actions.copy_directory( File.join( ceedling_root, DOCS_SITE_LOCAL_PATH ), docs_path_ceedling, force: true )
    else
      @loginator.console( "Found no HTML documentation bundle in '#{File.join( ceedling_root, DOCS_SITE_LOCAL_PATH ).chomp( '/' )}/', so none was exported.", LogLabels::WARNING )
      return
    end

    ceedling_index_html_filepath = File.absolute_path( File.join( docs_path_ceedling, 'index.html' ) )
    @loginator.console(
      "\nCeedling documentation available at #{ceedling_index_html_filepath}",
      LogLabels::DOCUMENTATION
    )
    
    dest_abs = File.absolute_path( dest )
    @loginator.console( " > All other documentation available at #{dest_abs}/\n" )
  end


  # Where the running installation's documentation is, online and on this machine
  def docs_reference(app_cfg)
    root = app_cfg[:ceedling_root_path]
    source_path = File.join( root, DOCS_SOURCE_PATH )

    return DocsReference.new(
      version: manufacture_app_version( app_cfg ).ceedling_version,
      bundle: docs_bundle?( root ),
      source_path: @file_wrapper.directory?( source_path ) ? File.join( File.absolute_path( source_path ), '' ) : nil
    )
  end


  # Whether an installation holds the HTML documentation bundle. A `--local` copy carries none.
  def docs_bundle?(ceedling_root)
    return @file_wrapper.directory?( File.join( ceedling_root, DOCS_SITE_LOCAL_PATH ) )
  end


  # Whether a project's docs/ holds documentation an export wrote, in the layout of 1.1.0
  # and later or of 1.0.x
  def exported_docs?(docs_path)
    return (EXPORTED_DOCS_DIRS + ['CeedlingPacket.md']).any? { |entry| @file_wrapper.exist?( File.join( docs_path, entry ) ) }
  end


  # Removes what an export wrote into a project's docs/, leaving everything else. An HTML
  # bundle the source cannot replace is kept. The export overwrites its own license, so a
  # license file here, which may be the project's, stays.
  def remove_exported_docs(docs_path, keep_bundle:)
    entries = EXPORTED_DOCS_DIRS + LEGACY_EXPORTED_DOCS
    entries -= [DOCS_BUNDLE_DIR] if keep_bundle

    entries.map { |entry| File.join( docs_path, entry ) }.each do |path|
      @actions.remove_directory( path ) if @file_wrapper.exist?( path )
    end
  end


  def vendor_tools(ceedling_root, dest)
    vendor_path = File.join( dest, 'vendor', 'ceedling' )

    # Copy folders from current Ceedling into project
    %w{plugins lib bin}.each do |folder|
      @actions.copy_directory( 
        folder,
        File.join( vendor_path, folder ),
        force: true
      )
    end

    # Mark ceedling as an executable
    @actions.chmod( File.join( vendor_path, 'bin', 'ceedling' ), 0755 ) unless @system_wrapper.windows?

    # Assembly necessary subcomponent dirs
    components = [
      'vendor/c_exception/lib/',
      'vendor/cmock/config/',   
      'vendor/cmock/lib/',      
      'vendor/cmock/src/',      
      'vendor/diy/lib/',         
      'vendor/unity/auto/',     
      'vendor/unity/src/',      
      'vendor/unity/test/targets/', # Built-in mixins, which the vendored launcher validates
    ]

    # Copy necessary subcomponent dirs into project
    components.each do |path|
      _src = path
      _dest = File.join( vendor_path, path )
      # Copy entire directory, filter out any junk files
      @actions.copy_directory(
        _src, _dest,
        force: true
      )
    end

    # Add licenses from Ceedling and supporting projects
    license_files = {}
    # Only the vendor/ subcomponents, which arrive here as selected subdirectories and
    # so would otherwise come without their licenses. plugins/, lib/, and bin/ are
    # copied whole above, which already carries fff's license along with its source.
    [ # Source paths
      '.', # Ceedling
      'vendor/unity',
      'vendor/cmock',
      'vendor/c_exception',
      'vendor/diy'
    ].each do |src|
      license = license_filepath( File.join( ceedling_root, src ) )
      next if license.nil?

      # Add license copying to hash
      filepath = File.join( vendor_path, src, File.basename( license ) )
      license_files[ filepath ] = license
    end

    # Copy license files into place
    license_files.each_pair do |dest, src|
      @actions.copy_file( src, dest, force: true)
    end

    # Silently copy the files a release identifies itself by, whichever exist, so the
    # vendored copy reports the same version as its source
    [GIT_COMMIT_SHA_FILENAME, BuildInfo::FILENAME].each do |filename|
      next unless @file_wrapper.exist?( File.join( ceedling_root, filename ) )

      @actions.copy_file(
        filename,
        File.join( vendor_path, filename ),
        force: true, verbose: false
      )
    end

    # Create executable helper scripts in project root
    if @system_wrapper.windows?
      # Windows command prompt launch script
      @actions.copy_file(
        File.join( 'assets', 'features', 'ceedling.cmd'),
        File.join( dest, 'ceedling.cmd'),
        force: true
      )
    else
      # Unix shell launch script
      launch = File.join( dest, 'ceedling')
      @actions.copy_file(
        File.join( 'assets', 'features', 'ceedling'),
        launch,
        force: true
      )
      @actions.chmod( launch, 0755 )
    end
  end


  private

  # Matches a license filename whatever its capitalization and extension. The vendored
  # projects disagree on all three: `license.txt`, `LICENSE.txt`, and fff's
  # extensionless `LICENSE` all appear.
  LICENSE_FILENAME = /\Alicen[sc]e/i

  # Absolute path to a directory's license file, or nil when it holds none.
  #
  # Entry matching rather than a glob, because a glob cannot do this portably. A
  # lowercase pattern finds `LICENSE.txt` only where the filesystem happens to be case
  # insensitive, so globbing succeeded on macOS and dropped the Unity, CMock, and DIY
  # licenses on Linux.
  def license_filepath(directory)
    return nil unless @file_wrapper.directory?( directory )

    name = @file_wrapper.directory_entries( directory ).grep( LICENSE_FILENAME ).first
    return nil if name.nil?

    File.join( directory, name )
  end

  def project_name_banner(config)
    name, _ = @config_walkinator.fetch_value( :project, :name, hash:config )
    return nil if name.nil? || name.empty?

    @reportinator.generate_banner(
      @loginator.decorate( name.upcase, LogLabels::TITLE )
    )
  end

end
