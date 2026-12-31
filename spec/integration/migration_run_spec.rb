# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# `ceedling migrate` on disk: Run, FileRun, OutputPlanner, FollowRun, TextWriter and
# ReportFile working together through a real FileWrapper, with every version step.
#
# The unit specs hold each object's own rules with files held in memory. These hold what
# the objects do together to real files: what is written where, what is left alone, and
# what a failure leaves behind. Only the interview (its safe defaults, as with --yes) and
# the final `ceedling check` (a stand-in that reads the file it is given) are not real.

require 'spec_helper'
require 'spec_integration_helper'
require 'file_tree_helper'
require 'migration_helper'
require 'stringio'
require 'migration/run'

describe 'ceedling migrate on disk (integration)' do
  include FileTreeHelper

  # Records each file `ceedling check` would be given, and what it held then
  class ReadingChecker
    attr_reader :checked

    def initialize
      @checked = []
    end

    def check(path, ruby_replacement:)
      @checked << [path, File.binread( path )]
      return Migration::CheckResult.new( status: :passed, problems: [], ruby_replacement: ruby_replacement )
    end
  end

  let( :loginator ) { MigrationHelper::CapturingLoginator.new }
  let( :checker ) { ReadingChecker.new }
  let( :app ) { Migration::App.new( ceedling_root: '/c', target_version: '1.2.3', release_version: '1.2.3', date: '2026-12-18' ) }
  let( :file_wrapper ) { FileWrapper.new( loginator: IntegrationSpecHelpers::NULL, verbosinator: IntegrationSpecHelpers::NULL ) }

  # CRLF, so a write that is not byte for byte shows on every platform
  let( :yaml ) { ":project:\r\n  :use_test_preprocessor: TRUE\r\n  :build_root: build\r\n" }

  around( :each ) do |example|
    with_tree_root do |root|
      @dir = root
      @input = File.join( root, 'project.yml' )
      write( @input, yaml )
      example.run
    end
  end

  let( :output ) { File.join( @dir, 'project.1.2.3.yml' ) }

  def run(filepath: @input, **options)
    session = Interview::Session.new( source: Interview::DefaultsSource.new, renderer: Interview::Renderer.new( output: StringIO.new ) )
    runner = Migration::Run.new( app: app, loginator: loginator, yaml_wrapper: YamlWrapper.new( { file_wrapper: nil } ),
                                 file_wrapper: file_wrapper, session: session, checker: checker )
    return runner.call( { verbosity: Verbosity::NORMAL, yes: true }.merge( options ), filepath )
  end

  def text(path)
    return File.binread( path ).force_encoding( Encoding::UTF_8 )
  end

  # Every file and directory, hidden ones too: the check copy and temporary files are
  def entries(dir = @dir)
    return Dir.glob( '**/*', File::FNM_DOTMATCH, base: dir ).reject { |entry| File.basename( entry ) == '.' }.sort
  end

  it 'writes the migration beside the input in its line endings, leaves the input, and checks what it wrote' do
    expect( run ).to eq( 0 )
    expect( text( output ) ).to include( ":use_test_preprocessor: :all\r\n" )
    expect( text( output ) ).not_to match( /[^\r]\n/ )
    expect( File.binread( @input ) ).to eq( yaml.b )
    expect( checker.checked ).to eq( [[output, File.binread( output )]] )
    expect( entries ).to eq( ['project.1.2.3.yml', 'project.yml'] )
  end

  it 'writes nothing on a dry run, and checks a hidden copy it then removes' do
    expect( run( dry_run: true ) ).to eq( 0 )
    hidden, bytes = checker.checked.first
    expect( File.dirname( hidden ) ).to eq( @dir )
    expect( bytes ).to include( ':use_test_preprocessor: :all'.b )
    expect( entries ).to eq( ['project.yml'] )
  end

  it 'migrates in place only with --force, keeping the original bytes as .bak' do
    expect( run( in_place: true, yes: false ) ).to eq( 1 )
    expect( File.binread( @input ) ).to eq( yaml.b )
    expect( run( in_place: true, force: true ) ).to eq( 0 )
    expect( File.binread( "#{@input}.bak" ) ).to eq( yaml.b )
    expect( text( @input ) ).to include( ':use_test_preprocessor: :all' )
    expect( entries ).to eq( ['project.yml', 'project.yml.bak'] )
  end

  it 'leaves an existing output alone without --force, and replaces it with --force' do
    write( output, 'keep' )
    expect( run ).to eq( 1 )
    expect( File.binread( output ) ).to eq( 'keep' )
    expect( run( force: true ) ).to eq( 0 )
    expect( text( output ) ).to include( ':use_test_preprocessor: :all' )
  end

  it 'writes the report beside the output, and finishes, saying why, when the report cannot be written' do
    expect( run( report: '' ) ).to eq( 0 )
    expect( text( "#{output}.migration.log" ) ).to include( 'REWRITTEN', "-----------------\nMIGRATION SUMMARY\n-----------------\n" )

    expect( run( force: true, report: File.join( @dir, 'none', 'r.log' ) ) ).to eq( 0 )
    expect( loginator.text( Verbosity::ERRORS ) ).to include( 'The report could not be written: ' )
    expect( File.exist?( File.join( @dir, 'none' ) ) ).to be( false )
  end

  {
    'YAML it cannot parse'                 => ":project:\n  :a: [1, 2\n",
    'YAML Ceedling would refuse to load'   => ":project:\n  :a: !ruby/object:Object {}\n"
  }.each do |what, bad|
    it "writes nothing for #{what}" do
      write( @input, bad )
      expect( run ).to eq( 1 )
      expect( entries ).to eq( ['project.yml'] )
    end
  end

  it 'refuses an input that is missing or a directory, writing nothing' do
    expect( run( filepath: File.join( @dir, 'none.yml' ) ) ).to eq( 1 )
    FileUtils.mkdir_p( File.join( @dir, 'dir.yml' ) )
    expect( run( filepath: File.join( @dir, 'dir.yml' ) ) ).to eq( 1 )
    expect( loginator.text ).to include( 'none.yml was not found', 'dir.yml was not found' )
    expect( entries ).to eq( ['dir.yml', 'project.yml'] )
  end

  describe 'with --follow' do
    let( :yaml ) do
      ":project:\n  :use_test_preprocessor: TRUE\n  :build_root: build\n" \
        ":mixins:\n  :enabled:\n    - extra\n    - more/second.yml\n  :load_paths:\n    - more\n"
    end

    before( :each ) do
      write( File.join( @dir, 'more', 'extra.yml' ), ":project:\n  :use_test_preprocessor: FALSE\n" )
      write( File.join( @dir, 'more', 'second.yml' ), ":defines:\n  :test:\n    - A\n" )
    end

    it 'writes each mixin beside itself and points the parent at them' do
      expect( run( follow: true ) ).to eq( 0 )
      expect( text( File.join( @dir, 'more', 'extra.1.2.3.yml' ) ) ).to include( ':use_test_preprocessor: :none' )
      expect( text( output ) ).to include( "- more/extra.1.2.3.yml\n    - more/second.1.2.3.yml\n" )
      expect( entries ).to eq( ['more', 'more/extra.1.2.3.yml', 'more/extra.yml', 'more/second.1.2.3.yml', 'more/second.yml',
                                'project.1.2.3.yml', 'project.yml'] )
    end

    it 'migrates every file in place with --force, keeping each original as .bak and the names as they were' do
      expect( run( follow: true, in_place: true, force: true ) ).to eq( 0 )
      expect( text( @input ) ).to include( "- extra\n    - more/second.yml\n" )
      expect( text( File.join( @dir, 'more', 'extra.yml' ) ) ).to include( ':use_test_preprocessor: :none' )
      expect( entries.grep( /\.bak\z/ ) ).to eq( ['more/extra.yml.bak', 'more/second.yml.bak', 'project.yml.bak'] )
    end

    it 'writes nothing at all when the mixins form a cycle' do
      write( File.join( @dir, 'more', 'second.yml' ), ":mixins:\n  :enabled:\n    - more/extra.yml\n" )
      write( File.join( @dir, 'more', 'extra.yml' ), ":mixins:\n  :enabled:\n    - more/second.yml\n" )
      expect( run( follow: true ) ).to eq( 1 )
      expect( entries.grep( /1\.2\.3/ ) ).to be_empty
    end

    it 'skips a mixin whose output a directory blocks, and writes the rest' do
      write( File.join( @dir, 'more', 'extra.1.2.3.yml', 'keep' ), 'k' )
      expect( run( follow: true, force: true ) ).to eq( 0 )
      expect( File.binread( File.join( @dir, 'more', 'extra.1.2.3.yml', 'keep' ) ) ).to eq( 'k' )
      expect( File.exist?( File.join( @dir, 'more', 'second.1.2.3.yml' ) ) ).to be( true )
      expect( text( output ) ).to include( "- extra\n    - more/second.1.2.3.yml\n" )
      expect( entries.grep( /\.tmp\z/ ) ).to be_empty
    end

    it 'skips a mixin it cannot read, and writes the rest' do
      write( File.join( @dir, 'more', 'second.yml' ), ":defines: [\n" )
      expect( run( follow: true ) ).to eq( 0 )
      expect( File.exist?( File.join( @dir, 'more', 'extra.1.2.3.yml' ) ) ).to be( true )
      expect( File.exist?( File.join( @dir, 'more', 'second.1.2.3.yml' ) ) ).to be( false )
      expect( text( output ) ).to include( "- more/extra.1.2.3.yml\n    - more/second.yml\n" )
    end
  end
end
