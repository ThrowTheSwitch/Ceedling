# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/filename_extension'
require 'ceedling/filesystem/file_finder'
require 'ceedling/filesystem/file_finder_helper'
require 'ceedling/test_invoker/test_source_file_advice'
require 'ceedling/test_invoker/test_source_file_answers'
require 'ceedling/test_invoker/test_source_file_locator'
require 'ceedling/test_invoker/test_source_file_notices'

# The locator with the objects it alone uses: TestSourceFileAnswers, TestSourceFileAdvice and
# TestSourceFileNotices. A real FileFinder answers from lists of paths, so these examples cover
# which file an entry names as well as what is said about it. No file is read. Each example
# describes a project by its directories and files, and the lists follow in the order Ceedling
# collects them.
describe TestSourceFileLocator do
  let( :test_file ) { 'test/test_x.c' }

  before(:each) do
    @logged = []
    @loginator = instance_double( 'Loginator' )
    allow( @loginator ).to receive( :log ) { |message, *| raise "Logged past log_once: #{message}" }
    allow( @loginator ).to receive( :log_once ) do |message, verbosity, label, cause:|
      @logged << { message: message, verbosity: verbosity, label: label, cause: cause }
    end
  end

  # The files directly in each directory, directory by directory, as a glob for each gives
  def listed(files, dirs, extensions)
    return dirs.flat_map { |dir| extensions.flat_map { |ext| files.select { |file| File.dirname( file ) == dir && File.extname( file ) == ext } } }
  end

  # The settings of a project. `added` and `removed` stand for `+:` and `-:` entries in :files.
  def layout(files, source: ['src'], test: ['test'], support: [], include: [], added: [], removed: [], assembly: false, release: false, release_assembly: false, extensions: ['.c'])
    return { files: files, source: source, test: test, support: support, include: include, added: added, removed: removed, assembly: assembly, release: release, release_assembly: release_assembly, extensions: extensions }
  end

  def collections(project)
    code    = project[:extensions] + (project[:assembly] ? ['.s'] : [])
    files   = project[:files]
    revised = ->(list) { (list + project[:added]).uniq - project[:removed] }
    tests   = listed( files, project[:test], ['.c'] ).select { |file| File.basename( file ).start_with?( 'test_' ) }

    return {
      collection_all_tests:   tests,
      collection_all_source:  revised.call( listed( files, project[:source], project[:extensions] ) ) - tests,
      collection_all_assembly: project[:assembly] ? listed( files, project[:source] + project[:support], ['.s'] ) : [],
      collection_all_support: listed( files, project[:support], code ) - project[:removed],
      collection_existing_test_build_input: revised.call( listed( files, project[:test] + project[:support] + project[:source], code ) )
    }
  end

  def locator_for(project)
    configurator = double(
      'Configurator',
      project_build_root: 'build', project_test_file_prefix: 'test_', test_runner_file_suffix: '_runner',
      cmock_mock_prefix: 'mock_', cmock_mock_suffix: '', collection_vendor_framework_sources: ['unity.c'],
      test_build_use_assembly: project[:assembly], release_build_use_assembly: project[:release_assembly], project_release_build: project[:release],
      extension_source: FilenameExtension.new( project[:extensions] ), extension_assembly: FilenameExtension.new( '.s' ),
      collection_mirror_roots_include: project[:include], collection_paths_source: project[:source],
      collection_paths_test: project[:test], collection_paths_support: project[:support],
      **collections( project )
    )
    finder = FileFinder.new(
      configurator: configurator, file_finder_helper: FileFinderHelper.new( loginator: @loginator ),
      file_path_utils: double( 'FilePathUtils', form_test_runners_path: 'build/test/runners' ),
      file_wrapper: double( 'FileWrapper', directory_listing: [] ), yaml_wrapper: nil,
      test_build_layout: double( 'TestBuildLayout', root: nil, locate: nil )
    )
    answers = TestSourceFileAnswers.new( file_finder: finder, configurator: configurator )
    advice  = TestSourceFileAdvice.new( file_finder: finder, configurator: configurator, test_source_file_answers: answers )
    notices = TestSourceFileNotices.new( configurator: configurator, test_source_file_answers: answers, test_source_file_advice: advice )
    return described_class.new( file_finder: finder, test_source_file_answers: answers, test_source_file_notices: notices, loginator: @loginator )
  end

  # The file an entry names in a project, with whatever was logged left in @logged
  def locate(entry, project, test_filepath: test_file)
    @logged.clear
    return locator_for( project ).locate( entry, test_filepath: test_filepath, context: TEST_SYM )
  end

  def message
    expect( @logged.length ).to eq( 1 )
    expect( @logged.first[:verbosity] ).to eq( Verbosity::COMPLAIN )
    expect( @logged.first[:label] ).to eq( LogLabels::NOTICE )
    return @logged.first[:message]
  end

  # Guidance ends its last line, and a plain message doesn't
  def guidance(*blocks)
    return "#{blocks.join( "\n\n" )}\n"
  end

  context 'an entry at its place below a source directory' do
    it 'names that file, and says nothing' do
      expect( locate( 'drivers/uart.c', layout( ['src/drivers/uart.c'], source: ['src', 'src/drivers'] ) ) ).to eq( 'src/drivers/uart.c' )
      expect( @logged ).to be_empty
    end

    it "names that file though a header directory's name would drop from the entry and leave another's" do
      project = layout( ['lib/uart.c', 'src/drv/uart.c'], source: ['lib', 'src', 'src/drv'], include: ['drv'] )

      expect( locate( 'drv/uart.c', project ) ).to eq( 'src/drv/uart.c' )
      expect( @logged ).to be_empty
    end

    it "names that file before one whose path only ends the same" do
      project = layout( ['test/uart.c', 'test/hal/drv/uart.c', 'src/drv/uart.c'], source: ['src', 'src/drv'], test: ['test', 'test/hal/drv'], include: ['drv'] )

      expect( locate( 'drv/uart.c', project ) ).to eq( 'src/drv/uart.c' )
    end

    it 'reads backslashes and a leading ./ as the same path' do
      project = layout( ['src/drivers/uart.c'], source: ['src', 'src/drivers'] )

      expect( locate( 'drivers\\uart.c', project ) ).to eq( 'src/drivers/uart.c' )
      expect( locate( './drivers/uart.c', project ) ).to eq( 'src/drivers/uart.c' )
      expect( @logged ).to be_empty
    end

    it 'gives the spelling of the files a test build compiles' do
      project = layout( [], source: ['src'] )
      lists   = collections( project ).merge( collection_all_source: ['./src/uart.c'], collection_existing_test_build_input: ['src/uart.c'] )
      allow( self ).to receive( :collections ).and_return( lists )

      expect( locate( 'uart.c', project ) ).to eq( 'src/uart.c' )
    end

    it 'names no source that a test build leaves out' do
      project = layout( ['src/drv/uart.c'], source: ['src', 'src/drv'] )
      lists   = collections( project ).merge( collection_existing_test_build_input: [] )
      allow( self ).to receive( :collections ).and_return( lists )

      expect( locate( 'drv/uart.c', project ) ).to be_nil
    end
  end

  context 'an entry that looks like another kind' do
    it 'reads two dots inside a name as part of the name' do
      expect( locate( 'x..y.c', layout( ['src/x..y.c'] ) ) ).to eq( 'src/x..y.c' )
      expect( @logged ).to be_empty
    end

    it 'takes a folder in another letter case for another folder' do
      expect( locate( 'Src/foo.c', layout( ['src/foo.c'], include: ['Src'] ) ) ).to eq( 'src/foo.c' )
      expect( message ).to include( "No source file has a path that ends with 'Src/foo.c'." )
    end
  end

  context 'an entry only :files adds a source for' do
    let( :project ) { layout( ['src/app.c', 'test/fakes/clock.c'], added: ['test/fakes/clock.c'] ) }

    it "counts the added source's directory as a source directory" do
      expect( locate( 'clock.c', project ) ).to eq( 'test/fakes/clock.c' )
      expect( @logged ).to be_empty
    end

    it 'counts it after the directories of :paths' do
      locate( 'dup.c', layout( ['a/dup.c', 'ext/dup.c', 'b/dup.c'], source: %w[a b], added: ['ext/dup.c'] ) )

      expect( message ).to include( "names 'a/dup.c', 'b/dup.c' and 'ext/dup.c', and" )
    end
  end

  context 'an entry whose path starts at the project root' do
    let( :project ) { layout( ['lib/uart.c', 'src/drivers/uart.c'], source: ['lib', 'src', 'src/drivers'], include: ['src/drivers'] ) }

    it 'names that file where the lookup by name would find another' do
      expect( locate( 'src/drivers/uart.c', project ) ).to eq( 'src/drivers/uart.c' )
    end

    it 'says that a future release will stop the build, and gives the path below a source directory' do
      locate( 'src/drivers/uart.c', project )

      expect( message ).to eq(
        %q{TEST_SOURCE_FILE("src/drivers/uart.c") in 'test/test_x.c' will stop the build in a future release, } +
        'because its path starts at the project root and not at a :paths ↳ :source directory. ' +
        %q{Write TEST_SOURCE_FILE("drivers/uart.c"). To keep every such path instead, add '.' to the end of :paths ↳ :source, so that other directories still come first. } +
        'Ceedling logs this once per command at the `warnings` and `normal` verbosity levels.'
      )
    end

    it 'keeps the decorator of the entry it rewrites' do
      locate( '-:src/drivers/uart.c', project )

      expect( message ).to include( 'Write TEST_SOURCE_FILE("-:drivers/uart.c"). To keep' )
    end

    it 'keeps a +: decorator too' do
      locate( '+:src/drivers/clock.c', layout( ['src/drivers/clock.c'], source: ['src', 'src/drivers'] ) )
      expect( message ).to include( 'Write TEST_SOURCE_FILE("+:drivers/clock.c"). To keep' )
    end

    it 'offers an excluding entry the path below a source directory that a support file shares a name with' do
      project = layout( ['src/drivers/clock.c', 'test/support/clock.c'], support: ['test/support'], include: ['drivers'], added: ['src/drivers/clock.c'] )

      locate( '-:src/drivers/clock.c', project )
      expect( message ).to include( 'Write TEST_SOURCE_FILE("-:drivers/clock.c"). To keep' )
    end

    it 'gives one cause for every such entry' do
      locator = locator_for( layout( ['src/a.c', 'src/b.c'] ) )
      locator.locate( 'src/a.c', test_filepath: 'test/test_a.c', context: TEST_SYM )
      locator.locate( 'src/b.c', test_filepath: 'test/test_b.c', context: TEST_SYM )

      expect( @logged.map { |entry| entry[:cause] }.uniq.length ).to eq( 1 )
      expect( @logged.length ).to eq( 2 )
    end

    it "offers only the added directory where the path below a source directory names another file, and no path that climbs" do
      locate( 'src/uart.c', layout( ['lib/uart.c', 'src/uart.c'], source: ['lib', 'src'], include: ['src'] ) )

      expect( message ).to include( "directory. To keep every such path, add '.' to the end of :paths ↳ :source, so that other directories still come first." )
      expect( message ).to_not include( 'Write' )
      expect( message ).to_not include( '..' )
    end

    it 'offers no path that would name a second file too' do
      locate( 'src/uart.c', layout( ['src/uart.c', 'lib/uart.c'], source: ['src', 'lib'] ) )

      expect( message ).to_not include( 'Write' )
    end

    it "says what the added directory does to a release build" do
      locate( 'src/drivers/uart.c', project.merge( release: true ) )

      expect( message ).to include( "so that other directories still come first. That also adds the source files in the project root to the release build. Ceedling logs" )
    end

    it 'says nothing once . is a source directory' do
      expect( locate( 'src/drivers/uart.c', project.merge( source: ['lib', 'src', 'src/drivers', '.'] ) ) ).to eq( 'src/drivers/uart.c' )
      expect( @logged ).to be_empty
    end
  end

  context 'an entry found by the end of a path' do
    it 'names the file, and gives its path below a source directory' do
      expect( locate( 'drivers/uart.c', layout( ['src/hal/drivers/uart.c'], source: ['src/hal/drivers'] ) ) ).to eq( 'src/hal/drivers/uart.c' )
      expect( message ).to eq(
        %q{TEST_SOURCE_FILE("drivers/uart.c") in 'test/test_x.c' will stop the build in a future release, } +
        'because no :paths ↳ :source directory holds that path. ' +
        %q{Ceedling found 'src/hal/drivers/uart.c' by the end of its path. Write TEST_SOURCE_FILE("uart.c").}
      )
    end

    it 'names such a file before one that only shares its filename' do
      project = layout( ['lib/uart.c', 'src/hal/drv/uart.c'], source: ['lib', 'src/hal/drv'], include: ['drv'] )

      expect( locate( 'drv/uart.c', project ) ).to eq( 'src/hal/drv/uart.c' )
    end

    it 'advises adding a file that lies outside every source directory' do
      locate( 'fakes/clock.c', layout( ['test/fakes/clock.c'], test: ['test', 'test/fakes'] ) )

      expect( message ).to end_with( %q{Add '+:test/fakes/clock.c' to :files ↳ :source, and write TEST_SOURCE_FILE("clock.c").} )
    end

    it 'says what adding the file does to a release build' do
      locate( 'fakes/clock.c', layout( ['test/fakes/clock.c'], test: ['test', 'test/fakes'], release: true ) )

      expect( message ).to end_with( 'and write TEST_SOURCE_FILE("clock.c"). That also adds the file to the release build, which stops if another source defines the same functions.' )
    end

    it 'gives no advice that would add an assembly file to a release build, which looks for C' do
      project = layout( ['test/fakes/clock.s'], test: ['test', 'test/fakes'], assembly: true )

      locate( 'clock.s', project )
      expect( message ).to include( "Add '+:test/fakes/clock.s' to :files" )
      locate( 'clock.s', project.merge( release: true ) )
      expect( message ).to end_with( "Ceedling found 'test/fakes/clock.s' by the end of its path." )
      locate( 'clock.s', project.merge( release: true, release_assembly: true ) )
      expect( message ).to include( "Add '+:test/fakes/clock.s' to :files" )
    end

    it 'advises deleting the directive for a framework source' do
      locate( 'unity.c', layout( ['build/vendor/unity/src/unity.c'], test: ['test', 'build/vendor/unity/src'] ) )
      expect( message ).to end_with( 'Delete the directive. Ceedling itself links each framework source a test needs.' )
    end

    it 'gives no advice where the filename below a source directory is taken' do
      locate( 'fakes/clock.c', layout( ['test/fakes/clock.c', 'src/clock.c'], test: ['test', 'test/fakes'] ) )

      expect( message ).to end_with( %q{Ceedling found 'test/fakes/clock.c' by the end of its path.} )
    end

    # The path below test/ is one a file from :files answers instead
    it 'offers no path that names another file' do
      project = layout( ['a/b.c', 'a/foo.c', 'test/b.c'], source: ['src'], test: ['test', 'a'], added: ['a/foo.c', 'test/b.c'] )

      expect( locate( 'a/b.c', project ) ).to eq( 'a/b.c' )
      expect( message ).to end_with( "Ceedling found 'a/b.c' by the end of its path." )
    end

    # A directive is read as ASCII text, and loses any other letter
    it 'offers no path that a directive could not hold' do
      expect( locate( 'drv/uart.c', layout( ['src/é/drv/uart.c'], source: ['src', 'src/é/drv'] ) ) ).to eq( 'src/é/drv/uart.c' )
      expect( message ).to end_with( 'Write TEST_SOURCE_FILE("uart.c").' )

      locate( '-:uart.c', layout( ['src/uart.c', 'é/uart.c'], source: ['src', 'é'] ) )
      expect( message ).to_not include( 'write TEST_SOURCE_FILE' )
    end

    it 'offers no path that would bring in a support file' do
      project = layout(
        ['lib/q/x/drivers/clock.c', 'test/support/clock.c'], source: ['lib/q'], support: ['test/support'], include: ['x/drivers'], added: ['lib/q/x/drivers/clock.c']
      )

      locate( 'q/x/drivers/clock.c', project )
      expect( message ).to_not include( 'Write TEST_SOURCE_FILE("x/drivers/clock.c")' )
    end

    it 'gives no advice where the filename finds another file first' do
      locate( 'fakes/clock.c', layout( ['test/sim/clock.c', 'test/fakes/clock.c'], test: ['test/sim', 'test/fakes'] ) )

      expect( message ).to end_with( %q{Ceedling found 'test/fakes/clock.c' by the end of its path.} )
    end

    it "gives no advice for a test file, which :source can't hold" do
      expect( locate( 'test_helper.c', layout( ['test/test_helper.c'] ) ) ).to eq( 'test/test_helper.c' )
      expect( message ).to end_with( %q{Ceedling found 'test/test_helper.c' by the end of its path.} )
    end

    it "gives no advice for a file below the build root, which :source can't hold" do
      expect( locate( 'extra.c', layout( ['build/vendor/extra.c'], test: ['test', 'build/vendor'] ) ) ).to eq( 'build/vendor/extra.c' )
      expect( message ).to end_with( %q{Ceedling found 'build/vendor/extra.c' by the end of its path.} )
    end

    it 'advises deleting the directive for a support file' do
      expect( locate( 'clock.c', layout( ['test/support/clock.c'], support: ['test/support'] ) ) ).to eq( 'test/support/clock.c' )
      expect( message ).to end_with( "by the end of its path. Delete the directive. Ceedling links every support file into every test." )
    end
  end

  context 'an entry found by its name alone' do
    let( :project ) { layout( ['src/hal/uart.c'], source: ['src', 'src/hal'], include: ['drivers'] ) }

    it 'names the file, and says that only its filename matches' do
      expect( locate( 'drivers/uart.c', project ) ).to eq( 'src/hal/uart.c' )
      expect( message ).to eq( guidance(
        %q{'test/test_x.c' may test the wrong code. Ceedling compiles 'src/hal/uart.c' for TEST_SOURCE_FILE("drivers/uart.c"), and only its filename matches.},
        "HOW THIS HAPPENS: No source file has a path that ends with 'drivers/uart.c'.",
        'NOTE: A future release will stop the build here.',
        %q{If 'src/hal/uart.c' is the right file, write TEST_SOURCE_FILE("hal/uart.c"), which starts at 'src/'.}
      ) )
    end

    it 'says how much of the path matches where that is more than the filename' do
      locate( 'inc/drv/foo.c', layout( ['src/drv/foo.c'], source: ['src', 'src/drv'], include: ['inc'] ) )

      expect( message ).to include( "and only the end of its path, 'drv/foo.c', matches." )
    end

    it "says so where the filename's extension doesn't match" do
      expect( locate( 'bar.cc', layout( ['src/bar.c'], extensions: ['.c', '.cc'] ) ) ).to eq( 'src/bar.c' )
      expect( message ).to include( 'and only its filename without the extension matches.' )
    end

    it 'takes an excluding entry for the file, and claims to compile nothing' do
      expect( locate( '-:drivers/uart.c', project ) ).to eq( 'src/hal/uart.c' )
      expect( message ).to include( %q{Ceedling takes TEST_SOURCE_FILE("-:drivers/uart.c") for 'src/hal/uart.c', and only its filename matches.} )
      expect( message ).to include( 'write TEST_SOURCE_FILE("-:hal/uart.c")' )
    end

    it "doesn't advise adding a file to the sources in order to leave it out" do
      project = layout( ['ext/uart.c'], test: ['test', 'ext'], include: ['drivers'] )

      locate( '-:drivers/uart.c', project )
      expect( message ).to end_with( "NOTE: A future release will stop the build here.\n" )
      locate( 'drivers/uart.c', project )
      expect( message ).to include( "add '+:ext/uart.c' to :files" )
    end

    it 'advises deleting the directive for a support file' do
      locate( 'inc/clock.c', layout( ['test/support/clock.c'], support: ['test/support'], include: ['inc'] ) )

      expect( message ).to end_with( "If 'test/support/clock.c' is the right file, delete the directive. Ceedling links every support file into every test.\n" )
    end

    it 'ends without advice where no change would name the file' do
      project = layout( ['test/crc.c', 'src/crc.c'], include: ['drv'] )

      expect( locate( 'drv/crc.c', project ) ).to eq( 'test/crc.c' )
      expect( message ).to end_with( "NOTE: A future release will stop the build here.\n" )
    end

    it 'ends an absolute source directory with a slash' do
      locate( 'bar/foo.c', layout( ['/opt/p/foo.c'], source: ['/opt/p'], include: ['bar'] ) )
      expect( message ).to include( "which starts at '/opt/p/'." )
    end

    it 'gives one cause for an entry and its file, whatever test holds the entry' do
      locator = locator_for( project )
      %w[test/test_a.c test/test_b.c].each { |test| locator.locate( 'drivers/uart.c', test_filepath: test, context: TEST_SYM ) }
      locator.locate( './drivers/uart.c', test_filepath: 'test/test_c.c', context: TEST_SYM )

      causes = @logged.map { |entry| entry[:cause] }
      expect( causes[0] ).to eq( causes[1] )
      expect( causes[2] ).to_not eq( causes[0] )
    end

    it 'gives one climbing entry a cause for each file that two tests find by it' do
      project = layout( ['lib/p/x/foo.c', 'lib/q/x/foo.c'], source: ['lib/p/x', 'lib/q/x'] )

      expect( locate( '../x/foo.c', project, test_filepath: 'p/t/test_a.c' ) ).to eq( 'lib/p/x/foo.c' )
      first = @logged.first[:cause]
      expect( locate( '../x/foo.c', project, test_filepath: 'q/t/test_b.c' ) ).to eq( 'lib/q/x/foo.c' )
      expect( @logged.first[:cause] ).to_not eq( first )
    end
  end

  context 'an entry that climbs, or an absolute one' do
    let( :project ) { layout( ['lib/foo.c', 'src/foo.c'], source: ['lib', 'src'], include: ['src'] ) }

    it 'names the file at exactly its place, and says nothing' do
      expect( locate( '../src/foo.c', project ) ).to eq( 'src/foo.c' )
      expect( locate( File.join( ProjectPaths.working_dir, 'src/foo.c' ), project ) ).to eq( 'src/foo.c' )
      expect( @logged ).to be_empty
    end

    it 'anchors a .. in the middle at the test file too' do
      expect( locate( 'sub/../foo.c', layout( ['src/foo.c', 'test/foo.c'] ) ) ).to eq( 'test/foo.c' )
      expect( @logged ).to be_empty
    end

    it 'takes the lookup by name where no file is at that place, and says so' do
      expect( locate( '../src/crc.c', layout( ['lib/hal/crc.c'], source: ['lib', 'lib/hal'], include: ['src'] ) ) ).to eq( 'lib/hal/crc.c' )
      expect( message ).to eq( guidance(
        %q{'test/test_x.c' may test the wrong code. Ceedling compiles 'lib/hal/crc.c' for TEST_SOURCE_FILE("../src/crc.c"), and only its filename matches.},
        "HOW THIS HAPPENS: No source file is at 'src/crc.c'.",
        'NOTE: A future release will stop the build here.',
        %q{If 'lib/hal/crc.c' is the right file, write TEST_SOURCE_FILE("hal/crc.c"), which starts at 'lib/'.}
      ) )
    end
  end

  context 'an entry for which the lookup by name finds a support file' do
    let( :files )   { ['test/support/clock.c', 'src/clock.c'] }
    let( :project ) { layout( files, support: ['test/support'], include: ['src'] ) }

    it 'keeps the support file, and says which source it stands in for' do
      expect( locate( 'src/clock.c', project ) ).to eq( 'test/support/clock.c' )
      expect( message ).to eq( guidance(
        %q{'test/test_x.c' builds without the source file it names. For TEST_SOURCE_FILE("src/clock.c"), Ceedling compiles the support file 'test/support/clock.c' in place of 'src/clock.c'.},
        'HOW THIS HAPPENS: Only its filename matches. Ceedling links every support file into every test, so a second file with the same functions would not link.',
        "NOTES:\n• Support files are for extending Unity and CMock, not for replacing a source file.\n" +
        '• A future release will stop the build here.',
        "OPTIONS:\n1. To use 'src/clock.c', add '-:test/support/clock.c' to :files ↳ :support. That removes the support file from every test.\n" +
        "2. To replace 'src/clock.c' in this test, remove the support file that way too, delete the directive, and mock the source's header."
      ) )
    end

    it 'says that a future release will compile the source where the path starts at a source directory' do
      expect( locate( 'src/clock.c', project.merge( source: ['src', '.'] ) ) ).to eq( 'test/support/clock.c' )
      expect( message ).to include( "• A future release will compile 'src/clock.c'." )
    end

    it 'names the source once its first option is followed' do
      expect( locate( 'src/clock.c', project.merge( removed: ['test/support/clock.c'] ) ) ).to eq( 'src/clock.c' )
    end

    it 'says how much of the path the support file matches' do
      expect( locate( 'src/drv/clock.c', layout( ['test/support/drv/clock.c', 'src/drv/clock.c'], source: ['src/drv'], support: ['test/support/drv'], include: ['src'] ) ) ).to eq( 'test/support/drv/clock.c' )
      expect( message ).to include( "HOW THIS HAPPENS: Only the end of its path, 'drv/clock.c', matches. Ceedling links every support file" )
    end

    it 'gives no advice where another support file would take the place' do
      locate( 'src/clock.c', layout( files + ['test/sim/clock.c'], support: ['test/support', 'test/sim'], include: ['src'] ) )

      expect( message ).to end_with( "will stop the build here.\n" )
    end

    it 'names the source for an entry that excludes it' do
      expect( locate( '-:src/clock.c', project ) ).to eq( 'src/clock.c' )
      expect( message ).to include( 'its path starts at the project root' )
    end
  end

  context 'an entry that names two files' do
    it 'keeps the first source directory, and advises the order that changes it' do
      project = layout( ['src/a/dup.c', 'lib/a/dup.c'], source: ['src', 'src/a', 'lib', 'lib/a'] )

      expect( locate( 'a/dup.c', project ) ).to eq( 'src/a/dup.c' )
      expect( message ).to eq( guidance(
        %q{'test/test_x.c' may test the wrong code. TEST_SOURCE_FILE("a/dup.c") names both 'src/a/dup.c' and 'lib/a/dup.c', and Ceedling compiles 'src/a/dup.c'.},
        "HOW THIS HAPPENS: Both 'src/' and 'lib/' are in :paths ↳ :source, and 'src/' comes first.",
        "To use 'lib/a/dup.c', list its directory first in :paths ↳ :source."
      ) )
      expect( locate( 'a/dup.c', project.merge( source: ['lib/a', 'src', 'src/a', 'lib'] ) ) ).to eq( 'lib/a/dup.c' )
    end

    it "keeps the file the lookup by name finds, and names the project root's too" do
      project = layout( ['vendor/acme/src/crc.c', 'src/crc.c'], source: ['vendor/acme/src', 'src'] )

      expect( locate( 'src/crc.c', project ) ).to eq( 'vendor/acme/src/crc.c' )
      expect( message ).to eq( guidance(
        %q{'test/test_x.c' may test the wrong code. TEST_SOURCE_FILE("src/crc.c") names both 'vendor/acme/src/crc.c' and 'src/crc.c', and Ceedling compiles 'vendor/acme/src/crc.c'.},
        "HOW THIS HAPPENS: Both paths end with 'src/crc.c'. Ceedling keeps the file that earlier releases compile.",
        "To use 'src/crc.c', list its directory first in :paths ↳ :source."
      ) )
      expect( locate( 'src/crc.c', project.merge( source: ['src', 'vendor/acme/src'] ) ) ).to eq( 'src/crc.c' )
    end

    it 'keeps a support file the entry names, and advises removing it' do
      project = layout( ['src/foo.c', 'test/support/foo.c'], support: ['test/support'] )

      expect( locate( 'foo.c', project ) ).to eq( 'test/support/foo.c' )
      expect( message ).to end_with( "To use 'src/foo.c', add '-:test/support/foo.c' to :files ↳ :support. That removes the support file from every test.\n" )
      expect( locate( 'foo.c', project.merge( removed: ['test/support/foo.c'] ) ) ).to eq( 'src/foo.c' )
    end

    it "keeps a test directory's copy, which no order of :source changes, and advises removing it" do
      project = layout( ['test/legacy/src/crc.c', 'src/crc.c'], test: ['test', 'test/legacy/src'] )

      expect( locate( 'src/crc.c', project ) ).to eq( 'test/legacy/src/crc.c' )
      expect( message ).to end_with( "To use 'src/crc.c', add '-:test/legacy/src/crc.c' to :files ↳ :test. That removes the file from every test.\n" )
      expect( locate( 'src/crc.c', project.merge( removed: ['test/legacy/src/crc.c'] ) ) ).to eq( 'src/crc.c' )
    end

    it 'gives no advice where one change would not be enough' do
      locate( 'foo.c', layout( ['src/foo.c', 'test/support/foo.c', 'test/sim/foo.c'], support: ['test/support', 'test/sim'] ) )

      expect( message ).to end_with( "Ceedling keeps the file that earlier releases compile.\n" )
    end

    it "doesn't advise listing a directory that only :files reaches, since it can hold more than the file" do
      locate( 'foo.c', layout( ['src/foo.c', 'ext/foo.c'], added: ['ext/foo.c'] ) )

      expect( message ).to end_with( "Ceedling keeps the file that earlier releases compile.\n" )
    end

    it 'names a file once where . and the project root both lead to it' do
      locate( 'a/dup.c', layout( ['src/a/dup.c', 'a/dup.c'], source: ['src', 'src/a', '.', 'a'] ) )

      expect( message ).to include( "names both 'src/a/dup.c' and 'a/dup.c', and" )
      expect( message ).to include( "Both 'src/' and './' are in :paths ↳ :source" )
    end

    it 'gives no order to list where an assembly file elsewhere decides the lookup by name' do
      project = layout( ['lib/a/dup.s', 'src/a/dup.c', 'x/a/dup.c'], source: ['lib/a', 'src', 'src/a', 'x', 'x/a'], assembly: true )

      expect( locate( 'a/dup.c', project ) ).to eq( 'src/a/dup.c' )
      expect( @logged.first[:message] ).to end_with( "and 'src/' comes first.\n" )
    end

    it 'names every file and gives an option for each where there are three' do
      locate( 'dup.c', layout( ['a/dup.c', 'b/dup.c', 'c/dup.c'], source: %w[a b c] ) )

      expect( message ).to include( "names 'a/dup.c', 'b/dup.c' and 'c/dup.c', and Ceedling compiles 'a/dup.c'." )
      expect( message ).to include( "'a/', 'b/' and 'c/' are all in :paths ↳ :source, and 'a/' comes first." )
      expect( message ).to include( "1. To use 'b/dup.c', list" )
      expect( message ).to include( "2. To use 'c/dup.c', list" )
    end

    it "gives the first directory's file where the lookup by name finds neither" do
      project = layout( ['src/dup.c', 'lib/a/dup.c', 'src/a/dup.c'], source: ['src', 'src/a', 'lib', 'lib/a'], include: ['a'] )

      expect( locate( 'a/dup.c', project ) ).to eq( 'src/a/dup.c' )
      expect( message ).to include( "and 'src/' comes first." )
      expect( locate( 'a/dup.c', project.merge( source: ['lib/a', 'src', 'src/a', 'lib'] ) ) ).to eq( 'lib/a/dup.c' )
    end

    it 'says that a source directory comes before the project root where the lookup by name finds neither' do
      project = layout( ['src/dup.c', 'src/a/dup.c', 'a/dup.c'], source: ['src', 'src/a', 'a'], include: ['a'] )

      expect( locate( 'a/dup.c', project ) ).to eq( 'src/a/dup.c' )
      expect( message ).to include( "Both paths end with 'a/dup.c'. Ceedling looks below each :paths ↳ :source directory before any other place." )
    end

    it 'says that every path ends the same where three do and the lookup by name decides' do
      locate( 'foo.c', layout( ['test/foo.c', 'src/foo.c', 'lib/foo.c'], source: ['src', 'lib'] ) )
      expect( message ).to include( "All of these paths end with 'foo.c'. Ceedling keeps the file that earlier releases compile." )
    end

    it 'advises an order of source directories though a support file has another extension' do
      project = layout( ['src/foo.c', 'lib/foo.c', 'test/support/foo.cc'], source: ['src', 'lib'], support: ['test/support'], extensions: ['.c', '.cc'] )

      expect( locate( 'foo.c', project ) ).to eq( 'src/foo.c' )
      expect( message ).to end_with( "To use 'lib/foo.c', list its directory first in :paths ↳ :source.\n" )
    end

    it 'takes an excluding entry for the first, and claims to compile nothing' do
      locate( '-:dup.c', layout( ['a/dup.c', 'b/dup.c'], source: %w[a b] ) )

      expect( message ).to include( %q{TEST_SOURCE_FILE("-:dup.c") names both 'a/dup.c' and 'b/dup.c', and Ceedling takes it for 'a/dup.c'.} )
    end
  end

  # Another order of source directories would change which file the test links as well
  context 'an excluding entry that names two files' do
    it 'advises the path that excludes the other alone, and no order of directories' do
      locate( '-:foo.c', layout( ['src/foo.c', 'sim/hal/foo.c'], source: ['src', 'sim', 'sim/hal'] ) )
      expect( message ).to end_with( "To leave out 'sim/hal/foo.c' instead, write TEST_SOURCE_FILE(\"-:hal/foo.c\").\n" )
    end

    it "advises the other's whole path where no shorter one names it alone, and the directory that path starts in" do
      project = layout( ['src/foo.c', 'sim/foo.c'], source: ['src', 'sim'] )

      locate( '-:foo.c', project )
      expect( message ).to end_with( "To leave out 'sim/foo.c' instead, write TEST_SOURCE_FILE(\"-:sim/foo.c\"), and add '.' to the end of :paths ↳ :source, so that other directories still come first.\n" )
      expect( locate( '-:sim/foo.c', project.merge( source: ['src', 'sim', '.'] ) ) ).to eq( 'sim/foo.c' )
      expect( @logged ).to be_empty
    end

    it 'says what the added directory does to a release build' do
      locate( '-:foo.c', layout( ['src/foo.c', 'sim/foo.c'], source: ['src', 'sim'], release: true ) )
      expect( message ).to end_with( "to the end of :paths ↳ :source, so that other directories still come first. That also adds the source files in the project root to the release build.\n" )
    end

    # A .. is read from the test file's directory, and this path starts at the project root
    it 'gives no advice for a file above the project root' do
      locate( '-:foo.c', layout( ['src/foo.c', '../shared/drv/foo.c'], source: ['src', '../shared/drv'] ) )
      expect( message ).to end_with( "'src/' comes first.\n" )
    end

    it 'gives no advice where that path names a second file' do
      locate( '-:foo.c', layout( ['src/foo.c', 'sim/foo.c', 'lib/sim/foo.c'], source: ['src', 'sim', 'lib/sim', 'lib'] ) )
      expect( message ).to_not include( "To leave out 'sim/foo.c'" )
    end

    it 'opens with what an excluding entry can get wrong' do
      locate( '-:foo.c', layout( ['src/foo.c', 'sim/foo.c'], source: ['src', 'sim'] ) )
      expect( message ).to start_with( %q{'test/test_x.c' may leave out the wrong file. TEST_SOURCE_FILE("-:foo.c") names both} )
    end
  end

  context 'an entry whose source has a neighbor of the same name with another extension' do
    let( :project ) { layout( ['src/foo.c', 'src/foo.s'], assembly: true ) }

    it 'names the neighbor the build compiles, and advises a name that changes it' do
      expect( locate( 'foo.c', project ) ).to eq( 'src/foo.s' )
      expect( message ).to eq( guidance(
        %q{'test/test_x.c' may test the wrong code. TEST_SOURCE_FILE("foo.c") names 'src/foo.c', but Ceedling compiles 'src/foo.s'.},
        'HOW THIS HAPPENS: Ceedling looks up a source file by its name without the extension, and takes an assembly file ahead of any other.',
        "To use 'src/foo.c', give 'src/foo.s' a filename of its own."
      ) )
      expect( locate( 'foo.c', layout( ['src/foo.c', 'src/foo_fast.s'], assembly: true ) ) ).to eq( 'src/foo.c' )
    end

    it 'says what an excluding entry would leave out' do
      locate( '-:foo.c', project )
      expect( message ).to end_with( "To leave out 'src/foo.c', give 'src/foo.s' a filename of its own.\n" )
    end

    it 'gives no advice where a second file of that name would take its place' do
      project = layout( ['src/foo.c', 'lib/src/foo.s', 'src/foo.s'], source: ['lib/src', 'src'], assembly: true )

      expect( locate( '../src/foo.c', project ) ).to eq( 'src/foo.s' )
      expect( message ).to_not include( 'To use' )
    end

    it 'keeps a support file ahead of the neighbor, since the two would not link together' do
      project = layout( ['src/foo.c', 'src/foo.s', 'test/support/foo.s'], support: ['test/support'], include: ['src'], assembly: true )

      expect( locate( 'src/foo.c', project ) ).to eq( 'test/support/foo.s' )
      expect( message ).to include( "compiles the support file 'test/support/foo.s' in place of 'src/foo.c'." )
      expect( message ).to_not include( 'To use' )
    end

    it 'keeps a support file ahead of a neighbor with an earlier source extension' do
      project = layout( ['src/foo.c', 'src/foo.cc', 'test/support/foo.c'], support: ['test/support'], include: ['src'], extensions: ['.c', '.cc'] )

      expect( locate( 'src/foo.cc', project ) ).to eq( 'test/support/foo.c' )
      expect( message ).to include( "in place of 'src/foo.cc'." )
    end

    it 'does the same for an entry that climbs' do
      expect( locate( '../src/foo.c', project ) ).to eq( 'src/foo.s' )
      expect( message ).to include( %q{names 'src/foo.c', but Ceedling compiles 'src/foo.s'.} )
      expect( message ).to end_with( "To use 'src/foo.c', give 'src/foo.s' a filename of its own.\n" )
    end

    it 'gives that advice where the lookup by name would find a third file' do
      project = layout( ['src/foo.c', 'src/foo.s', 'lib/foo.c'], source: ['lib', 'src'], include: ['src'], assembly: true )

      expect( locate( 'src/foo.c', project ) ).to eq( 'src/foo.s' )
      expect( message ).to end_with( "To use 'src/foo.c', give 'src/foo.s' a filename of its own.\n" )
    end

    it 'names the file beside the source before one whose path ends the same, and that one before the source' do
      files = ['src/foo.c', 'lib/src/foo.s', 'src/foo.s']

      expect( locate( '../src/foo.c', layout( files, source: ['lib/src', 'src'], assembly: true ) ) ).to eq( 'src/foo.s' )
      expect( locate( '../src/foo.c', layout( files.take( 2 ), source: ['lib/src', 'src'], assembly: true ) ) ).to eq( 'lib/src/foo.s' )
    end

    it 'does the same for a second source extension' do
      expect( locate( 'foo.cc', layout( ['src/foo.c', 'src/foo.cc'], extensions: ['.c', '.cc'] ) ) ).to eq( 'src/foo.c' )
      expect( message ).to include( %q{names 'src/foo.cc', but Ceedling compiles 'src/foo.c'.} )
      expect( message ).to include( 'by its name without the extension, and tries each extension in the order of :extension ↳ :source.' )
    end

    it 'names an assembly file by its own extension, and says nothing' do
      expect( locate( 'foo.s', project ) ).to eq( 'src/foo.s' )
      expect( @logged ).to be_empty
    end

    it 'does not count an assembly support file as a source' do
      locate( 'test/support/boot.s', layout( ['test/support/boot.s'], support: ['test/support'], assembly: true ) )

      expect( message ).to include( 'Delete the directive.' )
    end
  end

  context 'an entry that names a C file, where an assembly file elsewhere has its name' do
    let( :project ) { layout( ['src/crc.c', 'lib/crc.s'], source: ['src', 'lib'], assembly: true ) }

    it 'names the C file, and says how to name the assembly file' do
      expect( locate( 'crc.c', project ) ).to eq( 'src/crc.c' )
      expect( message ).to eq( %q{TEST_SOURCE_FILE("crc.c") in 'test/test_x.c' compiles 'src/crc.c' and not 'lib/crc.s'. To use 'lib/crc.s', write TEST_SOURCE_FILE("crc.s").} )
    end

    it 'says nothing of the assembly file where test builds do not assemble' do
      expect( locate( 'crc.c', project.merge( assembly: false ) ) ).to eq( 'src/crc.c' )
      expect( @logged ).to be_empty
    end

    it 'says nothing for the path it advises' do
      expect( locate( 'crc.s', project ) ).to eq( 'lib/crc.s' )
      expect( @logged ).to be_empty
    end

    it 'says so for an entry that climbs, and to delete it where a support file is what the test links' do
      project = layout( ['src/crc.c', 'test/support/crc.s'], support: ['test/support'], include: ['src'], assembly: true )

      expect( locate( '../src/crc.c', project ) ).to eq( 'src/crc.c' )
      expect( message ).to end_with( "To use 'test/support/crc.s', delete the directive. Ceedling links every support file into every test." )
    end

    # A release build that doesn't assemble would stop over an assembly file added to :files
    it 'ends there where no advice would hold' do
      project = layout( ['src/crc.c', 'test/crc.s'], assembly: true, release: true )

      locate( 'crc.c', project )
      expect( message ).to end_with( "compiles 'src/crc.c' and not 'test/crc.s'." )
    end

    it 'gives one cause for a line that several tests share, and another for each line and pair of files' do
      locator = locator_for( layout( ['src/crc.c', 'lib/crc.s', 'src/fft.c', 'lib/fft.s'], source: ['src', 'lib'], assembly: true ) )
      [['crc.c', 'test/test_a.c'], ['crc.c', 'test/test_b.c'], ['fft.c', 'test/test_a.c']].each do |entry, test|
        locator.locate( entry, test_filepath: test, context: TEST_SYM )
      end
      causes = @logged.map { |entry| entry[:cause] }

      expect( causes[0] ).to eq( causes[1] )
      expect( causes[0] ).to_not eq( causes[2] )
    end

    it 'says nothing of it for an excluding entry, which compiles nothing' do
      expect( locate( '-:crc.c', project ) ).to eq( 'src/crc.c' )
      expect( @logged ).to be_empty
    end

    it 'adds it to what else there is to say, each under a cause of its own' do
      locate( 'src/crc.c', project.merge( include: ['src'] ) )

      expect( @logged.map { |entry| entry[:message] } ).to match( [include( 'starts at the project root' ), include( "and not 'lib/crc.s'" )] )
      expect( @logged.map { |entry| entry[:cause] }.uniq.length ).to eq( 2 )
    end
  end

  context 'an entry that names nothing' do
    it 'gives nil, and says nothing' do
      expect( locate( 'missing.c', layout( ['src/foo.c'] ) ) ).to be_nil
      expect( @logged ).to be_empty
    end

    it 'stops the build over a filename in another letter case' do
      expect { locate( 'Uart.c', layout( ['src/uart.c'] ) ) }.to raise_error( CeedlingException, /having different capitalization was found: 'src\/uart\.c'/ )
      expect { locate( 'Drivers/uart.c', layout( ['src/drivers/uart.c'], source: ['src/drivers'] ) ) }.to raise_error( CeedlingException, /different capitalization/ )
    end

    it 'takes no generated runner of a test at the project root for an answer' do
      locator = locator_for( layout( ['src/foo.c'] ) )
      finder  = locator.instance_variable_get( :@file_finder )
      allow( finder ).to receive( :find_build_input_file ).and_return( 'build/test/runners/test_y_runner.c' )

      expect( locator.locate( 'test_y_runner.c', test_filepath: test_file, context: TEST_SYM ) ).to be_nil
    end
  end

  context '#earlier' do
    let( :project ) { layout( ['lib/uart.c', 'src/uart.c'], source: ['lib', 'src'], include: ['src'] ) }

    it 'gives the file the lookup by name finds, and says nothing' do
      expect( locator_for( project ).earlier( '-:src/uart.c', test_filepath: test_file, context: TEST_SYM ) ).to eq( 'lib/uart.c' )
      expect( locator_for( project ).earlier( '-:../src/uart.c', test_filepath: test_file, context: TEST_SYM ) ).to eq( 'lib/uart.c' )
      expect( @logged ).to be_empty
    end
  end

  # Random projects and entries, checked against the rules read plainly from lists of text.
  # Each piece of advice is then followed as printed.
  context 'fuzz' do
    let( :fuzz ) { Fuzz.new( seed_var: 'SOURCE_FILE_LOCATOR_FUZZ_SEED', seed: 1204, runs_var: 'SOURCE_FILE_LOCATOR_FUZZ_RUNS', runs: 250 ) }
    let( :random ) { fuzz.random }

    def some(list, least = 0)
      return list.shuffle( random: random ).take( random.rand( least..list.length ) )
    end

    def random_project
      source  = some( %w[src src/a lib lib/a lib/src src/lib ../shared/a], 1 )
      test    = ['test'] + some( %w[test/src test/a] )
      support = some( %w[test/support test/support/a] )
      names   = %w[foo.c bar.c foo.s]
      files   = (source + test + support + %w[ext/a]).product( names ).map { |dir, name| "#{dir}/#{name}" } + names
      files   = files.select { random.rand < 0.35 }
      added   = files.select { |file| file.start_with?( 'ext/' ) && file.end_with?( '.c' ) }

      return layout( files, source: source, test: test, support: support, include: some( %w[src lib a] ), added: added, assembly: random.rand < 0.3 )
    end

    def random_entry
      dirs = ['', '', 'a/', 'src/', 'lib/', 'src/a/', 'lib/src/', 'ext/a/', '../src/', '../lib/a/', '../a/']
      return "#{'-:' if random.rand < 0.2}#{dirs.sample( random: random )}#{%w[foo.c bar.c].sample( random: random )}"
    end

    def ends?(path, text)
      return "/#{path}".end_with?( "/#{text}" )
    end

    def endings(project)
      return project[:assembly] ? ['.s', '.c'] : ['.c']
    end

    # The file the lookup by name takes, which drops a header root from the entry
    def by_name(entry, project)
      input = collections( project )[:collection_existing_test_build_input]
      stem  = entry.delete_prefix( '-:' ).delete_prefix( '../' ).delete_suffix( '.c' )
      root  = project[:include].select { |dir| stem.start_with?( "#{dir}/" ) }.max_by( &:length )
      query = root ? stem.delete_prefix( "#{root}/" ) : stem

      return endings( project ).flat_map { |ext| input.select { |file| ends?( file, query + ext ) } }.first
    end

    # The assembly file an entry passes over to compile the C file `file`, or nil
    def passed_over(entry, file, project)
      earlier = by_name( entry, project )
      return earlier if file&.end_with?( '.c' ) && earlier.end_with?( '.s' ) && !entry.start_with?( '-:' )
    end

    # The file and the kind of message the rules give, from the lists alone
    def expected(entry, project)
      lists    = collections( project )
      input    = lists[:collection_existing_test_build_input]
      sources  = lists[:collection_all_source] & input
      text     = entry.delete_prefix( '-:' )
      climbs   = text.start_with?( '../' )
      text     = text.delete_prefix( '../' )
      by_name  = by_name( entry, project )
      compiles = ->( file ) { endings( project ).filter_map { |ext| own = file.sub( /\.\w\z/, ext ); input.find { |other| other == own } || input.find { |other| ends?( other, own ) } }.first }

      if climbs
        return [by_name, by_name && :name] unless input.include?( text )
        return [compiles.call( text ), compiles.call( text ) == text ? nil : :neighbor]
      end

      added  = lists[:collection_all_source].map { |file| File.dirname( file ) }.uniq - project[:source]
      below  = (project[:source] + added).map { |dir| "#{dir}/#{text}" } & sources
      places = below | ([text] & sources)
      kind   = lambda do |file|
        next :tie if (places - [file]).any?
        next nil if below.include?( file )
        next places.include?( file ) ? :root : :ending
      end

      return [by_name, kind.call( by_name )] if by_name && ends?( by_name, text )

      named = places.first || input.find { |file| ends?( file, text ) }
      return [by_name, by_name && :name] if named.nil?
      return [by_name, :support] if by_name && !entry.start_with?( '-:' ) && lists[:collection_all_support].include?( by_name )
      return [compiles.call( named ), :neighbor] if compiles.call( named ) != named

      return [named, kind.call( named )]
    end

    # What each kind of message says that no other does
    let( :kinds ) do
      {
        name: /and only .* match(es)?\.\n/, neighbor: /, but Ceedling /, tie: /" ?\) names (both )?'.*, and Ceedling /, support: /in place of/,
        root: /starts at the project root/, ending: /by the end of its path/, assembly: / compiles '[^']+' and not '/
      }
    end

    def follow(project, changes)
      return project.merge( changes ) { |key, old, new| key == :source ? (new + old).uniq : (old + new) }
    end

    # The project with '.' at the end of :source
    def with_root(project)
      return project.merge( source: project[:source] | ['.'] )
    end

    # Follows each piece of advice in `message`, and checks the file it promises
    def follow_advice(message, entry, file, project)
      suggested = message.gsub( "TEST_SOURCE_FILE(\"#{entry}\")", '' )
      expect( suggested ).to_not match( /TEST_SOURCE_FILE\("(-:)?\.\./ ), message

      message = message.gsub( /To leave out '([^']+)' instead, write TEST_SOURCE_FILE\("([^"]+)"\)\./ ) do
        expect( [locate( $2, project ), @logged.length] ).to eq( [$1, 0] ), message
        ''
      end
      message = message.gsub( /To leave out '([^']+)' instead, write TEST_SOURCE_FILE\("([^"]+)"\), and add '\.' to the end of :paths ↳ :source, so that other directories still come first\./ ) do
        expect( [locate( $2, with_root( project ) ), @logged.length] ).to eq( [$1, 0] ), message
        ''
      end
      body = message.sub( "TEST_SOURCE_FILE(\"#{entry}\")", '' )

      body.scan( /write TEST_SOURCE_FILE\("([^"]+)"\)/i ) do |(text)|
        added   = body[/dd '\+:([^']+)' to :files/, 1]
        changed = added.nil? ? project : follow( project, added: [added] )
        expect( locate( text, changed ) ).to eq( file ), "#{text} from: #{message}"
        expect( @logged.map { |entry| entry[:message] }.grep_v( kinds[:assembly] ) ).to be_empty, "#{text} from: #{message}"
      end
      body.scan( /To use '([^']+)', list its directory first/ ) do |(other)|
        expect( locate( entry, follow( project, source: [File.dirname( other )] ) ) ).to eq( other ), message
      end
      body.scan( /To use '([^']+)', add '-:([^']+)'/ ) do |other, removed|
        expect( locate( entry, follow( project, removed: [removed] ) ) ).to eq( other ), message
      end
      body.scan( /To (?:use|leave out) '([^']+)', give '([^']+)' a filename of its own/ ) do |other, renamed|
        moved = project[:files].map { |path| path == renamed ? renamed.sub( /\.\w\z/, '_own\0' ) : path }
        expect( locate( entry, project.merge( files: moved ) ) ).to eq( other ), message
      end
      expect( locate( entry, with_root( project ) ) ).to eq( file ) if body.match?( /add '\.' to/i )
    end

    it 'finds the file the rules give, says why, and gives advice that holds' do
      seen = Hash.new( 0 )

      fuzz.each_run do
        project = random_project
        entry   = random_entry
        file, kind = expected( entry, project )
        assembly   = passed_over( entry, file, project )
        said       = [kind, assembly && :assembly].compact

        expect( locate( entry, project ) ).to eq( file ), "#{entry} in #{project}"
        messages = @logged.map { |logged| logged[:message] }
        expect( messages.map { |text| kinds.select { |_, pattern| text.match?( pattern ) }.keys } ).to eq( said.map { |one| [one] } ), "#{entry} in #{project}: #{said} #{messages}"
        messages.each { |text| follow_advice( text, entry, text.match?( kinds[:assembly] ) ? assembly : file, project ) }
        [kind, *said].each { |one| seen[one] += 1 }
      end

      expect( seen.keys ).to include( nil, *kinds.keys )
    end
  end
end
