# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'in_memory_file_wrapper'
require 'stringio'
require 'migration/run'
require 'migration/migrator'
require 'migration/rules/v1_0_0_project'
require 'migration/rules/final'

describe Migration::Run do
  # Stands in for the child-process check, reading the file it is given as `ceedling check`
  # would
  class FakeChecker
    attr_reader :checked

    def initialize(result, files)
      @result = result
      @files = files
      @checked = []
    end

    def check(path, ruby_replacement:)
      @checked << [path, @files[path], ruby_replacement]
      return @result
    end
  end

  # A session whose every question is ended by the user
  class QuittingSource
    def interactive? = true

    def answer(question, _renderer)
      raise Interview::Aborted.new( :quit, question_id: question.id )
    end
  end

  let( :loginator ) { MigrationHelper::CapturingLoginator.new }
  let( :passed ) { Migration::CheckResult.new( status: :passed, problems: [], ruby_replacement: false ) }
  let( :checker ) { FakeChecker.new( passed, files ) }
  let( :session ) { Interview::Session.new( source: Interview::DefaultsSource.new, renderer: Interview::Renderer.new( output: StringIO.new ) ) }
  let( :app ) { Migration::App.new( ceedling_root: '/c', target_version: '1.2.3', release_version: '1.2.3', date: '2026-12-17' ) }

  let( :yaml ) do
    <<~YAML
      :project:
        :use_exceptions: FALSE
        :use_test_preprocessor: TRUE
        # tracked deeply
        :use_deep_dependencies: TRUE
        :build_root: build
      :graceful_fail: TRUE
    YAML
  end

  let( :files ) { InMemoryFileWrapper.new }

  before( :each ) do
    @dir = File.expand_path( '/w' )
    @input = File.join( @dir, 'project.yml' )
    files.add( @input, yaml )
  end

  # A file's text as written
  def text_of(path)
    return files[path]&.dup&.force_encoding( Encoding::UTF_8 )
  end

  def migrated_paths
    return files.paths.grep( /\.1\.2\.3\.yml\z/ )
  end

  before( :each ) do
    steps = [Migration::Step.new( '1.0.0', Migration::V1_0_0::Project::RULES ), Migration::Step.new( 'final', Migration::Final::RULES )]
    allow( Migration::Registry ).to receive( :steps_from ).and_return( steps )
  end

  def run(filepath: @input, with_session: session, with_checker: checker, with_loginator: loginator, **options)
    runner = described_class.new( app: app, loginator: with_loginator, yaml_wrapper: YamlWrapper.new( { file_wrapper: nil } ), file_wrapper: files,
                                  session: with_session, checker: with_checker )
    return runner.call( { verbosity: Verbosity::NORMAL }.merge( options ), filepath )
  end

  let( :output ) { File.join( @dir, 'project.1.2.3.yml' ) }

  it 'migrates, writes the output beside the input, checks it, and exits 0' do
    expect( run( yes: true ) ).to eq( 0 )
    expect( text_of( output ) ).to eq( <<~YAML )
      # Migrated by Ceedling 1.2.3 from project.yml on 2026-12-17 (ceedling migrate, beta)
      :project:
        :use_exceptions: FALSE
        :use_test_preprocessor: :all
        :build_root: build

      :test_build:
        :graceful_fail: TRUE
    YAML
    expect( text_of( @input ) ).to eq( yaml )
    expect( checker.checked.map( &:first ) ).to eq( [output] )
    text = loginator.text
    expect( text ).to start_with( "Migrating #{@input} ➡️ #{output}...\n" )
    # The source era is for --verbose
    expect( text ).not_to include( 'Source era' )
    # The line column is as wide as the widest reference, and the label column as the widest label shown
    expect( text ).to include( 'Line 3  REWRITTEN :project ↳ :use_test_preprocessor  TRUE ➡️ :all' )
    expect( text ).to include( 'Line 5  REMOVED   :project ↳ :use_deep_dependencies (dependency tracking is built in now; 1 comment dropped from line 4)' )
    expect( text ).to include( 'Line 7  MOVED     :graceful_fail ➡️ :test_build ↳ :graceful_fail (now line 8; test build options live under :test_build now)' )
    expect( text ).to include( "        ADDED     Provenance header comment\n" )
    expect( text ).not_to include( '—' )
    expect( text ).to include( "--------------------\n🟢 MIGRATION SUMMARY\n--------------------\nCHANGES:  " )
    expect( text ).to end_with( "Action required: <none>\n🟢 #{output} is very likely ready to use as is. " \
                                'All changes were automatic or answered, and Ceedling accepted the result.' )
  end

  it 'writes nothing on a dry run, but checks a hidden copy and removes it' do
    expect( run( dry_run: true ) ).to eq( 0 )
    expect( files.exist?( output ) ).to be( false )
    hidden, text, = checker.checked.first
    expect( File.basename( hidden ) ).to start_with( '.project.migrate-check-' )
    expect( text ).to include( ':test_build:' )
    expect( files.paths ).to eq( [@input] )
    expect( loginator.text ).to include( '(dry run: nothing written)' )
  end

  it 'writes a report file when asked' do
    run( dry_run: true, report: '' )
    report = text_of( "#{output}.migration.log" )
    expect( report ).to include( 'REWRITTEN', "-----------------\nMIGRATION SUMMARY\n-----------------\n", "#{output} would very likely be ready to use" )
    expect( report ).not_to include( '🟢' )
  end

  it 'still finishes, logging why, when the report file cannot be written' do
    expect( run( dry_run: true, report: File.join( @dir, 'no', 'such', 'r.log' ) ) ).to eq( 0 )
    expect( loginator.text( Verbosity::ERRORS ) ).to include( 'The report could not be written: ' )
  end

  it 'overwrites in place only with --force, keeping a .bak' do
    expect( run( in_place: true ) ).to eq( 1 )
    expect( text_of( @input ) ).to eq( yaml )
    expect( run( in_place: true, force: true ) ).to eq( 0 )
    expect( text_of( "#{@input}.bak" ) ).to eq( yaml )
    expect( text_of( @input ) ).to include( ':test_build:' )
  end

  it 'refuses to overwrite an existing output and says why' do
    files.add( output, 'keep' )
    expect( run ).to eq( 1 )
    expect( text_of( output ) ).to eq( 'keep' )
    expect( loginator.text ).to include( "🔴 #{output} was not written.", 'use --force' )
  end

  it 'reports unreadable YAML with its line and writes nothing' do
    files.add( @input, ":project:\n  :a: [1, 2\n" )
    expect( run ).to eq( 1 )
    expect( loginator.text( Verbosity::ERRORS ) ).to match( /Line \d+\s+ERROR\s+YAML syntax error/ )
    expect( files.exist?( output ) ).to be( false )
  end

  it 'reports YAML that parses but loads unsafely, as Ceedling would refuse it, and writes nothing' do
    files.add( @input, ":project:\n  :a: !ruby/object:Object {}\n" )
    expect( run ).to eq( 1 )
    expect( loginator.text( Verbosity::ERRORS ) ).to include( 'not permitted by safe YAML loading' )
    expect( files.exist?( output ) ).to be( false )
  end

  it 'exits 2, writing nothing, when the user quits the interview' do
    files.add( @input, ":project:\n  :options_paths:\n    - opts\n" )
    quitting = Interview::Session.new( source: QuittingSource.new, renderer: Interview::Renderer.new( output: StringIO.new ) )
    expect( run( with_session: quitting ) ).to eq( 2 )
    expect( files.exist?( output ) ).to be( false )
    expect( loginator.text ).to end_with( "🔴 #{output} was not written. Stopped at your request." )
  end

  it 'turns check problems into warnings and action items' do
    problems = Migration::CheckResult.new( status: :problems, problems: [['ERROR', 'bad path'], ['WARNING', 'odd']], ruby_replacement: false )
    expect( run( with_checker: FakeChecker.new( problems, files ) ) ).to eq( 0 )
    text = loginator.text
    expect( text ).to match( /^File\s+WARNING\s+ceedling check: bad path$/ ).and match( /^File\s+NOTICE\s+ceedling check: odd$/ )
    expect( text ).to include( 'Action required (1):', '🟠' )
  end

  it 'passes --ruby-replacement along when inline Ruby remains' do
    files.add( @input, ":project:\n  :build_root: \"\#{ENV['B']}\"\n" )
    run
    expect( checker.checked.first.last ).to be( true )
  end

  it 'does not check a file that is not a project file' do
    files.add( @input, ":paths:\n  :test: [t]\n" )
    expect( run ).to eq( 0 )
    expect( checker.checked ).to be_empty
  end

  it 'lists unchanged lines and evidence at OBNOXIOUS' do
    run( verbosity: Verbosity::OBNOXIOUS )
    text = loginator.text( Verbosity::OBNOXIOUS )
    expect( text ).to include( 'Lines 1–2  UNCHANGED :project', 'Line 6     UNCHANGED :project' )
    expect( text ).to include( "Source era: Ceedling 0.31.x (from old configuration found)\n", '  • :graceful_fail at the top level' )
  end

  it 'reports an internal failure as an error and exits 1' do
    allow( Migration::Registry ).to receive( :steps_from ).and_raise( RuntimeError, 'kaboom' )
    expect( run ).to eq( 1 )
    expect( loginator.text ).to include( 'Internal error (RuntimeError): kaboom' )
  end

  it 'reports a bad command line in the summary' do
    expect( run( from: 'nonsense' ) ).to eq( 1 )
    expect( loginator.text ).to include( '--from nonsense' )
  end

  describe 'with --follow' do
    let( :yaml ) do
      <<~YAML
        :project:
          :use_test_preprocessor: TRUE
          :build_root: build
        :mixins:
          :enabled:
            - extra
            - more/second.yml
            - missing
          :load_paths:
            - more
      YAML
    end

    before( :each ) do
      files.add( File.join( @dir, 'more', 'extra.yml' ), ":project:\n  :use_test_preprocessor: FALSE\n" )
      files.add( File.join( @dir, 'more', 'second.yml' ), ":defines:\n  :test:\n    - A\n" )
    end

    it 'migrates each mixin beside itself and points the parent at the migrated files' do
      expect( run( yes: true, follow: true ) ).to eq( 0 )
      expect( text_of( File.join( @dir, 'more', 'extra.1.2.3.yml' ) ) ).to include( ':use_test_preprocessor: :none' )
      expect( files.exist?( File.join( @dir, 'more', 'second.1.2.3.yml' ) ) ).to be( true )
      migrated = text_of( output )
      expect( migrated ).to include( "- more/extra.1.2.3.yml\n    - more/second.1.2.3.yml\n    - missing\n" )
      text = loginator.text( Verbosity::NORMAL )
      expect( text ).to match( /SKIPPED +Mixin missing not migrated \(no file it names could be found\)/ )
      # A skipped mixin leaves the run orange
      expect( text ).to include( "----------------------------\n🟠 OVERALL MIGRATION SUMMARY\n----------------------------\n" )
      extra = Regexp.escape( File.join( @dir, 'more', 'extra.1.2.3.yml' ) )
      expect( text ).to match( /^\S+ #{extra} +CHANGES \d+  NOTICES \d+  WARNINGS \d+  ERRORS 0$/ )
      expect( text ).to match( /^\S+ #{extra} (is|would)/ )
    end

    it 'leaves the names alone in place, and writes nothing in a dry run' do
      expect( run( yes: true, follow: true, dry_run: true ) ).to eq( 0 )
      expect( migrated_paths ).to be_empty
      expect( run( yes: true, follow: true, in_place: true, force: true ) ).to eq( 0 )
      expect( text_of( @input ) ).to include( "- extra\n    - more/second.yml\n" )
      expect( text_of( File.join( @dir, 'more', 'extra.yml' ) ) ).to include( ':use_test_preprocessor: :none' )
    end

    it 'skips a mixin that cannot be read, and still migrates the rest' do
      files.add( File.join( @dir, 'more', 'second.yml' ), ":defines: [\n" )
      expect( run( yes: true, follow: true ) ).to eq( 0 )
      migrated = text_of( output )
      expect( migrated ).to include( "- more/extra.1.2.3.yml\n    - more/second.yml\n" )
      text = loginator.text( Verbosity::NORMAL )
      expect( text ).to match( %r{SKIPPED +Mixin more/second\.yml not migrated \(YAML syntax error} )
      expect( text ).to match( /^🔴 #{Regexp.escape( File.join( @dir, 'more', 'second.1.2.3.yml' ) )} was not written\. YAML syntax error/ )
    end

    it 'skips a mixin whose output exists and may not be overwritten, writing no mixin over it' do
      taken = File.join( @dir, 'more', 'extra.1.2.3.yml' )
      files.add( taken, "kept\n" )
      expect( run( yes: true, follow: true ) ).to eq( 0 )
      expect( text_of( taken ) ).to eq( "kept\n" )
      expect( text_of( output ) ).to include( "- extra\n    - more/second.1.2.3.yml\n" )
      expect( loginator.text( Verbosity::NORMAL ) ).to match( /SKIPPED +Mixin extra not migrated \(.*--force/ )
    end

    it 'reports a mixin that fails as it is written, and still finishes the rest' do
      blocked = File.join( @dir, 'more', 'extra.1.2.3.yml' )
      files.mkdir( blocked )
      files.add( File.join( blocked, 'keep' ), '' )
      expect( run( yes: true, follow: true, force: true ) ).to eq( 0 )
      expect( files.directory?( blocked ) ).to be( true )
      expect( files.exist?( File.join( @dir, 'more', 'second.1.2.3.yml' ) ) ).to be( true )
      expect( text_of( output ) ).to include( "- extra\n    - more/second.1.2.3.yml\n" )
      expect( loginator.text( Verbosity::NORMAL ) ).to match( /SKIPPED +Mixin extra not migrated \(.*could not be written/ )
    end

    it 'fails before writing anything when the mixins form a cycle' do
      files.add( File.join( @dir, 'more', 'second.yml' ), ":mixins:\n  :enabled:\n    - more/extra.yml\n" )
      files.add( File.join( @dir, 'more', 'extra.yml' ), ":mixins:\n  :enabled:\n    - more/second.yml\n" )
      expect( run( yes: true, follow: true ) ).to eq( 1 )
      expect( migrated_paths ).to be_empty
      expect( loginator.text( Verbosity::NORMAL ) ).to match( /Mixins form a cycle/ )
    end

    it 'suggests --follow at --verbose when mixins were not migrated, and not with it' do
      hint = '3 mixin files not migrated (use --follow to migrate them too)'
      run( yes: true, verbosity: Verbosity::OBNOXIOUS )
      expect( loginator.text( Verbosity::OBNOXIOUS ) ).to match( /^File +NOTICE +#{Regexp.escape( hint )}$/ )
      expect( loginator.text( Verbosity::NORMAL ) ).not_to include( hint )

      followed = MigrationHelper::CapturingLoginator.new
      run( yes: true, follow: true, force: true, verbosity: Verbosity::OBNOXIOUS, with_loginator: followed )
      expect( followed.text( Verbosity::OBNOXIOUS ) ).not_to include( 'mixin files not migrated' )
    end
  end
end

describe Migration::Migrator do
  it 'runs a migration for its injected objects and returns the exit code' do
    loginator = MigrationHelper::CapturingLoginator.new
    migrator = described_class.new( loginator: loginator, yaml_wrapper: YamlWrapper.new( { file_wrapper: nil } ), file_wrapper: InMemoryFileWrapper.new )
    code = migrator.migrate( { verbosity: Verbosity::NORMAL }, '/no/such/project.yml',
                             { ceedling_root: '/c', target_version: '1.2.3', release_version: nil } )
    expect( code ).to eq( 1 )
    expect( loginator.text ).to include( 'was not found' )
  end
end
