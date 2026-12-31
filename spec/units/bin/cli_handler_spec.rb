# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'

# bin/versionator.rb (pulled in transitively by cli_handler.rb) uses bare `require`
# statements that only resolve when lib/ceedling/ and lib/ are directly on the load
# path -- true in the real bin/ceedling bootstrap but not in this spec harness's
# load path setup. Add the same directories here so `require 'cli_handler'` succeeds.
here = File.dirname(__FILE__)
$: << File.join(here, '../../../lib/ceedling')
$: << File.join(here, '../../../lib')

# cli_handler.rb requires 'mixins' before 'ceedling/constants', but bin/mixins.rb
# references UNITY_ROOT_PATH, a constant only defined by ceedling/constants. The
# real bin/ceedling bootstrap always loads ceedling/constants first, so this load
# order only ever bites a spec harness requiring cli_handler.rb directly.
require 'ceedling/constants'
require 'version' # The launcher's own version, which #version reports for this repository
require 'cli_handler'
require 'app_cfg'
require 'path_validator'
require 'cli_helper'
require 'ceedling/ruby_expandinator'
require 'ceedling/rake_app/rake_task_registry'

# Most of CliHandler's public methods (build, dumpconfig, check, environment,
# new_project, upgrade_project, create_example, list_rake_tasks) are thin
# orchestration wiring together many already-independently-tested collaborators
# in sequence. Unit testing those would mean mocking most of the collaborator
# chain just to reach the one interesting line, producing brittle tests that
# mirror the implementation rather than guard behavior -- they're exercised
# end-to-end by system tests instead. Coverage here is scoped to methods with
# real, self-contained branching logic: #inspect, #validate_string_param,
# #version, #list_examples, and the private #standardize_project_and_mixins
# helper (real collaborators, not doubles, since testing it meaningfully means
# exercising the real filtering/standardizing behavior it coordinates).
describe CliHandler do
  before(:each) do
    @loginator     = double('loginator').as_null_object
    @helper        = double('cli_helper').as_null_object
    @composinator  = double('composinator').as_null_object
    @projectinator = double('projectinator').as_null_object
    @path_validator = double('path_validator').as_null_object
    @actionator    = double('actionator').as_null_object
    @launchinator  = double('launchinator').as_null_object
    @migrator      = double('migrator')

    @cli_handler = described_class.new({
      :composinator       => @composinator,
      :projectinator      => @projectinator,
      :cli_helper         => @helper,
      :path_validator     => @path_validator,
      :rake_task_registry => double('rake_task_registry').as_null_object,
      :actionator         => @actionator,
      :launchinator       => @launchinator,
      :migrator           => @migrator,
      :loginator          => @loginator,
    })

    # Installations here are paths on no disk. Each resolves to itself, as a path with no
    # symlinks would, and has no lib/version.rb to read its version from.
    allow(File).to receive(:realpath) { |path| path }
    allow(File).to receive(:read).with( a_string_ending_with( Installation::VERSION_FILE ) ) { |path| raise Errno::ENOENT, path }
  end

  describe '#inspect' do
    it 'returns the class name instead of dumping instance variables' do
      expect(@cli_handler.inspect).to eq('CliHandler')
    end
  end

  describe '#validate_string_param' do
    it 'raises a Thor::Error when the param equals the missing sentinel' do
      expect {
        @cli_handler.validate_string_param( 'MISSING', 'MISSING', '--project is missing a required filename parameter' )
      }.to raise_error( Thor::Error, '--project is missing a required filename parameter' )
    end

    it 'does nothing when the param is a real value' do
      expect {
        @cli_handler.validate_string_param( 'project.yml', 'MISSING', 'unused message' )
      }.to_not raise_error
    end
  end

  describe '#version' do
    before(:each) do
      @app_cfg = CeedlingAppConfig.new
      # No project file unless an example says otherwise
      allow(@projectinator).to receive(:config_available?).and_return( false )
      allow(@path_validator).to receive(:standardize_paths) { |*paths| paths }
      # The launcher is the Ceedling running this spec, read from where it runs
      fake_launcher_version()
    end

    def fake_launcher_version(products: [['Ceedling', Ceedling::Version::GEM]], licenses: [])
      launcher = double('launcher_versionator',
        :ceedling_install_path => @app_cfg[:launcher_root_path],
        :products              => products,
        :licenses              => licenses,
        :build_info_problem    => nil,
      )
      allow(Versionator).to receive(:new).with( @app_cfg[:launcher_root_path] ).and_return( launcher )
    end

    def fake_application_version(install_path, products: [['Ceedling', '1.2.0']], licenses: [], problem: nil)
      double('application_versionator',
        :ceedling_install_path => install_path,
        :products              => products,
        :product_name          => products.first.first,
        :licenses              => licenses,
        :build_info_problem    => problem,
        :cmock_tag             => '2.7.0',
        :unity_tag             => '2.7.1',
        :cexception_tag        => '1.3.4',
      )
    end

    it 'renders a single Ceedling block when launcher and application share an install path' do
      allow(@helper).to receive(:manufacture_app_version).and_return(
        fake_application_version( @app_cfg[:ceedling_root_path] )
      )

      expect(@loginator).to receive(:console) do |message, _label|
        expect(message).to include( 'Ceedling => 1.2.0' )
        expect(message).to_not include( 'Ceedling Launcher' )
        expect(message).to_not include( 'Ceedling App' )
      end

      @cli_handler.version( {}, @app_cfg )
    end

    it 'renders separate launcher and application blocks when their install paths differ' do
      allow(@helper).to receive(:manufacture_app_version).and_return(
        fake_application_version( '/somewhere/else/entirely' )
      )

      expect(@loginator).to receive(:console) do |message, _label|
        # The launcher reports the version of the Ceedling running this spec
        expect(message).to include( "Ceedling Launcher => #{Ceedling::Version::GEM}" )
        expect(message).to include( 'Ceedling App => 1.2.0' )
      end

      @cli_handler.version( {}, @app_cfg )
    end

    def version_output
      output = []
      allow(@loginator).to receive(:console) { |message, _label| output << message }
      @cli_handler.version( {}, @app_cfg )
      return output
    end

    it 'ends with each product\'s license in order, and where the full record is' do
      allow(@helper).to receive(:manufacture_app_version).and_return(
        fake_application_version( @app_cfg[:ceedling_root_path], licenses: [['Outer Product', 'Commercial license'], ['Ceedling', 'MIT License']] )
      )

      expect(version_output().first.lines.map( &:rstrip ).last( 8 )).to eq( [
        '  CException => 1.3.4',
        '',
        '  Licenses',
        '  ----------------------',
        '  Outer Product => Commercial license',
        '       Ceedling => MIT License',
        '',
        '  The SBOM for this release is the definitive license record.'
      ] )
    end

    # The launcher runs `version`, and the project's builds use the application
    it 'gives only the application\'s licenses when the launcher is another installation' do
      fake_launcher_version( products: [['Launcher Product', '1.0.0']], licenses: [['Launcher Product', 'Launcher license']] )
      allow(@helper).to receive(:manufacture_app_version).and_return(
        fake_application_version( '/somewhere/else', licenses: [['Ceedling', 'MIT License']] )
      )

      output = version_output().first

      expect(output).to include( 'Launcher Product Launcher => 1.0.0' )
      expect(output).to include( "  Licenses\n  ----------------------\n  Ceedling => MIT License\n" )
      expect(output).not_to include( 'Launcher license' )
    end

    it 'ends with the build frameworks when the installation states no license' do
      allow(@helper).to receive(:manufacture_app_version).and_return( fake_application_version( @app_cfg[:ceedling_root_path] ) )

      expect(version_output().first).to end_with( 'CException => 1.3.4' )
    end

    context 'with several products in the installation' do
      before(:each) do
        @products = [['Outer Product', '2.0.0-01234567'], ['Ceedling', '1.2.0-fedcba98']]
      end

      it 'welcomes with the installed product and lists every product in order' do
        allow(@helper).to receive(:manufacture_app_version).and_return(
          fake_application_version( @app_cfg[:ceedling_root_path], products: @products )
        )

        output = version_output().first

        expect(output).to start_with( "Welcome to Outer Product!\n" )
        expect(output).to include( "  Outer Product => 2.0.0-01234567\n       Ceedling => 1.2.0-fedcba98\n  -----" )
      end

      it 'labels only the installed product with its role when launcher and application differ' do
        allow(@helper).to receive(:manufacture_app_version).and_return(
          fake_application_version( '/somewhere/else', products: @products )
        )

        expect(version_output().first).to include( "  Outer Product App => 2.0.0-01234567\n           Ceedling => 1.2.0-fedcba98\n" )
      end
    end

    it 'follows the report with the reason a build record went unused' do
      allow(@helper).to receive(:manufacture_app_version).and_return(
        fake_application_version( @app_cfg[:ceedling_root_path], problem: 'Left it out.' )
      )

      expect(@loginator).to receive(:console).with( /Ceedling => 1\.2\.0/, LogLabels::TITLE ).ordered
      expect(@loginator).to receive(:console).with( 'Left it out.', LogLabels::NOTICE ).ordered

      @cli_handler.version( {}, @app_cfg )
    end

    # GH #1365: `version` reported the launcher for a project selecting another installation
    context 'with a project' do
      before(:each) do
        allow(@helper).to receive(:manufacture_app_version).and_return( fake_application_version( '/elsewhere' ) )
        allow(@helper).to receive(:process_mixin_filepaths) { |mixins| mixins }
      end

      it 'resolves which Ceedling from an explicit --project and its mixins, loading silently' do
        config = {:project => {:which_ceedling => '/elsewhere'}}
        expect(@composinator).to receive(:loadinate).with(
          hash_including( filepath: 'other/project.yml', mixins: ['ci.yml'], silent: true )
        ).and_return( ['other/project.yml', config] )
        expect(@launchinator).to receive(:resolve).with( env: {}, app_cfg: @app_cfg, config: config )

        @cli_handler.version( {}, @app_cfg, {:project => 'other/project.yml', :mixin => ['ci.yml']} )
      end

      it 'raises when an explicit --project cannot be loaded' do
        allow(@composinator).to receive(:loadinate).and_raise( 'Could not find project filepath' )

        expect {
          @cli_handler.version( {}, @app_cfg, {:project => 'missing.yml', :mixin => []} )
        }.to raise_error( /Could not find project filepath/ )
      end

      it 'raises when an explicit --mixin cannot be loaded with the default project file' do
        allow(@composinator).to receive(:loadinate).and_raise( 'Command line failed validation' )

        expect {
          @cli_handler.version( {}, @app_cfg, {:project => nil, :mixin => ['missing.yml']} )
        }.to raise_error( /Command line failed validation/ )
      end

      it 'reads the default project file when one is available' do
        config = {:project => {:which_ceedling => 'vendor/ceedling'}}
        allow(@projectinator).to receive(:config_available?).and_return( true )
        allow(@composinator).to receive(:loadinate).and_return( ['project.yml', config] )
        expect(@launchinator).to receive(:resolve).with( env: {}, app_cfg: @app_cfg, config: config )

        @cli_handler.version( {}, @app_cfg )
      end

      it 'falls back to resolving without a project when the default project file cannot be loaded' do
        allow(@projectinator).to receive(:config_available?).and_return( true )
        allow(@composinator).to receive(:loadinate).and_raise( 'Project configuration file section :mixins failed validation' )
        expect(@launchinator).to receive(:resolve).with( env: {}, app_cfg: @app_cfg, config: {} )

        expect { @cli_handler.version( {}, @app_cfg ) }.to_not raise_error
      end

      it 'resolves without a project when no project file is available' do
        expect(@composinator).to_not receive(:loadinate)
        expect(@launchinator).to receive(:resolve).with( env: {}, app_cfg: @app_cfg, config: {} )

        @cli_handler.version( {}, @app_cfg )
      end

      it 'never hands off, since it reports on both installations' do
        @cli_handler.version( {}, @app_cfg )

        expect(@launchinator).to_not have_received(:launch)
      end

      it 'reports the launcher from where it runs, even after resolution moves the application paths' do
        allow(@launchinator).to receive(:resolve) { |app_cfg:, **| app_cfg.set_paths( '/elsewhere' ) }

        expect(@loginator).to receive(:console) do |message, _label|
          expect(message).to include( "Ceedling Launcher => #{Ceedling::Version::GEM}" )
          expect(message).to include( "#{@app_cfg[:launcher_root_path]}/" )
        end

        @cli_handler.version( {}, @app_cfg )
      end
    end
  end

  # `--skip-tool-checks` is hidden and reaches lib setup only through the application
  # configuration, so its one branch in `check` is covered here
  describe '#build' do
    before(:each) do
      allow(@path_validator).to receive(:standardize_paths).and_return([])
      allow(@helper).to receive(:process_mixin_filepaths).and_return([])
      allow(Versionator).to receive(:new).and_return( double('versionator').as_null_object )
    end

    def build(log_filepath)
      allow(@helper).to receive(:process_log_filepath).and_return( log_filepath )
      @cli_handler.build( env: {}, app_cfg: double('app_cfg').as_null_object, options: { log: true, mixin: [] }, tasks: [] )
    end

    it 'names the log file in a message --verbosity can hide' do
      expect(@loginator).to receive(:log).with( ' > Logfile: build/logs/ceedling.log', Verbosity::NORMAL )
      expect(@loginator).to_not receive(:console)

      build( 'build/logs/ceedling.log' )
    end

    it 'names none for a build that keeps no log' do
      expect(@loginator).to_not receive(:log).with( /Logfile/, any_args )

      build( '' )
    end
  end

  describe '#check' do
    before(:each) do
      @app_cfg = CeedlingAppConfig.new
      allow(@path_validator).to receive(:standardize_paths) { |*paths| paths }
      allow(@helper).to receive(:process_mixin_filepaths) { |mixins| mixins }
      allow(@composinator).to receive(:loadinate).and_return( ['project.yml', {:project => {}}] )
    end

    def check(**options)
      @cli_handler.check( {}, @app_cfg, {:project => nil, :mixin => []}.merge( options ) )
    end

    it 'has setup look for tools\' executables by default' do
      check()

      expect(@app_cfg[:skip_tool_checks]).to be( false )
      expect(@loginator).to_not have_received(:log).with( /not checked/, any_args )
    end

    it 'has setup skip looking for tools\' executables under --skip-tool-checks, and says so last' do
      expect(@helper).to receive(:load_ceedling).ordered do
        expect(@app_cfg[:skip_tool_checks]).to be( true )
      end
      expect(@loginator).to receive(:console).with( /Project configuration processed/, LogLabels::TITLE ).ordered
      expect(@loginator).to receive(:log).with(
        "Tool executables were not checked (--skip-tool-checks).\n", Verbosity::NORMAL, LogLabels::NOTICE
      ).ordered

      check( skip_tool_checks: true )
    end

    # A failed check still never looked for an executable, so that cannot be the cause
    it 'says executables were not checked when the check fails' do
      allow(@helper).to receive(:load_ceedling).and_raise( CeedlingException.new( 'failed validation' ) )
      expect(@loginator).to receive(:log).with( /Tool executables were not checked/, Verbosity::NORMAL, LogLabels::NOTICE )

      expect { check( skip_tool_checks: true ) }.to raise_error( CeedlingException, 'failed validation' )
    end
  end

  # GH #1365: every command but `version` runs in the installation it selects. An exec
  # never returns, so a raise stands in for it: nothing after the hand-off may run.
  describe 'hand-off' do
    HandedOff = Class.new( StandardError )

    before(:each) do
      @app_cfg = CeedlingAppConfig.new
      @config  = {:project => {:which_ceedling => 'vendor/ceedling'}}
      allow(@path_validator).to receive(:standardize_paths) { |*paths| paths }
      allow(@helper).to receive(:process_mixin_filepaths) { |mixins| mixins }
      allow(@composinator).to receive(:loadinate).and_return( ['project.yml', @config] )
    end

    def expect_no_work_done
      [:log_project_name, :console_project_name, :load_ceedling, :run_rake_tasks, :dump_yaml,
       :project_exists?, :vendor_tools, :copy_docs, :lookup_example_projects, :help_footer].each do |work|
        expect(@helper).to_not have_received( work )
      end
      expect(@actionator).to_not have_received(:make_directory)
      expect(@actionator).to_not have_received(:remove_directory)
      expect(@loginator).to_not have_received(:console)
    end

    {
      'build'                    => ->(h, cfg) { h.build( env: {}, app_cfg: cfg, options: {:project => nil, :mixin => []}, tasks: ['test:all'] ) },
      'check'                    => ->(h, cfg) { h.check( {}, cfg, {:project => nil, :mixin => []} ) },
      'environment'              => ->(h, cfg) { h.environment( {}, cfg, {:project => nil, :mixin => []} ) },
      'dumpconfig'               => ->(h, cfg) { h.dumpconfig( {}, cfg, {:project => nil, :mixin => [], :app => true}, 'out.yml', [] ) },
      'dumpconfig --no-app'      => ->(h, cfg) { h.dumpconfig( {}, cfg, {:project => nil, :mixin => [], :app => false}, 'out.yml', [] ) },
      '-T'                       => ->(h, cfg) { h.rake_help( env: {}, app_cfg: cfg ) },
    }.each do |name, command|
      it "#{name} hands off with the project's configuration before doing anything else" do
        expect(@launchinator).to receive(:launch).with( env: {}, app_cfg: @app_cfg, config: @config ).and_raise( HandedOff )

        expect { command.call( @cli_handler, @app_cfg ) }.to raise_error( HandedOff )
        expect_no_work_done()
      end
    end

    it 'help hands off with the project\'s configuration before printing any help' do
      allow(@projectinator).to receive(:config_available?).and_return( true )
      expect(@launchinator).to receive(:launch).with( env: {}, app_cfg: @app_cfg, config: @config ).and_raise( HandedOff )
      printed = false

      expect { @cli_handler.app_help( {}, @app_cfg, {:project => nil, :mixin => []}, nil ) { printed = true } }.to raise_error( HandedOff )
      expect(printed).to be( false )
      expect_no_work_done()
    end

    it 'help for one command hands off without the project when the project fails to load' do
      allow(@projectinator).to receive(:config_available?).and_return( true )
      allow(@composinator).to receive(:loadinate).and_raise( 'Project configuration file section :mixins failed validation' )
      expect(@launchinator).to receive(:launch).with( env: {}, app_cfg: @app_cfg, config: {} ).and_raise( HandedOff )

      expect { @cli_handler.app_help( {}, @app_cfg, {:project => nil, :mixin => []}, 'build' ) { } }.to raise_error( HandedOff )
    end

    it 'help for every command still fails when the project fails to load' do
      allow(@projectinator).to receive(:config_available?).and_return( true )
      allow(@composinator).to receive(:loadinate).and_raise( 'Project configuration file section :mixins failed validation' )

      expect {
        @cli_handler.app_help( {}, @app_cfg, {:project => nil, :mixin => []}, nil ) { }
      }.to raise_error( /failed validation/ )
      expect(@launchinator).to_not have_received(:launch)
    end

    it 'help without a project hands off by environment and vendor detection alone' do
      allow(@projectinator).to receive(:config_available?).and_return( false )
      expect(@launchinator).to receive(:launch).with( env: {}, app_cfg: @app_cfg, config: {} ).and_raise( HandedOff )

      expect { @cli_handler.app_help( {}, @app_cfg, {:project => nil, :mixin => []}, 'build' ) { } }.to raise_error( HandedOff )
      expect(@composinator).to_not have_received(:loadinate)
    end

    {
      'new'      => ->(h, cfg) { h.new_project( {}, cfg, '1.2.2', {:local => true, :configs => true}, 'proj' ) },
      'examples' => ->(h, cfg) { h.list_examples( {}, cfg, {} ) },
      'example'  => ->(h, cfg) { h.create_example( {}, cfg, {:local => true}, 'temp_sensor', nil ) },
    }.each do |name, command|
      it "#{name} hands off by environment and vendor detection before doing anything else" do
        expect(@launchinator).to receive(:launch).with( env: {}, app_cfg: @app_cfg ).and_raise( HandedOff )

        expect { command.call( @cli_handler, @app_cfg ) }.to raise_error( HandedOff )
        expect_no_work_done()
      end
    end

    # GH #1365: a `--local` copy carries no documentation bundle, so it would export only licenses
    describe 'docs' do
      before(:each) do
        @launcher = Installation.new( @app_cfg[:launcher_root_path] )
        @copy = Installation.new( 'vendor/ceedling' )
        allow(@launchinator).to receive(:resolve) { |app_cfg:, **| app_cfg.set_paths( @copy.root ); @copy }
      end

      it 'hands off to the selected installation when it holds a documentation bundle' do
        allow(@helper).to receive(:docs_bundle?).with( @copy.root ).and_return( true )
        expect(@launchinator).to receive(:proceed).with( target: @copy, app_cfg: @app_cfg ).and_raise( HandedOff )

        expect { @cli_handler.docs( {}, @app_cfg, 'out' ) }.to raise_error( HandedOff )
        expect_no_work_done()
      end

      it 'exports the launcher\'s documentation, saying so, when the selected installation has none' do
        allow(@helper).to receive(:docs_bundle?).with( @copy.root ).and_return( false )

        expect(@loginator).to receive(:console).with(
          "#{@copy.describe} holds no documentation bundle to export. " +
          "Exporting the documentation of #{@launcher.describe( 'Ceedling launcher' )} instead.",
          LogLabels::NOTICE
        ).ordered
        expect(@helper).to receive(:copy_docs).with( @launcher.root, 'out' ).ordered

        @cli_handler.docs( {}, @app_cfg, 'out' )

        expect(@launchinator).to_not have_received(:proceed)
        expect(@app_cfg[:ceedling_root_path]).to eq( @launcher.root )
      end

      it 'exports the launcher\'s own documentation with no notice when it is selected' do
        allow(@launchinator).to receive(:resolve).and_return( @launcher )

        expect(@helper).to receive(:copy_docs).with( @launcher.root, 'out' )

        @cli_handler.docs( {}, @app_cfg, 'out' )

        expect(@loginator).to_not have_received(:console)
      end
    end

  it 'upgrade hands off by environment alone, never to a vendor/ceedling it detects' do
    source = Installation.new( 'elsewhere/ceedling' )
    expect(@launchinator).to receive(:resolve).with( env: {}, app_cfg: @app_cfg, detect_vendor: false ).and_return( source )
    expect(@launchinator).to receive(:proceed).with( target: source, app_cfg: @app_cfg ).and_raise( HandedOff )

    expect { @cli_handler.upgrade_project( {}, @app_cfg, {:project => 'project.yml'}, 'proj' ) }.to raise_error( HandedOff )
    expect_no_work_done()
  end

  # GH #1365: WHICH_CEEDLING naming the project's own copy would hand off to it, and a copy
  # before 1.2.2 deletes itself as its own source
  it 'upgrade refuses to re-vendor a project from its own vendored copy, before handing off to it' do
    allow(@launchinator).to receive(:resolve) { |app_cfg:, **| app_cfg.set_paths( 'proj/vendor/ceedling' ); Installation.new( 'proj/vendor/ceedling' ) }

    expect {
      @cli_handler.upgrade_project( {'WHICH_CEEDLING' => 'proj/vendor/ceedling'}, @app_cfg, {:project => 'project.yml'}, 'proj' )
    }.to raise_error( CeedlingException, /Cannot upgrade #{Regexp.escape( File.expand_path( 'proj/vendor/ceedling' ) )}\/ from itself/ )
    expect(@launchinator).to_not have_received(:proceed)
    expect_no_work_done()
  end
end

  # GH #1371: exported documentation was never refreshed, and refreshing it removed all of docs/
  describe '#upgrade_project documentation' do
    before(:each) do
      @app_cfg = CeedlingAppConfig.new
      @source = Installation.new( 'elsewhere/ceedling' )
      @docs = File.join( 'proj', 'docs' )
      allow(@path_validator).to receive(:standardize_paths) { |*paths| paths }
      allow(@launchinator).to receive(:resolve) { |app_cfg:, **| app_cfg.set_paths( @source.root ); @source }
      allow(@helper).to receive(:project_exists?).and_return( true )
    end

    def upgrade
      @cli_handler.upgrade_project( {}, @app_cfg, {:project => 'project.yml'}, 'proj' )
    end

    it 'replaces what an export wrote, keeping the bundle when the source has none, then exports again' do
      allow(@helper).to receive(:exported_docs?).with( @docs ).and_return( true )
      allow(@helper).to receive(:docs_bundle?).with( @source.root ).and_return( false )

      expect(@helper).to receive(:remove_exported_docs).with( @docs, keep_bundle: true ).ordered
      expect(@helper).to receive(:copy_docs).with( @source.root, @docs ).ordered

      upgrade()

      expect(@actionator).to_not have_received(:remove_directory).with( @docs )
    end

    it 'leaves docs/ alone when it holds no export' do
      allow(@helper).to receive(:exported_docs?).with( @docs ).and_return( false )

      upgrade()

      expect(@helper).to_not have_received(:remove_exported_docs)
      expect(@helper).to_not have_received(:copy_docs)
    end
  end

  describe '#migrate' do
    let( :versionator ) { double( 'versionator', ceedling_tag: '1.2.3-beta', ceedling_version: '1.2.3', build_record?: false ) }

    before( :each ) do
      @root = '/ceedling'
      allow( Versionator ).to receive( :new ).with( @root ).and_return( versionator )
    end

    def migrate(code)
      allow( @migrator ).to receive( :migrate ).and_return( code )
      app_cfg = { ceedling_root_path: @root }
      @cli_handler.migrate( {}, app_cfg, { verbosity: Verbosity::NORMAL }, 'project.yml' )
    end

    it 'names no release version without a build record, so the output is named for a migration' do
      migrate( 0 )
      expect( @migrator ).to have_received( :migrate ).with(
        { verbosity: Verbosity::NORMAL }, 'project.yml', { ceedling_root: @root, target_version: '1.2.3-beta', release_version: nil }
      )
    end

    it 'names the release version when a build record is present and sound' do
      allow( versionator ).to receive( :build_record? ).and_return( true )
      migrate( 0 )
      expect( @migrator ).to have_received( :migrate ).with( anything, 'project.yml', hash_including( release_version: '1.2.3' ) )
    end

    it 'exits with the migration\'s code when it is not zero' do
      expect { migrate( 2 ) }.to raise_error( SystemExit ) { |error| expect( error.status ).to eq( 2 ) }
    end
  end

  describe '#list_examples' do
    it 'raises when no example projects are found' do
      allow(@helper).to receive(:lookup_example_projects).and_return( [] )

      expect {
        @cli_handler.list_examples( {}, CeedlingAppConfig.new, {} )
      }.to raise_error( 'No examples projects found' )
    end

    it 'lists each example project found' do
      allow(@helper).to receive(:lookup_example_projects).and_return( ['blinky', 'temp_sensor'] )

      # #list_examples logs the listing and a separate documentation pointer --
      # collect every console call rather than assume a single message.
      messages = []
      allow(@loginator).to receive(:console) {|message, _label| messages << message }

      @cli_handler.list_examples( {}, CeedlingAppConfig.new, {} )

      listing = messages.join
      expect(listing).to include( 'blinky' )
      expect(listing).to include( 'temp_sensor' )
    end
  end

  describe '#standardize_project_and_mixins (private)' do
    before(:each) do
      real_path_validator = PathValidator.new({
        :file_wrapper => double('file_wrapper').as_null_object,
        :loginator    => double('loginator').as_null_object,
      })
      real_cli_helper = CliHelper.new({
        :file_wrapper       => double('file_wrapper').as_null_object,
        :actionator         => double('actionator').as_null_object,
        :config_walkinator  => double('config_walkinator').as_null_object,
        :path_validator     => real_path_validator,
        :rake_task_registry => double('rake_task_registry').as_null_object,
        :loginator          => double('loginator').as_null_object,
        :reportinator       => double('reportinator').as_null_object,
        :system_wrapper     => double('system_wrapper').as_null_object,
        :ruby_expandinator  => RubyExpandinator.new,
      })

      @cli_handler_real = described_class.new({
        :composinator       => double('composinator').as_null_object,
        :projectinator      => double('projectinator').as_null_object,
        :cli_helper         => real_cli_helper,
        :path_validator     => real_path_validator,
        :rake_task_registry => double('rake_task_registry').as_null_object,
        :actionator         => double('actionator').as_null_object,
        :launchinator       => double('launchinator').as_null_object,
        :migrator           => double('migrator').as_null_object,
        :loginator          => double('loginator').as_null_object,
      })
    end

    def standardize(project, mixins)
      @cli_handler_real.send( :standardize_project_and_mixins, project, mixins )
    end

    it 'standardizes backslashes in the project path' do
      project, _mixins = standardize( 'some\\project.yml', [] )

      expect(project).to eq( 'some/project.yml' )
    end

    it 'standardizes filepath/name mixin entries but leaves inline YAML entries untouched' do
      inline_yaml = "=:project:\n  :build_root: some\\path"

      _project, mixins = standardize( nil, ['mixin\\dir\\clang.yml', inline_yaml] )

      expect(mixins).to eq( ['mixin/dir/clang.yml', inline_yaml] )
    end

    it 'standardizes each occurrence of a repeated mixin value independently' do
      _project, mixins = standardize( nil, ['dup\\path.yml', 'other\\path.yml', 'dup\\path.yml'] )

      expect(mixins).to eq( ['dup/path.yml', 'other/path.yml', 'dup/path.yml'] )
    end

    it 'passes a nil project through unchanged' do
      project, _mixins = standardize( nil, [] )

      expect(project).to be_nil
    end
  end
end
