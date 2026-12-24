# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'open3'
require 'fileutils'
require 'pathname'
require 'contract/contract'
require 'contract/directives'
require 'contract/normalizer'
require 'contract/tree_writer'

module Contract

  # Asks the compiler which file each `#include` in a row enters.
  #
  # The row's files are written into a scratch workspace, away from any build. For each
  # pair of includer directory and spelling, a one-line probe file holding just that
  # `#include` is written into the includer's directory and run through `-E -H`, with
  # `-I` in the configured `:paths` order. The first depth-1 `-H` entry is the answer, and
  # "No such file" is `missing`. The quote rule and the angle-bracket skip come from the
  # compiler itself. One probe per directive needs no pairing of `-H` entries with
  # directives, which `#if` blocks would break.
  #
  # A Partials directive names a module, not a file. The compiler expands its macro, as a
  # build does, and the answer is what the expanded module's header, `<dir>/<module>.h`,
  # resolves to from the includer's directory.
  class Oracle

    MISSING      = 'missing'.freeze
    PROBE        = '__contract_probe.c'.freeze
    PARTIAL_HEAD = 'ceedling_partial_'.freeze
    CEEDLING_H   = File.join( CHECKOUT, 'lib', 'ceedling', 'ceedling.h' ).freeze

    # The `:paths` sections that become `-I`, in the order a test's search paths list them
    INCLUDE_SECTIONS = [:test, :support, :include, :libraries].freeze

    attr_reader :cc

    # `project` is the row's whole project configuration, as the build reads it
    def initialize(project:, cc: Contract.cc)
      @project = project
      @cc      = cc
    end

    # The compiler's answer for every directive in `tree`, keyed by Directive#key. `cwd`
    # names the directory, relative to the project root, that the configured paths are
    # relative to, when a build runs from another directory.
    def resolve(tree, cwd: nil)
      answers = {}
      Workspace.create do |scratch|
        TreeWriter.write( scratch, tree )
        normalizer = Normalizer.new( scratch )
        includes   = search_order( scratch, cwd: cwd )
        ahead      = include_paths( scratch, tree )

        Directives.scan( tree ).each do |directive|
          answers[directive.key] ||= answer( scratch, normalizer, ahead.fetch( directive.includer, [] ) + includes, directive )
        end
      end
      return answers
    end

    # The `-I` order the oracle searches for `tree`, normalized as a report's paths are
    def order(tree, cwd: nil)
      Workspace.create do |scratch|
        TreeWriter.write( scratch, tree )
        normalizer = Normalizer.new( scratch )
        return search_order( scratch, cwd: cwd ).map { |dir| normalizer.path( dir ) }.uniq
      end
    end

    # The directories each test file's TEST_INCLUDE_PATH() directives name, normalized, by
    # the test's path. The compiler searches them ahead of the configured paths.
    def test_include_paths(tree)
      Workspace.create do |scratch|
        TreeWriter.write( scratch, tree )
        normalizer = Normalizer.new( scratch )
        return include_paths( scratch, tree ).transform_values { |dirs| dirs.map { |dir| normalizer.path( dir ) }.uniq }
      end
    end

    # Every header in `tree`, normalized. A search directory with none of them at or
    # below it can answer no include, so it can't decide whether two orders agree.
    def headers(tree)
      extensions = Array( @project.dig( :extension, :header ) || '.h' ).map( &:to_s )
      found = tree.keys.select { |path| extensions.include?( File.extname( path ) ) }
      return found.map { |path| Normalizer.clean( Normalizer.slashed( path ) ) }.uniq.sort
    end

    # The `-I` directories for a workspace, as the project file spells them, with globs
    # expanded as Ceedling documents them. Relative to `cwd` when a build runs from another
    # directory than the project root, so they are spelled absolutely then.
    def search_order(scratch, cwd: nil)
      paths = @project[:paths] || {}
      base  = cwd.nil? ? scratch.app : scratch.locate( cwd )
      found = INCLUDE_SECTIONS.flat_map do |section|
        dirs = expand( scratch, Array( paths[section] ), base: base )
        section == :test ? dirs.select { |dir| holds_header?( dir, base ) } : dirs
      end
      found = found.map { |dir| File.expand_path( dir, base ) } unless cwd.nil?
      return found.uniq
    end

    # Runs the compiler on one probe file, from the project root. Returns its stderr.
    def run_compiler(scratch, args, probe)
      command = [cc, '-E', '-H', *args, '-o', File::NULL, probe]
      _out, err, _status = Open3.capture3( *command, chdir: scratch.app )
      return err
    end

    private

    # Each test file's TEST_INCLUDE_PATH() directories, as the scratch workspace spells them
    def include_paths(scratch, tree)
      return Directives.include_paths( tree ).transform_values { |dirs| dirs.map { |dir| scratch.expand( dir ) } }
    end

    def answer(scratch, normalizer, includes, directive)
      return partial_answer( scratch, normalizer, includes, directive ) if directive.partial?

      return probe( scratch, normalizer, includes, directive.includer, directive.spelling, angle: directive.angle )
    end

    def probe(scratch, normalizer, includes, includer, spelling, angle: false)
      includer_dir = File.dirname( scratch.locate( includer ) )
      probe_path   = File.join( includer_dir, PROBE )
      File.write( probe_path, angle ? "#include <#{spelling}>\n" : "#include \"#{spelling}\"\n" )

      begin
        err = run_compiler( scratch, flags( includes ), probe_path )
      ensure
        FileUtils.rm_f( probe_path )
      end

      found = first_entry( err )
      if found.nil?
        return MISSING if err.match?( /No such file|file not found|cannot open/i )

        raise OracleError, "#{cc} gave no -H entry and no missing-file error for #{spelling} from #{includer}:\n#{err}"
      end

      check_angle!( scratch, includes, includer_dir, spelling, found ) if angle
      return collapsed( normalizer.path( found ) )
    end

    # GCC prints a climbing include's path as it joined it, `src/a/../b.h`, and MinGW prints
    # it collapsed. Each `..` after a named directory collapses, so one answer serves every
    # platform. A leading `../` names a file beside the project, so it stays.
    def collapsed(path)
      return path if path.start_with?( '<' )

      return Pathname.new( path ).cleanpath.to_s
    end

    # The first depth-1 `-H` line names the file the probe's own `#include` entered
    def first_entry(err)
      err.each_line do |line|
        match = line.chomp.match( /\A\. (.+)\z/ )
        return match[1] unless match.nil?
      end
      return nil
    end

    # An angle include never searches its includer's own directory, unless a search path
    # names that directory too. An answer there means the oracle, not the row, is wrong.
    def check_angle!(scratch, includes, includer_dir, spelling, found)
      found_dir = File.dirname( File.expand_path( Normalizer.slashed( Normalizer.unescape_c( found ) ), scratch.app ) )
      return unless same_dir?( found_dir, includer_dir )
      return if includes.any? { |dir| same_dir?( File.expand_path( dir, scratch.app ), includer_dir ) }

      raise OracleError, "the answer for <#{spelling}> lies in its includer's own directory #{includer_dir}, which no search path names"
    end

    def same_dir?(left, right)
      return File.expand_path( left ) == File.expand_path( right )
    end

    def flags(includes)
      return includes.map { |dir| "-I#{dir}" } + defines.map { |define| "-D#{define}" }
    end

    # The row's test defines, which decide what a macro expands to
    def defines
      value = @project.dig( :defines, :test )
      return value.is_a?( Array ) ? value.map( &:to_s ) : []
    end

    def mock_prefix
      return (@project.dig( :cmock, :mock_prefix ) || 'mock_').to_s
    end

    def mock_suffix
      return @project.dig( :cmock, :mock_suffix ).to_s
    end

    # The module header a Partials macro names, after the compiler expands it
    def partial_answer(scratch, normalizer, includes, directive)
      generated = expand_partial( scratch, directive )
      return MISSING if generated.nil?

      dir    = File.dirname( generated )
      name   = File.basename( generated, '.h' )
      # Each comes off only when it is there, so a macro that leaves one out still names its module
      name   = name.delete_prefix( mock_prefix ).delete_suffix( mock_suffix ) if directive.macro.start_with?( 'MOCK_' )
      module_name = name.delete_prefix( PARTIAL_HEAD ).sub( /_(impl|interface)\z/, '' )
      header = dir == '.' ? "#{module_name}.h" : "#{dir}/#{module_name}.h"

      return probe( scratch, normalizer, includes, directive.includer, header )
    end

    # The filename the macro stringifies to, with the row's defines and the compiler's own
    def expand_partial(scratch, directive)
      probe_path = File.join( scratch.app, PROBE )
      text = "#define CEEDLING_PARTIALS_PREFIX #{PARTIAL_HEAD}\n" \
             "#define CMOCK_MOCK_PREFIX #{mock_prefix}\n" \
             "#define CMOCK_MOCK_SUFFIX #{mock_suffix}\n" \
             "#include \"#{CEEDLING_H}\"\n" \
             "__contract__ #{directive.macro}(#{directive.args.join( ', ' )})\n"
      File.write( probe_path, text )

      begin
        command = [cc, '-E', '-P', *defines.map { |define| "-D#{define}" }, probe_path]
        out, _err, _status = Open3.capture3( *command, chdir: scratch.app )
      ensure
        FileUtils.rm_f( probe_path )
      end

      match = out.match( /__contract__\s+"([^"]*)"/ )
      return match.nil? ? nil : match[1]
    end

    # Ceedling's glob conventions: `x/**` is x and every directory below it, `x/*` is x
    # and its immediate subdirectories, and a `-:` entry removes what it names. Each
    # directory's parent is listed ahead of the directories below, so `x/**` over `x/a/b`
    # and `x/c` lists x, x/a, x/a/b, x/c. A glob that starts outside the build root never
    # yields a directory inside it.
    def expand(scratch, entries, base: scratch.app)
      paths = []
      build = File.expand_path( scratch.expand( (@project.dig( :project, :build_root ) || 'build').to_s ), base )
      entries.each do |entry|
        entry    = Normalizer.slashed( scratch.expand( entry.to_s ) )
        subtract = entry.start_with?( '-:' )
        entry    = entry.sub( /\A[-+]:/, '' )
        found    = expand_one( entry, base )
        found    = found.reject { |path| within?( File.expand_path( path, base ), build ) } unless within?( File.expand_path( entry.sub( %r{/\*\*?\z}, '' ), base ), build )

        if subtract
          paths.reject! { |path| found.any? { |gone| path == gone || path.start_with?( "#{gone}/" ) } }
        else
          paths.concat( found )
        end
      end
      return paths.uniq
    end

    # Whether a directory holds a header itself. Ceedling searches a `:test` directory only then.
    # Both glob the header names, so a dotfile never counts. This check also wants a regular
    # file, so a directory or dangling link named like a header counts for Ceedling only.
    def holds_header?(dir, root)
      extensions = Array( @project.dig( :extension, :header ) || '.h' ).map( &:to_s )
      base       = File.expand_path( dir, root )
      return false unless File.directory?( base )

      return Dir.glob( extensions.map { |ext| "*#{ext}" }, base: base ).any? { |name| File.file?( File.join( base, name ) ) }
    end

    def within?(path, dir)
      return path == dir || path.start_with?( "#{dir.chomp( '/' )}/" )
    end

    def expand_one(entry, base)
      if entry.end_with?( '/**', '/*' )
        root    = entry.sub( %r{/\*\*?\z}, '' )
        pattern = entry.end_with?( '/**' ) ? '**/*' : '*'
        below   = Dir.glob( pattern, base: File.expand_path( root, base ) ).select do |path|
          File.directory?( File.join( File.expand_path( root, base ), path ) )
        end
        below = below.sort.map { |path| root == '.' ? path : "#{root}/#{path}" }
        return ([root] + below.map { |path| File.dirname( path ) } + below).uniq
      end

      if entry.match?( /[*?\[{]/ )
        return Dir.glob( entry, base: base ).select { |path| File.directory?( File.expand_path( path, base ) ) }.sort
      end

      return [entry]
    end

  end

end
