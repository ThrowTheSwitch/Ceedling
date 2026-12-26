# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/generators/generator_partials'
require 'ceedling/partials/partials'
require 'ceedling/includes/includes'
require 'ceedling/c_extractor/c_extractor_types'
require 'stringio'
require 'include_guard_helper'

describe GeneratorPartials do
  include IncludeGuardHelper

  before(:each) do
    @file_wrapper    = double( "FileWrapper" )
    @file_path_utils = double( "FilePathUtils" )
    @loginator       = double( "Loginator" ).as_null_object

    # Every generator creates its target's own directory before writing.
    allow(@file_wrapper).to receive(:mkdir)

    @generator = described_class.new(
      {
        :file_wrapper    => @file_wrapper,
        :file_path_utils => @file_path_utils,
        :loginator       => @loginator,
      }
    )
  end

  # Helper to create CVariableDeclaration structs for testing
  def make_var(name:, type:, text:, decorators: [], line_num: nil, array_suffix: '', origin: nil)
    CExtractorTypes::CVariableDeclaration.new(
      name: name, type: type, decorators: decorators, array_suffix: array_suffix,
      text: text, original: text, line_num: line_num, origin: origin
    )
  end

  # Helper to create CStatement structs for testing
  def make_stmt(text:, line_num: nil)
    CExtractorTypes::CStatement.new(text: text, line_num: line_num)
  end

  # Helper to create a CModule whose element_sequence is exactly `items` (in the given order).
  # The typed arrays are populated from the items for completeness but generation uses element_sequence.
  def make_module(*items)
    vars   = items.select { |i| i.is_a?(CExtractorTypes::CVariableDeclaration) }
    macros = items.select { |i| i.is_a?(CExtractorTypes::CStatement) }
    fdefs  = items.select { |i| i.is_a?(CExtractorTypes::CFunctionDefinition) }
    fdecls = items.select { |i| i.is_a?(CExtractorTypes::CFunctionDeclaration) }
    CExtractorTypes::CModule.new(
      variable_declarations: vars,
      macro_definitions:     macros,
      function_definitions:  fdefs,
      function_declarations: fdecls,
      element_sequence:      items
    )
  end

  # Empty CModule — used when tests only care about function_list or includes
  def empty_module
    CExtractorTypes::CModule.new()
  end

  # A StringIO standing in for the generated types header, with the filename lookup stubbed.
  # Several examples differ only in what they hand generate_types, not in this plumbing.
  def types_buffer(name, header_filename)
    allow(@file_path_utils).to receive(:form_partial_types_header_filename)
      .with(name)
      .and_return(header_filename)

    buf = StringIO.new()
    allow(@file_wrapper).to receive(:open)
      .with(File.join('/path/to/output', header_filename), 'wb')
      .and_yield(buf)

    buf
  end

  context "#generate_implementation" do
    it "hands the carry plan and both Partials settings to source generation" do
      allow(@file_path_utils).to receive(:form_partial_implementation_source_filename).and_return( 'm_impl.c' )
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename).and_return( 'm_impl.h' )
      allow(@file_wrapper).to receive(:mkdir)
      allow(@file_wrapper).to receive(:open).and_yield( double('handle').as_null_object )
      allow(@generator).to receive(:generate_header)
      plan = Partials::CarryPlan.new

      expect(@generator).to receive(:generate_source).with(
        anything, [], [], empty_module, carry: plan, suppress_redundant_decls: false,
        extern_variables: :test, filepath: '/path/to/output/m_impl.c'
      )

      @generator.generate_implementation(
        name: 'm', function_definitions: [],
        source_includes: [], header_includes: [],
        c_module: empty_module, output_path: '/path/to/output',
        carry: plan, suppress_redundant_decls: false, extern_variables: :test
      )
    end

    # A bare module name implies no directory of its own, so the directory created is
    # just the output path it was handed.
    it "creates the output path for a module named without a directory" do
      allow(@file_path_utils).to receive(:form_partial_implementation_source_filename).and_return( 'm_impl.c' )
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename).and_return( 'm_impl.h' )
      allow(@file_wrapper).to receive(:open).and_yield( double('handle').as_null_object )
      allow(@generator).to receive(:generate_header)
      allow(@generator).to receive(:generate_source)

      expect(@file_wrapper).to receive(:mkdir).with( '/path/to/output' ).at_least(:once)

      @generator.generate_implementation(
        name: 'm', function_definitions: [],
        source_includes: [], header_includes: [],
        c_module: empty_module, output_path: '/path/to/output'
      )
    end

    # A module named by directory produces a nested filename, so the directory has to
    # exist before the write. Nothing else creates it.
    it "creates the nested directory for a module named by directory" do
      allow(@file_path_utils).to receive(:form_partial_implementation_source_filename)
        .and_return( 'drivers/uart/ceedling_partial_config_impl.c' )
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .and_return( 'drivers/uart/ceedling_partial_config_impl.h' )
      allow(@file_wrapper).to receive(:open).and_yield( double('handle').as_null_object )
      allow(@generator).to receive(:generate_header)
      allow(@generator).to receive(:generate_source)

      expect(@file_wrapper).to receive(:mkdir).with( '/path/to/output/drivers/uart' ).at_least(:once)

      @generator.generate_implementation(
        name: 'drivers/uart/config', function_definitions: [],
        source_includes: [], header_includes: [],
        c_module: empty_module, output_path: '/path/to/output'
      )
    end

    # Two modules sharing a basename generate two headers sharing one basename. A guard
    # built from the basename alone is the same in both, so whichever header the compiler
    # reads second is emptied and its declarations vanish.
    it "builds an include guard distinguishing modules that share a basename" do
      guards = []

      ['drivers/uart', 'drivers/spi'].each do |dir|
        handle = StringIO.new
        allow(@file_path_utils).to receive(:form_partial_implementation_source_filename)
          .and_return( "#{dir}/ceedling_partial_config_impl.c" )
        allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
          .and_return( "#{dir}/ceedling_partial_config_impl.h" )
        allow(@file_wrapper).to receive(:mkdir)
        allow(@file_wrapper).to receive(:open).and_yield( handle )

        @generator.generate_implementation(
          name: "#{dir}/config", function_definitions: [],
          source_includes: [], header_includes: [],
          c_module: empty_module, output_path: '/path/to/output'
        )

        guards << handle.string[/#ifndef (\S+)/, 1]
      end

      expect( guards.first ).to_not be_nil
      expect( guards.first ).to_not eq( guards.last )
    end

    it "should call generate_header() and generate_source() with correct parameters" do
      # Setup
      output_path = '/path/to/output'
      name = 'my_implementation'
      source_filename = 'my_implementation_impl.c'
      header_filename = 'my_implementation_impl.h'
      expected_source_filepath = File.join(output_path, source_filename)
      expected_header_filepath = File.join(output_path, header_filename)

      # Mock FilePathUtils
      allow(@file_path_utils).to receive(:form_partial_implementation_source_filename)
        .with(name)
        .and_return(source_filename)

      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with(name)
        .and_return(header_filename)

      # Mock FileWrapper.open to yield file handles
      header_file_handle = double('header_file_handle')
      source_file_handle = double('source_file_handle')

      # Binary mode ('wb'): generated files carry embedded content whose line
      # endings must reach disk unchanged, which text mode would not guarantee.
      allow(@file_wrapper).to receive(:open)
        .with(expected_header_filepath, 'wb')
        .and_yield(header_file_handle)

      allow(@file_wrapper).to receive(:open)
        .with(expected_source_filepath, 'wb')
        .and_yield(source_file_handle)

      # Spy on generate_header and generate_source -- allow them to be called but track the calls
      allow(@generator).to receive(:generate_header)
      allow(@generator).to receive(:generate_source)

      # Define test data
      defns = [
        Partials.manufacture_function_definition(
          name: 'initialize',
          signature: 'void initialize(void)',
          code_block: "void initialize(void) {\n  // implementation\n}"
        )
      ]
      source_includes = [UserInclude.new('types.h'), UserInclude.new('config.h')]
      header_includes = [SystemInclude.new('stdint.h'), SystemInclude.new('stdbool.h')]
      c_module = make_module(
        make_var(name: 'my_var', type: 'uint8_t', text: 'uint8_t my_var;'),
        make_stmt(text: "#define MAX_SIZE 100\n", line_num: 5)
      )

      # Execute
      result = @generator.generate_implementation(
        name: name,
        function_definitions: defns,
        source_includes: source_includes,
        header_includes: header_includes,
        c_module: c_module,
        output_path: output_path
      )

      # Verify generate_header was called with correct parameters
      expect(@generator).to have_received(:generate_header).with(
        header_file_handle,
        header_filename,
        header_includes,
        defns,
        c_module,
        { include_variables: true, include_guard: nil, following_includes: [] }
      )

      # Verify generate_source was called with correct parameters
      # With nothing to carry, the default plan is empty, suppression is on and extern
      # variables get weak definitions
      expect(@generator).to have_received(:generate_source).with(
        source_file_handle,
        source_includes,
        defns,
        c_module,
        { carry: an_instance_of( Partials::CarryPlan ).and( have_attributes( prototypes: [], helpers: {}, skipped: [] ) ),
          suppress_redundant_decls: true, extern_variables: :weak, filepath: expected_source_filepath }
      )

      # Verify file path utilities were called
      expect(@file_path_utils).to have_received(:form_partial_implementation_source_filename).with(name)
      expect(@file_path_utils).to have_received(:form_partial_implementation_header_filename).with(name)

      # Verify file operations
      expect(@file_wrapper).to have_received(:open).with(expected_header_filepath, 'wb')
      expect(@file_wrapper).to have_received(:open).with(expected_source_filepath, 'wb')

      # Verify return value is the source filepath
      expect(result).to eq(expected_source_filepath)
    end
  end

  context "#generate_interface" do
    it "should call generate_header() with correct parameters" do
      # Setup
      output_path = '/path/to/output'
      name = 'my_interface'
      header_filename = 'my_interface_interface.h'
      expected_filepath = File.join(output_path, header_filename)

      # Mock FilePathUtils
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with(name)
        .and_return(header_filename)

      # Mock FileWrapper.open to yield a file handle
      # Binary mode ('wb'): generated files carry embedded content whose line
      # endings must reach disk unchanged, which text mode would not guarantee.
      file_handle = double('file_handle')
      allow(@file_wrapper).to receive(:open)
        .with(expected_filepath, 'wb')
        .and_yield(file_handle)

      # Spy on generate_header -- allow it to be called but track the call
      allow(@generator).to receive(:generate_header)

      # Define test data
      decls = [
        Partials.manufacture_function_declaration(
          name: 'initilalize',
          signature: 'void initialize(void)'
        )
      ]
      includes = [UserInclude.new('types.h'), UserInclude.new('config.h')]
      c_module = make_module(
        make_stmt(text: "typedef uint8_t Byte;\n", line_num: 3)
      )

      # Execute
      result = @generator.generate_interface(
        function_declarations: decls,
        name: name,
        includes: includes,
        c_module: c_module,
        output_path: output_path
      )

      # Verify generate_header was called with correct parameters
      expect(@generator).to have_received(:generate_header).with(
        file_handle,
        header_filename,
        includes,
        decls,
        c_module,
        { include_variables: false, include_guard: nil, following_includes: [], extras_flag: nil }
      )

      # Verify file path utilities were called
      expect(@file_path_utils).to have_received(:form_partial_interface_header_filename).with(name)

      # Verify file operations
      expect(@file_wrapper).to have_received(:open).with(expected_filepath, 'wb')

      # Verify return value is the header filepath
      expect(result).to eq(expected_filepath)
    end
  end

  # A mock-only Partial's interface stands in for its real header, so what that header supplied
  # beyond the mocked functions goes in an extras header the interface includes
  context "#generate_extras" do
    def extras_module
      table = make_var(name: 'table', type: 'int', text: 'int table[] = { 1, 2 };', decorators: ['static', 'const'])
      count = make_var(name: 'count', type: 'int', text: 'int count;', decorators: ['extern'])
      init  = CExtractorTypes::CFunctionDeclaration.new(name: 'init', signature: 'int init(void);')
      twice = CExtractorTypes::CFunctionDefinition.new(name: 'twice', code_block: 'static inline int twice(int x) { return 2 * x; }')
      return make_module(table, count, init, twice), Partials::InterfaceExtras.new(items: [table, count, init, twice])
    end

    it "writes the kept items in the module's order, guarded, and returns the filename" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('sensor').and_return('sensor_extras.h')
      buf = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/sensor_extras.h', 'wb').and_yield(buf)
      c_module, extras = extras_module

      result = @generator.generate_extras( name: 'sensor', extras: extras, c_module: c_module, output_path: '/out' )

      expect( mask_include_guard_hashes( buf.string ) ).to eq( <<~CONTENTS )
        // Ceedling generated file

        #ifndef GEN<HASH>_SENSOR_EXTRAS_H_CEEDLING
        #define GEN<HASH>_SENSOR_EXTRAS_H_CEEDLING

        static const int table[] = { 1, 2 };
        extern int count;
        int init(void);

        static inline int twice(int x) { return 2 * x; }

        #endif // GEN<HASH>_SENSOR_EXTRAS_H_CEEDLING
      CONTENTS
      expect( result ).to eq( 'sensor_extras.h' )
    end

    # The source may size or type the variable with what the extras never see
    it "writes an extern as the header declares it, not as the source defines it" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('port').and_return('port_extras.h')
      buf = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/port_extras.h', 'wb').and_yield(buf)
      header_extern = make_var(name: 'port_buf', type: 'int', text: 'int port_buf[];', decorators: ['extern'], array_suffix: '[]', origin: :header)
      definition    = make_var(name: 'port_buf', type: 'int', text: 'int port_buf[PORT_BUF_LEN];', array_suffix: '[PORT_BUF_LEN]', origin: :source)

      @generator.generate_extras( name: 'port', extras: Partials::InterfaceExtras.new(items: [header_extern]),
                                  c_module: make_module(header_extern, definition), output_path: '/out' )

      expect( buf.string ).to include( "extern int port_buf[];\n" )
    end

    it "keeps an extern's qualifiers and an asm label another declaration holds" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('port').and_return('port_extras.h')
      buf = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/port_extras.h', 'wb').and_yield(buf)
      header_extern = make_var(name: 'port_k', type: 'int', text: 'int port_k;', decorators: ['extern', 'const'], origin: :header)
      labelled      = CExtractorTypes::CVariableDeclaration.new( name: 'port_k', type: 'int', text: 'int port_k __asm__("k_sym") = 1;',
                                                                 decorators: ['const'], asm_label: '__asm__("k_sym")', origin: :source )

      @generator.generate_extras( name: 'port', extras: Partials::InterfaceExtras.new(items: [header_extern]),
                                  c_module: make_module(header_extern, labelled), output_path: '/out' )

      expect( buf.string ).to include( "extern const int port_k __asm__(\"k_sym\");\n" )
    end

    # The real header may arrive before the interface, through another include. Its helpers are
    # then already defined, so the extras hold their content only where the interface spoofed it.
    it "holds its items under the flag an interface sets when it spoofs the real header" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('sensor').and_return('sensor_extras.h')
      buf = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/sensor_extras.h', 'wb').and_yield(buf)
      c_module, extras = extras_module

      @generator.generate_extras( name: 'sensor', extras: extras, c_module: c_module, output_path: '/out', flag: 'SENSOR_EXTRAS_WANTED' )

      expect( buf.string ).to match( %r{#ifdef SENSOR_EXTRAS_WANTED\n.*static const int table.*static inline int twice.*\n#endif\n#endif // }m )
    end

    it "sets that flag in the interface ahead of the spoof, only where the real header's guard isn't yet defined" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('sensor').and_return('sensor_extras.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename).with('sensor').and_return('sensor_interface.h')
      interface = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/sensor_extras.h', 'wb').and_yield(StringIO.new)
      allow(@file_wrapper).to receive(:open).with('/out/sensor_interface.h', 'wb').and_yield(interface)
      c_module, extras = extras_module

      @generator.generate_interface(
        name: 'sensor', function_declarations: [], includes: [], c_module: c_module, output_path: '/out',
        include_guard: 'SENSOR_H', extras: extras
      )

      flag = FileWrapper.generate_partial_macro( 'WANTED', 'sensor_extras.h' )
      expect( interface.string ).to include( "#ifndef SENSOR_H\n#define #{flag}\n#endif\n#define SENSOR_H\n" )
    end

    it "sets no flag for a header without an include guard, whose extras hold only declarations" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('sensor').and_return('sensor_extras.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename).with('sensor').and_return('sensor_interface.h')
      extras_buf = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/sensor_extras.h', 'wb').and_yield(extras_buf)
      allow(@file_wrapper).to receive(:open).with('/out/sensor_interface.h', 'wb').and_yield(StringIO.new)
      c_module, extras = extras_module

      @generator.generate_interface( name: 'sensor', function_declarations: [], includes: [], c_module: c_module, output_path: '/out', extras: extras )

      expect( extras_buf.string ).not_to include( '#ifdef' )
    end

    it "writes nothing and returns nil without extras" do
      allow(@file_wrapper).to receive(:open)

      expect( @generator.generate_extras( name: 'sensor', extras: Partials::InterfaceExtras.new, c_module: make_module, output_path: '/out' ) ).to be_nil
      expect( @generator.generate_extras( name: 'sensor', extras: nil, c_module: make_module, output_path: '/out' ) ).to be_nil
      expect( @file_wrapper ).not_to have_received(:open)
    end

    # It stands for the rest of the real header, which comes before the source's later includes
    it "is included by the interface where the header's items end, ahead of the source's later includes" do
      allow(@file_path_utils).to receive(:form_partial_extras_header_filename).with('sensor').and_return('sensor_extras.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename).with('sensor').and_return('sensor_interface.h')
      interface = StringIO.new
      allow(@file_wrapper).to receive(:open).with('/out/sensor_extras.h', 'wb').and_yield(StringIO.new)
      allow(@file_wrapper).to receive(:open).with('/out/sensor_interface.h', 'wb').and_yield(interface)
      allow(@generator).to receive(:generate_header)
      c_module, extras = extras_module

      @generator.generate_interface(
        name: 'sensor', function_declarations: [], includes: [], c_module: c_module, output_path: '/out',
        following_includes: [UserInclude.new('later.h')], extras: extras
      )

      expect(@generator).to have_received(:generate_header).with(
        interface, 'sensor_interface.h', [], [], c_module,
        { include_variables: false, include_guard: nil, following_includes: [UserInclude.new('sensor_extras.h'), UserInclude.new('later.h')], extras_flag: nil }
      )
    end
  end

  # A second form's text follows the `#else`, and the first form's precedes it
  context "second form" do
    let(:wanted) { FileWrapper.generate_partial_macro( 'WANTED', 'sensor_types.h' ) }
    let(:first)  { [UserInclude.new( 'config.h' )] }
    let(:second) { Partials::IncludeGroups.new( leading: [UserInclude.new( 'other.h' )], following: [UserInclude.new( 'later.h' )] ) }
    let(:files)  { {} }

    before(:each) do
      %i[types interface implementation extras].each do |kind|
        allow(@file_path_utils).to receive(:"form_partial_#{kind}_header_filename").and_return( "sensor_#{kind}.h" )
      end
      allow(@file_path_utils).to receive(:form_partial_implementation_source_filename).and_return( 'sensor_impl.c' )
      allow(@file_wrapper).to receive(:open) { |path, _mode, &block| block.call( files[path] = StringIO.new ) }
    end

    def statement(kind, text, origin, type_name: nil)
      return CExtractorTypes::CStatement.new( kind: kind, text: text, origin: origin, type_name: type_name )
    end

    def types_module(*items)
      return CExtractorTypes::CModule.new( type_definitions: items, element_sequence: items )
    end

    def second_form(path)
      return files[path].string[/^#else\n(.*)^#endif\n#endif \/\//m, 1]
    end

    def generate_types(c_module, include_guard: 'SENSOR_H')
      @generator.generate_types( name: 'sensor', c_module: c_module, output_path: '/out', includes: first, include_guard: include_guard, second: second )
      return second_form( '/out/sensor_types.h' )
    end

    it "has the header's types stand aside where the real header came first" do
      form = generate_types( types_module( statement( :typedef, 'typedef int a_t;', :header ), statement( :typedef, 'typedef int b_t;', :source ) ) )

      expect( form ).to eq( <<~HEADER )
        #ifndef SENSOR_H
        #define #{wanted}
        #endif
        #define SENSOR_H

        #include "other.h"

        #ifdef #{wanted}
        typedef int a_t;
        #endif

        #include "later.h"

        typedef int b_t;

      HEADER
    end

    it "has a header's struct definition stand aside too" do
      form = generate_types( types_module( statement( :aggregate, 'struct node { int v; };', :header ) ) )

      expect( form ).to include( "#ifdef #{wanted}\nstruct node { int v; };\n#endif" )
    end

    it "has a typedef that names its type stand aside" do
      form = generate_types( types_module( statement( :typedef, 'typedef int a_t;', :header, type_name: 'a_t' ) ) )

      expect( form ).to include( "#ifdef #{wanted}\ntypedef int a_t;\n#endif" )
    end

    it "leaves a macro invocation out of the types header" do
      form = generate_types( types_module( statement( :typedef, 'typedef int a_t;', :header ), statement( :invocation, 'DEFINE_POOL(4);', :header ) ) )

      expect( form ).not_to include( 'DEFINE_POOL' )
    end

    # Not every byte of a header is text in the project's encoding
    it "writes two forms of a type whose bytes are no valid UTF-8 beside a name that is not ASCII" do
      second.leading = [UserInclude.new( 'gerät.h' )]

      @generator.generate_types( name: 'sensor', output_path: '/out', includes: first, include_guard: 'SENSOR_H', second: second,
                                 c_module: types_module( statement( :typedef, "typedef int a_t; /* \xE9 */".b, :header ) ) )

      expect( files['/out/sensor_types.h'].string.b ).to include( "/* \xE9 */".b )
    end

    # Where the real header came first, it may have given a macro it defines by default another value
    it "has the header's macros stand aside with the types that need them, and leaves the source's" do
      form = generate_types( types_module(
        statement( :macro, '#define LEN 4', :header ), statement( :typedef, 'typedef char a_t[LEN];', :header ), statement( :macro, '#define MORE 1', :header ),
        statement( :macro, '#define OWN 8', :source ), statement( :typedef, 'typedef char b_t[OWN];', :source )
      ) )

      expect( form ).to end_with( <<~HEADER )
        #ifdef #{wanted}
        #define LEN 4
        typedef char a_t[LEN];
        #define MORE 1
        #endif

        #include "later.h"

        #define OWN 8
        typedef char b_t[OWN];

      HEADER
    end

    it "has the header's macros stand aside in the interface and implementation headers" do
      c_module = types_module( statement( :macro, '#define LEN 4', :header ), statement( :macro, '#define OWN 8', :source ) )
      common   = { name: 'sensor', c_module: c_module, output_path: '/out', include_guard: 'SENSOR_H', second: second }

      @generator.generate_interface( **common, function_declarations: [], includes: first )
      @generator.generate_implementation( **common, function_definitions: [], source_includes: [], header_includes: first )

      %w[interface implementation].each do |kind|
        expect( second_form( "/out/sensor_#{kind}.h" ) ).to end_with(
          "#ifdef #{wanted}\n#define LEN 4\n#endif\n\n#include \"later.h\"\n\n#define OWN 8\n\n"
        )
      end
    end

    # A macro held until the next type keeps its own origin, whichever file that type is from
    it "has the header's macro stand aside where the source's type follows it" do
      second.following = []
      form = generate_types( types_module( statement( :macro, '#define LEN 4', :header ), statement( :typedef, 'typedef char b_t[LEN];', :source ) ) )

      expect( form ).to end_with( "#ifdef #{wanted}\n#define LEN 4\n#endif\ntypedef char b_t[LEN];\n\n" )
    end

    it "always declares a function that follows the header's macros" do
      second.following = []
      function = CExtractorTypes::CFunctionDefinition.new( name: 'half', signature: 'int half(int v)', body: '{ return v / 2; }', origin: :source )
      c_module = types_module( statement( :macro, '#define LEN 4', :header ) )
      c_module.element_sequence << function

      @generator.generate_implementation( name: 'sensor', c_module: c_module, output_path: '/out', include_guard: 'SENSOR_H', second: second,
                                          function_definitions: [function], source_includes: [], header_includes: first )

      expect( second_form( '/out/sensor_implementation.h' ) ).to end_with( "#ifdef #{wanted}\n#define LEN 4\n#endif\n\nint half(int v);\n\n" )
    end

    # Ceedling forms this typedef for the variable's sake, so no real header supplies it
    it "always gives the typedef formed for a variable's type" do
      form = generate_types( types_module( statement( :aggregate, 'struct { int a; };', :header, type_name: 'sensor_ctx_t' ) ) )

      expect( form ).to include( "typedef struct { int a; } sensor_ctx_t;" )
      expect( form ).not_to include( wanted )
    end

    it "always gives the types of a header without an include guard, which can't say whether it came first" do
      form = generate_types( types_module( statement( :typedef, 'typedef int a_t;', :header ) ), include_guard: nil )

      expect( form ).to include( "typedef int a_t;" )
      expect( form ).not_to include( '#if' )
    end

    # Whichever of the module's headers a file reads first spoofs the guard, and so must take the note
    it "notes in the interface and implementation headers whether the real header came first" do
      c_module = types_module( statement( :typedef, 'typedef int a_t;', :header ) )
      common   = { name: 'sensor', c_module: c_module, output_path: '/out', include_guard: 'SENSOR_H', second: second }

      @generator.generate_interface( **common, function_declarations: [], includes: first )
      @generator.generate_implementation( **common, function_definitions: [], source_includes: [], header_includes: first )

      %w[interface implementation].each do |kind|
        expect( second_form( "/out/sensor_#{kind}.h" ) ).to eq(
          "#ifndef SENSOR_H\n#define #{wanted}\n#endif\n#define SENSOR_H\n\n#include \"other.h\"\n\n#include \"later.h\"\n\n"
        )
      end
    end

    it "names each header's note after its own module" do
      allow(@file_path_utils).to receive(:form_partial_types_header_filename) { |name| "#{name}_types.h" }
      c_module = types_module( statement( :typedef, 'typedef int a_t;', :header ) )
      common   = { name: 'sensor', c_module: c_module, output_path: '/out', include_guard: 'SENSOR_H', second: second }

      @generator.generate_types( **common, includes: first )
      @generator.generate_interface( **common, function_declarations: [], includes: first )
      @generator.generate_implementation( **common, function_definitions: [], source_includes: [], header_includes: first )

      %w[types interface implementation].each do |kind|
        expect( second_form( "/out/sensor_#{kind}.h" ) ).to include( "#define #{wanted}\n" )
      end
    end

    it "keeps an interface's extras, ahead of the later includes" do
      helper = CExtractorTypes::CVariableDeclaration.new( name: 'port', type: 'int', text: 'int port;', decorators: ['extern'], origin: :header )
      @generator.generate_interface(
        name: 'sensor', c_module: types_module, output_path: '/out', function_declarations: [], includes: first,
        extras: Partials::InterfaceExtras.new( items: [helper] ), second: second
      )

      expect( second_form( '/out/sensor_interface.h' ) ).to eq( "#include \"other.h\"\n\n#include \"sensor_extras.h\"\n#include \"later.h\"\n\n" )
    end

    # The extras hold their items under the interface's own note, whichever form that has
    it "sets both notes in an interface with extras" do
      helper = CExtractorTypes::CVariableDeclaration.new( name: 'port', type: 'int', text: 'int port;', decorators: ['extern'], origin: :header )
      type   = statement( :typedef, 'typedef int a_t;', :header )
      extras = FileWrapper.generate_partial_macro( 'WANTED', 'sensor_extras.h' )
      @generator.generate_interface(
        name: 'sensor', c_module: types_module( type ), output_path: '/out', function_declarations: [], includes: first, include_guard: 'SENSOR_H',
        extras: Partials::InterfaceExtras.new( items: [helper] ), second: second
      )

      expect( second_form( '/out/sensor_interface.h' ) ).to match( /\A#ifndef SENSOR_H\n(?=.*#define #{extras}\n)(?=.*#define #{wanted}\n).*^#endif\n/m )
    end

    it "puts an interface's extras under the note it sets" do
      helper = CExtractorTypes::CVariableDeclaration.new( name: 'port', type: 'int', text: 'int port;', decorators: ['extern'], origin: :header )
      @generator.generate_interface( name: 'sensor', c_module: types_module, output_path: '/out', function_declarations: [], includes: [],
                                     include_guard: 'SENSOR_H', extras: Partials::InterfaceExtras.new( items: [helper] ) )

      flag = FileWrapper.generate_partial_macro( 'WANTED', 'sensor_extras.h' )
      expect( files['/out/sensor_extras.h'].string ).to include( "#ifdef #{flag}\n" )
    end

    it "leaves the lists of later includes as they were given" do
      c_module = types_module( statement( :typedef, 'typedef int a_t;', :source ) )
      types, impl = [UserInclude.new( 'a.h' )], [UserInclude.new( 'b.h' )]

      @generator.generate_types( name: 'sensor', c_module: c_module, output_path: '/out', following_includes: types )
      @generator.generate_implementation( name: 'sensor', c_module: c_module, output_path: '/out', function_definitions: [],
                                          source_includes: [], header_includes: [], header_following_includes: impl )

      expect( [types.size, impl.size] ).to eq( [1, 1] )
    end

    # What a header of the module gives storage or a body, each as its own item
    def header_items
      return {
        variable:  CExtractorTypes::CVariableDeclaration.new( name: 'count', type: 'int', text: 'int count;', decorators: ['static'], origin: :header ),
        unnamed:   CExtractorTypes::CVariableDeclaration.new( text: 'DECLARE( x );', origin: :header ),
        stateful:  CExtractorTypes::CFunctionDefinition.new( name: 'tick', signature: 'int tick(void)', body: '{ static int n; return n++; }', origin: :header ),
        invoked:   statement( :invocation, 'DEFINE_POOL("a", 4)', :header ),
        stateless: CExtractorTypes::CFunctionDefinition.new( name: 'twice', signature: 'int twice(int a)', body: '{ return a + a; }', origin: :header ),
        extern:    CExtractorTypes::CVariableDeclaration.new( name: 'mode', type: 'int', text: 'int mode;', decorators: ['extern'], origin: :header ),
        sourced:   CExtractorTypes::CVariableDeclaration.new( name: 'state', type: 'int', text: 'int state;', origin: :source )
      }
    end

    # The errors in the second form of the header generated for a module holding `items`
    def errors(kind, *items, include_guard: 'SENSOR_H', mocked: [])
      c_module = CExtractorTypes::CModule.new( element_sequence: items )
      common   = { name: 'sensor', c_module: c_module, output_path: '/out', include_guard: include_guard, second: second }

      if kind == :interface
        @generator.generate_interface( **common, function_declarations: mocked, includes: first )
      else
        @generator.generate_implementation( **common, function_definitions: [], source_includes: [], header_includes: first )
      end
      return second_form( "/out/sensor_#{kind}.h" )[/^(?:#ifndef \S+WANTED\S+\n)?#error .*\n(?:#endif\n)?/]
    end

    # The test's file would hold its own copy of what the Partial's functions change
    it "stops the compile where a real header that came first gives anything storage" do
      expect( errors( :implementation, *header_items.values ) ).to eq( <<~HEADER )
        #ifndef #{wanted}
        #error "The real header defines count, DECLARE, tick, DEFINE_POOL, and may come before this one"
        #endif
      HEADER
    end

    it "stops the compile for a function-scope static that a macro spells" do
      kept = CExtractorTypes::CFunctionDefinition.new( name: 'next', body: '{ KEEP int n; return n++; }', expanded_body: '{ static int n; return n++; }', origin: :header )
      expect( errors( :implementation, kept ) ).to include( 'defines next, and' )
    end

    it "takes the word static in a string, a comment or a longer name for no storage" do
      named = CExtractorTypes::CFunctionDefinition.new( name: 'name', body: '{ /* static */ static_cfg = 1; return "static"; }', origin: :header )
      expect( errors( :implementation, named ) ).to be_nil
    end

    it "lets a real header come first that gives nothing storage" do
      expect( errors( :implementation, *header_items.values_at( :stateless, :extern, :sourced ) ) ).to be_nil
    end

    it "stops the compile where a real header that came first holds the body of a mocked function" do
      items  = header_items.values
      mocked = [Partials::FunctionDeclaration.new( name: 'twice', signature: 'int twice(int a)' ), Partials::FunctionDeclaration.new( name: 'other', signature: 'int other(void)' )]

      expect( errors( :interface, *items, mocked: mocked ) ).to include( "#ifndef #{wanted}\n#error \"The real header defines twice, and" )
      expect( errors( :interface, *items, mocked: mocked.drop( 1 ) ) ).to be_nil
    end

    it "stops only a real header that came first where storage is all it defines" do
      expect( errors( :implementation, header_items[:variable] ) ).to start_with( "#ifndef #{wanted}\n#error" )
    end

    it "doesn't stop for a mocked function whose body is in the source" do
      body = CExtractorTypes::CFunctionDefinition.new( name: 'twice', signature: 'int twice(int a)', body: '{ return a; }', origin: :source )

      expect( errors( :interface, body, mocked: [Partials::FunctionDeclaration.new( name: 'twice', signature: 'int twice(int a)' )] ) ).to be_nil
    end

    it "names a variable the header declares twice only once" do
      expect( errors( :implementation, header_items[:variable], header_items[:variable].dup ) ).to include( "defines count, and" )
    end

    it "always stops for a header without an include guard, which can't say whether it came first" do
      expect( errors( :implementation, header_items[:variable], include_guard: nil ) ).to start_with( '#error "The real header defines count' )
      expect( second_form( '/out/sensor_implementation.h' ) ).to start_with( '#error' )
    end

    # The interface header, read second, would otherwise take the implementation's spoof for the real header
    it "notes the real header's arrival in every header of a module with a clash in any" do
      items = [header_items[:stateless]]
      errors( :implementation, *items )

      expect( second_form( '/out/sensor_implementation.h' ) ).to include( "#define #{wanted}\n" )
    end

    it "ends an implementation header with its closing includes" do
      second.closing = [UserInclude.new( 'bus_interface.h' )]
      errors( :implementation )

      expect( second_form( '/out/sensor_implementation.h' ) ).to end_with( "#include \"later.h\"\n#include \"bus_interface.h\"\n\n" )
    end

    it "is not written where it is the same as the first" do
      c_module = types_module( statement( :typedef, 'typedef int b_t;', :source ) )
      same     = Partials::IncludeGroups.new( leading: first )
      @generator.generate_types( name: 'sensor', c_module: c_module, output_path: '/out', includes: first, include_guard: 'SENSOR_H', second: same )

      expect( files['/out/sensor_types.h'].string ).not_to include( Partials::TwoForms::MACRO )
    end
  end

  context "#generate_types" do
    it "writes nothing and returns nil when the module has no typedefs or aggregate definitions" do
      allow(@file_wrapper).to receive(:open)

      c_module = make_module(
        make_stmt(text: "#define FOO 1", line_num: 1),
        make_var(name: 'counter', type: 'int', text: 'int counter;', line_num: 2)
      )

      result = @generator.generate_types(
        name: 'my_module',
        c_module: c_module,
        output_path: '/path/to/output'
      )

      expect(@file_wrapper).not_to have_received(:open)
      expect(result).to be_nil
    end

    it "writes nothing when the module's only CStatement is a bare macro invocation (not type-defining)" do
      allow(@file_wrapper).to receive(:open)

      invocation = CExtractorTypes::CStatement.new(text: "FOO(0)", line_num: 1)
      c_module = CExtractorTypes::CModule.new(
        macro_invocations: [invocation],
        element_sequence:  [invocation]
      )

      result = @generator.generate_types(
        name: 'my_module',
        c_module: c_module,
        output_path: '/path/to/output'
      )

      expect(@file_wrapper).not_to have_received(:open)
      expect(result).to be_nil
    end

    it "writes the typedefs and aggregate definitions, guarded and in element_sequence order, carrying forward a macro that precedes one of them, and returns the bare filename" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_MY_MODULE_TYPES_H_CEEDLING
      #define GEN<HASH>_MY_MODULE_TYPES_H_CEEDLING

      typedef uint8_t Byte;
      #define FOO 1
      struct Config { int id; };

      #endif // GEN<HASH>_MY_MODULE_TYPES_H_CEEDLING

      CONTENTS

      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'
      expected_filepath = File.join(output_path, header_filename)

      allow(@file_path_utils).to receive(:form_partial_types_header_filename)
        .with(name)
        .and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open)
        .with(expected_filepath, 'wb')
        .and_yield(buf)

      # A variable and a macro sit between the two type-defining statements in
      # element_sequence. The variable (which stays behind for generate_header) is
      # entirely absent here, but the macro precedes the aggregate and is carried
      # forward immediately before it -- the aggregate's definition may depend on it
      # (e.g. an array-size constant), and this header is #included before
      # generate_header's own later, inline copy of that same macro would exist.
      typedef_stmt   = CExtractorTypes::CStatement.new(text: "typedef uint8_t Byte;", line_num: 1)
      var_decl       = make_var(name: 'counter', type: 'int', text: 'int counter;', line_num: 2)
      macro_stmt     = CExtractorTypes::CStatement.new(text: "#define FOO 1", line_num: 3)
      aggregate_stmt = CExtractorTypes::CStatement.new(text: "struct Config { int id; };", line_num: 4)

      c_module = CExtractorTypes::CModule.new(
        type_definitions:      [typedef_stmt],
        macro_definitions:     [macro_stmt],
        variable_declarations: [var_decl],
        aggregate_definitions: [aggregate_stmt],
        element_sequence:      [typedef_stmt, var_decl, macro_stmt, aggregate_stmt]
      )

      result = @generator.generate_types(
        name: name,
        c_module: c_module,
        output_path: output_path
      )

      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
      expect(@file_wrapper).to have_received(:open).with(expected_filepath, 'wb')
      expect(result).to eq(header_filename)
    end

    # The spoof and the carried includes are what make this header compile wherever it lands.
    # Order between them is load-bearing: a carried header can transitively reach the real
    # module header, so the guard has to be satisfied before any include is processed.
    it "states the module's own guard before the includes it carries, then the types" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_MY_MODULE_TYPES_H_CEEDLING
      #define GEN<HASH>_MY_MODULE_TYPES_H_CEEDLING

      #define MY_MODULE_H

      #include "foundation.h"
      #include <stdint.h>

      typedef uint8_t Byte;

      #endif // GEN<HASH>_MY_MODULE_TYPES_H_CEEDLING

      CONTENTS

      buf = types_buffer( 'my_module', 'my_module_types.h' )
      typedef_stmt = CExtractorTypes::CStatement.new(text: "typedef uint8_t Byte;", line_num: 1)

      @generator.generate_types(
        name: 'my_module',
        c_module: CExtractorTypes::CModule.new(
          type_definitions: [typedef_stmt],
          element_sequence: [typedef_stmt]
        ),
        output_path: '/path/to/output',
        includes: [UserInclude.new('foundation.h'), SystemInclude.new('stdint.h')],
        include_guard: 'MY_MODULE_H'
      )

      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    # The source's includes after the module header follow everything that header supplies, as
    # when the source compiles. The spoof keeps the real header out, so those includes find its
    # types and macros only here.
    context "with the source's includes after the module header" do
      def stamped(text, origin)
        make_stmt(text: text).tap { |stmt| stmt.origin = origin }
      end

      def generate_sensor_types(*items, following_includes:)
        buf = types_buffer( 'sensor', 'sensor_types.h' )
        types, macros = items.partition { |item| item.text.start_with?( 'typedef' ) }

        @generator.generate_types(
          name: 'sensor',
          c_module: CExtractorTypes::CModule.new(
            type_definitions: types, macro_definitions: macros, element_sequence: items
          ),
          output_path: '/path/to/output',
          includes: [SystemInclude.new('stdint.h'), UserInclude.new('sensor_config.h')],
          following_includes: following_includes,
          include_guard: 'SENSOR_H'
        )

        mask_include_guard_hashes( buf.string )
      end

      let(:header_type)  { stamped( 'typedef enum { SENSOR_OK } sensor_status_t;', :header ) }
      let(:header_macro) { stamped( '#define SENSOR_COUNT 4', :header ) }
      let(:source_type)  { stamped( 'typedef struct { sensor_status_t status; } sensor_reading_t;', :source ) }

      it "writes them where the header's types end, after the header's macros" do
        file_contents = <<~CONTENTS
        #ifndef GEN<HASH>_SENSOR_TYPES_H_CEEDLING
        #define GEN<HASH>_SENSOR_TYPES_H_CEEDLING

        #define SENSOR_H

        #include <stdint.h>
        #include "sensor_config.h"

        typedef enum { SENSOR_OK } sensor_status_t;
        #define SENSOR_COUNT 4

        #include "sensor_log.h"

        typedef struct { sensor_status_t status; } sensor_reading_t;

        #endif // GEN<HASH>_SENSOR_TYPES_H_CEEDLING
        CONTENTS

        result = generate_sensor_types( header_type, header_macro, source_type, following_includes: [UserInclude.new('sensor_log.h')] )

        expect( result.strip ).to eq( file_contents.strip )
      end

      it "writes them last when the source adds nothing" do
        file_contents = <<~CONTENTS
        #ifndef GEN<HASH>_SENSOR_TYPES_H_CEEDLING
        #define GEN<HASH>_SENSOR_TYPES_H_CEEDLING

        #define SENSOR_H

        #include <stdint.h>
        #include "sensor_config.h"

        typedef enum { SENSOR_OK } sensor_status_t;
        #define SENSOR_COUNT 4

        #include "sensor_log.h"

        #endif // GEN<HASH>_SENSOR_TYPES_H_CEEDLING
        CONTENTS

        result = generate_sensor_types( header_type, header_macro, following_includes: [UserInclude.new('sensor_log.h')] )

        expect( result.strip ).to eq( file_contents.strip )
      end

      # Without later includes, a macro goes only ahead of a type that follows it
      it "writes the same header as before when there are none" do
        result = generate_sensor_types( header_type, source_type, header_macro, following_includes: [] )

        expect( result ).to include( "sensor_status_t;\ntypedef struct { sensor_status_t status; } sensor_reading_t;\n\n#endif" )
        expect( result ).not_to include( 'SENSOR_COUNT' )
      end
    end

    it "states no guard when the module's header has none to spoof" do
      buf = types_buffer( 'my_module', 'my_module_types.h' )
      typedef_stmt = CExtractorTypes::CStatement.new(text: "typedef uint8_t Byte;", line_num: 1)

      @generator.generate_types(
        name: 'my_module',
        c_module: CExtractorTypes::CModule.new(
          type_definitions: [typedef_stmt],
          element_sequence: [typedef_stmt]
        ),
        output_path: '/path/to/output',
        includes: [UserInclude.new('foundation.h')],
        include_guard: nil
      )

      expect( buf.string ).to include('#include "foundation.h"')
      expect( buf.string.scan(/^#define /).length ).to eq(1) # the generated guard alone
    end

    it "carries a macro forward directly before the single typedef it immediately precedes" do
      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'

      allow(@file_path_utils).to receive(:form_partial_types_header_filename).and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open).and_yield(buf)

      macro_stmt   = CExtractorTypes::CStatement.new(text: "#define LOCAL_CAPACITY 4", line_num: 1)
      typedef_stmt = CExtractorTypes::CStatement.new(text: "typedef struct { int values[LOCAL_CAPACITY]; } Context;", line_num: 3)

      c_module = CExtractorTypes::CModule.new(
        type_definitions:  [typedef_stmt],
        macro_definitions: [macro_stmt],
        element_sequence:  [macro_stmt, typedef_stmt]
      )

      @generator.generate_types(name: name, c_module: c_module, output_path: output_path)

      expect( buf.string ).to include( "#define LOCAL_CAPACITY 4\ntypedef struct { int values[LOCAL_CAPACITY]; } Context;\n" )
    end

    it "carries forward multiple macros preceding one type-defining item, in their own original relative order" do
      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'

      allow(@file_path_utils).to receive(:form_partial_types_header_filename).and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open).and_yield(buf)

      macro_a      = CExtractorTypes::CStatement.new(text: "#define WIDTH 4", line_num: 1)
      macro_b      = CExtractorTypes::CStatement.new(text: "#define HEIGHT 8", line_num: 2)
      typedef_stmt = CExtractorTypes::CStatement.new(text: "typedef int Grid[WIDTH][HEIGHT];", line_num: 3)

      c_module = CExtractorTypes::CModule.new(
        type_definitions:  [typedef_stmt],
        macro_definitions: [macro_a, macro_b],
        element_sequence:  [macro_a, macro_b, typedef_stmt]
      )

      @generator.generate_types(name: name, c_module: c_module, output_path: output_path)

      expect( buf.string ).to include( "#define WIDTH 4\n#define HEIGHT 8\ntypedef int Grid[WIDTH][HEIGHT];\n" )
    end

    it "carries a macro forward only once, before the first type-defining item it precedes, not before a later one too" do
      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'

      allow(@file_path_utils).to receive(:form_partial_types_header_filename).and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open).and_yield(buf)

      macro_stmt     = CExtractorTypes::CStatement.new(text: "#define FOO 1", line_num: 1)
      typedef_stmt   = CExtractorTypes::CStatement.new(text: "typedef int Foo;", line_num: 2)
      aggregate_stmt = CExtractorTypes::CStatement.new(text: "struct Bar { int x; };", line_num: 3)

      c_module = CExtractorTypes::CModule.new(
        type_definitions:      [typedef_stmt],
        macro_definitions:     [macro_stmt],
        aggregate_definitions: [aggregate_stmt],
        element_sequence:      [macro_stmt, typedef_stmt, aggregate_stmt]
      )

      @generator.generate_types(name: name, c_module: c_module, output_path: output_path)

      expect( buf.string.scan("#define FOO 1").length ).to eq(1)
    end

    it "does not carry a macro into the shared header when it appears only after every type-defining item" do
      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'

      allow(@file_path_utils).to receive(:form_partial_types_header_filename).and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open).and_yield(buf)

      typedef_stmt = CExtractorTypes::CStatement.new(text: "typedef int Foo;", line_num: 1)
      macro_stmt   = CExtractorTypes::CStatement.new(text: "#define FOO 1", line_num: 2)

      c_module = CExtractorTypes::CModule.new(
        type_definitions:  [typedef_stmt],
        macro_definitions: [macro_stmt],
        element_sequence:  [typedef_stmt, macro_stmt]
      )

      @generator.generate_types(name: name, c_module: c_module, output_path: output_path)

      expect( buf.string ).to_not include("#define FOO 1")
    end

    # #1262: two consecutive typedefs (no macro carry-forward involved at
    # all) had no byte-exact adjacency coverage -- only the macro-before-
    # typedef pending_macros path did.
    it "emits two consecutive typedefs each on their own line" do
      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'

      allow(@file_path_utils).to receive(:form_partial_types_header_filename).and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open).and_yield(buf)

      typedef_a = CExtractorTypes::CStatement.new(text: "typedef uint8_t Byte;", line_num: 1)
      typedef_b = CExtractorTypes::CStatement.new(text: "typedef uint16_t Word;", line_num: 2)

      c_module = CExtractorTypes::CModule.new(
        type_definitions: [typedef_a, typedef_b],
        element_sequence: [typedef_a, typedef_b]
      )

      @generator.generate_types(name: name, c_module: c_module, output_path: output_path)

      expect( buf.string ).to include( "typedef uint8_t Byte;\ntypedef uint16_t Word;\n" )
    end

    # #1262: same gap for two consecutive aggregate definitions.
    it "emits two consecutive aggregate definitions each on their own line" do
      output_path = '/path/to/output'
      name = 'my_module'
      header_filename = 'my_module_types.h'

      allow(@file_path_utils).to receive(:form_partial_types_header_filename).and_return(header_filename)

      buf = StringIO.new()
      allow(@file_wrapper).to receive(:open).and_yield(buf)

      aggregate_a = CExtractorTypes::CStatement.new(text: "struct Point { int x; int y; };", line_num: 1)
      aggregate_b = CExtractorTypes::CStatement.new(text: "struct Color { int r; int g; int b; };", line_num: 2)

      c_module = CExtractorTypes::CModule.new(
        aggregate_definitions: [aggregate_a, aggregate_b],
        element_sequence:      [aggregate_a, aggregate_b]
      )

      @generator.generate_types(name: name, c_module: c_module, output_path: output_path)

      expect( buf.string ).to include( "struct Point { int x; int y; };\nstruct Color { int r; int g; int b; };\n" )
    end
  end

  context "#generate_header (private method)" do
    # Define common StringIO buffer
    let(:buf) { StringIO.new() }

    it "should generate a nearly empty header file" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_FOO_BAR_H_CEEDLING
      #define GEN<HASH>_FOO_BAR_H_CEEDLING

      #endif // GEN<HASH>_FOO_BAR_H_CEEDLING

      CONTENTS

      @generator.send(:generate_header, buf, 'foo_bar', [], [], empty_module, include_variables: false)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should generate a header file with #include statements but nothing else" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_APPLES_AND_BANANAS_H_CEEDLING
      #define GEN<HASH>_APPLES_AND_BANANAS_H_CEEDLING

      #include "foo.h"
      #include "bar.h"

      #endif // GEN<HASH>_APPLES_AND_BANANAS_H_CEEDLING

      CONTENTS

      @generator.send(
        :generate_header,
        buf,
        'Apples-and-Bananas',
        [UserInclude.new('foo.h'), UserInclude.new('bar.h')],
        [], empty_module, include_variables: false
      )

      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    # A module with no types has no types header, so its macros and the source's later
    # includes meet here, in the order the source compiles them
    it "writes the source's later includes where the header's items end" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_SENSOR_IMPL_H_CEEDLING
      #define GEN<HASH>_SENSOR_IMPL_H_CEEDLING

      #define SENSOR_H

      #include "sensor_config.h"

      #define SENSOR_COUNT 4

      #include "sensor_log.h"

      void sensor_read(void);

      #endif // GEN<HASH>_SENSOR_IMPL_H_CEEDLING

      CONTENTS

      macro = make_stmt(text: '#define SENSOR_COUNT 4').tap { |stmt| stmt.origin = :header }
      read  = CExtractorTypes::CFunctionDefinition.new(name: 'sensor_read', origin: :source)
      decls = [Partials.manufacture_function_declaration(name: 'sensor_read', signature: 'void sensor_read(void)')]

      @generator.send(
        :generate_header, buf, 'sensor_impl', [UserInclude.new('sensor_config.h')], decls, make_module( macro, read ),
        include_variables: true, include_guard: 'SENSOR_H', following_includes: [UserInclude.new('sensor_log.h')]
      )

      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "writes the source's later includes last when the source adds nothing" do
      macro = make_stmt(text: '#define SENSOR_COUNT 4').tap { |stmt| stmt.origin = :header }

      @generator.send(
        :generate_header, buf, 'sensor_impl', [], [], make_module( macro ),
        include_variables: true, following_includes: [UserInclude.new('sensor_log.h')]
      )

      expect( mask_include_guard_hashes(buf.string) ).to end_with(
        "#define SENSOR_COUNT 4\n\n#include \"sensor_log.h\"\n\n#endif // GEN<HASH>_SENSOR_IMPL_H_CEEDLING\n\n"
      )
    end

    it "should generate a header file with variable declarations (extern prefix added automatically)" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_PB_AND_J_H_CEEDLING
      #define GEN<HASH>_PB_AND_J_H_CEEDLING

      extern unsigned int slices_of_bread;
      extern char crumbs;

      #endif // GEN<HASH>_PB_AND_J_H_CEEDLING

      CONTENTS

      c_module = make_module(
        make_var(name: 'slices_of_bread', type: 'unsigned int', text: 'unsigned int slices_of_bread = 10;'),
        make_var(name: 'crumbs', type: 'char', text: 'char crumbs[10];')
      )
      @generator.send(:generate_header, buf, 'pb-and-j', [], [], c_module, include_variables: true)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should reapply a leading qualifier decorator to an extern declaration" do
      c_module = make_module(
        make_var(name: 'cmd', type: 'cmd_t', text: 'cmd_t cmd = { 0 };', decorators: ['static', 'volatile'])
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern volatile cmd_t cmd;')
    end

    # A header that declares a variable and a source that defines it name one variable
    it "should write one extern declaration for a variable both declared and defined" do
      c_module = make_module(
        make_var(name: 'mode', type: 'int', text: 'int mode;', decorators: ['extern']),
        make_var(name: 'mode', type: 'int', text: 'int mode = 3;')
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string.scan('extern int mode;').size).to eq(1)
    end

    # The definition knows the array's size, so a test's sizeof still works
    it "should write that one extern declaration from the variable's definition" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 'lut', type: 'int', array_suffix: '[]', text: 'int lut[];', decorators: ['extern', 'const']),
        CExtractorTypes::CVariableDeclaration.new(name: 'lut', type: 'int', array_suffix: '[4]', text: 'int lut[4] = {1, 2, 3, 4};', decorators: ['const'])
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern const int lut[4];')
      expect(buf.string).not_to include('lut[];')
    end

    # A function pointer's type wraps its name, so the extern needs the whole declarator
    it "should write a function pointer's extern declaration with its whole declarator" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 's_hook', type: 'int', declarator: '(*s_hook)(int)', text: 'int (*s_hook)(int);', decorators: ['static'])
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int (*s_hook)(int);')
    end

    it "should take a function-pointer array's declarator from its definition" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 'table', type: 'int', declarator: '(*table[])(int)', text: 'int (*table[])(int);', decorators: ['extern']),
        CExtractorTypes::CVariableDeclaration.new(name: 'table', type: 'int', declarator: '(*table[2])(int)', text: 'int (*table[2])(int) = { one, two };')
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int (*table[2])(int);')
      expect(buf.string).not_to include('table[])')
    end

    # An asm label names the symbol, so the extern must carry it to reach the definition
    it "should write a variable's asm label after its name, array size or declarator" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 'g_s', type: 'int', asm_label: '__asm__("g_sym")', text: 'int g_s __asm__("g_sym") = 1;'),
        CExtractorTypes::CVariableDeclaration.new(name: 'g_a', type: 'int', array_suffix: '[2]', asm_label: 'asm("a_sym")', text: 'int g_a[2] asm("a_sym");'),
        CExtractorTypes::CVariableDeclaration.new(name: 'g_fp', type: 'int', declarator: '(*g_fp)(int)', asm_label: '__asm("fp_sym")', text: 'int (*g_fp)(int) __asm("fp_sym");')
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int g_s __asm__("g_sym");', 'extern int g_a[2] asm("a_sym");', 'extern int (*g_fp)(int) __asm("fp_sym");')
    end

    # A compiler applies one declaration's label to the variable's other declarations
    it "should take an asm label from a header's extern when the definition has none" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 'g_h', type: 'int', asm_label: 'asm("h_sym")', text: 'int g_h asm("h_sym");', decorators: ['extern']),
        CExtractorTypes::CVariableDeclaration.new(name: 'g_h', type: 'int', text: 'int g_h = 3;')
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int g_h asm("h_sym");')
    end

    it "should take an asm label from a later declaration when neither the first nor the definition has one" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 'g_l', type: 'int', text: 'int g_l;', decorators: ['extern']),
        CExtractorTypes::CVariableDeclaration.new(name: 'g_l', type: 'int', asm_label: 'asm("l_sym")', text: 'int g_l asm("l_sym");', decorators: ['extern']),
        CExtractorTypes::CVariableDeclaration.new(name: 'g_l', type: 'int', text: 'int g_l = 1;')
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int g_l asm("l_sym");')
      expect(buf.string.scan('g_l').size).to eq(1)
    end

    # A macro may spell a whole declaration, and the extractor then reads no name from it
    it "should write no extern declaration for a variable without a name" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: nil, text: 'DEFINE_VAR(int, g_x) = 5;'),
        CExtractorTypes::CVariableDeclaration.new(name: 'g_y', type: 'int', text: 'int g_y;')
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int g_y;')
      expect(buf.string.scan('extern').size).to eq(1)
    end

    it "should reapply a leading qualifier ahead of a declarator" do
      c_module = make_module(
        CExtractorTypes::CVariableDeclaration.new(name: 'pick', type: 'char', declarator: '(*pick)(int)', text: 'char (*pick)(int);', decorators: ['const'])
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern const char (*pick)(int);')
    end

    it "should not reapply a qualifier already embedded in a pointer-level declarator" do
      c_module = make_module(
        make_var(name: 'lookup_table', type: 'uint8_t* const', text: 'uint8_t* const lookup_table;', decorators: ['static', 'const'])
      )
      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern const uint8_t* const lookup_table;')
    end

    it "should generate a header file with #include statements, variable declarations, and function signatures" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_APPLES_AND_BANANAS_H_CEEDLING
      #define GEN<HASH>_APPLES_AND_BANANAS_H_CEEDLING

      #include "Eeny.h"
      #include "Meeny.h"

      extern signed long int apples;
      extern double bananas;

      void foobarbaz(int x, int y);

      int razzleDazzle(void* ptr);

      #endif // GEN<HASH>_APPLES_AND_BANANAS_H_CEEDLING

      CONTENTS

      decls = []

      decls << Partials.manufacture_function_declaration(
        name: 'foobarbaz',
        signature: 'void foobarbaz(int x, int y)'
      )

      decls << Partials.manufacture_function_declaration(
        name: 'razzleDazzle',
        signature: 'int razzleDazzle(void* ptr)'
      )

      # Raw CExtractor stubs for the lookup by name — only :name must match decls
      foobarbaz_raw   = CExtractorTypes::CFunctionDeclaration.new(name: 'foobarbaz')
      razzledazzle_raw = CExtractorTypes::CFunctionDeclaration.new(name: 'razzleDazzle')

      c_module = make_module(
        make_var(name: 'apples', type: 'signed long int', text: 'signed long int apples;'),
        make_var(name: 'bananas', type: 'double', text: 'double bananas;'),
        foobarbaz_raw,
        razzledazzle_raw
      )

      @generator.send(
        :generate_header,
        buf,
        'Apples-and-Bananas',
        [UserInclude.new('Eeny.h'), UserInclude.new('Meeny.h')],
        decls,
        c_module,
        include_variables: true
      )

      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should emit CStatement text as-is in the header" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_DEFS_H_CEEDLING
      #define GEN<HASH>_DEFS_H_CEEDLING

      #define MAX_SIZE 100
      typedef uint8_t Byte;
      struct Point { int x; int y; };

      #endif // GEN<HASH>_DEFS_H_CEEDLING

      CONTENTS

      c_module = make_module(
        make_stmt(text: "#define MAX_SIZE 100"),
        make_stmt(text: "typedef uint8_t Byte;"),
        make_stmt(text: "struct Point { int x; int y; };")
      )

      @generator.send(:generate_header, buf, 'defs', [], [], c_module, include_variables: false)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    # #1262: a header with several single-line macros in a row and nothing
    # type-defining after them (so generate_types never runs at all, per its
    # own empty-module guard) is the ordinary, ungoverned case -- every macro
    # here goes through this inline CStatement branch, not generate_types'
    # own carry-forward logic, which already had its own adjacency coverage.
    it "emits three consecutive macros each on their own line, with nothing following them" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_REGS_H_CEEDLING
      #define GEN<HASH>_REGS_H_CEEDLING

      #define START_ADDRESS 0x00
      #define IDX_DATARATE (ADS124S08_REG_ADDR_DATARATE - START_ADDRESS)
      #define IDX_REF (ADS124S08_REG_ADDR_REF - START_ADDRESS)

      #endif // GEN<HASH>_REGS_H_CEEDLING

      CONTENTS

      c_module = make_module(
        make_stmt(text: "#define START_ADDRESS 0x00", line_num: 1),
        make_stmt(text: "#define IDX_DATARATE (ADS124S08_REG_ADDR_DATARATE - START_ADDRESS)", line_num: 2),
        make_stmt(text: "#define IDX_REF (ADS124S08_REG_ADDR_REF - START_ADDRESS)", line_num: 3)
      )

      @generator.send(:generate_header, buf, 'regs', [], [], c_module, include_variables: false)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    # #1262 regression: the actual reported shape -- one macro's trailing // comment
    # includes an apostrophe. Extraction is what previously merged the macros (see
    # c_extractor specs); this confirms generate_header still emits each item's text,
    # comment included, on its own line once extraction is correct.
    it "emits each macro on its own line even when one has a trailing comment with an apostrophe (GH #1262)" do
      c_module = make_module(
        make_stmt(text: "#define START_ADDRESS 0x00 // don't change this", line_num: 1),
        make_stmt(text: "#define IDX_DATARATE (ADS124S08_REG_ADDR_DATARATE - START_ADDRESS)", line_num: 2),
        make_stmt(text: "#define IDX_REF (ADS124S08_REG_ADDR_REF - START_ADDRESS)", line_num: 3)
      )

      @generator.send(:generate_header, buf, 'regs', [], [], c_module, include_variables: false)

      expect( buf.string ).to include(
        "#define START_ADDRESS 0x00 // don't change this\n" +
        "#define IDX_DATARATE (ADS124S08_REG_ADDR_DATARATE - START_ADDRESS)\n" +
        "#define IDX_REF (ADS124S08_REG_ADDR_REF - START_ADDRESS)\n"
      )
    end

    it "should emit macro and variable statements inline while routing typedefs and aggregates to the shared types header" do
      # One item of each category that can appear in a generated Partial header:
      #   macro_definitions     → CStatement emitted as-is, inline
      #   type_definitions      → CStatement skipped here; belongs to generate_types instead
      #   aggregate_definitions → CStatement skipped here; belongs to generate_types instead
      #   variable_declarations → CVariableDeclaration emitted as extern declaration, inline
      #
      # A typedef or aggregate defines a type, and C rejects a second definition of the same
      # type in one translation unit even when it's textually identical -- unlike a macro,
      # which may legally repeat. Since a module's implementation and interface headers can
      # both be included in the same test file, generate_header always defers type-defining
      # content to the one shared types header generate_types produces, rather than risking
      # two independent copies landing in the same translation unit.
      #
      # Ordering is intentionally interleaved (not grouped by category) to confirm that
      # element_sequence — not typed-array membership — governs emit order for the items
      # that do remain inline.
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_ALL_STATEMENTS_H_CEEDLING
      #define GEN<HASH>_ALL_STATEMENTS_H_CEEDLING

      #define MAX_ITEMS 16
      extern int item_count;

      #endif // GEN<HASH>_ALL_STATEMENTS_H_CEEDLING

      CONTENTS

      macro_stmt     = CExtractorTypes::CStatement.new(text: "#define MAX_ITEMS 16",              line_num: 1)
      typedef_stmt   = CExtractorTypes::CStatement.new(text: "typedef uint8_t Byte;",             line_num: 2)
      var_decl       = make_var(name: 'item_count', type: 'int', text: 'int item_count;',         line_num: 3)
      aggregate_stmt = CExtractorTypes::CStatement.new(text: "struct Config { int id; int flags; };", line_num: 4)

      c_module = CExtractorTypes::CModule.new(
        macro_definitions:     [macro_stmt],
        type_definitions:      [typedef_stmt],
        aggregate_definitions: [aggregate_stmt],
        variable_declarations: [var_decl],
        element_sequence:      [macro_stmt, typedef_stmt, var_decl, aggregate_stmt]
      )

      @generator.send(:generate_header, buf, 'all_statements', [], [], c_module, include_variables: true)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should emit mixed CStatement and CVariableDeclaration items in element_sequence order" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_MIXED_H_CEEDLING
      #define GEN<HASH>_MIXED_H_CEEDLING

      #define FOO 1
      extern int counter;
      typedef uint8_t Byte;

      #endif // GEN<HASH>_MIXED_H_CEEDLING

      CONTENTS

      # element_sequence dictates the order; line_num is informational only
      c_module = make_module(
        make_stmt(text: "#define FOO 1",      line_num: 1),
        make_var( name: 'counter', type: 'int', text: 'int counter;', line_num: 2),
        make_stmt(text: "typedef uint8_t Byte;", line_num: 3)
      )

      @generator.send(:generate_header, buf, 'mixed', [], [], c_module, include_variables: true)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should not emit variable declarations when include_variables is false" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_INTERFACE_H_CEEDLING
      #define GEN<HASH>_INTERFACE_H_CEEDLING

      #define FOO 1

      #endif // GEN<HASH>_INTERFACE_H_CEEDLING

      CONTENTS

      c_module = make_module(
        make_stmt(text: "#define FOO 1", line_num: 1),
        make_var( name: 'counter', type: 'int', text: 'int counter;', line_num: 2)
      )

      @generator.send(:generate_header, buf, 'interface', [], [], c_module, include_variables: false)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    # make_module bins every CStatement into macro_definitions, the wrong bucket for a
    # macro_invocations item -- CModule is constructed by hand here instead, same as
    # this describe block's other macro_invocations-specific tests below.
    #
    # A bare macro invocation is never emitted into any header, implementation or
    # interface, include_variables true or false -- unlike a #define (safe to repeat
    # identically across translation units), its expansion is real executable code
    # (typically a function definition), and both kinds of generated header routinely
    # get #include'd into more than one separately-compiled source for one test build
    # (the implementation source file, the test file itself, and the generated test
    # runner all #include the implementation header) -- landing it in any header risks
    # a one-definition-rule violation the moment more than one of those objects ends up
    # containing it. See #generate_source for where it actually belongs.
    it "should not emit a bare macro invocation in the implementation header (include_variables true)" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_IMPL_INVOCATION_H_CEEDLING
      #define GEN<HASH>_IMPL_INVOCATION_H_CEEDLING

      #define FOO(x) void bar##x(void) { }

      #endif // GEN<HASH>_IMPL_INVOCATION_H_CEEDLING

      CONTENTS

      macro_stmt = make_stmt(text: "#define FOO(x) void bar##x(void) { }", line_num: 1)
      invocation = make_stmt(text: "FOO(0)", line_num: 2)

      c_module = CExtractorTypes::CModule.new(
        macro_definitions: [macro_stmt],
        macro_invocations: [invocation],
        element_sequence:  [macro_stmt, invocation]
      )

      @generator.send(:generate_header, buf, 'impl_invocation', [], [], c_module, include_variables: true)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should not emit a bare macro invocation in the mockable interface header (include_variables false)" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_INTERFACE_INVOCATION_H_CEEDLING
      #define GEN<HASH>_INTERFACE_INVOCATION_H_CEEDLING

      #define FOO(x) void bar##x(void) { }

      #endif // GEN<HASH>_INTERFACE_INVOCATION_H_CEEDLING

      CONTENTS

      macro_stmt = make_stmt(text: "#define FOO(x) void bar##x(void) { }", line_num: 1)
      invocation = make_stmt(text: "FOO(0)", line_num: 2)

      c_module = CExtractorTypes::CModule.new(
        macro_definitions: [macro_stmt],
        macro_invocations: [invocation],
        element_sequence:  [macro_stmt, invocation]
      )

      @generator.send(:generate_header, buf, 'interface_invocation', [], [], c_module, include_variables: false)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should interleave functions with other elements in element_sequence order, skipping a leading typedef routed to the shared types header" do
      file_contents = <<~CONTENTS
      #ifndef GEN<HASH>_INTERLEAVED_H_CEEDLING
      #define GEN<HASH>_INTERLEAVED_H_CEEDLING

      void foo(void);

      extern int counter;

      int bar(int x);

      #endif // GEN<HASH>_INTERLEAVED_H_CEEDLING

      CONTENTS

      # typedef_stmt is a member of type_definitions, so generate_header leaves it out here;
      # it's the sole responsibility of generate_types (see the "shared types header" tests)
      typedef_stmt = make_stmt(text: "typedef uint8_t Byte;", line_num: 1)
      var_decl     = make_var( name: 'counter', type: 'int', text: 'int counter;', line_num: 5)

      foo_raw = CExtractorTypes::CFunctionDeclaration.new(
        name: 'foo', signature: 'void foo(void)', line_num: 3
      )
      bar_raw = CExtractorTypes::CFunctionDeclaration.new(
        name: 'bar', signature: 'int bar(int x)', line_num: 7
      )

      foo_decl = Partials.manufacture_function_declaration(name: 'foo', signature: 'void foo(void)')
      bar_decl = Partials.manufacture_function_declaration(name: 'bar', signature: 'int bar(int x)')

      # element_sequence captures original file order across all types
      c_module = CExtractorTypes::CModule.new(
        variable_declarations: [var_decl],
        function_declarations: [foo_raw, bar_raw],
        type_definitions:      [typedef_stmt],
        element_sequence:      [typedef_stmt, foo_raw, var_decl, bar_raw]
      )

      @generator.send(:generate_header, buf, 'interleaved', [], [foo_decl, bar_decl], c_module, include_variables: true)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "emits function signature with __declspec(dllexport) verbatim in header" do
      decl = Partials.manufacture_function_declaration(
        name: 'exported_func',
        signature: '__declspec(dllexport) void exported_func(void)'
      )
      raw = CExtractorTypes::CFunctionDeclaration.new(name: 'exported_func')
      c_module = make_module(raw)

      @generator.send(:generate_header, buf, 'mymod', [], [decl], c_module, include_variables: false)

      expect(buf.string).to include('__declspec(dllexport) void exported_func(void);')
    end

    it "emits extern variable declaration using clean type and name, not raw text with __attribute__" do
      c_module = make_module(
        make_var(name: 'counter', type: 'int', text: 'int counter __attribute__((aligned(16)));')
      )

      @generator.send(:generate_header, buf, 'mymod', [], [], c_module, include_variables: true)

      expect(buf.string).to include('extern int counter;')
      expect(buf.string).not_to include('__attribute__')
    end

  end

  context "#generate_source (private method)" do
    # Define common StringIO buffer
    let(:buf) { StringIO.new() }

    it "should generate a nearly empty source file" do
      @generator.send(:generate_source, buf, [], [], empty_module)
      expect( buf.string.strip() ).to eq '// Ceedling generated file'
    end

    it "should generate a source file with #include directives" do
      file_contents = <<~CONTENTS
      // Ceedling generated file
      #include "foo.h"
      #include <bar.h>

      CONTENTS

      @generator.send(
        :generate_source,
        buf,
        [UserInclude.new('foo.h'), SystemInclude.new('bar.h')],
        [], empty_module
      )

      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should preserve internal whitespace of function code block for coverage instrumentation line mapping" do
      file_contents = <<~CONTENTS
      // Ceedling generated file

      void foobar(int x, int y)

      {

        int z = x+y;


      }

      CONTENTS

      defns = []

      defns << Partials.manufacture_function_definition(
        name: 'foobar',
        signature: 'void foobar(int x, int y)',
        code_block: "void foobar(int x, int y)\n\n{\n\n  int z = x+y;\n\n\n}"
      )

      # Raw CExtractor stub for the lookup by name
      c_module = make_module( CExtractorTypes::CFunctionDefinition.new(name: 'foobar') )

      @generator.send(:generate_source, buf, [], defns, c_module)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should reapply a leading qualifier decorator to a variable definition" do
      c_module = make_module(
        make_var(name: 'cmd', type: 'cmd_t', text: 'cmd_t cmd = { 0 };', decorators: ['static', 'volatile'])
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).to include('volatile cmd_t cmd = { 0 };')
    end

    it "should emit a bare macro invocation -- this is the one file that compiles to the one object its real function definition can safely live in" do
      invocation = make_stmt(text: "FOO(0)", line_num: 1)
      c_module = CExtractorTypes::CModule.new(
        macro_invocations: [invocation],
        element_sequence:  [invocation]
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).to include('FOO(0)')
    end

    it "should not emit a plain macro definition or other non-invocation CStatement in source (headers only)" do
      macro_stmt = make_stmt(text: "#define FOO 1", line_num: 1)
      c_module = CExtractorTypes::CModule.new(
        macro_definitions: [macro_stmt],
        element_sequence:  [macro_stmt]
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).not_to include('#define FOO 1')
    end

    it "should generate a source file with include directives, variable declarations, and functions" do
      file_contents = <<~CONTENTS
      // Ceedling generated file
      #include "foobar.h"
      #include "baz.h"

      int abc = 123;
      char str[] = "Hello, World!";

      void foobar(int x, int y) {
        int z = x+y;
      }

      CONTENTS

      defn = Partials.manufacture_function_definition(
        name: 'foobar',
        signature: 'void foobar(int x, int y)',
        code_block: "void foobar(int x, int y) {\n  int z = x+y;\n}"
      )

      var_abc   = make_var(name: 'abc', type: 'int', text: 'int abc = 123;')
      var_str   = make_var(name: 'str', type: 'char', text: 'char str[] = "Hello, World!";')
      # Raw CExtractor stub for the lookup by name
      foobar_raw = CExtractorTypes::CFunctionDefinition.new(name: 'foobar')

      c_module = make_module(var_abc, var_str, foobar_raw)

      @generator.send(
        :generate_source,
        buf,
        [UserInclude.new('foobar.h'), UserInclude.new('baz.h')],
        [defn],
        c_module
      )
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should generate a source file with functions and #line directives" do
      file_contents = <<~CONTENTS
      // Ceedling generated file

      #line 9 "../foo/bar/fubar.c"
      void foobarbaz(int x, int y) {
        int z = x+y;
      }

      #line 123 "src/code/ABC.c"
      int
      razzleDazzle(void* ptr)
      {
        global_var = ptr;
        return 42;
      }

      CONTENTS

      defns = []

      defns << Partials.manufacture_function_definition(
        line_num: 9,
        source_filepath: '../foo/bar/fubar.c',
        name: 'foobarbaz',
        signature: 'void foobarbaz(int x, int y)',
        code_block: "void foobarbaz(int x, int y) {\n  int z = x+y;\n}"
      )

      defns << Partials.manufacture_function_definition(
        line_num: 123,
        source_filepath: 'src/code/ABC.c',
        name: 'razzleDazzle',
        signature: 'int razzleDazzle(void* ptr)',
        code_block: "int\nrazzleDazzle(void* ptr)\n{\n  global_var = ptr;\n  return 42;\n}"
      )

      # Raw CExtractor stubs for the lookup by name — in extraction order
      c_module = make_module(
        CExtractorTypes::CFunctionDefinition.new(name: 'foobarbaz'),
        CExtractorTypes::CFunctionDefinition.new(name: 'razzleDazzle')
      )

      @generator.send(:generate_source, buf, [], defns, c_module)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should pass a code_block's line endings through unchanged, including embedded CRLF" do
      # code_block content is written to the IO handle exactly as given, byte for
      # byte, since the file it ends up in is opened by its caller in binary mode
      # specifically so nothing here alters a line ending already present in it.
      code_block_with_crlf = "void helloBlanks(void) {\r\n\r\n  return;\r\n}"

      defn = Partials.manufacture_function_definition(
        line_num: 2,
        source_filepath: 'src/blanks.c',
        name: 'helloBlanks',
        signature: 'void helloBlanks(void)',
        code_block: code_block_with_crlf
      )
      c_module = make_module(
        CExtractorTypes::CFunctionDefinition.new(name: 'helloBlanks')
      )

      @generator.send(:generate_source, buf, [], [defn], c_module)

      expect( buf.string ).to include( code_block_with_crlf )
    end

    it "should emit only variable declarations and function definitions from all four element_sequence categories" do
      # Source generation emits two categories and silently skips two others:
      #   CVariableDeclaration  → emitted as-is
      #   CFunctionDefinition   → emitted (via filtered Partials lookup)
      #   CStatement            → skipped (macros, typedefs, aggregates belong in headers)
      #   CFunctionDeclaration  → skipped (forward declarations belong in headers)
      #
      # All four categories are present in element_sequence to confirm the full
      # filtering and emission behavior in a single test.
      file_contents = <<~CONTENTS
      // Ceedling generated file

      int counter = 0;

      void compute(int x) {
        return x;
      }

      CONTENTS

      macro_stmt  = CExtractorTypes::CStatement.new(text: "#define MAX 100",      line_num: 1)
      var_decl    = make_var(name: 'counter', type: 'int', text: 'int counter = 0;', line_num: 2)
      func_decl   = CExtractorTypes::CFunctionDeclaration.new(name: 'compute',     line_num: 3)
      func_def    = CExtractorTypes::CFunctionDefinition.new( name: 'compute',     line_num: 4)

      c_module = CExtractorTypes::CModule.new(
        macro_definitions:     [macro_stmt],
        variable_declarations: [var_decl],
        function_declarations: [func_decl],
        function_definitions:  [func_def],
        element_sequence:      [macro_stmt, var_decl, func_decl, func_def]
      )

      defn = Partials.manufacture_function_definition(
        name: 'compute',
        signature: 'void compute(int x)',
        code_block: "void compute(int x) {\n  return x;\n}"
      )

      @generator.send(:generate_source, buf, [], [defn], c_module)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should emit only CVariableDeclaration items from element_sequence, skipping CStatement items" do
      file_contents = <<~CONTENTS
      // Ceedling generated file

      int counter = 0;

      CONTENTS

      # Mixed collection: one variable and two CStatements (macro + typedef)
      c_module = make_module(
        make_stmt(text: "#define MAX 100\n", line_num: 1),
        make_var( name: 'counter', type: 'int', text: 'int counter = 0;'),
        make_stmt(text: "typedef uint8_t Byte;\n", line_num: 3)
      )

      @generator.send(:generate_source, buf, [], [], c_module)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "should interleave variables and functions in element_sequence order" do
      file_contents = <<~CONTENTS
      // Ceedling generated file

      int x = 1;

      void foo(void) {
        x++;
      }

      int y = 2;

      void bar(void) {
        y++;
      }

      CONTENTS

      var_x = make_var(name: 'x', type: 'int', text: 'int x = 1;', line_num: 1)
      var_y = make_var(name: 'y', type: 'int', text: 'int y = 2;', line_num: 5)

      foo_raw = CExtractorTypes::CFunctionDefinition.new(
        name: 'foo', signature: 'void foo(void)', line_num: 3,
        code_block: "void foo(void) {\n  x++;\n}", body: "{\n  x++;\n}"
      )
      bar_raw = CExtractorTypes::CFunctionDefinition.new(
        name: 'bar', signature: 'void bar(void)', line_num: 7,
        code_block: "void bar(void) {\n  y++;\n}", body: "{\n  y++;\n}"
      )

      foo_defn = Partials.manufacture_function_definition(
        name: 'foo', signature: 'void foo(void)',
        code_block: "void foo(void) {\n  x++;\n}"
      )
      bar_defn = Partials.manufacture_function_definition(
        name: 'bar', signature: 'void bar(void)',
        code_block: "void bar(void) {\n  y++;\n}"
      )

      c_module = CExtractorTypes::CModule.new(
        variable_declarations: [var_x, var_y],
        function_definitions:  [foo_raw, bar_raw],
        element_sequence:      [var_x, foo_raw, var_y, bar_raw]
      )

      @generator.send(:generate_source, buf, [], [foo_defn, bar_defn], c_module)
      expect( mask_include_guard_hashes(buf.string).strip() ).to eq file_contents.strip()
    end

    it "emits function code_block with __attribute__((noreturn)) verbatim in source" do
      defn = Partials.manufacture_function_definition(
        name: 'fatal_error',
        signature: '__attribute__((noreturn)) void fatal_error(const char* msg)',
        code_block: "__attribute__((noreturn)) void fatal_error(const char* msg)\n{\n  exit(1);\n}"
      )
      raw = CExtractorTypes::CFunctionDefinition.new(
        name: 'fatal_error',
        signature: '__attribute__((noreturn)) void fatal_error(const char* msg)',
        code_block: "__attribute__((noreturn)) void fatal_error(const char* msg)\n{\n  exit(1);\n}",
        body: "{\n  exit(1);\n}"
      )
      c_module = make_module(raw)

      @generator.send(:generate_source, buf, [], [defn], c_module)

      expect(buf.string).to include('__attribute__((noreturn)) void fatal_error(const char* msg)')
      expect(buf.string).to include('exit(1);')
    end

    it "emits variable .text with __attribute__((aligned)) verbatim in source" do
      c_module = make_module(
        make_var(name: 'counter', type: 'int', text: 'int counter __attribute__((aligned(16)));')
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).to include('int counter __attribute__((aligned(16)));')
    end

    # A variable declared `extern` lives elsewhere. A weak definition satisfies the link when
    # nothing else defines it, and yields to a real definition without a duplicate symbol.
    it "writes a weak definition of an extern variable by default" do
      c_module = make_module(
        make_var(name: 'board_count', type: 'int', text: 'int board_count;', decorators: ['extern'])
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).to include(
        "#if defined(__GNUC__)\n__attribute__((weak)) int board_count;\n#else\nint board_count;\n#endif\n"
      )
    end

    it "keeps a const qualifier on the weak definition" do
      c_module = make_module(
        make_var(name: 'limit', type: 'int', text: 'int limit;', decorators: ['extern', 'const'])
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).to include("__attribute__((weak)) const int limit;\n")
    end

    it "writes no definition of an extern variable when the test defines it" do
      c_module = make_module(
        make_var(name: 'board_count', type: 'int', text: 'int board_count;', decorators: ['extern'])
      )

      @generator.send(:generate_source, buf, [], [], c_module, extern_variables: :test)

      expect(buf.string).not_to include('board_count')
    end

    # The module's own definition is the variable, so its extern needs nothing more
    it "writes only the module's definition of a variable the header declares extern" do
      c_module = make_module(
        make_var(name: 'mode', type: 'int', text: 'int mode;', decorators: ['extern']),
        make_var(name: 'mode', type: 'int', text: 'int mode = 3;')
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string).not_to include('weak')
      expect(buf.string.scan('mode').size).to eq(1)
      expect(buf.string).to include('int mode = 3;')
    end

    # A header and its source may both declare the same extern variable
    it "writes one weak definition for a variable declared extern more than once" do
      c_module = make_module(
        make_var(name: 'board_count', type: 'int', text: 'int board_count;', decorators: ['extern']),
        make_var(name: 'board_count', type: 'int', text: 'int board_count;', decorators: ['extern'])
      )

      @generator.send(:generate_source, buf, [], [], c_module)

      expect(buf.string.scan('__attribute__((weak)) int board_count;').size).to eq(1)
    end

    # A definition of a type never completed in the module's translation unit cannot compile
    it "writes no weak definition for a variable the plan marks incomplete" do
      c_module = make_module(
        make_var(name: 'handle', type: 'struct handle_s', text: 'struct handle_s handle;', decorators: ['extern'])
      )
      carry = Partials::CarryPlan.new( incomplete: Set['handle'] )

      @generator.send(:generate_source, buf, [], [], c_module, carry: carry)

      expect(buf.string).not_to include('handle')
    end
  end

  context "#generate_source (private method) carrying unselected content" do
    let(:buf) { StringIO.new() }

    def make_decl(signature, line_num: nil, source_filepath: nil)
      CExtractorTypes::CFunctionDeclaration.new(
        name: signature[/(\w+)\s*\(/, 1], signature: signature, line_num: line_num, source_filepath: source_filepath
      )
    end

    def make_defn(code_block)
      CExtractorTypes::CFunctionDefinition.new( name: code_block[/(\w+)\s*\(/, 1], code_block: code_block )
    end

    def plan_with(prototypes: [], helpers: [])
      plan = Partials::CarryPlan.new
      prototypes.each { |d| plan.add_prototype( d, 'external: no body in module' ) }
      helpers.each { |h| plan.add_helper( h, 'helper: referenced by `get`' ) }
      plan
    end

    it "writes nothing new when nothing is carried" do
      tick = make_decl( 'int board_tick(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick ))

      expect( buf.string.strip ).to eq( '// Ceedling generated file' )
    end

    it "writes a carried prototype word for word after the includes" do
      twice = make_decl( 'extern inline int engine_get_twice(void);' )

      @generator.send(:generate_source, buf, [UserInclude.new('engine_api.h')], [], make_module( twice ), carry: plan_with( prototypes: [twice] ))

      expect( buf.string.index( 'extern inline int engine_get_twice(void);' ) ).to be > buf.string.index( '#include "engine_api.h"' )
    end

    it "writes only the prototypes the plan carries" do
      kept    = make_decl( 'int board_tick(void);' )
      dropped = make_decl( 'int engine_get(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( kept, dropped ), carry: plan_with( prototypes: [kept] ))

      expect( buf.string ).to include( 'int board_tick(void);' )
      expect( buf.string ).not_to include( 'int engine_get(void);' )
    end

    # Matching is by identity, because the plan chose particular declarations
    it "skips an equal declaration the plan did not choose" do
      chosen = make_decl( 'int board_tick(void);' )
      twin   = make_decl( 'int board_tick(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( chosen, twin ), carry: plan_with( prototypes: [chosen] ))

      expect( buf.string.scan( 'int board_tick(void);' ).size ).to eq( 1 )
    end

    it "anchors a located prototype to its original line" do
      tick = make_decl( 'int board_tick(void);', line_num: 5, source_filepath: 'src/engine.h' )

      @generator.send(:generate_source, buf, [], [], make_module( tick ), carry: plan_with( prototypes: [tick] ))

      expect( buf.string ).to include( "#line 5 \"src/engine.h\"\nint board_tick(void);\n" )
    end

    it "writes an unlocated prototype without a line directive" do
      tick = make_decl( 'int board_tick(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick ), carry: plan_with( prototypes: [tick] ))

      expect( buf.string ).not_to include( '#line' )
    end

    it "wraps a run of carried prototypes once in GCC diagnostic pragmas" do
      tick  = make_decl( 'int board_tick(void);' )
      poll  = make_decl( 'int engine_poll(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick, poll ), carry: plan_with( prototypes: [tick, poll] ))

      expect( buf.string ).to include( PartialSourceWriter::REDUNDANT_DECLS_PUSH + "int board_tick(void);\nint engine_poll(void);\n" + PartialSourceWriter::REDUNDANT_DECLS_POP )
      expect( buf.string.scan( 'diagnostic push' ).size ).to eq( 1 )
    end

    it "treats an uncarried declaration between prototypes as part of the run" do
      tick    = make_decl( 'int board_tick(void);' )
      skipped = make_decl( 'int engine_get(void);' )
      poll    = make_decl( 'int engine_poll(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick, skipped, poll ), carry: plan_with( prototypes: [tick, poll] ))

      expect( buf.string.scan( 'diagnostic push' ).size ).to eq( 1 )
    end

    it "closes the wrapper before other content and opens a new one after it" do
      tick = make_decl( 'int board_tick(void);' )
      mode = make_var( name: 'mode', type: 'int', text: 'int mode = 3;' )
      poll = make_decl( 'int engine_poll(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick, mode, poll ), carry: plan_with( prototypes: [tick, poll] ))

      expect( buf.string ).to include( "int board_tick(void);\n" + PartialSourceWriter::REDUNDANT_DECLS_POP + "int mode = 3;\n" + PartialSourceWriter::REDUNDANT_DECLS_PUSH + "int engine_poll(void);\n" )
    end

    it "writes carried prototypes bare when suppression is off" do
      tick = make_decl( 'int board_tick(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick ), carry: plan_with( prototypes: [tick] ), suppress_redundant_decls: false)

      expect( buf.string ).to include( 'int board_tick(void);' )
      expect( buf.string ).not_to include( '#pragma' )
    end

    it "writes a carried helper as written, anchored to the header" do
      clamp_def = make_defn( 'static inline int clamp(int v) { return v; }' )
      helper    = Partials.manufacture_function_definition(
        name: 'clamp', signature: 'static inline int clamp(int v)', code_block: 'static inline int clamp(int v) { return v; }',
        source_filepath: 'src/engine.h', line_num: 7
      )

      @generator.send(:generate_source, buf, [], [], make_module( clamp_def ), carry: plan_with( helpers: [helper] ))

      expect( buf.string ).to include( "#line 7 \"src/engine.h\"\nstatic inline int clamp(int v) { return v; }\n" )
    end

    it "writes a selected function rather than a helper of the same name" do
      get_def  = make_defn( 'int get(void) { return 1; }' )
      selected = Partials.manufacture_function_definition( name: 'get', signature: 'int get(void)', code_block: 'int get(void) { return 1; }' )
      helper   = Partials.manufacture_function_definition(
        name: 'get', signature: 'static inline int get(void)', code_block: 'static inline int get(void) { return 2; }'
      )

      @generator.send(:generate_source, buf, [], [selected], make_module( get_def ), carry: plan_with( helpers: [helper] ))

      expect( buf.string ).to include( 'int get(void) { return 1; }' )
      expect( buf.string ).not_to include( 'return 2;' )
    end

    # Items after a located prototype would otherwise be attributed to the prototype's header
    it "points the line marker back at the generated file after located prototypes" do
      tick = make_decl( 'int board_tick(void);', line_num: 5, source_filepath: 'src/engine.h' )
      mode = make_var( name: 'mode', type: 'int', text: 'int mode = 3;' )

      @generator.send(:generate_source, buf, [UserInclude.new('a.h')], [], make_module( tick, mode ),
                      carry: plan_with( prototypes: [tick] ), filepath: 'build/partials/engine_impl.c')

      lines = buf.string.lines
      reset = lines.index { |l| l.include?( '"build/partials/engine_impl.c"' ) }
      expect( lines[reset] ).to eq( "#line #{reset + 2} \"build/partials/engine_impl.c\"\n" )
      expect( lines[reset + 1] ).to eq( "int mode = 3;\n" )
    end

    it "leaves the line marker alone when a located function follows" do
      tick    = make_decl( 'int board_tick(void);', line_num: 5, source_filepath: 'src/engine.h' )
      get_def = make_defn( 'int get(void) { return 1; }' )
      get     = Partials.manufacture_function_definition(
        name: 'get', signature: 'int get(void)', code_block: 'int get(void) { return 1; }', source_filepath: 'src/engine.c', line_num: 9
      )

      @generator.send(:generate_source, buf, [], [get], make_module( tick, get_def ),
                      carry: plan_with( prototypes: [tick] ), filepath: 'build/partials/engine_impl.c')

      expect( buf.string ).not_to include( 'engine_impl.c' )
    end

    it "leaves the line marker alone at the end of the file" do
      tick = make_decl( 'int board_tick(void);', line_num: 5, source_filepath: 'src/engine.h' )

      @generator.send(:generate_source, buf, [], [], make_module( tick ),
                      carry: plan_with( prototypes: [tick] ), filepath: 'build/partials/engine_impl.c')

      expect( buf.string ).not_to include( 'engine_impl.c' )
    end

    it "closes an open wrapper at the end of the file" do
      tick = make_decl( 'int board_tick(void);' )

      @generator.send(:generate_source, buf, [], [], make_module( tick ), carry: plan_with( prototypes: [tick] ))

      expect( buf.string ).to end_with( PartialSourceWriter::REDUNDANT_DECLS_POP )
    end
  end

end
