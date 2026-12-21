# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'yaml'
require 'find'
require 'contract/contract'
require 'contract/directives'
require 'contract/normalizer'

module Contract

  # Turns what the probe saw in one build, and the build's log, into the normalized
  # report a row's current column records.
  #
  # The sections are `outcome`, `resolved`, `search_paths`, `placements`, `link_set` and
  # `entered`, and those the step asks for. Every path in them is normalized (see
  # Normalizer), and `entered` keeps each raw spelling beside it.
  class Report

    SECTIONS     = %w[outcome resolved search_paths placements link_set entered].freeze
    # Sections a report holds only when its step asks for them
    OPTIONAL_SECTIONS = %w[listing messages results directories].freeze
    STANDIN_MARK = '// Ceedling stand-in header'.freeze
    # A tool's or a test's own error line is preferred to the exception Ceedling raises
    # around it
    COMPILER_ERROR = /\berror:|:FAIL:|undefined reference|multiple definition|Undefined symbols|duplicate symbol/.freeze
    ERROR_LINE     = /\b(error|EXCEPTION|ERROR)\b:|:FAIL:|undefined reference|Undefined symbols/.freeze
    # The last of the lines Ceedling prints before it runs a task
    WORKING_DIRECTORY = '> Working directory:'.freeze
    # The file in the build root that lists each shortened root by its marker
    BUILD_ROOTS_FILE = 'build_roots.yml'.freeze

    # The progress lines Executing logs after a test summary: each executable Ceedling runs,
    # alone or under Valgrind, and a delta build's reuse of cached results
    RUNNING = /\A(Running \S+( under Valgrind)?|Skipping test execution for .+)\.\.\.\z/.freeze

    # The summary line Unity prints for each test executable it runs
    UNITY_SUMMARY = /\A(\d+) Tests (\d+) Failures (\d+) Ignored\s*\z/.freeze

    # A labeled line another thread may print between a heading and the blank lines around it
    LABELED = /\A(WARNING|NOTICE):/.freeze

    # A failed test's results file, which Ceedling reads ahead of a passing one
    FAILED_RESULTS = '.fail'.freeze

    # `probe` is the probe's parsed JSON, nil when the build ended before the probe loaded.
    # `objects` maps each object to its source across a variant's builds, since a later
    # build links objects an earlier one compiled. `build_root` is the project's build root
    # as its project file spells it, expanded from `work`, the directory Ceedling ran in,
    # which is the project root unless the step names another. `listing` adds the task's
    # own output lines, `messages` the build's WARNING and NOTICE lines, `results` each
    # test's results file, and `directories` lists each directory it names.
    def self.build(probe:, output:, status:, workspace:, tree:, mock_prefix:, objects: {}, build_root: 'build', work: nil, **asked)
      return new( probe, output, status, workspace, tree, mock_prefix, objects, build_root: build_root, work: work, **asked ).to_h
    end

    def initialize(probe, output, status, workspace, tree, mock_prefix, objects, build_root: 'build', work: nil,
                   listing: false, messages: false, results: false, directories: [])
      @probe       = probe || {}
      @output      = output.to_s
      @status      = status
      @workspace   = workspace
      @tree        = tree
      @mock_prefix = mock_prefix
      @objects     = objects
      @build_root  = build_root
      @work        = work || workspace.app
      @asked       = { 'listing' => listing, 'messages' => messages, 'results' => results, 'directories' => !directories.empty? }
      @directories = directories
      @norm        = Normalizer.new( workspace, base: @work )
      @testables   = (Array( @probe['builds'] ).last || {})['testables'] || {}

      Array( @probe['compiles'] ).each { |compile| @objects[norm( compile['object'] )] = norm( compile['source'] ) }
    end

    def to_h
      report = {
        'outcome'      => outcome,
        'resolved'     => resolved,
        'search_paths' => search_paths,
        'placements'   => placements,
        'link_set'     => link_set,
        'entered'      => entered
      }
      OPTIONAL_SECTIONS.each { |section| report[section] = send( section ) if @asked[section] }
      return report
    end

    private

    def norm(path)
      return @norm.path( path )
    end

    def app_file?(path)
      return !path.start_with?( '<', '%', '../' ) && File.file?( File.join( @workspace.app, path ) )
    end

    # ------------------------------------------------------------------------- outcome

    # Pass or fail by exit status, then the first error line and the stage it fell under.
    # `stages` holds each stage heading's progress lines, so a delta build shows which
    # stages did work. Tool output and guidance text are left out of them, since their
    # wording varies by compiler and release, and the error line carries the failure.
    # `tests` holds the counts of the tests that ran, since an exit status can't tell a test
    # that ran from one the runner never found.
    def outcome
      stages = log_stages
      stage, error = first_error( stages, COMPILER_ERROR ) || first_error( stages, ERROR_LINE ) || [nil, nil]
      error ||= log_lines.find { |text| text.match?( ERROR_LINE ) }

      return {
        'status' => @status.to_i.zero? ? 'pass' : 'fail',
        'stage'  => stage,
        'error'  => error,
        'stages' => stages.transform_values { |lines| lines.select { |line| line.end_with?( '...' ) } },
        'tests'  => test_counts
      }
    end

    # The tests every executable ran, summed from Unity's summary lines. Nil when no
    # executable ran, as in a release build, one that stopped first, or a delta build that
    # reused cached results.
    def test_counts
      summaries = log_lines.map { |line| line.match( UNITY_SUMMARY ) }.compact
      return nil if summaries.empty?

      tested, failed, ignored = [1, 2, 3].map { |group| summaries.sum { |match| match[group].to_i } }
      return { 'tested' => tested, 'passed' => tested - failed - ignored, 'failed' => failed, 'ignored' => ignored }
    end

    # ------------------------------------------------------------------------- listing

    # The lines a task printed after Ceedling's own start-up lines, normalized, without
    # blank lines. A listing task such as `files:header` prints nothing else.
    def listing
      lines = log_lines
      start = lines.index { |line| line.start_with?( WORKING_DIRECTORY ) }
      lines = lines[(start + 1)..-1] unless start.nil?
      return lines.reject { |line| line.strip.empty? }
    end

    # ------------------------------------------------------------------------ messages

    # Every WARNING and NOTICE line in the whole output, normalized and sorted. Configuration
    # warnings print before setup completes, so the whole output counts. Threads log in no
    # fixed order, so the lines are sorted, and a repeated line stays, so its count shows.
    # A message's later lines are left out, since another thread's line may follow it.
    def messages
      lines = @output.gsub( "\r\n", "\n" ).lines.map( &:chomp )
      return lines.select { |line| line.match?( LABELED ) }.map { |line| @norm.text( line ) }.sort
    end

    # ------------------------------------------------------------------------- results

    # Each test's counts from the results file it has on disk after the build, and whether
    # this build ran the test, reused its cached results or reached neither, so an earlier
    # build's file is told apart. A delta build that reuses cached results prints no Unity
    # summary, so only these files hold its counts. Ceedling removes both of a test's files
    # before it runs the test again, and a failing one is read ahead of a passing one, as
    # Ceedling reads cached results. `none` for a test with no results file.
    def results
      ran = Array( @probe['fixtures'] ).to_h { |fixture| [fixture['test'], fixture['ran'] ? 'ran' : 'reused'] }
      return @testables.map { |name, testable| [name, results_of( testable['results_pass'], ran[name] || 'none' )] }.sort.to_h
    end

    def results_of(passed, execution)
      return 'none' if passed.to_s.empty?

      file = [passed.to_s.sub( /\.[^.\/\\]+\z/, FAILED_RESULTS ), passed.to_s].find { |path| File.file?( File.expand_path( path, @work ) ) }
      return 'none' if file.nil?

      counts = YAML.safe_load( File.read( File.expand_path( file, @work ) ), permitted_classes: [Symbol] )[:counts]
      return {
        'file'      => norm( file ),
        'execution' => execution,
        'tested'    => counts[:total],
        'passed'    => counts[:passed],
        'failed'    => counts[:failed],
        'ignored'   => counts[:ignored]
      }
    end

    # --------------------------------------------------------------------- directories

    # Every file at or below each directory the step names, and each empty directory with a
    # trailing `/`, normalized and sorted. A directory is named from the project root, as a
    # tree path is, wherever the step ran. One that holds the project leaves the project
    # out, since the tree and the other sections show its files. `missing` for a directory
    # that doesn't exist.
    def directories
      return @directories.to_h do |dir|
        base = @workspace.locate( dir )
        next [dir, 'missing'] unless File.directory?( base )

        [dir, listed( base ).sort]
      end
    end

    def listed(base)
      found = []
      Find.find( base ) do |path|
        next if path == base

        Find.prune if path == @workspace.app
        if File.directory?( path )
          found << "#{norm( path )}/" if Dir.empty?( path )
        else
          found << norm( path )
        end
      end
      return found
    end

    # The first stage heading and line matching `pattern`, nil when none does
    def first_error(stages, pattern)
      stages.each do |heading, lines|
        line = lines.find { |text| text.match?( pattern ) }
        return [heading, line] unless line.nil?
      end
      return nil
    end

    # The log after setup, normalized, without blank lines
    def log_lines
      lines = @output.gsub( "\r\n", "\n" ).lines.map( &:chomp )
      start = lines.index { |line| line.match?( /set up completed/ ) }
      lines = lines[(start + 1)..-1] unless start.nil?
      return lines.map { |line| @norm.text( line ) }
    end

    # Each heading's progress lines. A heading is a line its own width of dashes
    # underlines, or a line ending `...` that stands alone between blank lines. Another
    # thread's WARNING or NOTICE may land between such a heading and a blank line, so
    # those lines don't count against standing alone. A test summary, which a dashed line
    # opens, and the build failure summary belong to no stage.
    # Unity prints a summary after each executable, so the next executable's `Running`
    # line, or the line reusing cached results, resumes the stage the summary paused. Other
    # lines after a summary, such as a coverage tool's compiles with no heading of their
    # own, belong to no stage.
    def log_stages
      lines   = log_lines
      stages  = {}
      current = nil
      paused  = nil

      lines.each_with_index do |line, index|
        following = lines[index + 1]
        previous  = index.zero? ? '' : lines[index - 1]
        dashes    = line.match?( /\A-+\z/ )

        if line.strip == 'BUILD FAILURE SUMMARY' || line.match?( /\ACeedling (operations completed|could not complete)/ )
          current = paused = nil
          next
        end

        underlined = !following.nil? && following.match?( /\A-+\z/ ) && following.length == line.length && !line.strip.empty?
        alone      = line.end_with?( '...' ) && blank_beside?( lines, index, -1 ) && blank_beside?( lines, index, 1 )

        if (underlined || alone) && !dashes
          current = line.strip
          paused  = nil
          stages[current] ||= []
          next
        end

        next if dashes && previous.strip == current
        if dashes
          paused  = current unless current.nil?
          current = nil
          next
        end
        current = paused if current.nil? && !paused.nil? && line.match?( RUNNING )
        next if current.nil? || line.strip.empty?

        stages[current] << line.strip
      end

      return stages
    end

    # Whether the nearest line in `step`'s direction that isn't a WARNING or NOTICE is blank.
    # The log's start and end count as blank.
    def blank_beside?(lines, index, step)
      index += step
      index += step while index.between?( 0, lines.size - 1 ) && lines[index].match?( LABELED )
      return !index.between?( 0, lines.size - 1 ) || lines[index].strip.empty?
    end

    # ------------------------------------------------------------------------ resolved

    # What Ceedling believes each of a test file's `#include`s reaches: a mock's header, a
    # Partial's module header and source, a plain header and the sources paired with it
    def resolved
      result = {}
      @testables.each_value do |testable|
        test = testable['filepath'].to_s
        mocks( result, test, testable )
        partials( result, test, testable )
        headers( result, test, testable )
      end
      return result.sort.to_h
    end

    def mocks(result, test, testable)
      (testable['mocks'] || {}).each_value do |mock|
        next if mock['partial']

        result["#{norm( test )} \"#{mock['include_path']}\""] = norm( mock['source'] )
      end
    end

    def test_directives(test)
      text = @tree[norm( test )]
      return text.nil? ? [] : Directives.in_file( norm( test ), text )
    end

    def partials(result, test, testable)
      configs = (testable['partials'] || {})['configs'] || {}
      test_directives( test ).select( &:partial? ).each do |directive|
        config = configs[module_key( directive )] || {}
        header = config.dig( 'header', 'filepath' )
        source = config.dig( 'source', 'filepath' )
        result[directive.key]             = header.nil? ? 'none' : norm( header )
        result["#{directive.key} source"] = source.nil? ? 'none' : norm( source )
      end
    end

    # A Partials directive's module, as Ceedling keys its configuration
    def module_key(directive)
      dir = directive.partial_dir
      return directive.partial_module if dir.nil?

      segments = dir.split( %r{[\\/]} ).reject { |segment| segment.empty? || segment == '.' }
      return File.join( *segments, directive.partial_module )
    end

    # A plain `#include` pairs with the runner's include that names it most closely. Only
    # a runner include naming a project file is a belief, since without test preprocessing
    # an include holds its text as written. The sources paired with it are those the test
    # links that share the header's stem, or the spelling's where no header is believed.
    def headers(result, test, testable)
      pool = Array( testable.dig( 'runner', 'includes' ) ).filter_map do |include|
        next if include['class'] == 'SystemInclude'

        path = norm( include['filepath'] )
        next unless app_file?( path ) && !path.start_with?( 'build/' )

        { 'path' => path, 'spelling' => include['include_path'] || include['filepath'] }
      end

      sources = Array( testable['sources'] ).map { |source| norm( source ) }
      plain   = test_directives( test ).reject { |directive| directive.partial? || directive.framework? || mock?( directive.spelling ) }

      plain.each do |directive|
        found = pick( pool, directive.spelling )
        pool.delete( found ) unless found.nil?
        result[directive.key] = found['path'] unless found.nil?

        stem = File.basename( found.nil? ? directive.spelling : found['path'], '.*' )
        result["#{directive.key} source"] = sources.select { |source| File.basename( source, '.*' ) == stem }
      end
    end

    def mock?(spelling)
      return File.basename( spelling ).start_with?( @mock_prefix )
    end

    def pick(pool, spelling)
      return pool.find { |item| item['spelling'] == spelling } ||
             pool.find { |item| item['path'] == spelling || item['path'].end_with?( "/#{spelling}" ) } ||
             pool.find { |item| File.basename( item['path'] ) == File.basename( spelling ) }
    end

    # -------------------------------------------------------------------- search paths

    def search_paths
      stage5 = @probe['stage5'] || {}
      tests  = {}

      @testables.each do |name, testable|
        snapshot = stage5[name] || {}
        entry = {
          'derived'  => Array( testable['derived_search_paths'] ).map { |path| norm( path ) },
          'refusals' => (testable['search_path_refusals'] || {}).map { |query, why| [query, @norm.text( why.to_s )] }.sort.to_h,
          'test'     => Array( snapshot['search_paths'] ).map { |path| norm( path ) },
          'mocks'    => Array( snapshot['mock_search_paths'] ).map { |path| norm( path ) }
        }
        final = Array( testable['search_paths'] ).map { |path| norm( path ) }
        entry['final'] = final unless final == entry['test']
        tests[name] = entry
      end

      compile = {}
      Array( @probe['compiles'] ).each do |item|
        compile["#{item['module_name']} #{norm( item['source'] )}"] = item['search_paths'].map { |path| norm( path ) }
      end

      link = {}
      Array( @probe['links'] ).each { |item| link[norm( item['executable'] )] = item['libpaths'].map { |path| norm( path ) } }

      return { 'tests' => tests, 'compile' => compile, 'link' => link }
    end

    # ---------------------------------------------------------------------- placements

    # The generated files on disk below each test's generated roots after the build, each
    # object this build compiled, and what this build itself generated
    def placements
      files = { 'mocks' => [], 'standins' => [], 'copies' => [], 'partials' => [], 'runners' => [], 'preprocessed' => [] }
      mock_headers = {}

      @testables.each_value do |testable|
        paths = testable['paths'] || {}

        walk( paths['mocks'] ).each do |path|
          files[mock_kind( path )] << norm( path )
        end
        walk( paths['partials'] ).each { |path| files['partials'] << norm( path ) }
        walk( paths['preprocess_files'] ).each { |path| files['preprocessed'] << norm( path ) }

        runner = testable.dig( 'runner', 'output_filepath' )
        files['runners'] << norm( runner ) if runner && File.file?( File.join( @work, runner ) )

        (testable['mocks'] || {}).each_value do |mock|
          mock_headers[mock['include_path'].to_s] = @norm.raw( mock['source'] ) unless mock['partial']
        end
      end

      result = files.transform_values { |list| list.uniq.sort }
      result['objects']      = Array( @probe['compiles'] ).map { |item| ["#{item['module_name']} #{norm( item['source'] )}", norm( item['object'] )] }.sort.to_h
      result['mock_headers'] = mock_headers.sort.to_h
      result['isolation']    = isolation
      roots = build_roots
      result['build_roots']  = roots unless roots.empty?
      result['generated']    = {
        'mocks'   => Array( @probe['mocks'] ).map { |mock| norm( mock['header_file'] ) }.uniq.sort,
        'runners' => Array( @probe['runners'] ).map { |runner| norm( runner['runner_file'] ) }.uniq.sort
      }
      return result
    end

    # The roots a build shortened, as the build root's listing names them: each marker and
    # the root it stands for. Empty when the build shortened none. A marker's digits are
    # masked, so two roots whose markers differ only there would share one key, and that fails.
    def build_roots
      file = File.expand_path( File.join( @build_root, BUILD_ROOTS_FILE ), @work )
      return {} unless File.file?( file )

      listed = (YAML.safe_load( File.read( file ) ) || {}).group_by { |marker, _| Normalizer.mask_markers( marker ) }
      listed.each do |key, entries|
        next if entries.size == 1

        roots = entries.map { |_, root| "'#{norm( root )}'" }.sort
        raise "Marker #{key} in #{BUILD_ROOTS_FILE} stands for shortened roots #{roots.join( ' and ' )} " \
              "once its digits are masked, so the report cannot tell them apart. Give a row's long roots distinct names."
      end

      return listed.to_h { |key, entries| [key, norm( entries.first.last )] }.sort.to_h
    end

    def mock_kind(path)
      head = File.binread( File.join( @work, path ), STANDIN_MARK.length ).to_s
      return 'standins' if head == STANDIN_MARK
      return 'mocks' if File.basename( path ).start_with?( @mock_prefix )

      return 'copies'
    end

    # Every file below a build directory, relative to the project root
    def walk(dir)
      return [] if dir.nil?

      base = File.join( @work, dir )
      return [] unless File.directory?( base )

      return Dir.glob( '**/*', base: base ).select { |path| File.file?( File.join( base, path ) ) }.map { |path| File.join( dir, path ) }
    end

    def isolation
      result = {}
      Array( @probe['isolations'] ).each do |item|
        copies = (item['copies'] || {}).map { |original, copy| [norm( original ), norm( copy )] }.sort.to_h
        result[item['test']] = { 'dir' => norm( item['dir'] ), 'copies' => copies }
      end
      return result
    end

    # ------------------------------------------------------------------------ link set

    # Each linked executable's objects, as the sources they were compiled from
    def link_set
      result = {}
      Array( @probe['links'] ).each do |link|
        result[norm( link['executable'] )] = link['objects'].map do |object|
          path = norm( object )
          @objects[path] || path
        end
      end
      return result
    end

    # ------------------------------------------------------------------------- entered

    # The headers each compiled object's `.d` file lists, and the files each test's
    # directives-only preprocessing entered by its line markers, raw beside normalized, with
    # what it found at each mock's path. System headers are left out.
    def entered
      dependencies = {}
      Array( @probe['compiles'] ).each do |compile|
        file = File.join( @work, compile['dependencies'].to_s )
        next if compile['dependencies'].to_s.empty? || !File.file?( file )

        listed = Normalizer.parse_d( File.binread( file ) ).filter_map { |token| entry( token ) }
        dependencies["#{compile['module_name']} #{norm( compile['source'] )}"] = listed
      end

      markers    = {}
      mocks_read = {}
      @testables.each do |name, testable|
        raw = testable.dig( 'preprocess', 'directives_only', 'filepath' )
        next if raw.nil?

        file = File.join( @work, raw )
        next unless File.file?( file )

        text = File.binread( file )
        markers[name] = Normalizer.parse_markers( text ).filter_map { |literal| entry( literal, literal: true ) }

        read = mocks_read( text, testable.dig( 'paths', 'mocks' ) )
        mocks_read[name] = read unless read.empty?
      end

      return { 'dependencies' => dependencies, 'markers' => markers, 'mocks_read' => mocks_read }
    end

    # What the test's directives-only preprocessing found at each mock's path, `mock` for
    # a generated mock and `stand-in` for anything else. The output keeps every #define, so
    # a generated mock shows its own include guard, named from its filename as CMock names it.
    def mocks_read(text, mocks_root)
      return {} if mocks_root.nil?

      root    = norm( mocks_root )
      current = nil
      found   = {}

      text.each_line do |line|
        literal = Normalizer.parse_markers( line ).first
        unless literal.nil?
          current = norm( Normalizer.unescape_c( literal ) )
          found[current] ||= 'stand-in' if current.start_with?( "#{root}/" )
          next
        end

        next if current.nil? || !found.key?( current )

        guard = "_#{File.basename( current, '.*' ).upcase}_H"
        found[current] = 'mock' if line.match?( /\A#\s*define\s+#{Regexp.escape( guard )}\b/ )
      end

      return found.select { |path, _| File.basename( path ).start_with?( @mock_prefix ) }.sort.to_h
    end

    def entry(token, literal: false)
      path = norm( literal ? Normalizer.unescape_c( token ) : token )
      return nil if path == Normalizer::SYSTEM

      return { 'raw' => @norm.raw( token ), 'path' => path }
    end

  end

end
