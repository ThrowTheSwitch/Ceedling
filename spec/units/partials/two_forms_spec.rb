# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'fuzz'
require 'ceedling/c_extractor/c_extractor_types'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/generators/generator_partials'
require 'ceedling/includes/includes'
require 'ceedling/partials/include_groups'
require 'ceedling/partials/two_forms'

describe Partials::TwoForms do
  # Reads a header as a C preprocessor does with `defined` macros set, less its includes and
  # its macro values. Returns the lines left and the macros defined at the end. A conditional
  # left open or closed twice raises.
  def read(text, defined: [])
    defined = defined.dup
    stack   = []
    lines   = []

    text.each_line( chomp: true ) do |line|
      case line
      when /\A#ifndef (\S+)/ then stack.push( !defined.include?( $1 ) )
      when /\A#ifdef (\S+)/  then stack.push( defined.include?( $1 ) )
      when '#else'           then stack.push( !stack.pop )
      when /\A#endif/        then raise "unmatched: #{line}" if stack.empty?

                                  stack.pop
      else
        next unless stack.all?

        defined << $1 if line =~ /\A#define (\S+)/
        lines << line
      end
    end

    raise "#{stack.size} conditionals left open" unless stack.empty?

    return lines, defined
  end

  context ".merge" do
    let(:first)  { "#ifndef GUARD\n#define GUARD\n\nint a;\n\n#endif // GUARD\n\n" }
    let(:second) { "#ifndef GUARD\n#define GUARD\n\nint a;\nint b;\n\n#endif // GUARD\n\n" }

    it "keeps one form where both are the same" do
      expect( described_class.merge( first, first.dup ) ).to eq( first )
    end

    it "holds both forms inside the header's one include guard" do
      expect( described_class.merge( first, second ) ).to eq( <<~HEADER )
        #ifndef GUARD
        #define GUARD
        #ifndef CEEDLING_PARTIALS_SECOND_FORM
        int a;

        #else
        int a;
        int b;

        #endif
        #endif // GUARD

      HEADER
    end

    it "leaves each line of the first form its number" do
      merged = described_class.merge( first, second ).lines

      expect( merged.index( "int a;\n" ) ).to eq( first.lines.index( "int a;\n" ) )
    end

    # A module may be saved in an encoding of its own, and its bytes pass through as they are
    it "merges text that is no valid UTF-8" do
      raw = first.b.sub( 'int a;', "/* caf\xE9 */".b )

      expect( read( described_class.merge( first.b, raw ), defined: [described_class::MACRO] ).first ).to include( "/* caf\xE9 */".b )
    end
  end

  context ".attempts" do
    let(:arg_hash) { { source: 'test/a.c', defines: ['TEST'], dependencies: 'build/a.d', search_paths: ['src'] } }

    it "lists an attempt as it stands, then the same with the second form's macro" do
      original = CompilationRetryinator::Attempt.new( name: :original )
      first, second = described_class.attempts( original, arg_hash )

      expect( first ).to equal( original )
      expect( second.name ).to eq( :original_second_form )
      expect( second.changes ).to eq( { defines: ['TEST', described_class::MACRO], dependencies: 'build/a.d.second_form' } )
    end

    it "builds on what the attempt itself changes" do
      isolated = CompilationRetryinator::Attempt.new( name: :isolated, changes: { search_paths: ['copies'], dependencies: 'build/a.d.isolated' } )

      expect( described_class.attempts( isolated, arg_hash ).last.changes ).to eq(
        { search_paths: ['copies'], defines: ['TEST', described_class::MACRO], dependencies: 'build/a.d.isolated.second_form' }
      )
    end

    it "changes none of the arguments it is given, which the first form still compiles with" do
      described_class.attempts( CompilationRetryinator::Attempt.new( name: :original ), arg_hash )

      expect( arg_hash ).to include( defines: ['TEST'], dependencies: 'build/a.d' )
    end

    # The console shows one line for each file
    it "keeps the second attempt's progress line off the console" do
      expect( described_class.attempts( CompilationRetryinator::Attempt.new( name: :original ), arg_hash ).map( &:verbosity ) )
        .to eq( [Verbosity::NORMAL, Verbosity::OBNOXIOUS] )
    end

    it "tells the second attempt from the first" do
      attempts = described_class.attempts( CompilationRetryinator::Attempt.new( name: :original ), arg_hash )

      expect( attempts.map { |attempt| described_class.second?( attempt ) } ).to eq( [false, true] )
    end
  end

  # Random modules through the real generator. Each header read with the macro off is what the
  # generator writes when it is asked for one form, and with it on, the second form.
  context "fuzz" do
    def fuzz
      return Fuzz.new( seed_var: 'TWO_FORMS_FUZZ_SEED', seed: 20_261_226, runs_var: 'TWO_FORMS_FUZZ_RUNS', runs: 250 )
    end

    let(:files)     { {} }
    let(:generator) do
      file_wrapper = double( 'FileWrapper', mkdir: nil )
      allow( file_wrapper ).to receive( :open ) do |path, _mode, &block|
        block.call( files[path] = StringIO.new( ''.b ) )
      end
      paths = FilePathUtils.allocate

      GeneratorPartials.new( { file_wrapper: file_wrapper, file_path_utils: paths, loginator: double( 'Loginator' ).as_null_object } )
    end

    def random_name(random)
      stem = Array.new( random.rand( 1..8 ) ) { %w[a B z 0 9 _ - .].sample( random: random ) }.join
      dirs = Array.new( random.rand( 0..2 ) ) { %w[lib src_ x-y Lib v1.2 ..].sample( random: random ) }
      return (dirs + ["m#{stem}"]).join( '/' )
    end

    def random_item(random, number)
      type, variable, function = CExtractorTypes::CStatement, CExtractorTypes::CVariableDeclaration, CExtractorTypes::CFunctionDefinition
      item =
        case random.rand( 6 )
        when 0 then type.new( kind: :macro, text: "#define M#{number} #{number}" )
        when 1 then type.new( kind: :typedef, text: "typedef int t#{number};" )
        when 2 then type.new( kind: :aggregate, text: "struct s#{number} { int a; };" )
        when 3 then type.new( kind: :aggregate, text: "struct { int a; };", type_name: "formed#{number}_t" )
        when 4 then variable.new( name: "v#{number}", type: 'int', text: "int v#{number};" )
        else function.new( name: "f#{number}", signature: "int f#{number}(void)", body: ['{}', '{ static int n; }'].sample( random: random ), code_block: "int f#{number}(void) {}" )
        end
      item.origin = random.rand( 2 ).zero? ? :header : :source
      return item
    end

    def random_module(random)
      items = Array.new( random.rand( 0..7 ) ) { |number| random_item( random, number ) }.sort_by { |item| item.origin == :header ? 0 : 1 }
      of    = ->( kind ) { items.select { |item| item.is_a?( kind ) } }
      kinds = of.call( CExtractorTypes::CStatement ).group_by( &:kind )

      return CExtractorTypes::CModule.new(
        type_definitions: kinds[:typedef] || [], aggregate_definitions: kinds[:aggregate] || [], macro_definitions: kinds[:macro] || [],
        variable_declarations: of.call( CExtractorTypes::CVariableDeclaration ),
        function_definitions: of.call( CExtractorTypes::CFunctionDefinition ), element_sequence: items
      )
    end

    def random_groups(random)
      lists = Array.new( 2 ) { Array.new( random.rand( 0..3 ) ) { UserInclude.new( "i#{random.rand( 6 )}.h" ) } }
      return Partials::IncludeGroups.new( leading: lists[0], following: lists[1] )
    end

    # Writes one of a module's three headers, in two forms where `second` is given
    def write(kind, name, c_module, guard, groups, second)
      files.clear
      common    = { name: name, c_module: c_module, output_path: '/out', include_guard: guard, second: second }
      functions = c_module.function_definitions
      case kind
      when :types     then generator.generate_types( **common, includes: groups.leading, following_includes: groups.following )
      when :interface then generator.generate_interface( **common, function_declarations: functions, includes: groups.leading, following_includes: groups.following )
      else
        generator.generate_implementation( **common, function_definitions: functions, source_includes: [], header_includes: groups.leading,
                                           header_following_includes: groups.following )
      end

      return files.find { |path, _| path.end_with?( '.h' ) }&.last&.string
    end

    it "reads as one form or the other, whole, for any module and includes" do
      random = fuzz.random

      fuzz.each_run do
        name, c_module = random_name( random ), random_module( random )
        guard = [nil, 'REAL_H'].sample( random: random )
        one, two = random_groups( random ), random_groups( random )

        %i[types interface implementation].each do |kind|
          forms = nil
          allow( described_class ).to( receive( :merge ).and_wrap_original { |merge, *texts| merge.call( *(forms = texts) ) } )
          alone  = write( kind, name, c_module, guard, one, nil )
          merged = write( kind, name, c_module, guard, one, two )
          next expect( merged ).to be_nil if alone.nil?

          expect( forms.first ).to eq( alone )
          expect( read( merged ) ).to eq( read( alone ).tap { |lines, _| lines.delete_at( 1 ) if merged != alone } )
          expect( read( merged, defined: [described_class::MACRO] ).first.reject( &:empty? ) ).to eq( read( forms.last ).first.reject( &:empty? ) )
          expect( two.to_a.map( &:to_s ) - read( merged, defined: [described_class::MACRO] ).first ).to be_empty
        end
      end
    end

    # The types header holds each type once with the real header, whichever of them comes first
    it "gives the header's types only where the real header hasn't, for any module" do
      random = fuzz.random

      fuzz.each_run do
        name, c_module = random_name( random ), random_module( random )
        merged = write( :types, name, c_module, 'REAL_H', random_groups( random ), random_groups( random ) )
        next if merged.nil?

        types  = c_module.element_sequence.select { |item| item.is_a?( CExtractorTypes::CStatement ) and item.kind != :macro }
        header = types.select { |item| item.origin == :header and item.type_name.nil? }.map( &:text )
        absent = read( merged, defined: [described_class::MACRO] ).first
        before = read( merged, defined: [described_class::MACRO, 'REAL_H'] ).first

        expect( header - absent ).to be_empty
        expect( before & header ).to be_empty
        expect( before.grep( /\A(typedef|struct)/ ).size ).to eq( types.size - header.size )
      end
    end

    # Neither header may let a file read what the real header would define in its place
    it "stops the compile exactly where a real header that came first defines what clashes, for any module" do
      random = fuzz.random

      fuzz.each_run do
        name, c_module = random_name( random ), random_module( random )
        from_header = c_module.element_sequence.select { |item| item.origin == :header and item.respond_to?( :name ) }
        bodies      = from_header.select { |item| item.respond_to?( :body ) }
        objects     = from_header - bodies + bodies.select { |item| item.body.include?( 'static' ) }

        { implementation: objects, interface: bodies }.each do |kind, clashes|
          merged = write( kind, name, c_module, 'REAL_H', random_groups( random ), random_groups( random ) )
          before = read( merged, defined: [described_class::MACRO, 'REAL_H'] ).first.grep( /\A#error/ )

          expect( before.join.scan( /\b[fv]\d+/ ) ).to match_array( clashes.map( &:name ) )
          expect( read( merged, defined: [described_class::MACRO] ).first.grep( /\A#error/ ) ).to be_empty
          expect( read( merged ).first.grep( /\A#error/ ) ).to be_empty
        end
      end
    end

    it "names macros that are valid C identifiers, with no two alike, for any modules" do
      random  = fuzz.random
      headers = []

      fuzz.each_run do
        headers.push( *%w[types extras].map { |role| File.join( File.dirname( name = random_name( random ) ), "ceedling_partial_#{File.basename( name )}_#{role}.h" ) } )
        expect( FileWrapper.generate_partial_macro( 'WANTED', headers.last ) ).to match( /\ACEEDLING_PARTIAL_WANTED_[0-9A-F]{8}_(?!\w*__)[A-Z]\w*\z/ )
      end

      macros = headers.uniq.map { |header| FileWrapper.generate_partial_macro( 'WANTED', header ) }
      expect( macros.uniq.size ).to eq( headers.uniq.size )
    end
  end
end
