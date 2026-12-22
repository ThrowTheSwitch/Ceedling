# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# What a Partial carries beyond the functions a test selected, proven with a real compiler.
#
# A module's code relies on more than its own selected functions. It declares functions
# defined elsewhere, and its header defines small static or inline helpers. A Partial
# carries the prototypes and the referenced helpers into its implementation source, after
# every include, so that code compiles and links. Each case below is a shape that failed to
# compile or link before carrying, or a shape carrying must leave alone.
#
# Generation runs through spec/support/integration/partials_generation_integration_helper.rb,
# which plans carrying the way PartialsManager does.

require 'spec_helper'
require 'spec_integration_helper'
require 'partials_generation_integration_helper'
require 'fixtures/c_fixtures'

describe 'What a Partial carries' do

  include_context 'requires gcc'
  before { skip 'directives-only preprocessing is unavailable' unless directives_only_supported? }

  after(:each) { cleanup_partial( @result ) }

  # The harness mocks every function unless told otherwise. A mocked function is never carried,
  # so cases about carrying turn mocking off and a case about mocking says how it mocks.

  let(:engine_api_h) do
    <<~C
      #ifndef ENGINE_API_H
      #define ENGINE_API_H
      inline int engine_get_twice(void) { return 42; }
      #endif
    C
  end

  # ---------------------------------------------------------------------------
  context 'prototypes of functions the module declares but never defines' do
  # ---------------------------------------------------------------------------

    # The C99 inline idiom: a header holds the inline body, and one source file declares the
    # function `extern inline` so its object holds the external definition. Nothing calls the
    # prototype. Its whole job is that definition, which an unoptimized call links against.
    it 'links a call to an inline function whose external definition the module provides' do
      @result = generate_partial(
        module_name: 'engine',
        header: CFixtures.guarded_header( 'ENGINE_H', 'int engine_get(void);' ),
        source: CFixtures.module_source( ['engine.h', 'engine_api.h'], 'extern inline int engine_get_twice(void);', 'int engine_get(void) { return 1; }' ),
        source_includes: ['engine.h', 'engine_api.h'],
        extra: { 'engine_api.h' => engine_api_h },
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).to include( 'extern inline int engine_get_twice(void);' )

      link = link_partial( @result, references: ['engine_get_twice'], flags: '-O0' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end

    # C99 gives the external definition to a file declaring the function `extern` or without
    # `inline`, so a plain prototype does the same job as `extern inline`
    ['extern int engine_get_twice(void);', 'int engine_get_twice(void);'].each do |declaration|
      it "links a call to an inline function the module declares as `#{declaration}`" do
        @result = generate_partial(
          module_name: 'engine',
          header: CFixtures.guarded_header( 'ENGINE_H', 'int engine_get(void);' ),
          source: CFixtures.module_source( ['engine.h', 'engine_api.h'], declaration, 'int engine_get(void) { return 1; }' ),
          source_includes: ['engine.h', 'engine_api.h'],
          extra: { 'engine_api.h' => engine_api_h },
          tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
        )

        expect( @result.impl_c ).to include( declaration )

        link = link_partial( @result, references: ['engine_get_twice'], flags: '-O0' )
        expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
      end
    end

    it 'compiles a call to a function the source declares extern' do
      @result = generate_partial(
        module_name: 'ticker',
        header: CFixtures.guarded_header( 'TICKER_H', 'int ticker_get(void);' ),
        source: CFixtures.module_source( 'ticker.h', 'extern int board_tick(void);', 'int ticker_get(void) { return board_tick() + 1; }' ),
        source_includes: ['ticker.h'], mocks_expose: nil
      )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Its #line names the header line the prototype came from, found in the header's own text
    it 'compiles a call to a function the header declares and another module defines' do
      @result = generate_partial(
        module_name: 'counter',
        header: CFixtures.guarded_header( 'COUNTER_H', 'int counter_get(void);', 'int board_tick(void);' ),
        source: CFixtures.module_source( 'counter.h', 'int counter_get(void) { return board_tick() + 1; }' ),
        source_includes: ['counter.h'], mocks_expose: nil
      )

      expect( @result.impl_c ).to match( /^#line 4 "[^"]*counter\.h"\nint board_tick\(void\);$/ )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'prototypes a later macro renames' do
  # ---------------------------------------------------------------------------

    # A header included after the prototype turns calls into calls of another function. Nothing
    # kept calls the original name, so its prototype stays behind where the macro can't mangle it.
    it 'compiles when a function-like macro defined later shares a prototype\'s name' do
      @result = generate_partial(
        module_name: 'pooled',
        header: CFixtures.guarded_header( 'POOLED_H', 'void *pool_alloc(unsigned n);', 'void *pooled_buf(void);' ),
        source: CFixtures.module_source( ['pooled.h', 'pool_dbg.h'], 'void *pooled_buf(void) { return pool_alloc(4); }' ),
        source_includes: ['pooled.h', 'pool_dbg.h'],
        extra: { 'pool_dbg.h' => CFixtures.guarded_header( 'POOL_DBG_H', 'void *pool_alloc_dbg(unsigned n, int line);', '#define pool_alloc(n) pool_alloc_dbg((n), __LINE__)' ) },
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'functions the test left out' do
  # ---------------------------------------------------------------------------

    # A test subtracts a function to stub it. The selected function calling it links to the stub.
    it 'links a selected call to a subtracted function against the test stub' do
      @result = generate_partial(
        module_name: 'reporter',
        header: CFixtures.guarded_header( 'REPORTER_H', 'int reporter_poll(void);', 'int reporter_report(void);' ),
        source: CFixtures.module_source( 'reporter.h', 'int reporter_poll(void) { return 1; }', 'int reporter_report(void) { return reporter_poll() + 1; }' ),
        source_includes: ['reporter.h'],
        tests_expose: PartializerConfig::PUBLIC, tests_subtract: ['reporter_poll'], mocks_expose: nil
      )

      expect( @result.impl_c ).not_to include( 'return 1; }' )

      link = link_partial( @result, references: ['reporter_report'], stubs: 'int reporter_poll(void) { return 7; }' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'helpers the module header defines' do
  # ---------------------------------------------------------------------------

    it 'compiles a selected call to a static inline helper' do
      @result = generate_partial(
        module_name: 'clamped',
        header: CFixtures.guarded_header( 'CLAMPED_H', 'static inline int clamp(int v) { return v > 9 ? 9 : v; }', 'int clamped_get(int v);' ),
        source: CFixtures.module_source( 'clamped.h', 'int clamped_get(int v) { return clamp(v); }' ),
        source_includes: ['clamped.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).to include( 'static inline int clamp(int v)' )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'leaves out a helper nothing kept calls, so its own calls never have to compile' do
      @result = generate_partial(
        module_name: 'quiet',
        header: CFixtures.guarded_header( 'QUIET_H', 'static void raw_write(void);', 'static inline void log_raw(void) { raw_write(); }', 'int quiet_get(void);' ),
        source: CFixtures.module_source( 'quiet.h', 'static void raw_write(void) { }', 'int quiet_get(void) { return 1; }' ),
        source_includes: ['quiet.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).not_to include( 'log_raw' )

      compile = compile_objects( @result, flags: '-Wall -Werror' )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # The expanded copy shows the call the macro hides
    it 'carries a helper that a macro calls' do
      @result = generate_partial(
        module_name: 'macroed',
        header: CFixtures.guarded_header( 'MACROED_H', '#define CLAMP(x) clamp(x)', 'static inline int clamp(int v) { return v > 9 ? 9 : v; }', 'int macroed_get(int v);' ),
        source: CFixtures.module_source( 'macroed.h', 'int macroed_get(int v) { return CLAMP(v); }' ),
        source_includes: ['macroed.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).to include( 'static inline int clamp(int v)' )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Promotion renames a helper's function-scope static and defines it once in the same file
    it 'links a helper whose function-scope static was promoted' do
      @result = generate_partial(
        module_name: 'ticks',
        header: CFixtures.guarded_header( 'TICKS_H', 'static inline int counter(void) { static int n = 0; return ++n; }', 'int ticks_next(void);' ),
        source: CFixtures.module_source( 'ticks.h', 'int ticks_next(void) { return counter(); }' ),
        source_includes: ['ticks.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      link = link_partial( @result, references: ['ticks_next'] )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end

    # The helper sits after the module's own interface include, where the mocked function is declared
    it 'compiles a helper that calls a function the test mocks' do
      @result = generate_partial(
        module_name: 'noted',
        header: CFixtures.guarded_header( 'NOTED_H', 'void noted_log(int code);', 'static inline void note(int code) { noted_log(code); }', 'int noted_get(int v);' ),
        source: CFixtures.module_source( 'noted.h', 'void noted_log(int code) { (void)code; }', 'int noted_get(int v) { note(v); return v + 1; }' ),
        source_includes: ['noted.h'],
        tests_expose: PartializerConfig::PUBLIC,
        mocks_expose: PartializerConfig::ACCUMULATE, mocks_add: ['noted_log']
      )

      expect( @result.impl_c.index( 'static inline void note' ) ).to be > @result.impl_c.index( 'ceedling_partial_noted_interface.h' )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # A mock-only Partial's interface stands in for its real header wherever another Partial
    # includes it, so that header's helpers, statics and types still reach the other's code
    it "compiles a module using a mocked header-only module's helper, table and types" do
      dir    = shared_partials_dir
      header = <<~C
        #ifndef SENSOR_INTERFACE_H
        #define SENSOR_INTERFACE_H
        #define SENSOR_SCALE 2
        typedef struct { int raw; } sensor_reading_t;
        static const int sensor_table[] = { 1, 2 };
        static inline int sensor_twice(int x) { return SENSOR_SCALE * x; }
        static sensor_reading_t sensor_inf_read(void);
        #endif
      C

      mock = generate_partial(
        module_name: 'sensor_interface', header: header, source: nil, tests_expose: nil,
        mocks_expose: PartializerConfig::PRIVATE, mocks_subtract: ['sensor_twice'], dir: dir
      )

      expect( mock.extras_h ).to include( 'static const int sensor_table[] = { 1, 2 };' )
      expect( mock.extras_h ).to include( 'static inline int sensor_twice(int x)' )
      expect( mock.interface_h ).to include( 'sensor_reading_t sensor_inf_read(void);' )

      @result = generate_partial(
        module_name: 'sensor_manager',
        header: CFixtures.guarded_header( 'SENSOR_MANAGER_H', 'int sensor_get(void);' ),
        source: CFixtures.module_source( ['sensor_manager.h', 'sensor_interface.h'],
                                         'int sensor_get(void) { sensor_reading_t r = sensor_inf_read(); return sensor_twice(r.raw) * sensor_table[0]; }' ),
        source_includes: ['sensor_manager.h', 'sensor_interface.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil,
        partials: other_partial( 'sensor_interface', mocked: true ), dir: dir
      )

      compile = compile_objects( @result, flags: '-Wall -Werror' )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # A call through a member that shares a helper's name is not a use of the helper. Carrying
    # the helper anyway leaves an unused static function, which -Wall -Werror rejects.
    it 'carries no helper that only a member access names' do
      @result = generate_partial(
        module_name: 'buffers',
        header: CFixtures.guarded_header( 'BUFFERS_H', 'typedef struct buf { int len; int (*size)(const struct buf *b); } buf_t;',
                                          'static int size(const buf_t *b) { return b->len; }', 'int buffers_get(const buf_t *b);' ),
        source: CFixtures.module_source( 'buffers.h', 'int buffers_get(const buf_t *b) { return b->size(b); }' ),
        source_includes: ['buffers.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).not_to include( 'static int size' )

      compile = compile_objects( @result, flags: '-Wall -Werror' )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Passing a helper by name uses it as surely as calling it
    it 'compiles a helper a selected body passes as a callback' do
      @result = generate_partial(
        module_name: 'ticker',
        header: CFixtures.guarded_header( 'TICKER_H', 'typedef int (*ticker_cb_t)(int);', 'static inline int doubled(int v) { return v * 2; }',
                                          'void ticker_register(ticker_cb_t cb);', 'void ticker_init(void);' ),
        source: CFixtures.module_source( 'ticker.h', 'void ticker_init(void) { ticker_register(doubled); }' ),
        source_includes: ['ticker.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).to include( 'static inline int doubled(int v)' )

      compile = compile_objects( @result, flags: '-Wall -Werror' )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # A plain inline helper gets its external definition from the source's extern inline prototype
    it 'links a plain inline helper through its extern inline prototype' do
      @result = generate_partial(
        module_name: 'twicer',
        header: CFixtures.guarded_header( 'TWICER_H', 'int twicer_base(void);', 'inline int twicer_twice(void) { return 2 * twicer_base(); }', 'int twicer_get(void);' ),
        source: CFixtures.module_source( 'twicer.h', 'extern inline int twicer_twice(void);', 'int twicer_base(void) { return 21; }', 'int twicer_get(void) { return twicer_twice(); }' ),
        source_includes: ['twicer.h'],
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      link = link_partial( @result, references: ['twicer_get'], flags: '-O0' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'a module header without an include guard' do
  # ---------------------------------------------------------------------------

    # Another header pulls the real module header in, helpers and all. A carried copy would collide.
    it 'carries no helper, so the real header\'s copy compiles alone' do
      @result = generate_partial(
        module_name: 'onceful',
        header: "#pragma once\nstatic inline int clamp(int v) { return v > 9 ? 9 : v; }\nint onceful_get(int v);\n",
        source: CFixtures.module_source( ['onceful.h', 'onceful_cfg.h'], 'int onceful_get(int v) { return clamp(v) + ONCEFUL_BIAS; }' ),
        source_includes: ['onceful.h', 'onceful_cfg.h'],
        extra: { 'onceful_cfg.h' => CFixtures.guarded_header( 'ONCEFUL_CFG_H', '#include "onceful.h"', '#define ONCEFUL_BIAS 0' ) },
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: nil
      )

      expect( @result.impl_c ).not_to include( 'static inline int clamp' )
      expect( @result.carry.skipped.map( &:item ) ).to eq( ['clamp'] )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'prototypes a header already declared' do
  # ---------------------------------------------------------------------------

    def generate_repeats(suppress:)
      generate_partial(
        module_name: 'repeats',
        header: CFixtures.guarded_header( 'REPEATS_H', 'int board_tick(void);', 'int repeats_get(void);' ),
        source: CFixtures.module_source( ['repeats.h', 'repeats_board.h'], 'extern int board_tick(void);', 'int repeats_get(void) { return board_tick(); }' ),
        source_includes: ['repeats.h', 'repeats_board.h'],
        extra: { 'repeats_board.h' => CFixtures.guarded_header( 'REPEATS_BOARD_H', 'int board_tick(void);' ) },
        suppress_redundant_decls: suppress, mocks_expose: nil
      )
    end

    it 'compiles under -Wredundant-decls -Werror with the redundant declarations suppressed' do
      @result = generate_repeats( suppress: true )

      compile = compile_objects( @result, flags: '-Wredundant-decls -Werror' )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'writes the prototypes bare when suppression is off' do
      @result = generate_repeats( suppress: false )

      expect( @result.impl_c ).to include( 'extern int board_tick(void);' )
      expect( @result.impl_c ).not_to include( '#pragma' )
    end

    # Clang accepts -Wredundant-decls but never reports it, so only GCC shows what the pragmas quiet
    it 'fails under -Wredundant-decls -Werror with suppression off' do
      skip 'only GCC reports -Wredundant-decls' unless partials_compiler_gcc?

      @result = generate_repeats( suppress: false )

      compile = compile_objects( @result, flags: '-Wredundant-decls -Werror' )
      expect( compile.ok ).to be(false)
      expect( compile.stderr ).to include( 'redundant redeclaration' )
    end
  end

  # ---------------------------------------------------------------------------
  context 'a selected function that never returns' do
  # ---------------------------------------------------------------------------

    # A caller ending in a call to it needs to know it never returns, or -Wreturn-type objects
    it 'keeps _Noreturn, so its callers compile under -Wall -Werror' do
      @result = generate_partial(
        module_name: 'parser',
        header: CFixtures.guarded_header( 'PARSER_H', 'int parser_parse(int x);' ),
        source: CFixtures.module_source( 'parser.h', 'static _Noreturn void fatal(void) { for (;;) {} }', 'int parser_parse(int x) { if (x >= 0) return x; fatal(); }' ),
        source_includes: ['parser.h'], mocks_expose: nil
      )

      expect( @result.impl_c ).to include( '_Noreturn void fatal(void)' )

      compile = compile_objects( @result, flags: '-Wall -Werror' )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'variables' do
  # ---------------------------------------------------------------------------

    let(:tally_h) { CFixtures.guarded_header( 'TALLY_H', 'extern int board_count;', 'int tally_get(void);' ) }
    let(:tally_c) { CFixtures.module_source( 'tally.h', 'int tally_get(void) { return board_count + 1; }' ) }

    # The weak definition gives way, even where common symbols are off and two definitions collide
    it 'links a real definition of an extern variable over the weak one' do
      @result = generate_partial(
        module_name: 'tally', header: tally_h, source: tally_c, source_includes: ['tally.h'], mocks_expose: nil
      )

      expect( @result.impl_c ).to include( '__attribute__((weak)) int board_count;' )

      link = link_partial( @result, references: ['tally_get'], stubs: 'int board_count = 41;', flags: '-fno-common' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end

    # The weak definition stands in when the defining module isn't part of the test
    it 'links an extern variable nothing else defines' do
      @result = generate_partial(
        module_name: 'tally', header: tally_h, source: tally_c, source_includes: ['tally.h'], mocks_expose: nil
      )

      link = link_partial( @result, references: ['tally_get'], flags: '-fno-common' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end

    it 'leaves the definition to the test when told to' do
      @result = generate_partial(
        module_name: 'tally', header: tally_h, source: tally_c, source_includes: ['tally.h'],
        mocks_expose: nil, extern_variables: :test
      )

      expect( @result.impl_c ).not_to include( 'int board_count' )

      link = link_partial( @result, references: ['tally_get'], stubs: 'int board_count = 41;', flags: '-fno-common' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end

    # The implementation header declares the variable from its definition, size included
    it 'keeps an array\'s size for a test\'s sizeof' do
      @result = generate_partial(
        module_name: 'table',
        header: CFixtures.guarded_header( 'TABLE_H', 'extern const int lut[];', 'int table_get(int i);' ),
        source: CFixtures.module_source( 'table.h', 'const int lut[4] = { 1, 2, 3, 4 };', 'int table_get(int i) { return lut[i]; }' ),
        source_includes: ['table.h'], mocks_expose: nil
      )

      link = link_partial( @result, references: ['table_get'], stubs: 'unsigned lut_size(void) { return sizeof(lut); }' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end

    # No definition of a type the module never completes can compile, so the defining module supplies it
    it 'writes no definition of an extern variable of an opaque struct' do
      @result = generate_partial(
        module_name: 'handle',
        header: CFixtures.guarded_header( 'HANDLE_H', 'struct handle_s;', 'extern struct handle_s the_handle;', 'struct handle_s *handle_get(void);' ),
        source: CFixtures.module_source( 'handle.h', 'struct handle_s *handle_get(void) { return &the_handle; }' ),
        source_includes: ['handle.h'], mocks_expose: nil
      )

      expect( @result.impl_c ).not_to include( 'struct handle_s the_handle;' )

      link = link_partial( @result, references: ['handle_get'], stubs: 'struct handle_s { int id; }; struct handle_s the_handle;' )
      expect( link.ok ).to be(true), "expected a clean link, got: #{link.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'under fallback preprocessing' do
  # ---------------------------------------------------------------------------

    # Fallback keeps one branch of a conditional it can't evaluate, so a prototype arrives once
    it 'carries a prototype from a conditional header' do
      @result = generate_partial(
        module_name: 'branchy',
        header: "#ifndef BRANCHY_H\n#define BRANCHY_H\n#if BOARD_REV > 2\nint board_tick(int);\n#else\nlong board_tick(int);\n#endif\nint branchy_get(void);\n#endif\n",
        source: CFixtures.module_source( 'branchy.h', 'int branchy_get(void) { return (int)board_tick(1); }' ),
        source_includes: ['branchy.h'], mode: :fallback, mocks_expose: nil
      )

      expect( @result.carry.prototypes.size ).to eq( 1 )

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'an inline function the module only declares, under a private mock' do
  # ---------------------------------------------------------------------------

    # Its body lives in a header the module includes, so a mock could never replace it
    it 'keeps it out of the mock and carries its prototype instead' do
      @result = generate_partial(
        module_name: 'mocked',
        header: CFixtures.guarded_header( 'MOCKED_H', 'int mocked_get(void);' ),
        source: CFixtures.module_source( ['mocked.h', 'engine_api.h'], 'extern inline int engine_get_twice(void);', 'static int mocked_base(void) { return 41; }', 'int mocked_get(void) { return mocked_base() + 1; }' ),
        source_includes: ['mocked.h', 'engine_api.h'],
        extra: { 'engine_api.h' => engine_api_h },
        tests_expose: PartializerConfig::PUBLIC, mocks_expose: PartializerConfig::PRIVATE
      )

      expect( @result.interface_h ).not_to include( 'engine_get_twice' )
      expect( @result.interface_h ).to include( 'int mocked_base(void);' )
      expect( @result.impl_c ).to include( 'extern inline int engine_get_twice(void);' )
    end
  end
end
