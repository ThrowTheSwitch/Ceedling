# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'contract/runner'

describe Contract::Runner do

  def row( extra = {} )
    data = {
      'id'    => 'RES-901',
      'title' => 'A small project',
      'modes' => ['none'],
      'tree'  => {
        'src/a.h'       => "int a_twice(int x);\n",
        'src/a.c'       => "#include \"a.h\"\nint a_twice(int x) { return 2 * x; }\n",
        'src/b.h'       => "int b_get(void);\n",
        'test/test_a.c' => "#include \"unity.h\"\n#include \"a.h\"\n#include \"mock_b.h\"\n" \
                           "void setUp(void) {}\nvoid tearDown(void) {}\n" \
                           "void test_a(void) { b_get_ExpectAndReturn(3); TEST_ASSERT_EQUAL(6, a_twice(b_get())); }\n"
      },
      'project' => { paths: { include: ['src'] } }
    }
    return Contract::Loader.parse( data.merge( extra ), source: 'spec' )
  end

  def run( row )
    return described_class.new( row ).run( row.variants.first )
  end

  it 'merges the base project, the row, the leg and the mode, and enables the probe' do
    leg_row = row( 'legs' => { 'cov' => { 'plugins' => ['gcov'], 'project' => { gcov: { summaries: false } } } } )
    Contract::Workspace.create do |workspace|
      project = described_class.new( leg_row ).project_for( leg_row.variants.first, workspace, '/probe' )

      expect( project[:project] ).to include( use_test_preprocessor: :none, which_ceedling: Contract::CHECKOUT, build_root: 'build' )
      expect( project[:paths] ).to eq( test: ['test/**'], source: ['src/**'], include: ['src'] )
      expect( project[:plugins] ).to eq( load_paths: ['/probe'], enabled: ['contract_probe', 'gcov'], display_raw_test_results: true )
      expect( project[:gcov] ).to eq( summaries: false )
      expect( project[:flags] ).to eq( test: { compile: ['-Werror=implicit-function-declaration'] } )
    end
  end

  it "leaves %{app} and %{far} unexpanded for the oracle, which expands them for its own workspace" do
    spelled = row( 'project' => { paths: { include: ['%{app}/src', '%{far}/inc'] } } )
    Contract::Workspace.create do |workspace|
      runner = described_class.new( spelled )
      built  = runner.project_for( spelled.variants.first, workspace, '/probe' )
      asked  = runner.project_for( spelled.variants.first, workspace, '/probe', expanded: false )

      expect( built[:paths][:include] ).to eq( [File.join( workspace.app, 'src' ), File.join( workspace.far, 'inc' )] )
      expect( asked[:paths][:include] ).to eq( ['%{app}/src', '%{far}/inc'] )
    end
  end

  it "expands %{tools} in a tool's arguments" do
    arguments = ['"%{tools}/respelling_compiler.rb"', 'gcc']
    faked     = row( 'project' => { tools: { test_compiler: { executable: 'ruby', arguments: arguments } } } )
    Contract::Workspace.create do |workspace|
      project = described_class.new( faked ).project_for( faked.variants.first, workspace, '/probe' )

      script = project[:tools][:test_compiler][:arguments].first.delete( '"' )
      expect( script ).to eq( File.join( Contract::CHECKOUT, 'spec', 'support', 'contract', 'tools', 'respelling_compiler.rb' ) )
      expect( File.file?( script ) ).to be( true )
    end
  end

  # GCC 13 warns about an implicit declaration and GCC 14 rejects it, so without the flag a
  # row's outcome would depend on the compiler's version
  it "adds the implicit-declaration error after a row's own compile flags" do
    flagged = row( 'project' => { paths: { include: ['src'] }, flags: { test: { compile: ['-std=c17'] } } } )
    Contract::Workspace.create do |workspace|
      project = described_class.new( flagged ).project_for( flagged.variants.first, workspace, '/probe' )
      expect( project[:flags][:test][:compile] ).to eq( ['-std=c17', '-Werror=implicit-function-declaration'] )
    end
  end

  # The rows run bin/ceedling whole, so their coverage counts in the system tier
  context 'the environment of each Ceedling run' do
    let(:runner) { described_class.new( row ) }
    let(:boot)   { File.join( Contract::CHECKOUT, 'spec', 'support', 'system', 'simplecov_boot.rb' ) }

    it 'points the probe at its record and turns decorations off' do
      expect( runner.child_env( '/rec.yml', {} ) ).to eq( 'CONTRACT_PROBE_OUT' => '/rec.yml', 'CEEDLING_DECORATORS' => '0' )
    end

    it "loads the system tier's coverage boot and names this checkout when the system tier measures coverage" do
      env = runner.child_env( '/rec.yml', 'CEEDLING_TEST_COVERAGE' => 'system' )

      expect( env ).to include( 'RUBYOPT' => "-r#{boot}", 'CEEDLING_TEST_COVERAGE_ROOT' => Contract::CHECKOUT )
    end

    it 'keeps the options a Ruby already has, such as bundler/setup, ahead of the boot' do
      env = runner.child_env( '/rec.yml', 'CEEDLING_TEST_COVERAGE' => 'system', 'RUBYOPT' => '-rbundler/setup' )

      expect( env['RUBYOPT'] ).to eq( "-rbundler/setup -r#{boot}" )
    end

    # SimpleCov prints a notice when it sees them, which would show up in a row's report
    it 'hides from Ceedling that a parallel worker runs it' do
      env = runner.child_env( '/rec.yml', 'TEST_ENV_NUMBER' => '2', 'PARALLEL_TEST_GROUPS' => '4', 'PARALLEL_PID_FILE' => '/pids' )

      expect( env ).to include( 'TEST_ENV_NUMBER' => nil, 'PARALLEL_TEST_GROUPS' => nil, 'PARALLEL_PID_FILE' => nil )
    end

    context 'in a worker that Bundler started' do
      let( :env ) do
        { 'CONTRACT_OUTSIDE_BUNDLER' => '1', 'RUBYOPT' => '-rbundler/setup', 'BUNDLE_GEMFILE' => '/repo/Gemfile', 'PATH' => '/gems:/bin',
          'BUNDLER_ORIG_RUBYOPT' => '-w', 'BUNDLER_ORIG_PATH' => '/bin',
          'BUNDLER_ORIG_BUNDLE_GEMFILE' => 'BUNDLER_ENVIRONMENT_PRESERVER_INTENTIONALLY_NIL' }
      end

      it 'runs Ceedling with the variables Bundler replaced' do
        expect( runner.child_env( '/rec.yml', env ) ).to include( 'RUBYOPT' => '-w', 'BUNDLE_GEMFILE' => nil, 'BUNDLER_ORIG_PATH' => nil )
      end

      # Windows names it `Path`, which Bundler does not find and records as not set.
      # Unsetting it would leave Ceedling without a compiler.
      it 'never changes the path' do
        ['/bin', 'BUNDLER_ENVIRONMENT_PRESERVER_INTENTIONALLY_NIL'].each do |kept|
          changed = runner.child_env( '/rec.yml', env.merge( 'BUNDLER_ORIG_PATH' => kept, 'BUNDLER_ORIG_Path' => kept ) )
          expect( changed.keys ).not_to include( 'PATH', 'Path' )
        end
      end

      it 'adds the coverage boot to the original options' do
        expect( runner.child_env( '/rec.yml', env.merge( 'CEEDLING_TEST_COVERAGE' => 'system' ) )['RUBYOPT'] ).to eq( "-w -r#{boot}" )

        env['BUNDLER_ORIG_RUBYOPT'] = 'BUNDLER_ENVIRONMENT_PRESERVER_INTENTIONALLY_NIL'
        expect( runner.child_env( '/rec.yml', env.merge( 'CEEDLING_TEST_COVERAGE' => 'system' ) )['RUBYOPT'] ).to eq( "-r#{boot}" )
      end

      it "leaves Bundler alone in a serial run, and in a parallel run under it" do
        env.delete( 'CONTRACT_OUTSIDE_BUNDLER' )
        expect( runner.child_env( '/rec.yml', env ).keys ).to contain_exactly( 'CONTRACT_PROBE_OUT', 'CEEDLING_DECORATORS' )
      end

      # Bundler's own names for what it keeps, read from the Bundler that runs these specs
      it 'knows how Bundler marks what it keeps' do
        require 'bundler'
        expect( WorkerEnvironment::KEPT ).to eq( Bundler::EnvironmentPreserver::BUNDLER_PREFIX )
        expect( WorkerEnvironment::UNSET ).to eq( Bundler::EnvironmentPreserver::INTENTIONALLY_NIL )
      end
    end

    # RUBYOPT splits on whitespace and has no quoting, so a boot path holding a space
    # would make every Ceedling run fail with an invalid-switch error
    it 'refuses a coverage boot whose path holds a space, naming the path' do
      env = { 'CEEDLING_TEST_COVERAGE' => 'system' }

      expect { runner.child_env( '/rec.yml', env, '/Users/A B/ceedling/simplecov_boot.rb' ) }
        .to raise_error( RuntimeError, %r{'/Users/A B/ceedling/simplecov_boot.rb'.*space} )
    end

    ['units', 'integration', 'false', ''].each do |suite|
      it "measures nothing when the coverage suite is #{suite.inspect}" do
        env = runner.child_env( '/rec.yml', 'CEEDLING_TEST_COVERAGE' => suite, 'RUBYOPT' => '-rbundler/setup' )

        expect( env.keys ).to contain_exactly( 'CONTRACT_PROBE_OUT', 'CEEDLING_DECORATORS' )
      end
    end
  end

  # The oracle writes the row's files into a workspace of its own, so a root written
  # with %{app} must name that workspace and not the build's
  it 'expands an include root written with %{app} for the oracle as for the build' do
    build = run( row( 'project' => { paths: { include: ['%{app}/src'] } } ) ).builds.first

    expect( build.search_order ).to eq( ['src'] )
    expect( build.compiler ).to include( 'test/test_a.c "a.h"' => 'src/a.h' )
  end

  context 'with a project that builds and passes' do
    before( :all ) do
      @result = run( row( 'modes' => ['tests'] ) )
      @build  = @result.builds.first
      @report = @build.report
    end

    it 'reports one build of its task, passing' do
      expect( @result.builds.map( &:task ) ).to eq( ['test:all'] )
      expect( @report['outcome'] ).to include( 'status' => 'pass', 'stage' => nil, 'error' => nil )
      expect( @report['outcome']['stages']['Building Objects'] ).to include( 'Compiling test_a.c...' )
    end

    it 'reports the counts from the test summary' do
      expect( @report['outcome']['tests'] ).to eq( 'tested' => 1, 'passed' => 1, 'failed' => 0, 'ignored' => 0 )
    end

    it 'reports what Ceedling resolved for each test include' do
      expect( @report['resolved'] ).to include(
        'test/test_a.c "mock_b.h"' => 'src/b.h',
        'test/test_a.c "a.h"'      => 'src/a.h',
        'test/test_a.c "a.h" source' => ['src/a.c']
      )
    end

    it 'reports search paths, placements and the link set as normalized paths' do
      expect( @report['search_paths']['tests']['test/test_a']['test'] ).to include( 'src' )
      expect( @report['placements']['mocks'] ).to include( 'build/test/mocks/test/test_a/_t_/mock_b.h' )
      expect( @report['placements']['generated']['mocks'] ).to eq( ['src/b.h'] )
      expect( @report['link_set'].values.first ).to include( 'test/test_a.c', 'src/a.c' )
    end

    it "reports the headers each object's .d file lists, raw beside normalized" do
      listed = @report['entered']['dependencies']['test/test_a test/test_a.c']
      expect( listed ).to include( { 'raw' => 'src/a.h', 'path' => 'src/a.h' } )
    end

    it 'reports that the first build preprocesses the test through a stand-in at the mock path' do
      expect( @report['entered']['mocks_read'] ).to eq( 'test/test_a' => { 'build/test/mocks/test/test_a/_t_/mock_b.h' => 'stand-in' } )
    end

    it "gives the oracle's search order and the tree's headers, normalized" do
      expect( @build.search_order ).to eq( ['src'] )
      expect( @build.headers ).to eq( ['src/a.h', 'src/b.h'] )
    end

    it 'asks the oracle about the same tree' do
      expect( @build.compiler ).to include( 'test/test_a.c "a.h"' => 'src/a.h', 'test/test_a.c "mock_b.h"' => 'missing', 'src/a.c "a.h"' => 'src/a.h' )
    end
  end

  it 'pairs a source with a plain include by its spelling where test preprocessing is off' do
    resolved = run( row ).builds.first.report['resolved']
    expect( resolved ).to include( 'test/test_a.c "a.h" source' => ['src/a.c'] )
    expect( resolved ).not_to include( 'test/test_a.c "a.h"' )
  end

  it 'reports a failed compile as an observation, with its stage and first error line' do
    broken = row( 'tree' => row.tree.merge( 'src/a.c' => "#include \"a.h\"\nint a_twice(int x) { return 2 * y; }\n" ) )
    report = run( broken ).builds.first.report

    expect( report['outcome']['status'] ).to eq( 'fail' )
    expect( report['outcome']['stage'] ).to eq( 'Building Objects' )
    expect( report['outcome']['error'] ).to match( %r{\Asrc/a\.c:2:.*error:.*'y'} )
    # A stage lists Ceedling's progress lines only. Tool output and guidance text vary by
    # compiler and wording, and the error line already carries the failure.
    expect( report['outcome']['stages'].values.flatten ).to all( end_with( '...' ) )
    # No test ran, so the build printed no summary to count
    expect( report['outcome'] ).to include( 'tests' => nil )
  end

  # Passed is what remains of the tests run, so only a mixed run shows it leaves out the
  # failed and the ignored
  it 'counts failed and ignored tests, each beside the passing ones' do
    tests = "#include \"unity.h\"\n#include \"a.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n" \
            "void test_twice(void) { TEST_ASSERT_EQUAL(4, a_twice(2)); }\n" \
            "void test_wrong(void) { TEST_ASSERT_EQUAL(5, a_twice(2)); }\n" \
            "void test_later(void) { TEST_IGNORE(); }\n"
    report = run( row( 'tree' => row.tree.merge( 'test/test_a.c' => tests ) ) ).builds.first.report

    expect( report['outcome']['status'] ).to eq( 'fail' )
    expect( report['outcome']['tests'] ).to eq( 'tested' => 3, 'passed' => 1, 'failed' => 1, 'ignored' => 1 )
  end

  # Console report plugins hide Unity's own output, which the counts come from
  it 'counts the tests where a row enables a console report plugin' do
    report = run( row( 'plugins' => ['report_tests_pretty_stdout'] ) ).builds.first.report

    expect( report['outcome']['tests'] ).to eq( 'tested' => 1, 'passed' => 1, 'failed' => 0, 'ignored' => 0 )
  end

  # Bullseye compiles untested sources after the last summary, under no heading of its own
  it 'leaves progress lines after a test summary out of Executing unless they run a test' do
    log = ['Ceedling set up completed', '', 'Executing', '---------', 'Running test_a.out...', 'test_a.c:5:test_a:PASS', '',
           '-----------------------', '1 Tests 0 Failures 0 Ignored ', 'OK', 'Running test_b.out...', 'test_b.c:5:test_b:PASS', '',
           '-----------------------', '1 Tests 0 Failures 0 Ignored ', 'OK', 'Compiling with coverage util.c...', ''].join( "\n" )
    report = Contract::Workspace.create do |workspace|
      Contract::Report.build( probe: nil, output: log, status: 0, workspace: workspace, tree: {}, mock_prefix: 'mock_' )
    end

    expect( report['outcome']['stages'] ).to eq( 'Executing' => ['Running test_a.out...', 'Running test_b.out...'] )
    expect( report['outcome']['tests'] ).to eq( 'tested' => 2, 'passed' => 2, 'failed' => 0, 'ignored' => 0 )
  end

  # A delta build logs its reuse of cached results after the tests it reran, and Valgrind
  # words its Running line its own way
  it 'keeps the cached-results line and a Valgrind run under Executing after a summary' do
    log = ['Ceedling set up completed', '', 'Executing', '---------', 'Running test_b.out under Valgrind...', 'test_b.c:5:test_b:PASS', '',
           '-----------------------', '1 Tests 0 Failures 0 Ignored ', 'OK', 'Running test_c.out under Valgrind...', 'test_c.c:5:test_c:PASS', '',
           '-----------------------', '1 Tests 0 Failures 0 Ignored ', 'OK',
           'Skipping test execution for 1 test (reusing cached results)...', ''].join( "\n" )
    report = Contract::Workspace.create do |workspace|
      Contract::Report.build( probe: nil, output: log, status: 0, workspace: workspace, tree: {}, mock_prefix: 'mock_' )
    end

    expect( report['outcome']['stages']['Executing'] ).to eq(
      ['Running test_b.out under Valgrind...', 'Running test_c.out under Valgrind...', 'Skipping test execution for 1 test (reusing cached results)...']
    )
  end

  # Unity's summary after each executable must not end the stage, or a second executable
  # that never ran would look the same as one that did
  it 'lists every executable it ran under Executing, and sums their counts' do
    second = "#include \"unity.h\"\n#include \"a.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n" \
             "void test_b(void) { TEST_ASSERT_EQUAL(8, a_twice(4)); }\n"
    report = run( row( 'tree' => row.tree.merge( 'test/test_b.c' => second ) ) ).builds.first.report

    exe = Contract.windows? ? '.exe' : '.out'
    expect( report['outcome']['stages']['Executing'] ).to eq( ["Running test_a#{exe}...", "Running test_b#{exe}..."] )
    expect( report['outcome']['tests'] ).to eq( 'tested' => 2, 'passed' => 2, 'failed' => 0, 'ignored' => 0 )
  end

  it 'applies write steps between builds, and the oracle sees the tree each build saw' do
    steps = [
      { 'build' => 'test:all' },
      { 'write' => { 'src/sub/a.h' => "int a_twice(int x);\n" } },
      { 'build' => 'test:all' }
    ]
    shadowed = row( 'steps' => steps, 'project' => { paths: { include: ['src/sub', 'src'] } } )
    builds = run( shadowed ).builds

    expect( builds.map { |build| build.compiler['test/test_a.c "a.h"'] } ).to eq( ['src/a.h', 'src/sub/a.h'] )
  end

  context 'a step with more than a task' do
    def moved( extra = {} )
      steps = [{ 'build' => 'test:all', 'args' => ['--project', 'app/project.yml'], 'cwd' => '..' }]
      project = { project: { build_root: 'app/build' }, paths: { test: ['app/test/**'], source: ['app/src/**'], include: ['app/src'] } }
      return row( { 'modes' => ['tests'], 'steps' => steps, 'project' => project }.merge( extra ) )
    end

    # The project's relative paths and its build root then read from that directory
    it 'runs Ceedling with its arguments from that directory, and reports paths from the project root' do
      build  = run( moved ).builds.first
      report = build.report

      expect( [build.task, build.args, build.cwd] ).to eq( ['test:all', ['--project', 'app/project.yml'], '..'] )
      expect( report['outcome'] ).to include( 'status' => 'pass', 'tests' => { 'tested' => 1, 'passed' => 1, 'failed' => 0, 'ignored' => 0 } )
      # The test is named from the directory Ceedling ran in, and every path is then spelled from the project root
      expect( report['placements']['mocks'] ).to include( 'build/test/mocks/app/test/test_a/_t_/mock_b.h' )
      expect( report['link_set'].values.first ).to include( 'test/test_a.c', 'src/a.c' )
      expect( report['search_paths']['tests']['app/test/test_a']['test'] ).to include( 'src' )
      expect( report ).not_to have_key( 'listing' )
    end

    # The test directory holds no header, so neither Ceedling nor the oracle searches it
    it "asks the oracle for the same paths read from that directory" do
      build = run( moved ).builds.first

      expect( build.search_order ).to eq( ['src'] )
      expect( build.compiler ).to include( 'test/test_a.c "a.h"' => 'src/a.h' )
    end

    it 'expands %{app} in an argument' do
      steps = [{ 'build' => 'test:all', 'args' => ['--project', '%{app}/project.yml'], 'cwd' => '..' }]
      build = run( moved( 'steps' => steps ) ).builds.first

      expect( build.report['outcome']['status'] ).to eq( 'pass' )
    end

    it 'lists the lines a listing task prints, and the paths it names, from the project root' do
      steps  = [{ 'build' => 'files:header', 'listing' => true }]
      report = run( row( 'steps' => steps ) ).builds.first.report

      expect( report['listing'] ).to eq(
        ['Header files:', '* src/a.h', '* src/b.h', 'File count: 2', 'This list sourced only from your project file, not from any build directive macros in test files.']
      )
      expect( report['outcome'] ).to include( 'status' => 'pass', 'tests' => nil )
    end

    it 'lists a task run from another directory with its paths as that directory spells them' do
      steps  = [{ 'build' => 'paths:include', 'args' => ['--project', 'app/project.yml'], 'cwd' => '..', 'listing' => true }]
      report = run( moved( 'steps' => steps ) ).builds.first.report

      expect( report['listing'] ).to eq( ['Include paths:', '* app/src', 'Path count: 1'] )
    end
  end

  # A second, unchanged build reuses the first one's results, so it runs no executable
  context 'a step that opts into more sections' do
    before( :all ) do
      steps = [
        { 'build' => 'test:all', 'messages' => true, 'directories' => ['build/test/mocks', '..'] },
        { 'build' => 'test:all', 'results' => true }
      ]
      project = { paths: { include: ['src'], source: ['src/**', '-:src/gone'] } }
      @builds = run( row( 'steps' => steps, 'project' => project ) ).builds
    end

    it "reports the build's messages, a configuration warning among them" do
      expect( @builds.first.report['messages'] ).to include( a_string_matching( /\AWARNING: .*'-:src\/gone' leaves out nothing/ ) )
      expect( @builds.last.report ).not_to have_key( 'messages' )
    end

    it 'lists the mocks directory whole, and nothing written beside the project' do
      directories = @builds.first.report['directories']

      expect( directories['build/test/mocks'] ).to include( 'build/test/mocks/test/test_a/_t_/mock_b.c', 'build/test/mocks/test/test_a/_t_/mock_b.h' )
      expect( directories['..'] ).to eq( [] )
    end

    it 'reads the counts of a build that reused cached results from the results file' do
      report = @builds.last.report

      expect( report['outcome']['tests'] ).to be_nil
      expect( report['results'] ).to eq(
        'test/test_a' => { 'file' => 'build/test/results/test/test_a.pass', 'execution' => 'reused', 'tested' => 1, 'passed' => 1, 'failed' => 0, 'ignored' => 0 }
      )
    end
  end

  it 'skips a leg whose tool this machine lacks' do
    absent = row( 'legs' => { 'odd' => { 'requires' => ['no-such-tool-contract'] } } )
    result = run( absent )

    expect( result.skipped ).to match( /needs no-such-tool-contract/ )
    expect( result.builds ).to be_empty
  end

end
