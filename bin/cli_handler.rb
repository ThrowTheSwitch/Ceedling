# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'thor'
require 'mixins' # Built-in Mixins
require 'ceedling/constants' # From Ceedling application
require 'ceedling/rake_app/rake_task_registry' # From Ceedling application
require 'versionator' # Outside DIY context
require 'ceedling/installation'

class CliHandler

  DOCS_SUBDIR = 'docs'

  constructor :composinator, :projectinator, :cli_helper, :path_validator, :rake_task_registry, :actionator, :launchinator, :migrator, :loginator

  # Override to prevent exception handling from walking & stringifying the object variables.
  # Object variables are lengthy and produce a flood of output.
  def inspect
    return self.class.name
  end


  def setup()
    # Aliases
    @helper = @cli_helper
    @actions = @actionator
    @registry = @rake_task_registry
  end


  def validate_string_param( param, missing, message )
    if param == missing
      raise Thor::Error.new( message )
    end
  end


  # Thor application help + Rake help (if available)
  def app_help(env, app_cfg, options, command, &thor_help)
    verbosity = @helper.set_verbosity( options[:verbosity] )
    @helper.set_ruby_replacement( options[:ruby_replacement] )

    # Help comes from the installation the project (if any) selects, so hand off before printing any
    options[:project], options[:mixin] = standardize_project_and_mixins( options[:project], options[:mixin] )
    config, rakefile_path = nil, nil
    if @projectinator.config_available?( filepath:options[:project], env:env )
      begin
        # Silent Ceedling loading unless debug verbosity
        config, rakefile_path = load_project_and_launch( env:env, app_cfg:app_cfg, options:options, silent:!(verbosity == Verbosity::DEBUG) )
      rescue StandardError
        # Help for one command needs no project, so a project that fails to load does not block it
        raise if command.nil?

        @launchinator.launch( env:env, app_cfg:app_cfg, config:{} )
      end
    else
      @launchinator.launch( env:env, app_cfg:app_cfg, config:{} )
    end

    # If help requested for a command, show it and skip listing build tasks
    if !command.nil?
      # Block handler
      yield( command ) if block_given?
      return
    end

    # Display Thor-generated help listing
    yield( command ) if block_given?

    # If project configuration is available, also display Rake tasks
    if !config.nil?
      list_rake_tasks( app_cfg:app_cfg, config:config, rakefile_path:rakefile_path )
    else
      # If no project configuration is available then note why we aren't displaying more
      msg = "Run help commands in a directory with a project file to list additional options\n\n"
      @loginator.console( msg, LogLabels::NOTICE )
    end

    @helper.help_footer( @helper.docs_reference( app_cfg ) )
  end


  # Public to be used by `-T` ARGV hack handling
  def rake_help(env:, app_cfg:)
    @helper.set_verbosity( Verbosity::ERRORS )

    config, rakefile_path = load_project_and_launch( env:env, app_cfg:app_cfg, options:{:project => nil, :mixin => []} )

    list_rake_tasks( app_cfg:app_cfg, config:config, rakefile_path:rakefile_path )
  end


  def new_project(env, app_cfg, ceedling_tag, options, dest)
    @helper.set_verbosity( options[:verbosity] )

    # The selected installation creates the project with its own code and contents
    @launchinator.launch( env:env, app_cfg:app_cfg )

    dest = @path_validator.standardize_paths( dest ).first

    # If destination is nil, assume it's the working directory
    dest ||= '.'

    # Check for existing project (unless --force) -- #1250: either default project
    # filename counts, so `ceedling new` doesn't silently overwrite an existing
    # ceedling.yml-based project just because it's looking for project.yml.
    if @helper.project_exists?( dest, :|, DEFAULT_PROJECT_FILENAME, ALTERNATE_PROJECT_FILENAME, 'src', 'test' )
      msg = "It appears a project already exists at \"#{dest}/\"! Use --force to destroy it and create a new project."
      raise msg
    end unless options[:force]

    # Source paths for project tasks resolve in relation to this path
    @actions.source_root = app_cfg[:ceedling_root_path]

    # Blow away any existing directories and contents if --force
    @actions.remove_directory( dest ) if options[:force]

    # Create blank directory structure
    ['.', 'src', 'test', 'test/support'].each do |path|
      @actions.make_directory( File.join( dest, path) )
    end

    # Vendor the tools and install command line helper scripts
    @helper.vendor_tools( app_cfg[:ceedling_root_path], dest ) if options[:local]

    # Copy / set up project file
    @helper.create_project_file( dest, options[:local], ceedling_tag, ceedling_yml: options[:ceedling_yml] ) if options[:configs]
    
    # Copy in documentation
    @helper.copy_docs( app_cfg[:ceedling_root_path], File.join( dest, DOCS_SUBDIR ) ) if options[:docs]

    # Copy Git Ignore file 
    if options[:gitsupport]
      @actions.copy_file(
        File.join( 'assets', 'features', 'default_gitignore' ),
        File.join( dest, '.gitignore' ),
        force: true
      )
      @actions.touch_file( File.join( dest, 'test/support', '.gitkeep') )
    end
    
    @loginator.console( "\nNew project created at #{File.absolute_path(dest)}/\n", LogLabels::TITLE )
  end


  def upgrade_project(env, app_cfg, options, path)
    @helper.set_verbosity( options[:verbosity] )

    path, options[:project] = @path_validator.standardize_paths( path, options[:project] )

    # The source is the Ceedling running or WHICH_CEEDLING. A detected vendor/ceedling/ is
    # likely the very copy being replaced. A source that is that copy is refused before any
    # hand-off, since an older copy would delete itself.
    source = @launchinator.resolve( env:env, app_cfg:app_cfg, detect_vendor:false )
    if source == Installation.new( File.join( path, 'vendor', 'ceedling' ) )
      raise CeedlingException.new( "Cannot upgrade #{source.root}/ from itself. Run `upgrade` with the Ceedling to upgrade to, or set WHICH_CEEDLING." )
    end
    @launchinator.proceed( target:source, app_cfg:app_cfg )

    # Check for existing project
    if !@helper.project_exists?( path, :&, options[:project], 'vendor/ceedling/lib/version.rb' )
      msg = "Could not find an existing project at #{path}/."
      raise msg
    end

    # Source paths for project tasks resolve in relation to this path
    @actions.source_root = app_cfg[:ceedling_root_path]

    # Recreate vendored tools
    vendor_path = File.join( path, 'vendor', 'ceedling' )
    @actions.remove_directory( vendor_path )
    @helper.vendor_tools( app_cfg[:ceedling_root_path], path )

    # Refresh documentation an export wrote, leaving the project's own files in docs/
    docs_path = File.join( path, DOCS_SUBDIR )
    if @helper.exported_docs?( docs_path )
      @helper.remove_exported_docs( docs_path, keep_bundle: !@helper.docs_bundle?( app_cfg[:ceedling_root_path] ) )
      @helper.copy_docs( app_cfg[:ceedling_root_path], docs_path )
    end

    @loginator.console( "\nUpgraded project at #{path}/\n", LogLabels::TITLE )
  end


  # Hidden and in beta: migrates an older project configuration file to current syntax
  def migrate(_env, app_cfg, options, filepath)
    @helper.set_verbosity( options[:verbosity] )

    root = app_cfg[:ceedling_root_path]
    versionator = Versionator.new( root )

    # Only a build record makes a release or prerelease; anything else names its output `migration`
    record = File.exist?( File.join( root, BuildInfo::FILENAME ) ) && versionator.build_info_problem.nil?

    code = @migrator.migrate( options, filepath, {
      ceedling_root: root,
      target_version: versionator.ceedling_tag,
      release_version: record ? versionator.ceedling_version : nil
    } )
    exit( code ) unless code.zero?
  end


  def build(env:, app_cfg:, options:{}, tasks:)
    # No override, allow build verbosity to be set by config or command line
    # But, we may change verbosity just before processing the project configuration and running tasks (at bottom)
    _verbosity = options[:verbosity]
    @helper.set_verbosity( _verbosity, override: false )
    @helper.set_ruby_replacement( options[:ruby_replacement] )

    options[:logfile] = @path_validator.standardize_paths( options[:logfile] ).first

    config, rakefile_path = load_project_and_launch( env:env, app_cfg:app_cfg, options:options )

    @cli_helper.log_project_name( config )

    # Populate Rake task registry early (Pass 1) so the same instance is reused by
    # rakefile.rb via CEEDLING_HANDOFF_OBJECTS injection and re-scanned (Pass 2)
    # after all .rake files are loaded with constants fully resolved.
    @helper.build_rake_task_registry( config:config )

    default_tasks = @composinator.default_tasks( config:config, default_tasks:app_cfg[:default_tasks] )

    @helper.process_testcase_filters(
      config: config,
      include: options[:test_case],
      exclude: options[:exclude_test_case],
      tasks: tasks,
      default_tasks: default_tasks
    )

    @helper.process_force_test_rerun(
      force_test_rerun: options[:force_test_rerun],
      tasks: tasks,
      default_tasks: default_tasks
    )

    logging_path = @helper.process_logging_path( config )
    log_filepath = @helper.process_log_filepath( logging_path, options[:log], options[:logfile] )

    @loginator.console( " > Logfile: #{log_filepath}" ) if !log_filepath.empty?

    # Save references
    app_cfg.set_project_config( config )
    app_cfg.set_logging_path( logging_path )
    app_cfg.set_log_filepath( log_filepath )
    app_cfg.set_include_test_case( options[:test_case] )
    app_cfg.set_exclude_test_case( options[:exclude_test_case] )
    app_cfg.set_force_test_rerun( options[:force_test_rerun] )

    # Set graceful_exit from command line & configuration options
    app_cfg.set_tests_graceful_fail(
      @helper.process_graceful_fail(
        config: config,
        cmdline_graceful_fail: options[:graceful_fail],
        tasks: tasks,
        default_tasks: default_tasks
      )
    )

    # Look up if any tasks we will execute are build tasks
    requested = (tasks.empty? ? default_tasks : tasks)
    build_tasks = @helper.build_task?( tasks: requested )

    # Enable setup / operations duration logging in Rake context if build tasks are being invoked
    app_cfg.set_build_tasks( build_tasks )

    # Only a build populates build/vendor, so a command that only reads the project leaves a
    # concurrent build's vendored files alone
    app_cfg.set_test_build_tasks( @helper.test_task?( tasks: requested ) )
    app_cfg.set_release_build_tasks( @helper.release_task?( tasks: requested ) )

    # Log Ceedling Application version information
    _version = Versionator.new(
      app_cfg[:ceedling_root_path],
      app_cfg[:ceedling_vendor_path]
    )

    @loginator.lazy( Verbosity::OBNOXIOUS, LogLabels::CONSTRUCT ) do 
      versions = _version.products + [
        ['CMock',      _version.cmock_tag],
        ['Unity',      _version.unity_tag],
        ['CException', _version.cexception_tag]
      ]

      "\nApplication & Build Frameworks\n" +
        version_lines( versions ).map { |line| " #{line}\n" }.join
    end
  
    # If no build tasks are to be invoked, then quiet down logging during configuration processing.
    # This prevents a flood of often non-relevant configuration processing logging during simple tasks.
    # (Unless debug verbosity)
    if (!build_tasks and options[:verbosity] != Verbosity::DEBUG)
      @helper.set_verbosity( Verbosity::ERRORS )
    end

    @helper.load_ceedling(
      config: config,
      rakefile_path: rakefile_path,
      default_tasks: default_tasks
    )

    # Restore original verbosity state after optionally quieting down configuration processing logging
    @helper.set_verbosity( _verbosity )

    # Hand Rake tasks off to be executed
    @helper.run_rake_tasks( tasks )
  end


  def dumpconfig(env, app_cfg, options, filepath, sections)
    @helper.set_verbosity( options[:verbosity] )
    @helper.set_ruby_replacement( options[:ruby_replacement] )

    filepath = @path_validator.standardize_paths( filepath ).first

    # Even without --app, the selected installation merges the configuration by its own rules
    config, rakefile_path = load_project_and_launch( env:env, app_cfg:app_cfg, options:options )

    # A nil filepath means --stdout was set -- the YAML itself is the only thing
    # that may reach stdout in that case, for a consuming tool to parse cleanly,
    # so every banner/notice below is skipped rather than interleaved into it.
    stdout_mode = filepath.nil?

    @cli_helper.console_project_name( config ) unless stdout_mode

    # Exception handling to ensure we dump the configuration regardless of config validation errors
    begin
      # If enabled, process the configuration through Ceedling automatic settings, defaults, plugins, etc.
      if options[:app]
        default_tasks = @composinator.default_tasks( config:config, default_tasks:app_cfg[:default_tasks] )

        # Save references
        app_cfg.set_project_config( config )
        app_cfg.set_logging_path( @helper.process_logging_path( config ) )

        config = @helper.load_ceedling(
          config: config,
          rakefile_path: rakefile_path,
          default_tasks: default_tasks
        )
      else
        @loginator.console( " > Skipped loading Ceedling application" ) unless stdout_mode
      end
    ensure
      @helper.dump_yaml( config, filepath, sections )

      @loginator.console( "\nDumped project configuration to #{filepath}\n", LogLabels::TITLE ) unless stdout_mode
    end
  end


  def check(env, app_cfg, options)
    # Force obnoxious (or debug) verbosity, overriding any prior verbosity state
    @helper.set_verbosity( options[:verbosity] )
    @helper.set_ruby_replacement( options[:ruby_replacement] )

    config, rakefile_path = load_project_and_launch( env:env, app_cfg:app_cfg, options:options )

    @cli_helper.log_project_name( config )

    default_tasks = @composinator.default_tasks( config:config, default_tasks:app_cfg[:default_tasks] )

    # Save references; explicitly disable log file output
    app_cfg.set_project_config( config )
    app_cfg.set_logging_path( @helper.process_logging_path( config ) )
    app_cfg.set_log_filepath( '' )
    app_cfg.set_skip_tool_checks( options[:skip_tool_checks] == true )

    begin
      @helper.load_ceedling(
        config: config,
        rakefile_path: rakefile_path,
        default_tasks: default_tasks
      )
    ensure
      @loginator.console( "\nProject configuration processed.\n\n", LogLabels::TITLE )
      # Says what a clean check did not prove, and that executables played no part in a failure
      @loginator.log( "Tool executables were not checked (--skip-tool-checks).\n", Verbosity::NORMAL, LogLabels::NOTICE ) if app_cfg[:skip_tool_checks]
    end
  end


  def environment(env, app_cfg, options)
    @helper.set_verbosity( options[:verbosity] )
    @helper.set_ruby_replacement( options[:ruby_replacement] )

    config, rakefile_path = load_project_and_launch( env:env, app_cfg:app_cfg, options:options )

    @cli_helper.console_project_name( config )

    # Save references
    app_cfg.set_project_config( config )
    app_cfg.set_logging_path( @helper.process_logging_path( config ) )

    config = @helper.load_ceedling(
      config: config,
      rakefile_path: rakefile_path
    )

    env_list = []

    # Process external environment -- filter for Ceedling variables
    env.each do |var, value|
      next if !(var =~ /ceedling/i)
      name = var.to_s
      env_list << "#{name}: \"#{value}\""
    end

    # Process environment created by configuration
    config[:environment].each do |section|
      section.each_key do |key|
        name = key.to_s.upcase
        env_list << "#{name}: \"#{section[key]}\""
      end
    end

    output = "Environment variables:"

    env_list.sort.each do |line|
      output << "\n • #{line}"
    end

    if env_list.empty?
      output << " <none>\n"
    else
      output << "\n"
    end

    @loginator.console( "\n#{output}\n", LogLabels::TITLE )
  end


  def list_examples(env, app_cfg, options)
    @helper.set_verbosity( options[:verbosity] )

    # The selected installation lists its own examples
    @launchinator.launch( env:env, app_cfg:app_cfg )

    examples = @helper.lookup_example_projects( app_cfg[:ceedling_examples_path] )

    raise( "No examples projects found") if examples.empty?

    output = "Available example projects:\n"

    examples.each {|example| output << " • #{example}\n" }

    @loginator.console(
      "#{output}\n",
      LogLabels::TITLE
    )

    @loginator.console(
      "See Ceedling documentation for details of each project.\n",
      LogLabels::DOCUMENTATION
    )
  end


  def create_example(env, app_cfg, options, name, dest)
    @helper.set_verbosity( options[:verbosity] )

    # The selected installation creates the example with its own code and contents
    @launchinator.launch( env:env, app_cfg:app_cfg )

    dest = @path_validator.standardize_paths( dest ).first

    examples = @helper.lookup_example_projects( app_cfg[:ceedling_examples_path] )

    if !examples.include?( name )
      raise( "No example project '#{name}' could be found" )
    end

    # If destination is nil, reassign it to name
    # Otherwise, join the destination and name into a new path
    dest = dest.nil? ? ('./' + name) : File.join( dest, name )

    dest_src      = File.join( dest, 'src' )
    dest_test     = File.join( dest, 'test' )
    dest_mixin    = File.join( dest, 'mixin' )
    dest_project  = File.join( dest, DEFAULT_PROJECT_FILENAME )
    dest_readme   = File.join( dest, 'README.md' )

    # Source paths for project tasks resolve in relation to this path
    @actions.source_root = app_cfg[:ceedling_root_path]

    @actions.copy_directory( "examples/#{name}/src", dest_src, force: true )
    @actions.copy_directory( "examples/#{name}/test", dest_test, force: true )
    @actions.copy_directory( "examples/#{name}/mixin", dest_mixin, force: true )
    @actions.copy_file( "examples/#{name}/#{DEFAULT_PROJECT_FILENAME}", dest_project, force: true )
    @actions.copy_file( "examples/#{name}/README.md", dest_readme, force: true )

    # Vendor the tools and install command line helper scripts
    @helper.vendor_tools( app_cfg[:ceedling_root_path], dest ) if options[:local]

    # Copy in documentation
    @helper.copy_docs( app_cfg[:ceedling_root_path], File.join( dest, DOCS_SUBDIR ) ) if options[:docs]

    @loginator.console(
      "\nExample project '#{name}' created at #{dest}/\n\n",
      LogLabels::TITLE
    )

    @loginator.console(
      "See #{dest}/README.md for project details.\n",
      LogLabels::DOCUMENTATION
    )
  end


  def docs(env, app_cfg, dest)
    # The selected installation exports its own documentation, if it has any to export
    target = @launchinator.resolve( env:env, app_cfg:app_cfg )
    launcher = Installation.new( app_cfg[:launcher_root_path] )
    if target == launcher or @helper.docs_bundle?( target.root )
      @launchinator.proceed( target:target, app_cfg:app_cfg )
    else
      app_cfg.set_paths( launcher.root )
      msg = "#{target.describe()} holds no documentation bundle to export. " +
            "Exporting the documentation of #{launcher.describe( 'Ceedling launcher' )} instead."
      @loginator.console( msg, LogLabels::NOTICE )
    end

    # File operations require an anchored source root
    @actions.source_root = app_cfg[:ceedling_root_path]

    # Default to current working directory when no destination is given
    dest ||= '.'

    # Written directly to chosen destination path
    @helper.copy_docs( app_cfg[:ceedling_root_path], dest )
  end


  def version(env, app_cfg, options={})
    # Versionator is not needed to persist. So, it's not built in the DIY collection.

    @helper.set_verbosity( options[:verbosity] || Verbosity::ERRORS )

    # Ceedling bootloader
    launcher = Versionator.new( app_cfg[:launcher_root_path] )

    # This call updates Ceedling paths in app_cfg if the project or environment selects another Ceedling
    config = version_project_config( env, options )
    @launchinator.resolve( env:env, app_cfg:app_cfg, config:config )

    # Ceedling application
    application = @helper.manufacture_app_version( app_cfg )

    # Blank Ceedling version block to be built out conditionally below
    ceedling = nil

    # Each block names every product the installation holds, which is Ceedling alone unless
    # a build record says otherwise

    # A simple Ceedling version block because launcher and application are the same
    if Installation.new( launcher.ceedling_install_path ) == Installation.new( application.ceedling_install_path )
      ceedling = <<~CEEDLING
      #{version_lines( application.products ).join( "\n" )}
      ----------------------
      #{application.ceedling_install_path + '/'}
      CEEDLING

    # Full Ceedling version block because launcher and application are not the same
    else
      ceedling = <<~CEEDLING
      #{version_lines( launcher.products, 'Launcher' ).join( "\n" )}
      ----------------------
      #{launcher.ceedling_install_path + '/'}

      #{version_lines( application.products, 'App' ).join( "\n" )}
      ----------------------
      #{application.ceedling_install_path + '/'}
      CEEDLING
    end

    build_frameworks = <<~BUILD_FRAMEWORKS
    Build Frameworks
    ----------------------
         CMock => #{application.cmock_tag}
         Unity => #{application.unity_tag}
    CException => #{application.cexception_tag}
    BUILD_FRAMEWORKS

    # Assemble version details
    version = [ceedling, build_frameworks, license_footer( application.licenses )].compact.join( "\n" )

    # Add some indent
    version = version.split( "\n" ).map {|line| '  ' + line}.join( "\n" )

    # Add a header
    version = "Welcome to #{application.product_name}!\n\n" + version

    @loginator.console( version, LogLabels::TITLE )

    [launcher, application].filter_map( &:build_info_problem ).uniq.each do |problem|
      @loginator.console( problem, LogLabels::NOTICE )
    end
  end


  ### Private ###

  private

  # "<name> => <detail>" for each pair, with the names right aligned. A role, such as
  # 'Launcher', labels the first, which stands for the whole installation.
  def version_lines(details, role=nil)
    names = details.map( &:first )
    names[0] = "#{names[0]} #{role}" unless role.nil?
    width = names.map( &:length ).max

    return names.zip( details.map( &:last ) ).map { |name, detail| "#{name.rjust( width )} => #{detail}" }
  end

  # Each product's license in brief, or nil when the installation states none. The text is
  # the build record's own, so a product that packages Ceedling words its own license.
  def license_footer(licenses)
    return nil if licenses.empty?

    return <<~LICENSES
    Licenses
    ----------------------
    #{version_lines( licenses ).join( "\n" )}

    The SBOM for this release is the definitive license record.
    LICENSES
  end

  # The project configuration `version` resolves which Ceedling from. A --project or
  # --mixin the user names must load. The default project file is read only when it
  # loads cleanly, so `version` still answers for a broken or absent project.
  def version_project_config(env, options)
    project, mixins = standardize_project_and_mixins( options[:project], options[:mixin] || [] )
    explicit = !project.nil? || !mixins.empty?

    return {} if !explicit and !@projectinator.config_available?( env:env )

    begin
      _, config = @composinator.loadinate( builtin_load_paths:BUILTIN_MIXIN_LOAD_PATHS, filepath:project, mixins:mixins, env:env, silent:true )
    rescue StandardError
      raise if explicit
      config = {}
    end

    return config
  end

  # Standardizes a project filepath and a mixins list together. PathValidator's
  # standardize_paths() returns new values rather than updating its arguments in
  # place, so the mixins list can't just be passed through it directly -- inline
  # YAML mixin entries aren't filepaths at all and must be left untouched, and
  # only the filepath/name entries come back out standardized.
  #
  # Entries are matched by value. standardize_paths() is a pure mapping, so two
  # equal inputs always produce equal outputs and a repeated mixin value gets the
  # same replacement either way.
  def standardize_project_and_mixins(project, mixins)
    _project = @path_validator.standardize_paths( project ).first

    file_mixins = @helper.process_mixin_filepaths( mixins )
    standardized = @path_validator.standardize_paths( *file_mixins )
    replacements = file_mixins.zip( standardized ).to_h
    _mixins = mixins.map {|m| replacements.fetch( m, m ) }

    return _project, _mixins
  end

  # Loads the project configuration, then runs this command in the installation it selects.
  # Returns the configuration and the rakefile to load, unless another installation took over.
  def load_project_and_launch(env:, app_cfg:, options:, silent:false)
    options[:project], options[:mixin] = standardize_project_and_mixins( options[:project], options[:mixin] )

    _, config = @composinator.loadinate(
      builtin_load_paths: BUILTIN_MIXIN_LOAD_PATHS,
      filepath: options[:project],
      mixins: options[:mixin],
      env: env,
      silent: silent
    )

    rakefile_path = @launchinator.launch( env:env, app_cfg:app_cfg, config:config )

    return config, rakefile_path
  end

  def list_rake_tasks(app_cfg:, config:, rakefile_path:)
    # Save reference to loaded configuration
    app_cfg.set_project_config( config )
    app_cfg.set_logging_path( @helper.process_logging_path( config ) )

    @helper.load_ceedling(
      config: config,
      rakefile_path: rakefile_path,
      default_tasks: app_cfg[:default_tasks]
    )

    msg = "Ceedling build & plugin tasks:\n(Parameterized tasks tend to need enclosing quotes or escape sequences in most shells)"
    @loginator.console( msg, LogLabels::TITLE )

    @helper.print_rake_tasks()
  end

end
