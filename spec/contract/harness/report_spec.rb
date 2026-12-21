# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fileutils'
require 'yaml'
require 'contract/report'
require 'contract/tree_writer'

describe Contract::Report do

  # A report of a build the probe saw nothing of, so only what is on disk shows
  def report( workspace, **options )
    defaults = { probe: {}, output: '', status: 0, workspace: workspace, tree: {}, mock_prefix: 'mock_' }
    return described_class.build( **defaults.merge( options ) )
  end

  # Writes the listing of shortened roots, marker to root, as Ceedling writes it
  def list_roots( workspace, build_root, roots )
    dir = File.join( workspace.app, build_root )
    FileUtils.mkdir_p( dir )
    File.write( File.join( dir, 'build_roots.yml' ), YAML.dump( roots ) )
  end

  context 'the shortened roots in placements' do
    it "lists the markers from the listing in the configured build root" do
      Contract::Workspace.create do |workspace|
        list_roots( workspace, 'out/build', { '_inc_1234ABCD' => File.join( workspace.far, 'inc' ) } )

        placements = report( workspace, build_root: 'out/build' )['placements']
        expect( placements['build_roots'] ).to eq( '_inc_<hash>' => '%{far}/inc' )
      end
    end

    it 'leaves the key out when the build root holds no listing' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace )['placements'] ).not_to have_key( 'build_roots' )
      end
    end

    # A marker's digits are masked, so two roots whose names match share one key
    it 'fails on two roots whose markers normalize alike, naming both, rather than keep one' do
      Contract::Workspace.create do |workspace|
        list_roots( workspace, 'build', {
          '_inc_1234ABCD' => File.join( workspace.far, 'a', 'inc' ),
          '_inc_89ABCDEF' => File.join( workspace.far, 'b', 'inc' )
        } )

        expect { report( workspace ) }.to raise_error( %r{_inc_<hash>.*'%\{far\}/a/inc'.*'%\{far\}/b/inc'}m )
      end
    end
  end

  # Ceedling's threads may print a WARNING or NOTICE between a heading and the blank line
  # around it, so a heading that stands alone does so apart from those lines
  context 'the stages of a build' do
    def stages_of( workspace, lines )
      text = ['Ceedling set up completed in 1 milliseconds', '', *lines].join( "\n" )
      return report( workspace, output: text )['outcome']['stages']
    end

    let( :ingesting ) { ['Ingesting Test Configurations', '-----------------------------', 'Collecting search paths for test_a.c...', ''] }

    it 'keeps a heading a WARNING follows before its blank line' do
      Contract::Workspace.create do |workspace|
        stages = stages_of( workspace, [*ingesting, 'Determining Files to Be Generated...', 'WARNING: No function prototypes found by CMock in board', '', 'Mocking', '-------', 'Generating mock for a.h...'] )

        expect( stages ).to eq(
          'Ingesting Test Configurations'        => ['Collecting search paths for test_a.c...'],
          'Determining Files to Be Generated...' => [],
          'Mocking'                              => ['Generating mock for a.h...']
        )
      end
    end

    it 'keeps a heading a NOTICE precedes after its blank line' do
      Contract::Workspace.create do |workspace|
        stages = stages_of( workspace, [*ingesting, 'NOTICE: Isolated a.h', 'Determining Files to Be Generated...', '', 'Mocking', '-------', 'Generating mock for a.h...'] )

        expect( stages.keys ).to eq( ['Ingesting Test Configurations', 'Determining Files to Be Generated...', 'Mocking'] )
      end
    end

    # A coverage leg may leave its plugin's summaries on. Their text varies with the tool's
    # version and ends no line `...`, so only their headings show.
    it "keeps a coverage summary's text out of its headings' stages" do
      Contract::Workspace.create do |workspace|
        summary = [
          'Executing', '---------', 'Running test_m.out...', 'test_m.c:5:test_twice:PASS', '', '-----------------------',
          '1 Tests 0 Failures 0 Ignored ', 'OK', '', '---------------------------', 'GCOV: CODE COVERAGE SUMMARY',
          '---------------------------', '', 'test/test_m', '-----------', 'm.c | Lines executed:100.00% of 1', 'm.c | No branches', '',
          'Untested Source Files', '---------------------', 'util.c | No tests executed: 0% coverage', ''
        ]

        expect( stages_of( workspace, summary ) ).to eq(
          'Executing'                   => ['Running test_m.out...'],
          'GCOV: CODE COVERAGE SUMMARY' => [],
          'test/test_m'                 => [],
          'Untested Source Files'       => []
        )
      end
    end

    it 'takes no progress line for a heading, though a blank line and a WARNING surround it' do
      Contract::Workspace.create do |workspace|
        stages = stages_of( workspace, ['Building Objects', '----------------', 'Compiling a.c...', 'WARNING: a', 'Compiling b.c...', ''] )

        expect( stages ).to eq( 'Building Objects' => ['Compiling a.c...', 'Compiling b.c...'] )
      end
    end
  end

  context 'the listing of a listing task' do
    let( :lines ) do
      [' > Working directory: <app>', '', 'Header files:', ' * src/a.h', ' * src/b.h', 'File count: 2', '', 'This list sourced only from your project file.', '']
    end

    def listed( workspace, text, **options )
      return report( workspace, output: text, **options )
    end

    it 'holds the lines after the start-up lines, without blank ones' do
      Contract::Workspace.create do |workspace|
        text = ['Loaded project configuration from working directory.', " > Using: #{File.join( workspace.app, 'project.yml' )}", *lines].join( "\n" )

        expect( listed( workspace, text, listing: true )['listing'] ).to eq(
          ['Header files:', '* src/a.h', '* src/b.h', 'File count: 2', 'This list sourced only from your project file.']
        )
      end
    end

    it 'normalizes a path in a line as every other path is' do
      Contract::Workspace.create do |workspace|
        text = [' > Working directory: x', 'Include paths:', " * #{File.join( workspace.app, 'src' )}", " * #{File.join( workspace.far, 'inc' )}"].join( "\n" )

        expect( listed( workspace, text, listing: true )['listing'] ).to eq( ['Include paths:', '* src', '* %{far}/inc'] )
      end
    end

    it 'keeps every line after the setup line of a build, and all of them where there is none' do
      Contract::Workspace.create do |workspace|
        expect( listed( workspace, "OVERALL TEST SUMMARY\nTESTED:  2\n", listing: true )['listing'] ).to eq( ['OVERALL TEST SUMMARY', 'TESTED:  2'] )
      end
    end

    it 'is no section of a report that did not ask for it' do
      Contract::Workspace.create do |workspace|
        expect( listed( workspace, lines.join( "\n" ) ).keys ).to eq( Contract::Report::SECTIONS )
      end
    end
  end

  context 'the messages of a build' do
    let( :text ) do
      [
        "WARNING: :paths >> :source => '-:src/gone' leaves out nothing; no source matches it",
        'Ceedling set up completed in 12 milliseconds',
        '',
        'Building Objects',
        '----------------',
        "NOTICE: Multiple files matched 'a.h' but chose '%s' by search-path priority.",
        'Compiling a.c...',
        'src/a.c:3:1: warning: unused variable',
        "NOTICE: Multiple files matched 'a.h' but chose '%s' by search-path priority.",
        'WARNING: Done in 214 milliseconds',
        ''
      ].join( "\n" )
    end

    # A message names each path as the build wrote it, so the workspace must be known
    def output( workspace )
      return text.gsub( '%s', File.join( workspace.app, 'src', 'a.h' ) )
    end

    it 'holds every WARNING and NOTICE line, those before setup included, normalized and sorted' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace, output: output( workspace ), messages: true )['messages'] ).to eq(
          [
            "NOTICE: Multiple files matched 'a.h' but chose 'src/a.h' by search-path priority.",
            "NOTICE: Multiple files matched 'a.h' but chose 'src/a.h' by search-path priority.",
            'WARNING: :paths >> :source => \'-:src/gone\' leaves out nothing; no source matches it',
            'WARNING: Done in <time>'
          ]
        )
      end
    end

    it 'is an empty list for a build that logged none' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace, output: "Compiling a.c...\n", messages: true )['messages'] ).to eq( [] )
      end
    end

    it 'is no section of a report that did not ask for it' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace, output: output( workspace ) ) ).not_to have_key( 'messages' )
      end
    end
  end

  # A delta build that reuses cached results runs no executable, so only the results
  # files on disk hold its tests' counts
  context 'the results of a build' do
    def results_file( workspace, path, counts )
      file = File.join( workspace.app, path )
      FileUtils.mkdir_p( File.dirname( file ) )
      File.write( file, YAML.dump( { source: { file: 'x.c' }, counts: counts, stdout: [], time: 0.01 } ) )
    end

    # Each test's results file as Ceedling names it, from the directory it ran in, and
    # whether this build ran each fixture in `ran`, or reused its results
    def probe( names, build_root: 'build', ran: {} )
      testables = names.to_h { |name| [name, { 'name' => name, 'results_pass' => "#{build_root}/test/results/#{name}.pass" }] }
      fixtures  = ran.map { |name, executed| { 'test' => name, 'ran' => executed } }
      return { 'builds' => [{ 'context' => 'test', 'testables' => testables }], 'fixtures' => fixtures }
    end

    it "reads each test's counts from its results file, a failing one ahead of a passing one" do
      Contract::Workspace.create do |workspace|
        results_file( workspace, 'build/test/results/test/test_a.pass', { total: 2, passed: 2, failed: 0, ignored: 0 } )
        results_file( workspace, 'build/test/results/test/test_b.pass', { total: 3, passed: 3, failed: 0, ignored: 0 } )
        results_file( workspace, 'build/test/results/test/test_b.fail', { total: 3, passed: 1, failed: 1, ignored: 1 } )

        results = report( workspace, probe: probe( ['test/test_b', 'test/test_a'], ran: { 'test/test_a' => true, 'test/test_b' => true } ), results: true )['results']
        expect( results ).to eq(
          'test/test_a' => { 'file' => 'build/test/results/test/test_a.pass', 'execution' => 'ran', 'tested' => 2, 'passed' => 2, 'failed' => 0, 'ignored' => 0 },
          'test/test_b' => { 'file' => 'build/test/results/test/test_b.fail', 'execution' => 'ran', 'tested' => 3, 'passed' => 1, 'failed' => 1, 'ignored' => 1 }
        )
        expect( results.keys ).to eq( ['test/test_a', 'test/test_b'] )
      end
    end

    # A build that stopped before it ran a test leaves an earlier build's results file
    it "says whether this build ran each test, reused its results, or reached neither" do
      Contract::Workspace.create do |workspace|
        %w[a b c].each { |name| results_file( workspace, "build/test/results/test/test_#{name}.pass", { total: 1, passed: 1, failed: 0, ignored: 0 } ) }

        ran     = { 'test/test_a' => true, 'test/test_b' => false }
        results = report( workspace, probe: probe( ['test/test_a', 'test/test_b', 'test/test_c'], ran: ran ), results: true )['results']
        expect( results.transform_values { |entry| entry['execution'] } ).to eq( 'test/test_a' => 'ran', 'test/test_b' => 'reused', 'test/test_c' => 'none' )
      end
    end

    it 'gives none for a test with no results file' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace, probe: probe( ['test/test_c'] ), results: true )['results'] ).to eq( 'test/test_c' => 'none' )
      end
    end

    # Run from the directory above, the project's build root is `app/build`
    it 'reads a results file from the directory a step ran in' do
      Contract::Workspace.create do |workspace|
        results_file( workspace, 'build/test/results/app/test/test_a.pass', { total: 1, passed: 1, failed: 0, ignored: 0 } )

        results = report( workspace, probe: probe( ['app/test/test_a'], build_root: 'app/build' ), results: true, work: workspace.root )['results']
        expect( results['app/test/test_a'] ).to include( 'file' => 'build/test/results/app/test/test_a.pass', 'tested' => 1 )
      end
    end

    it 'is no section of a report that did not ask for it' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace, probe: probe( ['test/test_c'] ) ) ).not_to have_key( 'results' )
      end
    end
  end

  context 'the directories a step lists' do
    def touch( path )
      FileUtils.mkdir_p( File.dirname( path ) )
      File.write( path, '' )
    end

    it 'lists every file below each directory, dot files and empty directories included, sorted' do
      Contract::Workspace.create do |workspace|
        mocks = File.join( workspace.app, 'build', 'test', 'mocks' )
        touch( File.join( mocks, 'test', 'test_a', '_t_', 'mock_b.h' ) )
        touch( File.join( mocks, '.stray' ) )
        FileUtils.mkdir_p( File.join( mocks, 'empty' ) )

        expect( report( workspace, directories: ['build/test/mocks'] )['directories'] ).to eq(
          'build/test/mocks' => ['build/test/mocks/.stray', 'build/test/mocks/empty/', 'build/test/mocks/test/test_a/_t_/mock_b.h']
        )
      end
    end

    # The project's own files are the tree's and the build's, which other sections show
    it 'leaves the project out of a directory that holds it' do
      Contract::Workspace.create do |workspace|
        touch( File.join( workspace.root, 'shared', 'x.h' ) )
        touch( File.join( workspace.app, 'build', 'a.o' ) )

        expect( report( workspace, directories: ['..'] )['directories'] ).to eq( '..' => ['../shared/x.h'] )
      end
    end

    it 'lists a directory far outside the project, and an empty one as an empty list' do
      Contract::Workspace.create do |workspace|
        touch( File.join( workspace.far, 'inc', 'f.h' ) )
        FileUtils.mkdir_p( File.join( workspace.app, 'build' ) )

        expect( report( workspace, directories: ['%{far}', 'build'] )['directories'] ).to eq( '%{far}' => ['%{far}/inc/f.h'], 'build' => [] )
      end
    end

    it 'gives missing for a directory the build never made' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace, directories: ['build/release'] )['directories'] ).to eq( 'build/release' => 'missing' )
      end
    end

    # A step's directory names a place in the project, as a tree path does, wherever it ran
    it 'names each directory from the project root, though the step ran elsewhere' do
      Contract::Workspace.create do |workspace|
        touch( File.join( workspace.app, 'build', 'a.o' ) )

        expect( report( workspace, directories: ['build'], work: workspace.root )['directories'] ).to eq( 'build' => ['build/a.o'] )
      end
    end

    it 'is no section of a report that did not ask for it' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace ) ).not_to have_key( 'directories' )
      end
    end
  end

  it 'adds the sections a step asks for after the others, in one order' do
    Contract::Workspace.create do |workspace|
      keys = report( workspace, listing: true, messages: true, results: true, directories: ['build'] ).keys
      expect( keys ).to eq( Contract::Report::SECTIONS + %w[listing messages results directories] )
      expect( Contract::Report::OPTIONAL_SECTIONS ).to eq( %w[listing messages results directories] )
    end
  end

  # A step run from another directory gets its relative paths from there
  context 'a build run from another directory' do
    it 'reads the build root from that directory, and lists the shortened roots there' do
      Contract::Workspace.create do |workspace|
        FileUtils.mkdir_p( File.join( workspace.app, 'out', 'build' ) )
        File.write( File.join( workspace.app, 'out', 'build', 'build_roots.yml' ), YAML.dump( '_inc_1234ABCD' => File.join( workspace.far, 'inc' ) ) )

        placements = report( workspace, build_root: 'app/out/build', work: workspace.root )['placements']
        expect( placements['build_roots'] ).to eq( '_inc_<hash>' => '%{far}/inc' )
      end
    end
  end

end
