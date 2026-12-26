# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/preprocess/preprocessinator_line_marker_includes_extractor'
require 'ceedling/includes/includes'
require 'fuzz'

# Built entirely on #extract_includes_from_string -- a StringIO wrapper around the
# same private #extract_includes every production call eventually reaches, so no
# real files or fixtures are needed for full coverage of this parser's branching.
describe PreprocessinatorLineMarkerIncludesExtractor do
  before(:each) do
    @include_factory = double('include_factory')
    @file_wrapper     = double('file_wrapper')

    allow(@include_factory).to receive(:user_include_from_filepath) do |filepath, test: nil|
      UserInclude.new(filepath)
    end
    allow(@include_factory).to receive(:system_include_from_filepath) do |filepath|
      SystemInclude.new(filepath)
    end

    @extractor = described_class.new(
      :include_factory => @include_factory,
      :file_wrapper    => @file_wrapper
    )
  end

  def paths_of(includes)
    includes.map(&:filepath)
  end

  describe '#extract_includes_from_string' do
    it 'raises for an invalid type argument' do
      expect {
        @extractor.extract_includes_from_string( "# 1 \"test.c\"\n", 'test.c', :bogus )
      }.to raise_error( CeedlingException, /Invalid type argument/ )
    end

    it 'skips <built-in> and <command-line> markers regardless of initial-file state' do
      content = <<~OUTPUT
        # 1 "<built-in>"
        # 1 "<command-line>" 2
        # 1 "test.c"
        # 1 "widget.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['widget.h'] )
    end

    it 'ignores line markers before the initial file is found, even at line 1' do
      # A `# 1` marker for some other file (e.g. from an early command-line define)
      # must not be mistaken for the real source file's own opening marker.
      content = <<~OUTPUT
        # 1 "something_else.h"
        # 1 "test.c"
        # 1 "widget.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['widget.h'] )
    end

    # #1268: GCC's -fdirectives-only output preserves the ORIGINAL indentation of a
    # top-level #include when it replaces that directive with a line marker entering
    # the included file -- an indented `    #include "widget.h"` produces an indented
    # `    # 1 "widget.h" 1`, not the flush-left marker every other marker GCC
    # generates uses. LINE_MARKER_REGEX must recognize that marker too, or the include
    # is silently missing from the extracted list entirely.
    it 'recognizes a line marker that is itself indented (e.g. from an indented #include)' do
      content = <<~OUTPUT
        # 1 "test.c"
            # 1 "widget.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['widget.h'] )
    end

    it 'extracts only non-system (flag 3 absent) includes for USER type' do
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
        # 1 "/usr/include/stdint.h" 1 3 4
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['widget.h'] )
      expect( includes.first ).to be_a( UserInclude )
    end

    it 'extracts only system (flag 3 present) includes for SYSTEM type' do
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
        # 1 "/usr/include/stdint.h" 1 3 4
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::SYSTEM )

      expect( paths_of(includes) ).to eq( ['/usr/include/stdint.h'] )
      expect( includes.first ).to be_a( SystemInclude )
    end

    it 'threads the test: keyword argument into user_include_from_filepath' do
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
      OUTPUT

      expect(@include_factory).to receive(:user_include_from_filepath).with('widget.h', test: 'test_widget')

      @extractor.extract_includes_from_string( content, 'test.c', described_class::USER, test: 'test_widget' )
    end

    it 'increments depth entering a nested file and decrements when returning' do
      # widget.h (depth 2) includes nested.h (depth 3); control then returns to
      # test.c (flag 2, depth back to 1) before a sibling top-level include
      # (also depth 2) -- confirms depth tracking survives a return.
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
        # 1 "nested.h" 1
        # 9 "widget.h" 2
        # 2 "test.c" 2
        # 1 "sibling.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['widget.h', 'nested.h', 'sibling.h'] )
    end

    it 'excludes a file beyond max_depth while keeping shallower ones' do
      # The source file itself is depth 1, so its own top-level includes (widget.h)
      # are depth 2 -- max_depth: 2 keeps those while excluding anything nested deeper.
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
        # 1 "nested.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER, 2 )

      expect( paths_of(includes) ).to eq( ['widget.h'] )
    end

    it 'applies no depth limit when max_depth is nil' do
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
        # 1 "nested.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER, nil )

      expect( paths_of(includes) ).to eq( ['widget.h', 'nested.h'] )
    end

    it 'collapses a .. segment GCC leaves uncanonicalized in a directory-relative quoted include line marker' do
      # GCC forms a directory-relative quoted include's line marker as the including
      # file's own directory concatenated with the literal include text -- it does not
      # canonicalize away a .. this produces. Left uncanonicalized, this candidate could
      # never correspond to the project's own, real, ..-free file list downstream.
      content = <<~OUTPUT
        # 1 "test/unit/test_dotdot.c"
        # 1 "test/unit/../common/helper.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test/unit/test_dotdot.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['test/common/helper.h'] )
    end

    it 'collapses a .. segment even when GCC emits an absolute marker path' do
      # PathMatcher.resolve_relative deliberately leaves an ABSOLUTE query's own ..
      # untouched (its documented contract defers that case to File.expand_path-based
      # comparison elsewhere) -- reachable here whenever the file actually being
      # preprocessed has an absolute path of its own, which makes GCC's own marker
      # text for a directory-relative include absolute too. Left uncanonicalized (as
      # it was before this test), the marker's own literal '..' segment can never
      # correspond to the project's real, ..-free file list downstream, and the
      # include silently vanishes.
      content = <<~OUTPUT
        # 1 "/proj/test/unit/test_dotdot.c"
        # 1 "/proj/test/unit/../common/helper.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, '/proj/test/unit/test_dotdot.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['/proj/test/common/helper.h'] )
    end

    # The compiler joins `#include "./../common/helper.h"` to the including file's directory
    # as written. A `.` names no directory, so the `..` climbs from the one before it.
    it 'climbs from the directory before a . segment in an absolute marker path' do
      { '/proj/test/unit' => '/proj/test/common/helper.h', 'C:/proj/test/unit' => 'C:/proj/test/common/helper.h' }.each do |dir, header|
        content = <<~OUTPUT
          # 1 "#{dir}/test_dotdot.c"
          # 1 "#{dir}/./../common/helper.h" 1
        OUTPUT

        includes = @extractor.extract_includes_from_string( content, "#{dir}/test_dotdot.c", described_class::USER )

        expect( paths_of(includes) ).to eq( [header] )
      end
    end

    it 'collapses a .. segment in an absolute Windows drive-letter marker path, preserving the drive letter' do
      # Collapsed with a plain segment walk, not File.expand_path -- which is
      # CWD/drive-dependent and would silently inject the CURRENT process's own
      # drive letter here instead of preserving this marker's own "C:".
      content = <<~OUTPUT
        # 1 "C:\\proj\\test\\unit\\test_dotdot.c"
        # 1 "C:\\proj\\test\\unit\\..\\common\\helper.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'C:\\proj\\test\\unit\\test_dotdot.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['C:/proj/test/common/helper.h'] )
    end

    # An include path above the project root, such as `:paths` ↳ `:include: [../shared]`
    # or a dependency beside the project, gives GCC a marker that starts with ..
    it 'keeps a marker path that lies above the project root, relative' do
      content = <<~OUTPUT
        # 1 "test/test_value.c"
        # 1 "../shared/shared.h" 1
        # 1 "../supervisor/build/../src/supervisor.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test/test_value.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['../shared/shared.h', '../supervisor/src/supervisor.h'] )
    end

    it 'deduplicates a path reached more than once (e.g. via an include guard)' do
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "shared.h" 1
        # 2 "test.c" 2
        # 1 "shared.h" 1
      OUTPUT

      includes = @extractor.extract_includes_from_string( content, 'test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['shared.h'] )
    end
  end

  # The files a directives-only run read, so a change to one of them reruns it
  describe '#extract_entered_files_from_string' do
    it 'lists each user file the preprocessor entered, once, skipping system headers and its own markers' do
      content = <<~OUT
        # 1 "test/test_a.c"
        # 1 "<built-in>" 1
        # 1 "<command line>" 1
        # 1 "test/test_a.c" 2
        # 1 "build/mocks/test_a/mock_config.h" 1
        # 1 "src/config.h" 1
        # 2 "build/mocks/test_a/mock_config.h" 2
        # 1 "/usr/include/stddef.h" 1 3
        # 2 "test/test_a.c" 2
            # 1 "src/config.h" 1
      OUT

      expect(@extractor.extract_entered_files_from_string( content )).to eq( ['build/mocks/test_a/mock_config.h', 'src/config.h'] )
    end
  end

  describe '#resolve_computed_includes' do
    # Correlates `-fdirectives-only` entering markers back to the raw source lines
    # that produced them. Used to recover GCC's own resolution of a macro-target
    # `#include` -- the directive has no literal filename to scan for, but the
    # accurate pass still opens the header and emits an ordinary entering marker.

    def resolve(content, basename, lines)
      allow(@file_wrapper).to receive(:open_with_retry).with('donly.c', 'rb').and_yield( StringIO.new(content) )
      @extractor.resolve_computed_includes(
        preprocessed_filepath: 'donly.c', source_basename: basename, source_lines: lines
      )
    end

    it 'returns an empty hash (and reads nothing) when no source lines are wanted' do
      expect(@file_wrapper).to_not receive(:open_with_retry)
      expect(
        @extractor.resolve_computed_includes(
          preprocessed_filepath: 'donly.c', source_basename: 'foo.c', source_lines: []
        )
      ).to eq({})
    end

    it 'maps a wanted source line to the path GCC entered at that line' do
      # foo.c line 3 carries the computed #include; the marker replaces that line, so
      # the running source-line counter still reads 3 when the entering marker appears.
      content = <<~OUTPUT
        # 1 "foo.c"
        int a;
        int b;
        # 1 "device.h" 1

        typedef int dev_t;
        # 4 "foo.c" 2
        int c;
      OUTPUT

      expect( resolve(content, 'foo.c', [3]) ).to eq( { 3 => 'device.h' } )
    end

    it 'ignores an entering marker attributed to a line that was not asked about' do
      content = <<~OUTPUT
        # 1 "foo.c"
        int a;
        # 1 "literal.h" 1
        # 3 "foo.c" 2
        int c;
      OUTPUT

      expect( resolve(content, 'foo.c', [99]) ).to eq( {} )
    end

    it 'does not let another file\'s own nested markers or body drift the source-line counter' do
      # Two computed includes, on lines 1 and 3. device_a.h itself includes inner.h;
      # neither inner.h's marker nor any non-target body line may advance the count,
      # or the line-3 correlation lands wrong.
      content = <<~OUTPUT
        # 1 "foo.c"
        # 1 "device_a.h" 1
        # 1 "inner.h" 1
        deep stuff
        more deep stuff
        # 2 "device_a.h" 2
        shallow stuff
        # 2 "foo.c" 2
        int x;
        # 1 "device_b.h" 1
        # 3 "foo.c" 2
        int y;
      OUTPUT

      expect( resolve(content, 'foo.c', [1, 3]) ).to eq(
        { 1 => 'device_a.h', 3 => 'device_b.h' }
      )
    end

    # The two share a filename, so only the path tells one's markers from the other's
    it 'counts no line of a same-named file that the file of interest includes' do
      content = <<~OUTPUT
        # 1 "drv/sensor.h"
        # 1 "cfg/sensor.h" 1
        int a;
        # 1 "cfg/deep.h" 1
        # 3 "cfg/sensor.h" 2
        # 2 "drv/sensor.h" 2
        # 1 "drv/types.h" 1
      OUTPUT

      expect( resolve( content, 'sensor.h', [1, 2] ) ).to eq( { 1 => 'cfg/sensor.h', 2 => 'drv/types.h' } )
    end

    it 'skips <built-in> / <command-line> markers without disturbing correlation' do
      content = <<~OUTPUT
        # 1 "<built-in>"
        # 1 "<command-line>" 2
        # 1 "foo.c"
        int a;
        int b;
        # 1 "device.h" 1
        # 3 "foo.c" 2
      OUTPUT

      expect( resolve(content, 'foo.c', [3]) ).to eq( { 3 => 'device.h' } )
    end

    it 'reports nothing for a wanted line whose computed include produced no entering marker' do
      # e.g. the guard around it evaluated false, or the target was already included.
      content = <<~OUTPUT
        # 1 "foo.c"
        int a;
        int b;

        int c;
      OUTPUT

      expect( resolve(content, 'foo.c', [3]) ).to eq( {} )
    end

    it 'collapses an uncanonicalized .. in the entered path, matching the other marker walk' do
      content = <<~OUTPUT
        # 1 "test/unit/foo.c"
        a;
        # 1 "test/unit/../common/dev.h" 1
        # 3 "test/unit/foo.c" 2
      OUTPUT

      expect( resolve(content, 'foo.c', [2]) ).to eq( { 2 => 'test/common/dev.h' } )
    end

    it 'wraps an underlying read failure in a CeedlingException naming the file' do
      allow(@file_wrapper).to receive(:open_with_retry).and_raise( StandardError.new('gone') )

      expect {
        @extractor.resolve_computed_includes(
          preprocessed_filepath: 'donly.c', source_basename: 'foo.c', source_lines: [1]
        )
      }.to raise_error( CeedlingException, /donly\.c/ )
    end
  end

  describe '#read_markers' do
    def read(content)
      allow(@file_wrapper).to receive(:open_with_retry).with('donly.c', 'rb').and_yield( StringIO.new( content ) )
      return @extractor.read_markers( 'donly.c' ).map( &:to_a )
    end

    it "lists each marker's line, path and flags, and the body lines that follow it" do
      content = <<~OUTPUT
        # 1 "foo.c"
        int a;
        #define B 1
        # 1 "src/./x/../device.h" 1 3 4
        # 4 "foo.c" 2
        int c;
      OUTPUT

      expect( read( content ) ).to eq( [[1, 'foo.c', [], 2], [1, 'src/device.h', [1, 3, 4], 0], [4, 'foo.c', [2], 1]] )
    end

    it "leaves out the preprocessor's own markers, counting the lines around them toward the file before" do
      content = <<~OUTPUT
        lost
        # 1 "foo.c"
        int a;
        # 1 "<built-in>" 1
        int b;
      OUTPUT

      expect( read( content ) ).to eq( [[1, 'foo.c', [], 2]] )
    end

    it "reads Windows' line endings" do
      expect( read( "# 1 \"foo.c\"\r\nint a;\r\n# 1 \"device.h\" 1\r\n" ) ).to eq( [[1, 'foo.c', [], 1], [1, 'device.h', [1], 0]] )
    end

    # A localized preprocessor names its own markers in bytes no text encoding here expects
    it "reads bytes of any encoding" do
      expect( read( "# 1 \"foo.c\"\n# 1 \"<\x91g\x82\xDD>\" 1\n#define A \"\xFF\"\n".b ) ).to eq( [[1, 'foo.c', [], 1]] )
    end

    it 'names the file it could not read' do
      allow(@file_wrapper).to receive(:open_with_retry).and_raise( StandardError.new('gone') )

      expect { @extractor.read_markers( 'donly.c' ) }.to raise_error( CeedlingException, /donly\.c.*gone/ )
    end

    it 'answers every question about the file with no further read' do
      allow(@file_wrapper).to receive(:open_with_retry).once.and_yield( StringIO.new( <<~OUTPUT ) )
        # 1 "foo.c"
        # 1 "widget.h" 1
        # 2 "foo.c" 2
        # 1 "/usr/include/stdio.h" 1 3
      OUTPUT
      markers = @extractor.read_markers( 'build/foo.c' )

      expect(@file_wrapper).to_not receive(:open_with_retry)

      expect( @extractor.extract_entered_files_from_file( 'build/foo.c', markers: markers ) ).to eq( ['widget.h'] )
      expect( paths_of( @extractor.extract_includes_from_file( 'build/foo.c', described_class::USER, markers: markers ) ) ).to eq( ['widget.h'] )
      expect( paths_of( @extractor.extract_includes_from_file( 'build/foo.c', described_class::SYSTEM, 5, markers: markers ) ) ).to eq( ['/usr/include/stdio.h'] )
      expect(
        @extractor.resolve_computed_includes( preprocessed_filepath: 'build/foo.c', source_basename: 'foo.c', source_lines: [1, 2], markers: markers )
      ).to eq( { 1 => 'widget.h', 2 => '/usr/include/stdio.h' } )
    end
  end

  describe '#extract_includes_from_file' do
    it 'opens the file in binary mode and extracts the same way as from a string' do
      # The initial-marker match is by basename against the filepath argument itself
      # (there is no separate "original source" argument) -- the fixture path here
      # must share a basename with the marker for extraction to find its start.
      content = <<~OUTPUT
        # 1 "test.c"
        # 1 "widget.h" 1
      OUTPUT

      allow(@file_wrapper).to receive(:open_with_retry).with('build/test.c', 'rb').and_yield( StringIO.new(content) )

      includes = @extractor.extract_includes_from_file( 'build/test.c', described_class::USER )

      expect( paths_of(includes) ).to eq( ['widget.h'] )
    end

    it 'wraps an underlying failure in a CeedlingException identifying the file and type' do
      allow(@file_wrapper).to receive(:open_with_retry).and_raise( StandardError.new('file vanished') )

      expect {
        @extractor.extract_includes_from_file( 'directives_only.txt', described_class::SYSTEM )
      }.to raise_error( CeedlingException, /directives_only\.txt/ )
    end
  end

  # Each question has a plain answer in the text of the output. The one list of markers must
  # give all of those answers, whatever the order of files, flags and body lines.
  describe 'fuzz' do
    let(:fuzz)   { Fuzz.new( seed_var: 'LINE_MARKER_FUZZ_SEED', seed: 1225, runs_var: 'LINE_MARKER_FUZZ_RUNS', runs: 400 ) }
    let(:random) { fuzz.random }

    # Each path as a marker writes it, and the path read from it, or nil for no file. Only a `..`
    # is worked out.
    let(:paths) do
      {
        'drv/sensor.h' => 'drv/sensor.h', './drv/sensor.h' => './drv/sensor.h', 'cfg/sensor.h' => 'cfg/sensor.h',
        'drv/../cfg/config.h' => 'cfg/config.h', 'src/config.h' => 'src/config.h', '../shared/a.h' => '../shared/a.h',
        '/usr/include/stdio.h' => '/usr/include/stdio.h', '/opt/x/../a.h' => '/opt/a.h', '<built-in>' => nil, '<command-line>' => nil
      }
    end
    let(:bodies) { ['', 'int a;', '#define A "x"', '  # pragma once', '#', '# 12', '/* # 1 "no.h" 1 */', '#include "never.h"'] }
    let(:flags)  { [[], [1], [2], [1, 3], [1, 3, 4], [2, 3], [3, 4]] }

    # A line of output: [number, path as written, flags], or a body line's text
    def random_line
      return bodies.sample( random: random ) if random.rand < 0.4

      return [random.rand( 1..6 ), paths.keys.sample( random: random ), flags.sample( random: random )]
    end

    def text_of(lines)
      ending = ["\n", "\r\n"].sample( random: random )
      return lines.map do |line|
        next "#{line}#{ending}" if line.is_a?( String )

        "#{[' ' * random.rand( 0..2 ) + '#', line[0], %("#{line[1]}"), *line[2]].join( ' ' )}#{ending}"
      end.join
    end

    # What each line says, for a reading of its own: a marker with its real path, or nil for a
    # body line. The preprocessor's own markers say nothing.
    def reading(lines)
      return lines.reject { |line| line.is_a?( Array ) && paths[line[1]].nil? }.map { |line| line.is_a?( Array ) ? [line[0], paths[line[1]], line[2]] : nil }
    end

    def entered_files(lines)
      return reading( lines ).compact.select { |_, _, flags| flags.include?( 1 ) && !flags.include?( 3 ) }.map { |_, path, _| path }.uniq
    end

    # Files entered below the source, once each. The depth counts entries less returns.
    def includes(lines, system:, max_depth: nil)
      markers = reading( lines ).compact.drop_while { |number, path, _| number != 1 || File.basename( path ) != 'sensor.h' }.drop( 1 )
      depth   = 1
      found   = markers.filter_map do |_, path, flags|
        depth += 1 if flags.include?( 1 )
        depth -= 1 if flags.include?( 2 ) && depth.positive?
        [path, flags.include?( 3 )] if flags.include?( 1 ) && (max_depth.nil? || depth <= max_depth)
      end
      return found.uniq( &:first ).select { |_, is_system| is_system == system }.map( &:first )
    end

    # The header each line of the source entered, by counting the source's lines one by one. The
    # source is the first file with its name.
    def lines_entered(lines)
      at      = nil
      entered = {}
      source  = reading( lines ).compact.map { |_, path, _| path }.find { |path| File.basename( path ) == 'sensor.h' }
      reading( lines ).each do |marker|
        next at &&= at + 1 if marker.nil?

        number, path, flags = marker
        next at = number if path == source

        entered[at] = path if at && flags.include?( 1 )
        at = nil
      end
      return entered
    end

    it 'answers each question from one read as a reading of the text alone does' do
      fuzz.each_run do
        lines = Array.new( random.rand( 0..25 ) ) { random_line }
        text  = text_of( lines )
        allow(@file_wrapper).to receive(:open_with_retry) { |*_, &block| block.call( StringIO.new( text ) ) }
        markers = @extractor.read_markers( 'out/sensor.h' )
        depth   = random.rand( 2..4 )
        wanted  = (1..12).to_a.sample( 9, random: random )

        expect( @extractor.extract_entered_files_from_file( 'out/sensor.h', markers: markers ) ).to eq( entered_files( lines ) )
        expect( paths_of( @extractor.extract_includes_from_file( 'out/sensor.h', described_class::USER, markers: markers ) ) )
          .to eq( includes( lines, system: false ) )
        expect( paths_of( @extractor.extract_includes_from_file( 'out/sensor.h', described_class::SYSTEM, depth, markers: markers ) ) )
          .to eq( includes( lines, system: true, max_depth: depth ) )
        expect( @extractor.resolve_computed_includes( preprocessed_filepath: 'out/sensor.h', source_basename: 'sensor.h', source_lines: wanted, markers: markers ) )
          .to eq( lines_entered( lines ).slice( *wanted ) )
      end
    end
  end
end
