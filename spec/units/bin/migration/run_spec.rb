# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'tmpdir'
require 'fileutils'
require 'stringio'
require 'migration/run'
require 'migration/migrator'
require 'migration/rules/v1_0_0_project'
require 'migration/rules/final'

describe Migration::Run do
  # Stands in for the child-process check
  class FakeChecker
    attr_reader :checked

    def initialize(result)
      @result = result
      @checked = []
    end

    def check(path, ruby_replacement:)
      @checked << [path, File.read( path ), ruby_replacement]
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
  let( :checker ) { FakeChecker.new( passed ) }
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

  around( :each ) do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      @input = File.join( dir, 'project.yml' )
      File.write( @input, yaml )
      example.run
    end
  end

  before( :each ) do
    steps = [Migration::Step.new( '1.0.0', Migration::V1_0_0::Project::RULES ), Migration::Step.new( 'final', Migration::Final::RULES )]
    allow( Migration::Registry ).to receive( :steps_from ).and_return( steps )
  end

  def run(filepath: @input, with_session: session, with_checker: checker, **options)
    runner = described_class.new( app: app, loginator: loginator, yaml_wrapper: YamlWrapper.new( { file_wrapper: nil } ),
                                  session: with_session, checker: with_checker )
    return runner.call( { verbosity: Verbosity::NORMAL }.merge( options ), filepath )
  end

  let( :output ) { File.join( @dir, 'project.1.2.3.yml' ) }

  it 'migrates, writes the output beside the input, checks it, and exits 0' do
    expect( run( yes: true ) ).to eq( 0 )
    expect( File.read( output, encoding: 'UTF-8' ) ).to eq( <<~YAML )
      # Migrated by Ceedling 1.2.3 from project.yml on 2026-12-17 (ceedling migrate, beta)
      :project:
        :use_exceptions: FALSE
        :use_test_preprocessor: :all
        :build_root: build

      :test_build:
        :graceful_fail: TRUE
    YAML
    expect( File.read( @input ) ).to eq( yaml )
    expect( checker.checked.map( &:first ) ).to eq( [output] )
    text = loginator.text
    expect( text ).to include( "Migrating #{@input} ➡️ #{output}", 'Source era: Ceedling 0.31.x' )
    # The line column is as wide as the widest reference in the file
    expect( text ).to include( 'Line 3  REWRITTEN     :project ↳ :use_test_preprocessor  TRUE ➡️ :all' )
    expect( text ).to include( 'Line 5  REMOVED       :project ↳ :use_deep_dependencies — dependency tracking is built in now; 1 comment dropped (line 4)' )
    expect( text ).to include( 'Line 7  MOVED         :graceful_fail ➡️ :test_build ↳ :graceful_fail (now line 8)' )
    expect( text ).to include( 'Action required: <none>', '🟢 Very likely ready to use as is.' )
  end

  it 'writes nothing on a dry run, but checks a hidden copy and removes it' do
    expect( run( dry_run: true ) ).to eq( 0 )
    expect( File.exist?( output ) ).to be( false )
    hidden, text, = checker.checked.first
    expect( File.basename( hidden ) ).to start_with( '.project.migrate-check-' )
    expect( text ).to include( ':test_build:' )
    expect( Dir.children( @dir ) ).to eq( ['project.yml'] )
    expect( loginator.text ).to include( '(dry run: nothing written)' )
  end

  it 'writes a report file when asked' do
    run( dry_run: true, report: '' )
    report = File.read( "#{output}.migration.log", encoding: 'UTF-8' )
    expect( report ).to include( 'REWRITTEN', 'Migration summary:', 'Very likely ready to use' )
    expect( report ).not_to include( '🟢' )
  end

  it 'still finishes, logging why, when the report file cannot be written' do
    expect( run( dry_run: true, report: File.join( @dir, 'no', 'such', 'r.log' ) ) ).to eq( 0 )
    expect( loginator.text( Verbosity::ERRORS ) ).to include( 'The report could not be written: ' )
  end

  it 'overwrites in place only with --force, keeping a .bak' do
    expect( run( in_place: true ) ).to eq( 1 )
    expect( File.read( @input ) ).to eq( yaml )
    expect( run( in_place: true, force: true ) ).to eq( 0 )
    expect( File.read( "#{@input}.bak" ) ).to eq( yaml )
    expect( File.read( @input ) ).to include( ':test_build:' )
  end

  it 'refuses to overwrite an existing output and says why' do
    File.write( output, 'keep' )
    expect( run ).to eq( 1 )
    expect( File.read( output ) ).to eq( 'keep' )
    expect( loginator.text ).to include( '🔴 Not ready to use. Nothing was written.', 'use --force' )
  end

  it 'reports unreadable YAML with its line and writes nothing' do
    File.write( @input, ":project:\n  :a: [1, 2\n" )
    expect( run ).to eq( 1 )
    expect( loginator.text( Verbosity::ERRORS ) ).to match( /Line \d+\s+ERROR\s+YAML syntax error/ )
    expect( File.exist?( output ) ).to be( false )
  end

  it 'reports YAML that parses but loads unsafely, as Ceedling would refuse it, and writes nothing' do
    File.write( @input, ":project:\n  :a: !ruby/object:Object {}\n" )
    expect( run ).to eq( 1 )
    expect( loginator.text( Verbosity::ERRORS ) ).to include( 'not permitted by safe YAML loading' )
    expect( File.exist?( output ) ).to be( false )
  end

  it 'exits 2, writing nothing, when the user quits the interview' do
    File.write( @input, ":project:\n  :options_paths:\n    - opts\n" )
    quitting = Interview::Session.new( source: QuittingSource.new, renderer: Interview::Renderer.new( output: StringIO.new ) )
    expect( run( with_session: quitting ) ).to eq( 2 )
    expect( File.exist?( output ) ).to be( false )
    expect( loginator.text ).to include( '🔴 Not ready to use. Nothing was written. Stopped at your request.' )
  end

  it 'turns check problems into warnings and action items' do
    problems = Migration::CheckResult.new( status: :problems, problems: [['ERROR', 'bad path'], ['WARNING', 'odd']], ruby_replacement: false )
    expect( run( with_checker: FakeChecker.new( problems ) ) ).to eq( 0 )
    text = loginator.text
    expect( text ).to match( /^File\s+WARNING\s+ceedling check: bad path$/ ).and match( /^File\s+NOTICE\s+ceedling check: odd$/ )
    expect( text ).to include( 'Action required (1):', '🟠' )
  end

  it 'passes --ruby-replacement along when inline Ruby remains' do
    File.write( @input, ":project:\n  :build_root: \"\#{ENV['B']}\"\n" )
    run
    expect( checker.checked.first.last ).to be( true )
  end

  it 'does not check a file that is not a project file' do
    File.write( @input, ":paths:\n  :test: [t]\n" )
    expect( run ).to eq( 0 )
    expect( checker.checked ).to be_empty
  end

  it 'lists unchanged lines and evidence at OBNOXIOUS' do
    run( verbosity: Verbosity::OBNOXIOUS )
    text = loginator.text( Verbosity::OBNOXIOUS )
    expect( text ).to include( 'Lines 1–2  UNCHANGED     :project', 'Line 6     UNCHANGED     :project' )
    expect( text ).to include( '  • :graceful_fail at the top level' )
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
      FileUtils.mkdir_p( File.join( @dir, 'more' ) )
      File.write( File.join( @dir, 'more', 'extra.yml' ), ":project:\n  :use_test_preprocessor: FALSE\n" )
      File.write( File.join( @dir, 'more', 'second.yml' ), ":defines:\n  :test:\n    - A\n" )
    end

    it 'migrates each mixin beside itself and points the parent at the migrated files' do
      expect( run( yes: true, follow: true ) ).to eq( 0 )
      expect( File.read( File.join( @dir, 'more', 'extra.1.2.3.yml' ), encoding: 'UTF-8' ) ).to include( ':use_test_preprocessor: :none' )
      expect( File.exist?( File.join( @dir, 'more', 'second.1.2.3.yml' ) ) ).to be( true )
      migrated = File.read( output, encoding: 'UTF-8' )
      expect( migrated ).to include( "- more/extra.1.2.3.yml\n    - more/second.1.2.3.yml\n    - missing\n" )
      text = loginator.text( Verbosity::NORMAL )
      expect( text ).to match( /SKIPPED +Mixin missing not migrated — no file it names could be found/ )
      expect( text ).to include( 'Migration summary ⏩️ 3 files' )
    end

    it 'leaves the names alone in place, and writes nothing in a dry run' do
      expect( run( yes: true, follow: true, dry_run: true ) ).to eq( 0 )
      expect( Dir.glob( File.join( @dir, '**', '*.1.2.3.yml' ) ) ).to be_empty
      expect( run( yes: true, follow: true, in_place: true, force: true ) ).to eq( 0 )
      expect( File.read( @input, encoding: 'UTF-8' ) ).to include( "- extra\n    - more/second.yml\n" )
      expect( File.read( File.join( @dir, 'more', 'extra.yml' ), encoding: 'UTF-8' ) ).to include( ':use_test_preprocessor: :none' )
    end

    it 'skips a mixin that cannot be read, and still migrates the rest' do
      File.write( File.join( @dir, 'more', 'second.yml' ), ":defines: [\n" )
      expect( run( yes: true, follow: true ) ).to eq( 0 )
      migrated = File.read( output, encoding: 'UTF-8' )
      expect( migrated ).to include( "- more/extra.1.2.3.yml\n    - more/second.yml\n" )
      text = loginator.text( Verbosity::NORMAL )
      expect( text ).to match( %r{SKIPPED +Mixin more/second\.yml not migrated — YAML syntax error} )
      expect( text ).to match( /Not every file is ready to use: .*second\.yml could not be migrated\./ )
    end

    it 'skips a mixin whose output exists and may not be overwritten, writing no mixin over it' do
      taken = File.join( @dir, 'more', 'extra.1.2.3.yml' )
      File.write( taken, "kept\n" )
      expect( run( yes: true, follow: true ) ).to eq( 0 )
      expect( File.read( taken ) ).to eq( "kept\n" )
      expect( File.read( output, encoding: 'UTF-8' ) ).to include( "- extra\n    - more/second.1.2.3.yml\n" )
      expect( loginator.text( Verbosity::NORMAL ) ).to match( /SKIPPED +Mixin extra not migrated — .*--force/ )
    end

    it 'reports a mixin that fails as it is written, and still finishes the rest' do
      blocked = File.join( @dir, 'more', 'extra.1.2.3.yml' )
      FileUtils.mkdir_p( blocked )
      File.write( File.join( blocked, 'keep' ), '' )
      expect( run( yes: true, follow: true, force: true ) ).to eq( 0 )
      expect( File.directory?( blocked ) ).to be( true )
      expect( File.exist?( File.join( @dir, 'more', 'second.1.2.3.yml' ) ) ).to be( true )
      expect( File.read( output, encoding: 'UTF-8' ) ).to include( "- extra\n    - more/second.1.2.3.yml\n" )
      expect( loginator.text( Verbosity::NORMAL ) ).to match( /SKIPPED +Mixin extra not migrated — .*could not be written/ )
    end

    it 'fails before writing anything when the mixins form a cycle' do
      File.write( File.join( @dir, 'more', 'second.yml' ), ":mixins:\n  :enabled:\n    - more/extra.yml\n" )
      File.write( File.join( @dir, 'more', 'extra.yml' ), ":mixins:\n  :enabled:\n    - more/second.yml\n" )
      expect( run( yes: true, follow: true ) ).to eq( 1 )
      expect( Dir.glob( File.join( @dir, '**', '*.1.2.3.yml' ) ) ).to be_empty
      expect( loginator.text( Verbosity::NORMAL ) ).to match( /Mixins form a cycle/ )
    end

    it 'lists what became of each mixin at --verbose, and suggests --follow without it' do
      run( yes: true, follow: true, verbosity: Verbosity::OBNOXIOUS )
      expect( loginator.text( Verbosity::OBNOXIOUS ) ).to match( /Referenced: +extra migrated ⏩️ .*extra\.1\.2\.3\.yml · more\/second\.yml migrated .* · missing skipped/ )
      run( yes: true, force: true, verbosity: Verbosity::OBNOXIOUS )
      expect( loginator.text( Verbosity::OBNOXIOUS ) ).to match( /Referenced: +3 mixin files not migrated \(use --follow\)/ )
    end
  end
end

describe Migration::Migrator do
  it 'runs a migration for its injected objects and returns the exit code' do
    loginator = MigrationHelper::CapturingLoginator.new
    migrator = described_class.new( loginator: loginator, yaml_wrapper: YamlWrapper.new( { file_wrapper: nil } ) )
    code = migrator.migrate( { verbosity: Verbosity::NORMAL }, '/no/such/project.yml',
                             { ceedling_root: '/c', target_version: '1.2.3', release_version: nil } )
    expect( code ).to eq( 1 )
    expect( loginator.text ).to include( 'was not found' )
  end
end
