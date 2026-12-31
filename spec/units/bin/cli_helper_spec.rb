# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'rake'
require 'in_memory_file_wrapper'

# bin/versionator.rb (pulled in transitively by cli_helper.rb) uses bare `require`
# statements (`require 'exceptions'`, `require 'constants'`, `require 'version'`)
# that only resolve when lib/ceedling/ and lib/ are directly on the load path --
# true in the real bin/ceedling bootstrap (which adds lib/ceedling/ via
# CEEDLING_APPCFG[:ceedling_lib_path]) but not in this spec harness's load path
# setup. Add the same directories here so `require 'cli_helper'` succeeds.
here = File.dirname(__FILE__)
$: << File.join(here, '../../../lib/ceedling')
$: << File.join(here, '../../../lib')

require 'cli_helper'
require 'app_cfg'
require 'ceedling/ruby_expandinator'
require 'ceedling/config/config_walkinator'
# CliHelper#test_task? references RakeTaskRegistry::TAG_TEST, but only
# bin/cli_handler.rb requires this file in the real bootstrap (loaded before
# cli_helper.rb's methods are ever called) -- required directly here since this
# spec exercises CliHelper in isolation.
require 'ceedling/rake_app/rake_task_registry'

describe CliHelper do
  before(:each) do
    @ruby_expandinator  = RubyExpandinator.new
    @rake_task_registry = double('rake_task_registry').as_null_object
    @file_wrapper       = double('file_wrapper').as_null_object
    @config_walkinator  = double('config_walkinator').as_null_object
    @path_validator     = double('path_validator').as_null_object
    @loginator          = double('loginator').as_null_object

    @cli_helper = described_class.new({
      :file_wrapper       => @file_wrapper,
      :actionator         => double('actionator').as_null_object,
      :config_walkinator  => @config_walkinator,
      :path_validator     => @path_validator,
      :rake_task_registry => @rake_task_registry,
      :loginator          => @loginator,
      :reportinator       => double('reportinator').as_null_object,
      :system_wrapper     => double('system_wrapper').as_null_object,
      :ruby_expandinator  => @ruby_expandinator,
    })
  end

  describe '#set_ruby_replacement' do
    it 'enables the feature when passed true' do
      @cli_helper.set_ruby_replacement( true )

      expect(@ruby_expandinator.enabled?).to eq(true)
    end

    it 'leaves the feature disabled when passed false' do
      @cli_helper.set_ruby_replacement( false )

      expect(@ruby_expandinator.enabled?).to eq(false)
    end

    it 'leaves the feature disabled when passed nil' do
      @cli_helper.set_ruby_replacement( nil )

      expect(@ruby_expandinator.enabled?).to eq(false)
    end

    it 'never disables an already-enabled feature' do
      @cli_helper.set_ruby_replacement( true )
      @cli_helper.set_ruby_replacement( false )

      expect(@ruby_expandinator.enabled?).to eq(true)
    end
  end

  describe '#process_force_test_rerun' do
    it 'does nothing when the flag is false, without even consulting the task registry' do
      expect(@rake_task_registry).to_not receive(:task_is?)

      expect {
        @cli_helper.process_force_test_rerun( force_test_rerun: false, tasks: [], default_tasks: [] )
      }.to_not raise_error
    end

    it 'raises when the flag is true and no test task is present in tasks or default_tasks' do
      allow(@rake_task_registry).to receive(:task_is?).and_return( false )

      expect {
        @cli_helper.process_force_test_rerun( force_test_rerun: true, tasks: ['release'], default_tasks: ['test:all'] )
      }.to raise_error( CeedlingException, /only applicable to test tasks/ )
    end

    it 'does not raise when the flag is true and a test task is present in tasks' do
      allow(@rake_task_registry).to receive(:task_is?).with( 'test:all', RakeTaskRegistry::TAG_TEST ).and_return( true )

      expect {
        @cli_helper.process_force_test_rerun( force_test_rerun: true, tasks: ['test:all'], default_tasks: [] )
      }.to_not raise_error
    end

    it 'does not raise when the flag is true, tasks is empty, and a test task is present in default_tasks' do
      allow(@rake_task_registry).to receive(:task_is?).with( 'test:all', RakeTaskRegistry::TAG_TEST ).and_return( true )

      expect {
        @cli_helper.process_force_test_rerun( force_test_rerun: true, tasks: [], default_tasks: ['test:all'] )
      }.to_not raise_error
    end
  end

  # Whether a command's tasks build a release decides what build/vendor needs (GH #1361)
  describe '#release_task?' do
    it 'is true when any task belongs to a release-building namespace' do
      allow(@rake_task_registry).to receive(:task_is?) { |task, tag| task == 'release' && tag == RakeTaskRegistry::TAG_RELEASE }

      expect( @cli_helper.release_task?( tasks: ['test:all', 'release'] ) ).to be(true)
      expect( @cli_helper.release_task?( tasks: ['test:all', 'files:test'] ) ).to be(false)
    end
  end

  describe '#docs_bundle?' do
    it 'is true when the installation holds an HTML documentation bundle' do
      allow(@file_wrapper).to receive(:directory?).with( File.join( '/ceedling', DOCS_SITE_LOCAL_PATH ) ).and_return( true )

      expect(@cli_helper.docs_bundle?( '/ceedling' )).to be( true )
    end

    it 'is false when it does not, as for any --local copy' do
      allow(@file_wrapper).to receive(:directory?).with( File.join( '/ceedling', DOCS_SITE_LOCAL_PATH ) ).and_return( false )

      expect(@cli_helper.docs_bundle?( '/ceedling' )).to be( false )
    end
  end

  describe '#help_footer' do
    def footer(offline)
      lines = []
      allow(@loginator).to receive(:console) { |message = "\n", label = nil| lines << [message, label] }
      docs = double( 'docs', label: 'v1.2.x', url: 'https://docs.throwtheswitch.org/Ceedling/1.2.0/', offline: offline )

      @cli_helper.help_footer( docs )
      return lines
    end

    it 'links the online manual, then the offline one on the next line' do
      lines = footer( 'Offline manual: `ceedling docs [DEST]`' )

      expect( lines[1] ).to eq( ['Ceedling Packet (v1.2.x) ➡️ https://docs.throwtheswitch.org/Ceedling/1.2.0/', LogLabels::DOCUMENTATION] )
      expect( lines[2] ).to eq( ['Offline manual: `ceedling docs [DEST]`', LogLabels::NOTICE] )
    end

    it 'leaves the offline line out when there is none' do
      lines = footer( nil )

      expect( lines.map( &:last ) ).to_not include( LogLabels::NOTICE )
    end
  end

  describe '#docs_reference' do
    before(:each) do
      @root = File.expand_path( '/ceedling' )
      @directories = []
      allow(Versionator).to receive(:new).with( @root, nil ).and_return( double( 'versionator', ceedling_version: '1.3.0.dev' ) )
    end

    def reference
      allow(@file_wrapper).to receive(:directory?) { |path| @directories.include?( path ) }
      return @cli_helper.docs_reference( { :ceedling_root_path => @root } )
    end

    it 'gives a checkout\'s Markdown source as its offline manual' do
      @directories << File.join( @root, 'docs', 'mkdocs' )

      expect( reference.offline ).to eq( "[1.3.0.dev] Offline manual: '#{File.join( File.absolute_path( @root ), 'docs', 'mkdocs', '' )}' (Markdown source)" )
    end

    it 'offers the export command for an installation with a bundle' do
      @directories << File.join( @root, DOCS_SITE_LOCAL_PATH )

      expect( reference.offline ).to eq( '[1.3.0.dev] Offline manual: `ceedling docs [DEST]` (may differ from the online manual)' )
    end

    it 'offers nothing for an installation with neither, as for a --local copy' do
      expect( reference.offline ).to be_nil
      expect( reference.url ).to eq( 'https://docs.throwtheswitch.org/Ceedling/latest/' )
    end
  end

  # GH #1371: `upgrade` detected exported documentation by a file exports stopped writing in
  # 1.1.0, and refreshed it by deleting all of docs/, the project's own files included
  describe 'exported documentation' do
    LEGACY_PAGES = %w[BreakingChanges.md CODE_OF_CONDUCT.md CONTRIBUTING.md CeedlingPacket.md CeedlingUpgrade.md
                      Changelog.md PluginDevelopmentGuide.md ReleaseNotes.md ThrowTheSwitchCodingStandard.md]

    before(:each) do
      @docs = File.expand_path( '/project/docs' )
      @files = InMemoryFileWrapper.new
      @actions = double('actionator')
      @removed = []
      allow(@actions).to receive(:remove_directory) { |path| @removed << path }
      @helper = described_class.new({
        :file_wrapper       => @files,
        :actionator         => @actions,
        :config_walkinator  => @config_walkinator,
        :path_validator     => @path_validator,
        :rake_task_registry => @rake_task_registry,
        :loginator          => @loginator,
        :reportinator       => double('reportinator').as_null_object,
        :system_wrapper     => double('system_wrapper').as_null_object,
        :ruby_expandinator  => @ruby_expandinator,
      })
    end

    def make(*entries)
      entries.each do |entry|
        path = File.join( @docs, entry )
        entry.end_with?( '/' ) ? @files.mkdir( path ) : @files.add( path, '' )
      end
    end

    def removed
      return @removed.map { |path| path.delete_prefix( File.join( @docs, '' ) ) }.sort
    end

    describe '#exported_docs?' do
      it 'finds an export of 1.1.0 or later by its framework or bundle directories' do
        %w[ceedling/ unity/ cmock/ c_exception/].each do |entry|
          # Each in a docs/ of its own
          dir = File.expand_path( "/#{entry.chomp( '/' )}_export/docs" )
          @files.mkdir( File.join( dir, entry ) )
          expect(@helper.exported_docs?( dir )).to be( true ), entry
        end
      end

      it 'finds a 1.0.x export by its CeedlingPacket.md' do
        make( 'CeedlingPacket.md' )

        expect(@helper.exported_docs?( @docs )).to be( true )
      end

      it 'finds nothing in a docs/ holding only the project\'s own files, or in no docs/ at all' do
        make( 'notes.md', 'design/' )

        expect(@helper.exported_docs?( @docs )).to be( false )
        expect(@helper.exported_docs?( File.join( @docs, 'absent' ) )).to be( false )
      end
    end

    describe '#remove_exported_docs' do
      it 'removes what an export of 1.1.0 or later wrote, and leaves the project\'s own files' do
        make( 'ceedling/', 'unity/', 'cmock/', 'c_exception/', 'license.txt', 'LICENSE.md', 'notes.md', 'design/' )

        @helper.remove_exported_docs( @docs, keep_bundle: false )

        # The export overwrites its own license, so a license file in docs/ may be the project's
        expect(removed).to eq( %w[c_exception ceedling cmock unity] )
      end

      it 'removes what a 1.0.x export wrote, and leaves the project\'s own files' do
        make( *LEGACY_PAGES, 'plugins/', 'unity/', 'LICENSE.txt', 'notes.md' )

        @helper.remove_exported_docs( @docs, keep_bundle: false )

        expect(removed).to eq( (LEGACY_PAGES + %w[plugins unity]).sort )
      end

      it 'keeps the HTML bundle when the source has none to replace it with' do
        make( 'ceedling/', 'unity/' )

        @helper.remove_exported_docs( @docs, keep_bundle: true )

        expect(removed).to eq( %w[unity] )
      end
    end
  end

  describe '#set_verbosity' do
    after(:each) do
      # These globals are frozen once set -- clear them so later specs in the
      # same process (unit suite runs as one process) start from a clean slate.
      Object.send(:remove_const, 'PROJECT_VERBOSITY') if Object.const_defined?('PROJECT_VERBOSITY')
      Object.send(:remove_const, 'PROJECT_DEBUG') if Object.const_defined?('PROJECT_DEBUG')
    end

    it 'defaults to Verbosity::NORMAL when given nil' do
      expect(@cli_helper.set_verbosity( nil )).to eq( Verbosity::NORMAL )
      expect(PROJECT_VERBOSITY).to eq( Verbosity::NORMAL )
      expect(PROJECT_DEBUG).to eq( false )
    end

    it 'passes an Integer verbosity constant through directly' do
      expect(@cli_helper.set_verbosity( Verbosity::OBNOXIOUS )).to eq( Verbosity::OBNOXIOUS )
    end

    it 'parses a numeric string as an integer verbosity level' do
      expect(@cli_helper.set_verbosity( '4' )).to eq( 4 )
    end

    it 'looks up a named verbosity string' do
      expect(@cli_helper.set_verbosity( 'debug' )).to eq( Verbosity::DEBUG )
      expect(PROJECT_DEBUG).to eq( true )
    end

    it 'raises for an unrecognized named verbosity' do
      expect { @cli_helper.set_verbosity( 'not-a-real-level' ) }.to raise_error( /Unkown Verbosity/ )
    end

    it 'is idempotent once established unless override is true' do
      @cli_helper.set_verbosity( Verbosity::DEBUG )

      expect(@cli_helper.set_verbosity( Verbosity::NORMAL, override: false )).to eq( Verbosity::DEBUG )
    end

    it 'reconfigures when override is true, the default' do
      @cli_helper.set_verbosity( Verbosity::DEBUG )

      expect(@cli_helper.set_verbosity( Verbosity::NORMAL )).to eq( Verbosity::NORMAL )
    end
  end

  # The path handling audit around GH #1370: every other build path reads the build root
  # after Ruby expansion
  describe 'G17: #process_logging_path' do
    it 'places the log directory below the build root as expanded' do
      helper = described_class.new({
        :file_wrapper => @file_wrapper, :actionator => double('actionator').as_null_object, :config_walkinator => ConfigWalkinator.new,
        :path_validator => @path_validator, :rake_task_registry => @rake_task_registry, :loginator => @loginator,
        :reportinator => double('reportinator').as_null_object, :system_wrapper => double('system_wrapper').as_null_object,
        :ruby_expandinator => @ruby_expandinator
      })
      helper.set_ruby_replacement( true )

      expect(helper.process_logging_path( { project: { build_root: "\#{'out'}/build" } } )).to eq( 'out/build/logs' )
    end

    # An unset environment variable expands to nothing, which would place the logs at the
    # filesystem root before configuration could refuse the build root
    it 'refuses a build root that expands to nothing, as configuration does' do
      helper = described_class.new({
        :file_wrapper => @file_wrapper, :actionator => double('actionator').as_null_object, :config_walkinator => ConfigWalkinator.new,
        :path_validator => @path_validator, :rake_task_registry => @rake_task_registry, :loginator => @loginator,
        :reportinator => double('reportinator').as_null_object, :system_wrapper => double('system_wrapper').as_null_object,
        :ruby_expandinator => @ruby_expandinator
      })
      helper.set_ruby_replacement( true )

      expect { helper.process_logging_path( { project: { build_root: "\#{''}" } } ) }
        .to raise_error( CeedlingException, ":project ↳ :build_root => '' names no directory. Give the build its own directory, such as 'build'." )
    end
  end

  describe '#process_log_filepath' do
    before(:each) do
      @logs = File.expand_path( '/project/build/logs' )
    end

    it 'returns an empty string when logging is explicitly disabled' do
      result = @cli_helper.process_log_filepath( @logs, false, 'ignored.log' )

      expect(result).to eq( '' )
    end

    it 'returns an empty string when neither --log nor --logfile is set' do
      result = @cli_helper.process_log_filepath( @logs, nil, '' )

      expect(result).to eq( '' )
    end

    it 'uses the explicit --logfile path when one is given, creating its directory' do
      logfile = File.join( @logs, 'nested', 'custom.log' )
      allow(@file_wrapper).to receive(:exist?).with( File.join( @logs, 'nested' ) ).and_return( false )
      expect(@file_wrapper).to receive(:mkdir).with( File.join( @logs, 'nested' ) )

      result = @cli_helper.process_log_filepath( @logs, nil, logfile )

      expect(result).to eq( File.expand_path( logfile ) )
    end

    it 'falls back to the default logfile path under logging_path when --log is enabled with no --logfile' do
      # The logging path already exists, so no mkdir call is expected here.
      allow(@file_wrapper).to receive(:exist?).with( @logs ).and_return( true )
      expect(@file_wrapper).to_not receive(:mkdir)

      result = @cli_helper.process_log_filepath( @logs, true, '' )

      expect(result).to eq( File.expand_path( File.join( @logs, DEFAULT_CEEDLING_LOGFILE ) ) )
    end
  end

  describe '#lookup_example_projects' do
    it "names each directory in the examples listing by its last path segment" do
      allow(@file_wrapper).to receive(:directory_listing).with( 'gem/examples/*' ).and_return( ['gem/examples/temp_sensor', 'gem/examples/README.md', 'gem/examples/forest'] )
      allow(@file_wrapper).to receive(:directory?) { |path| !path.end_with?( '.md' ) }

      expect(@cli_helper.lookup_example_projects( 'gem/examples' )).to eq( %w[temp_sensor forest] )
    end
  end

  describe '#run_rake_tasks' do
    before(:each) do
      @rake_application = double('rake_application')
      allow(Rake).to receive(:application).and_return( @rake_application )
    end

    it 'raises a friendlier CeedlingException when Rake reports an unrecognized task' do
      allow(@rake_application).to receive(:collect_command_line_tasks).with( ['bogus:task'] )
      allow(@rake_application).to receive(:top_level).and_raise(
        RuntimeError.new("Don't know how to build task 'bogus:task' (See the list of available tasks with `rake --tasks`)")
      )

      expect {
        @cli_helper.run_rake_tasks( ['bogus:task'] )
      }.to raise_error( CeedlingException, /Unrecognized build task 'bogus:task'/ )
    end

    it 're-raises RuntimeErrors unrelated to an unrecognized task unchanged' do
      allow(@rake_application).to receive(:collect_command_line_tasks)
      allow(@rake_application).to receive(:top_level).and_raise( RuntimeError.new('Something else entirely went wrong') )

      expect {
        @cli_helper.run_rake_tasks( ['test:all'] )
      }.to raise_error( RuntimeError, 'Something else entirely went wrong' )
    end

    it 'does not raise when Rake completes normally' do
      allow(@rake_application).to receive(:collect_command_line_tasks)
      allow(@rake_application).to receive(:top_level)

      expect { @cli_helper.run_rake_tasks( ['test:all'] ) }.to_not raise_error
    end
  end
end
