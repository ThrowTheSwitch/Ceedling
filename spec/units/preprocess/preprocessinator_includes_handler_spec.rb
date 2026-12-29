# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/quote_include_isolator'
require 'stringio'
require 'ceedling/preprocess/preprocessinator_includes_handler'
require 'ceedling/preprocess/preprocessinator_line_marker_includes_extractor'
require 'ceedling/parsing_parcels'
require 'ceedling/includes/includes'
require 'ceedling/includes/header_search'
require 'ceedling/encodinator'

RSpec.describe PreprocessinatorIncludesHandler do

  # Use real ParsingParcels so code_lines / conditional tracking works correctly
  let(:real_parsing_parcels) { ParsingParcels.new }

  before :each do
    @configurator     = double('configurator')
    @include_factory  = double('include_factory')
    @file_wrapper     = double('file_wrapper')
    @file_path_utils  = double('file_path_utils')
    @tool_executor    = double('tool_executor')
    @yaml_wrapper     = double('yaml_wrapper')
    @isolator         = double('quote_include_isolator')
    @loginator        = double('loginator')
    @reportinator     = double('reportinator')
    @preprocessinator_line_marker_includes_extractor =
      double('preprocessinator_line_marker_includes_extractor')

    allow(@loginator).to receive(:log)
    allow(@loginator).to receive(:lazy)
    allow(@loginator).to receive(:log_list)
    allow(@reportinator).to receive(:generate_module_progress).and_return('')

    # Include factory helpers: return typed Include objects based on the path
    allow(@include_factory).to receive(:user_include_from_directive) do |line|
      m = line.match(PATTERNS::USER_INCLUDE_DIRECTIVE_FILENAME)
      m ? UserInclude.new(m[1]) : nil
    end

    allow(@include_factory).to receive(:system_include_from_directive) do |line|
      m = line.match(PATTERNS::SYSTEM_INCLUDE_DIRECTIVE_FILENAME)
      m ? SystemInclude.new(m[1]) : nil
    end
  end

  subject do
    PreprocessinatorIncludesHandler.new(
      {
        configurator:           @configurator,
        include_factory:        @include_factory,
        preprocessinator_line_marker_includes_extractor:
          @preprocessinator_line_marker_includes_extractor,
        tool_executor:          @tool_executor,
        file_wrapper:           @file_wrapper,
        file_path_utils:        @file_path_utils,
        yaml_wrapper:           @yaml_wrapper,
        parsing_parcels:        real_parsing_parcels,
        quote_include_isolator: @isolator,
        loginator:              @loginator,
        reportinator:           @reportinator
      }
    )
  end

  # Helper: yield StringIO of content from file_wrapper.open
  def stub_file_open(filepath, content)
    allow(@file_wrapper).to receive(:open).with(filepath, 'rb').and_yield(StringIO.new(content))
  end


  # ===========================================================================
  describe '#extract_bare_includes' do
  # ===========================================================================
  # Extraction stages an isolated, sibling-free copy of the file being scanned before running
  # GCC's bare-includes preprocessor pass, so that GCC's own directory-relative #include
  # resolution has no real sibling header available to find and recurse into.

    let(:test_name)         { 'test_other' }
    let(:filepath)          { '/project/test/test_other.c' }
    let(:isolation_parent)  { '/project/build/test/preprocess/files/test_other' }
    let(:isolation_dir)     { "#{isolation_parent}/tmp1234" }
    let(:isolated_filepath) { "#{isolation_dir}/test_other.c" }
    let(:make_rules) do
      "test_other.o: #{isolated_filepath} unity.h mock_foo_func.h other.h\n\n" \
      "unity.h:\n\nmock_foo_func.h:\n\nother.h:\n"
    end

    before :each do
      allow(@file_path_utils).to receive(:form_test_preprocess_files_path)
        .with(test_name).and_return(isolation_parent)
      isolation = QuoteIncludeIsolator::Isolation.new(isolation_dir, { filepath => isolated_filepath })
      allow(@isolator).to receive(:within).with(parent: isolation_parent, files: [filepath]).and_yield(isolation)

      allow(@configurator).to receive(:tools_test_bare_includes_preprocessor).and_return(:bare_tool)

      allow(@tool_executor).to receive(:build_command_line) do |tool, _extra_args, fp, defs, flgs, paths|
        { options: {}, tool: tool, filepath: fp, defines: defs, flags: flgs, search_paths: paths }
      end

      allow(@tool_executor).to receive(:exec).and_return(output: make_rules)
    end

    def call_it
      subject.extract_bare_includes(
        test: test_name, filepath: filepath, search_paths: [], flags: [], defines: []
      )
    end

    # The isolator releases the copy when its block ends, raised or not, so extraction
    # running inside that block is what keeps cleanup guaranteed.
    it 'runs extraction inside an isolation of the file, sibling-free' do
      ran_within = false
      allow(@isolator).to receive(:within).with(parent: isolation_parent, files: [filepath]) do |**_, &block|
        ran_within = true
        block.call(QuoteIncludeIsolator::Isolation.new(isolation_dir, { filepath => isolated_filepath }))
      end

      call_it()

      expect(ran_within).to be true
      expect(@tool_executor).to have_received(:exec)
    end

    it 'builds the bare-includes command against the isolated staged path, not the original' do
      call_it()

      expect(@tool_executor).to have_received(:build_command_line)
        .with(:bare_tool, [], isolated_filepath, [], [], [])
    end

    it 'returns the includes parsed from the staged file make-rule output' do
      result = call_it()
      expect(result.map(&:filename)).to contain_exactly('unity.h', 'mock_foo_func.h', 'other.h')
    end

    # A rule naming only the object and the file itself is a file with no #includes, not a
    # failed run
    it 'returns an empty list when GCC\'s rule names no #includes' do
      allow(@tool_executor).to receive(:exec).and_return(output: "test_other.o: #{isolated_filepath}\n")

      expect(call_it()).to eq( [] )
    end

    # Errors in the file's own code still leave a rule; its absence means the tool itself
    # failed, which is not a file with no #includes
    it 'returns nil, logging the tool\'s output, when the run gives no make rule' do
      allow(@tool_executor).to receive(:exec).and_return(output: "gcc: error: unrecognized command-line option\n")

      expect(call_it()).to be_nil
      expect(@loginator).to have_received(:log).with(
        "Failed to extract bare #includes (text-scan #includes will stand in) for #{filepath}:\ngcc: error: unrecognized command-line option",
        Verbosity::OBNOXIOUS, LogLabels::ERROR
      )
    end

    it 'still cleans self-reference against the original filepath identity, not the staged copy' do
      self_ref_rules =
        "test_other.o: #{isolated_filepath} #{filepath} other.h\n\n#{filepath}:\n\nother.h:\n"
      allow(@tool_executor).to receive(:exec).and_return(output: self_ref_rules)

      result = call_it()
      expect(result.map(&:filename)).to contain_exactly('other.h')
    end

    # Each entry is an #include as written, and a pathless one can name another header
    it 'keeps a pathless #include beside a same-named one with a folder' do
      allow(@tool_executor).to receive(:exec).and_return(
        output: "test_other.o: #{isolated_filepath} mock_task.h other/mock_task.h\n\nmock_task.h:\n\nother/mock_task.h:\n"
      )

      expect(call_it().map(&:filepath)).to eq(['mock_task.h', 'other/mock_task.h'])
    end

  end


  # ===========================================================================
  describe '#extract_user_includes_from_text' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    context 'basic extraction' do

      it 'extracts a simple user include' do
        stub_file_open(filepath, "#include \"foo.h\"\n")
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
        expect(result.map(&:filename)).to include('foo.h')
      end

      it 'extracts multiple user includes' do
        content = "#include \"alpha.h\"\n#include \"beta.h\"\n"
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
        expect(result.map(&:filename)).to contain_exactly('alpha.h', 'beta.h')
      end

      it 'reads the conditions beside comments' do
        stub_file_open(filepath, %(/* a\n*/ #if 0 /* http://b.c */\n#include "gone.h"\n#endif /* "d"\n#if 0 */\n#include "foo.h"\n))
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
        expect(result.map(&:filename)).to eq(['foo.h'])
      end

      it 'does not extract system includes' do
        stub_file_open(filepath, "#include <stdio.h>\n")
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
        expect(result).to be_empty
      end

      it 'ignores includes inside line comments' do
        stub_file_open(filepath, "// #include \"commented_out.h\"\n")
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
        expect(result).to be_empty
      end

      it 'ignores includes inside block comments' do
        content = "/* #include \"in_block.h\" */\n#include \"real.h\"\n"
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
        expect(result.map(&:filename)).to contain_exactly('real.h')
      end

      it 'anchors a .. in the directive text against the scanned file\'s own directory' do
        nested_filepath = 'test/unit/module.c'
        stub_file_open(nested_filepath, "#include \"../common/helper.h\"\n")
        result = subject.extract_user_includes_from_text(name: 'test', filepath: nested_filepath)
        expect(result.map(&:filepath)).to eq(['test/common/helper.h'])
      end

    end


    context 'with defines: [] (no macros defined)' do

      it 'skips include inside #ifdef block when no defines provided' do
        content = <<~C
          #include "always.h"
          #ifdef FEATURE_A
          #include "conditional.h"
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath, defines: [])
        expect(result.map(&:filename)).to contain_exactly('always.h')
      end

      it 'includes the #else branch when #ifdef undefined' do
        content = <<~C
          #ifdef UNDEFINED
          #include "a.h"
          #else
          #include "b.h"
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath, defines: [])
        expect(result.map(&:filename)).to contain_exactly('b.h')
      end

    end


    context 'with active defines' do

      it 'includes the #ifdef branch when macro is defined' do
        content = <<~C
          #ifdef FEATURE_A
          #include "feature_a.h"
          #else
          #include "feature_b.h"
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(
          name: 'test', filepath: filepath, defines: ['FEATURE_A']
        )
        expect(result.map(&:filename)).to contain_exactly('feature_a.h')
      end

      it 'skips the #else branch when #ifdef macro is defined' do
        content = <<~C
          #ifdef FEATURE_A
          #include "yes.h"
          #else
          #include "no.h"
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(
          name: 'test', filepath: filepath, defines: ['FEATURE_A']
        )
        expect(result.map(&:filename)).to contain_exactly('yes.h')
        expect(result.map(&:filename)).not_to include('no.h')
      end

      it 'handles nested #ifdef correctly' do
        content = <<~C
          #ifdef OUTER
          #include "outer.h"
          #ifdef INNER
          #include "inner.h"
          #endif
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(
          name: 'test', filepath: filepath, defines: ['OUTER']
        )
        # INNER not defined, so inner.h should be excluded
        expect(result.map(&:filename)).to contain_exactly('outer.h')
      end

      it 'handles -D prefix in defines list' do
        content = <<~C
          #ifdef FEATURE
          #include "feature.h"
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(
          name: 'test', filepath: filepath, defines: ['-DFEATURE']
        )
        expect(result.map(&:filename)).to contain_exactly('feature.h')
      end

      it 'handles defines with =value suffix' do
        content = <<~C
          #ifdef VERSION
          #include "version.h"
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_user_includes_from_text(
          name: 'test', filepath: filepath, defines: ['VERSION=3']
        )
        expect(result.map(&:filename)).to contain_exactly('version.h')
      end

    end


    context 'encoding safety' do

      it 'does not raise on non-ASCII UTF-8 characters in comments adjacent to includes' do
        content = "/* © 2024 Résumé Corp. */\n#include \"safe.h\"\n"
        stub_file_open(filepath, content)
        expect {
          result = subject.extract_user_includes_from_text(name: 'test', filepath: filepath)
          expect(result.map(&:filename)).to contain_exactly('safe.h')
        }.not_to raise_error
      end

      it 'does not raise on non-ASCII near a conditional directive' do
        content = <<~C
          /* Ünïcödé header © 2024 */
          #ifdef FEATURE  /* naïve check */
          #include "feature.h"
          #endif
        C
        stub_file_open(filepath, content)
        expect {
          result = subject.extract_user_includes_from_text(
            name: 'test', filepath: filepath, defines: ['FEATURE']
          )
          expect(result.map(&:filename)).to contain_exactly('feature.h')
        }.not_to raise_error
      end

    end

  end


  # ===========================================================================
  describe '#extract_bare_includes_from_text' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    it 'extracts a simple user include' do
      stub_file_open(filepath, "#include \"foo.h\"\n")
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filename)).to include('foo.h')
    end

    it 'extracts a system include too, unlike extract_user_includes_from_text' do
      stub_file_open(filepath, "#include <stdio.h>\n")
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filename)).to include('stdio.h')
    end

    it 'extracts the includes beside comments' do
      stub_file_open(filepath, %(/* http://a.b */\n#include "foo.h" /* the "real" one */\n/*\n*/ #include "bar.h" /* c */\n))
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filename)).to eq(['foo.h', 'bar.h'])
    end

    it 'returns plain Include objects, not UserInclude/SystemInclude' do
      stub_file_open(filepath, "#include \"foo.h\"\n#include <stdio.h>\n")
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result).to all( be_an_instance_of(Include) )
    end

    it 'ignores includes inside line comments' do
      stub_file_open(filepath, "// #include \"commented_out.h\"\n")
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result).to be_empty
    end

    it 'ignores includes inside block comments' do
      content = "/* #include \"in_block.h\" */\n#include \"real.h\"\n"
      stub_file_open(filepath, content)
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filename)).to contain_exactly('real.h')
    end

    # The defining difference from extract_user_includes_from_text: no conditional
    # tracking at all -- an #include inside an #ifdef for an undefined macro is
    # still captured, since this method's whole purpose is to see past a guard
    # whose condition can't be evaluated without opening another header (issue #1223).
    it 'captures a conditionally-guarded include regardless of whether the guard could be evaluated true' do
      content = <<~C
        #ifdef UNDEFINED_MACRO
        #include "conditional.h"
        #endif
      C
      stub_file_open(filepath, content)
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filename)).to include('conditional.h')
    end

    it 'removes a self-referential include matching the file being scanned' do
      stub_file_open(filepath, "#include \"#{filepath}\"\n#include \"foo.h\"\n")
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filename)).to contain_exactly('foo.h')
    end

    it 'keeps a pathless #include beside a same-named one with a folder' do
      stub_file_open(filepath, "#include \"config.h\"\n#include \"app/config.h\"\n")
      result = subject.extract_bare_includes_from_text(filepath: filepath)
      expect(result.map(&:filepath)).to eq(['config.h', 'app/config.h'])
    end

  end


  # ===========================================================================
  describe '#extract_preprocessed_dependencies' do
    it "gives the files a preprocessor's output entered, from its line markers" do
      allow(@preprocessinator_line_marker_includes_extractor).to receive(:extract_entered_files_from_file).with( 'build/do/test_a.c' ).and_return( ['src/config.h'] )

      expect(subject.extract_preprocessed_dependencies( preprocessed_filepath: 'build/do/test_a.c' )).to eq( ['src/config.h'] )
    end
  end


  # ===========================================================================
  describe '#read_line_markers' do
    it "gives the line markers of a preprocessor's output, for the extractions to share" do
      allow(@preprocessinator_line_marker_includes_extractor).to receive(:read_markers).with( 'build/do/test_a.c' ).and_return( [:the_markers] )

      expect(subject.read_line_markers( preprocessed_filepath: 'build/do/test_a.c' )).to eq( [:the_markers] )
    end
  end


  # ===========================================================================
  describe '#extract_computed_includes' do
  # ===========================================================================
  # Resolves an #include whose target is a macro invocation, not a literal filename.
  # Finds each such directive's source line, asks the line-marker extractor which
  # header GCC entered at that line in the accurate pass, and returns base Includes.

    let(:filepath)  { '/src/module.c' }
    let(:donly)     { '/build/directives_only/module.c' }
    let(:markers)   { [:the_markers] }

    it 'returns an empty list without touching the line-marker extractor when there is no directives-only output' do
      expect(@preprocessinator_line_marker_includes_extractor).to_not receive(:resolve_computed_includes)
      expect(
        subject.extract_computed_includes( filepath: filepath, directives_only_filepath: nil )
      ).to eq([])
    end

    it 'returns an empty list for a file whose every #include is a literal "..." or <...>' do
      stub_file_open(filepath, %(#include "foo.h"\n#include <stdio.h>\nint m(void){return 0;}\n))
      expect(@preprocessinator_line_marker_includes_extractor).to_not receive(:resolve_computed_includes)

      expect(
        subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly )
      ).to eq([])
    end

    it 'does not treat a commented-out or string-embedded #include as a computed directive' do
      content = <<~C
        // #include COMMENTED_MACRO
        /* #include BLOCK_MACRO */
        const char *s = "#include STRING_MACRO";
        int m(void) { return 0; }
      C
      stub_file_open(filepath, content)
      expect(@preprocessinator_line_marker_includes_extractor).to_not receive(:resolve_computed_includes)

      expect(
        subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly )
      ).to eq([])
    end

    it 'asks the line-marker extractor about each non-literal #include line and wraps the resolved paths as bare Includes' do
      content = <<~C
        #include "literal.h"
        #include DEVICE_HEADER(a)
        int m(void) { return 0; }
      C
      stub_file_open(filepath, content)

      expect(@preprocessinator_line_marker_includes_extractor).to receive(:resolve_computed_includes).with(
        preprocessed_filepath: donly,
        source_basename:       'module.c',
        source_lines:          [2],
        markers:               markers
      ).and_return( { 2 => 'src/device_a.h' } )

      result = subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly, markers: markers )

      expect(result.map(&:filepath)).to eq(['src/device_a.h'])
      expect(result).to all( be_an_instance_of(Include) )
    end

    it 'passes every computed-include line number through, in source order' do
      content = <<~C
        #include FIRST_MACRO
        int a;
        #include SECOND_MACRO
        int b;
      C
      stub_file_open(filepath, content)

      expect(@preprocessinator_line_marker_includes_extractor).to receive(:resolve_computed_includes).with(
        hash_including( source_lines: [1, 3] )
      ).and_return( {} )

      subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly )
    end

    # -fdirectives-only attributes a consumed multi-line directive's own entering
    # marker to its LAST physical line, not its first (see preprocess/README.md) --
    # so the line asked about here must be the line the backslash continuation ends
    # on, not the line it starts on, or a correlating marker at the right line never
    # matches.
    it 'asks about the LAST physical line of a backslash-continued computed #include, not the first' do
      content = "#include \"literal.h\"\n#include \\\n  DEVICE_HEADER(a)\nint m(void) { return 0; }\n"
      stub_file_open(filepath, content)

      expect(@preprocessinator_line_marker_includes_extractor).to receive(:resolve_computed_includes).with(
        hash_including( source_lines: [3] )
      ).and_return( {} )

      subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly )
    end

    it 'asks about a computed #include beside comments, and none within' do
      stub_file_open(filepath, %(/* http://a.b */\n#include DEVICE /* "c" */\n/* d\n#include GONE // */\n))

      expect(@preprocessinator_line_marker_includes_extractor).to receive(:resolve_computed_includes).with(
        hash_including( source_lines: [2] )
      ).and_return( {} )

      subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly )
    end

    it 'drops a computed-include line the extractor could not correlate to an entered header' do
      content = %(#include ACTIVE_MACRO\n#include INACTIVE_MACRO\nint m(void){return 0;}\n)
      stub_file_open(filepath, content)

      allow(@preprocessinator_line_marker_includes_extractor).to receive(:resolve_computed_includes)
        .and_return( { 1 => 'src/active.h' } )  # line 2 absent -- guard was false

      result = subject.extract_computed_includes( filepath: filepath, directives_only_filepath: donly )

      expect(result.map(&:filepath)).to eq(['src/active.h'])
    end
  end


  # ===========================================================================
  describe '#extract_entered_includes' do
  # ===========================================================================
  # Which header each literal #include of a file entered, for a file that reads two headers of
  # one name. A line marker says so for an #include that opened its header. One whose header
  # was read before has no marker, and the compiler's own search says so.

    let(:filepath) { 'src/drv/uart.c' }
    let(:headers)  { ['src/config.h', 'src/drv/config.h', 'lib/config.h'] }

    # The map for a file holding `text`. `by_line` is the header each line's marker names, and
    # `read` lists every header the preprocessor entered. `tree` is what the search paths hold.
    def entered(text, by_line: {}, read: headers, live: nil, paths: ['src', 'lib'], tree: headers, user: nil)
      stub_file_open( filepath, text )
      allow(@preprocessinator_line_marker_includes_extractor).to receive(:resolve_computed_includes) { |source_lines:, **| by_line.slice( *source_lines ) }
      allow(@preprocessinator_line_marker_includes_extractor).to receive(:extract_entered_files_from_file).and_return( read )

      search = paths && HeaderSearch.new( paths, ->(dir) { tree.select { |header| File.dirname( header ) == dir } } )
      live ||= text.scan( /["<]([^">]+)[">]/ ).flatten
      return subject.extract_entered_includes(
        filepath: filepath, preprocessed_filepath: 'build/do/uart.c', markers: [:the_markers], user: user || read.map { |path| UserInclude.new( path ) },
        live: live.map { |path| Include.new( path ) }, search: search
      )
    end

    it "gives the header each #include's own line entered" do
      expect( entered( %(#include "config.h"\nint a;\n#include <sub/config.h>\n), by_line: { 1 => 'src/drv/config.h', 3 => 'lib/sub/config.h' } ) )
        .to eq( { 'config.h' => 'src/drv/config.h', 'sub/config.h' => 'lib/sub/config.h' } )
    end

    it "asks the line-marker extractor about its own file, from the markers already read" do
      entered( %(#include "config.h"\n) )

      expect(@preprocessinator_line_marker_includes_extractor).to have_received(:resolve_computed_includes).with(
        preprocessed_filepath: 'build/do/uart.c', markers: [:the_markers], source_basename: 'uart.c', source_lines: [1]
      )
      expect(@preprocessinator_line_marker_includes_extractor).to have_received(:extract_entered_files_from_file).with( 'build/do/uart.c', markers: [:the_markers] )
    end

    it "lists no headers entered where every #include has a marker" do
      entered( %(#include "config.h"\n), by_line: { 1 => 'lib/config.h' } )

      expect(@preprocessinator_line_marker_includes_extractor).to_not have_received(:extract_entered_files_from_file)
    end

    it "takes filenames that differ in letter case for one where Matchinator does" do
      stub_const( 'Matchinator::KEY', :downcase.to_proc )

      expect( entered( %(#include "Config.h"\n), by_line: { 1 => 'lib/config.h' }, read: ['src/Config.h', 'lib/config.h'] ) )
        .to eq( { 'Config.h' => 'lib/config.h' } )
    end

    it "gives the header of an #include beside comments, and of none within" do
      text = %(/* http://a.b */\n#include "config.h" /* the "real" one */\n/* c\n#include "sub/config.h" // */\n)

      expect( entered( text, by_line: { 2 => 'lib/config.h', 4 => 'src/sub/config.h' }, live: ['config.h'] ) ).to eq( { 'config.h' => 'lib/config.h' } )
    end

    # The marker replaces the last line of a continued directive
    it "asks about the last physical line of a continued #include" do
      expect( entered( %(#include \\\n  "config.h"\n), by_line: { 2 => 'lib/config.h' } ) ).to eq( { 'config.h' => 'lib/config.h' } )
    end

    it "takes the marker of whichever line has one, where branches repeat an #include" do
      text = %(#ifdef A\n#include "config.h"\n#else\n#include "config.h"\n#endif\n)

      expect( entered( text, by_line: { 4 => 'lib/config.h' } ) ).to eq( { 'config.h' => 'lib/config.h' } )
    end

    # Quotes and angle brackets can lead one text to two headers. The first is the one read first.
    it "takes the first header of a text written in quotes and in angle brackets" do
      expect( entered( %(#include "config.h"\n#include <config.h>\n), by_line: { 1 => 'src/drv/config.h', 2 => 'src/config.h' } ) )
        .to eq( { 'config.h' => 'src/drv/config.h' } )
    end

    context "for a file whose headers all have names of their own" do
      it "answers nothing and reads nothing" do
        expect(@file_wrapper).to_not receive(:open)
        expect(@preprocessinator_line_marker_includes_extractor).to_not receive(:resolve_computed_includes)

        expect(
          subject.extract_entered_includes(
            filepath: filepath, preprocessed_filepath: 'build/do/uart.c', markers: [], live: [],
            user: [UserInclude.new('src/config.h'), UserInclude.new('src/./config.h'), UserInclude.new('src/types.h')]
          )
        ).to eq( {} )
      end

      it "counts no mocks, whose lines enter stand-ins" do
        expect(@file_wrapper).to_not receive(:open)

        expect(
          subject.extract_entered_includes(
            filepath: filepath, preprocessed_filepath: 'build/do/uart.c', markers: [], live: [],
            user: [MockInclude.new('a/mock_config.h'), MockInclude.new('b/mock_config.h')]
          )
        ).to eq( {} )
      end
    end

    it "leaves out an #include whose filename no two headers share" do
      expect( entered( %(#include "types.h"\n#include "config.h"\n), by_line: { 1 => 'src/types.h', 2 => 'lib/config.h' }, read: headers + ['src/types.h'] ) )
        .to eq( { 'config.h' => 'lib/config.h' } )
    end

    context "for an #include with no marker" do
      it "finds a quoted #include's header beside the file first" do
        expect( entered( %(#include "config.h"\n) ) ).to eq( { 'config.h' => 'src/drv/config.h' } )
      end

      it "finds a climbing #include's header from the file's directory" do
        expect( entered( %(#include "../config.h"\n) ) ).to eq( { '../config.h' => 'src/config.h' } )
      end

      it "finds an angle-bracket #include's header through the search paths alone" do
        expect( entered( %(#include <config.h>\n) ) ).to eq( { 'config.h' => 'src/config.h' } )
      end

      it "searches the search paths, in order, where no header lies beside the file" do
        read = ['src/config.h', 'lib/config.h']

        expect( entered( %(#include "config.h"\n), read: read, tree: read, paths: ['lib', 'src'] ) ).to eq( { 'config.h' => 'lib/config.h' } )
      end

      it "matches the header found to the one entered, however each is spelled" do
        read = [File.expand_path( 'lib/config.h' ), 'src/config.h']

        expect( entered( %(#include <config.h>\n), read: read, tree: headers, paths: ['lib', 'src'] ) ).to eq( { 'config.h' => read.first } )
      end

      # The compiler stops at the first header it finds, so a later one is never the answer
      it "leaves out one whose first header found was never entered" do
        read = ['lib/config.h', 'other/config.h']

        expect( entered( %(#include <config.h>\n), read: read, paths: ['src', 'lib'] ) ).to eq( {} )
        expect( entered( %(#include "config.h"\n), read: read, paths: ['lib'] ) ).to eq( {} )
      end

      it "leaves out one no search path reaches" do
        expect( entered( %(#include <config.h>\n), paths: ['src/other'] ) ).to eq( {} )
      end

      # The compiler joins a text to a search path. HeaderSearch also matches the end of a path.
      it "leaves out one whose folder only the end of a header's path names" do
        read = ['lib/sub/config.h', 'src/config.h']

        expect( entered( %(#include <sub/config.h>\n), read: read, tree: read, paths: ['lib/sub'] ) ).to eq( {} )
      end

      it "looks beside the file alone without a search" do
        expect( entered( %(#include "config.h"\n#include <sub/config.h>\n), paths: nil ) ).to eq( { 'config.h' => 'src/drv/config.h' } )
        expect( entered( %(#include "config.h"\n), read: ['src/config.h', 'lib/config.h'], paths: nil ) ).to eq( {} )
      end

      # A branch that is off gives no marker either, and its #include entered nothing
      it "leaves out one the first pass didn't list as live" do
        expect( entered( %(#include "config.h"\n#include <sub/config.h>\n), live: ['sub/config.h'], tree: ['lib/sub/config.h'], read: ['lib/sub/config.h', 'src/drv/config.h'] ) )
          .to eq( { 'sub/config.h' => 'lib/sub/config.h' } )
      end

      it "compares a live #include by its segments" do
        expect( entered( %(#include "./config.h"\n), live: ['config.h'] ) ).to eq( { './config.h' => 'src/drv/config.h' } )
      end
    end
  end


  # ===========================================================================
  describe '#written_include' do
  # ===========================================================================

    it "gives an #include's path as the file writes it, delimiters and all" do
      text = %(#include "other/config.h"\n#include "./config.h"\n#include <sub/config.h>\n)

      { 'config.h' => '"./config.h"', 'sub/config.h' => '<sub/config.h>' }.each do |path, written|
        stub_file_open( 'src/uart.c', text )
        expect( subject.written_include( 'src/uart.c', path ) ).to eq( written )
      end
    end

    it "quotes the path of an #include a macro writes" do
      stub_file_open( 'src/uart.c', "#include CONFIG_HEADER\n" )

      expect( subject.written_include( 'src/uart.c', 'src/config.h' ) ).to eq( '"src/config.h"' )
    end
  end

  # ===========================================================================
  describe '#extract_system_includes_from_text' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    context 'basic extraction' do

      it 'extracts a simple system include' do
        stub_file_open(filepath, "#include <stdio.h>\n")
        result = subject.extract_system_includes_from_text(name: 'test', filepath: filepath)
        expect(result.map(&:filename)).to include('stdio.h')
      end

      it 'does not extract user includes' do
        stub_file_open(filepath, "#include \"user.h\"\n")
        result = subject.extract_system_includes_from_text(name: 'test', filepath: filepath)
        expect(result).to be_empty
      end

      it 'anchors a .. in the directive text against the scanned file\'s own directory, same as a user include' do
        nested_filepath = 'test/unit/module.c'
        stub_file_open(nested_filepath, "#include <../vendor/compat.h>\n")
        result = subject.extract_system_includes_from_text(name: 'test', filepath: nested_filepath)
        expect(result.map(&:filepath)).to eq(['test/vendor/compat.h'])
      end

    end


    context 'with conditional filtering' do

      it 'skips system include in inactive #ifdef block' do
        content = <<~C
          #include <always.h>
          #ifdef PLATFORM_A
          #include <platform_a.h>
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_system_includes_from_text(
          name: 'test', filepath: filepath, defines: []
        )
        expect(result.map(&:filename)).to contain_exactly('always.h')
      end

      it 'includes system include in active #ifdef block' do
        content = <<~C
          #ifdef USE_STDLIB
          #include <stdlib.h>
          #endif
        C
        stub_file_open(filepath, content)
        result = subject.extract_system_includes_from_text(
          name: 'test', filepath: filepath, defines: ['USE_STDLIB']
        )
        expect(result.map(&:filename)).to contain_exactly('stdlib.h')
      end

      it 'handles #ifndef correctly for system includes' do
        content = <<~C
          #ifndef NO_STDLIB
          #include <stdlib.h>
          #endif
        C
        stub_file_open(filepath, content)
        # NO_STDLIB is NOT defined, so #ifndef is active → should include
        result = subject.extract_system_includes_from_text(
          name: 'test', filepath: filepath, defines: []
        )
        expect(result.map(&:filename)).to contain_exactly('stdlib.h')
      end

    end


    context 'encoding safety' do

      it 'does not raise on non-ASCII UTF-8 characters near system includes' do
        content = "/* Résumé header © */\n#include <system.h>\n"
        stub_file_open(filepath, content)
        expect {
          result = subject.extract_system_includes_from_text(name: 'test', filepath: filepath)
          expect(result.map(&:filename)).to contain_exactly('system.h')
        }.not_to raise_error
      end

    end

  end


  # ===========================================================================
  describe '#extract_user_includes_preprocess' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    it 'delegates to the line-marker extractor with USER type, no depth limit, and the test name' do
      expect(@preprocessinator_line_marker_includes_extractor).to receive(:extract_includes_from_file).with(
        '/build/directives_only/module.c',
        PreprocessinatorLineMarkerIncludesExtractor::USER,
        test: 'test',
        markers: [:the_markers]
      ).and_return( [ UserInclude.new('widget.h') ] )

      result = subject.extract_user_includes_preprocess(
        name: 'test', filepath: filepath, preprocessed_filepath: '/build/directives_only/module.c', markers: [:the_markers]
      )

      expect(result.map(&:filename)).to eq(['widget.h'])
    end

    it 'removes a self-referential entry matching the file being processed' do
      allow(@preprocessinator_line_marker_includes_extractor).to receive(:extract_includes_from_file).and_return(
        [ UserInclude.new(filepath), UserInclude.new('widget.h') ]
      )

      result = subject.extract_user_includes_preprocess(
        name: 'test', filepath: filepath, preprocessed_filepath: '/build/directives_only/module.c'
      )

      expect(result.map(&:filename)).to eq(['widget.h'])
    end

  end


  # ===========================================================================
  describe '#extract_system_includes_preprocess' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    it 'delegates to the line-marker extractor with SYSTEM type and a practical max depth of 5' do
      expect(@preprocessinator_line_marker_includes_extractor).to receive(:extract_includes_from_file).with(
        '/build/directives_only/module.c',
        PreprocessinatorLineMarkerIncludesExtractor::SYSTEM,
        5,
        markers: [:the_markers]
      ).and_return( [ SystemInclude.new('stdint.h') ] )

      result = subject.extract_system_includes_preprocess(
        name: 'test', filepath: filepath, preprocessed_filepath: '/build/directives_only/module.c', markers: [:the_markers]
      )

      expect(result.map(&:filename)).to eq(['stdint.h'])
    end

    it 'removes a self-referential entry matching the file being processed' do
      allow(@preprocessinator_line_marker_includes_extractor).to receive(:extract_includes_from_file).and_return(
        [ SystemInclude.new(filepath), SystemInclude.new('stdint.h') ]
      )

      result = subject.extract_system_includes_preprocess(
        name: 'test', filepath: filepath, preprocessed_filepath: '/build/directives_only/module.c'
      )

      expect(result.map(&:filename)).to eq(['stdint.h'])
    end

  end


  # ===========================================================================
  describe '#write_includes_list' do
  # ===========================================================================

    it 'dumps the includes list, converted to hashes, to the given filepath' do
      captured = nil
      allow(@yaml_wrapper).to receive(:dump) { |filepath, hashes| captured = [filepath, hashes] }

      subject.write_includes_list( '/build/includes/module.c.yml', [ UserInclude.new('widget.h') ] )

      expect(captured[0]).to eq('/build/includes/module.c.yml')
      expect(captured[1]).to eq( Includes.to_hashes( [ UserInclude.new('widget.h') ] ) )
    end

  end


  # ===========================================================================
  describe '#load_includes_list' do
  # ===========================================================================

    it 'loads and converts a hash list back into Include objects' do
      allow(@yaml_wrapper).to receive(:load).and_return(
        [ { 'type' => 'user', 'filepath' => 'widget.h' } ]
      )

      result = subject.load_includes_list( '/build/includes/module.c.yml' )

      expect(result.map(&:filename)).to eq(['widget.h'])
      expect(result.first).to be_a(UserInclude)
    end

    it 'treats nil YAML content (an empty cache file) as an empty list, not nil' do
      allow(@yaml_wrapper).to receive(:load).and_return(nil)

      result = subject.load_includes_list( '/build/includes/module.c.yml' )

      expect(result).to eq([])
    end

    it 'wraps a YamlLoadException with a clearer message, preserving reason/source/original_error' do
      original_error = StandardError.new('boom')
      allow(@yaml_wrapper).to receive(:load).and_raise(
        YamlLoadException.new( reason: :syntax, source: '/build/includes/module.c.yml', original_error: original_error, message: 'line 3: bad indentation' )
      )

      expect {
        subject.load_includes_list( '/build/includes/module.c.yml' )
      }.to raise_error do |error|
        expect(error).to be_a(YamlLoadException)
        expect(error.reason).to eq(:syntax)
        expect(error.source).to eq('/build/includes/module.c.yml')
        expect(error.original_error).to eq(original_error)
        expect(error.message).to match(/Cached #include list is corrupted or unreadable/)
        expect(error.message).to match(/line 3: bad indentation/)
      end
    end

  end

end
