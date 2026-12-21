# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# How a Partial's generated headers compose, and whether a compiler accepts them.
#
# Every example here states the behavior Ceedling should have. Several fail against the
# current implementation, which is the point: issue #1319 reports that the generated types
# header is not self-contained, and issue #1293 reports that it must nonetheless appear
# early. The two requirements conflict, and the failures below mark exactly where.
#
# Generation runs through the helpers in
# spec/support/integration/partials_generation_integration_helper.rb rather than a
# `ceedling test:` build. See that file for why, and for what is real versus doubled.
#
# A case states its own include lists because includes reach the partializer from the
# preprocessor stage rather than from the extractor. Varying that order is how the
# ordering question becomes testable.
#
# Every case's C is preprocessed before extraction, the way the real pipeline does it. That
# rules whole classes of suspicion out: conditional compilation is already resolved by real
# GCC, comments are gone, and a module's file holds only its own lines. What remains is what
# survives that treatment -- which is the only thing worth asserting about.

require 'spec_helper'
require 'spec_integration_helper'
require 'partials_generation_integration_helper'
require 'fixtures/c_fixtures'

describe 'Partial header composition' do

  # Compiling is the whole point, so a missing compiler must not read as a pass. These cases
  # also assume accurate preprocessing: fallback resolves strictly less, and what it cannot
  # resolve is the fallback spec's subject rather than a failure here.
  include_context 'requires gcc'
  before { skip 'directives-only preprocessing is unavailable' unless directives_only_supported? }

  after(:each) { cleanup_partial( @result ) }

  # A header declaring a type Ceedling knows nothing about. Standing in for the
  # reporters' common.h and Types.h.
  FOUNDATION_H = <<~C
    #ifndef FOUNDATION_H
    #define FOUNDATION_H
    typedef signed short S16;
    typedef unsigned char U8;
    typedef struct { int id; } Event_t;
    #endif
  C

  # ---------------------------------------------------------------------------
  context 'a types header that references types from elsewhere' do
  # ---------------------------------------------------------------------------

    # Issue #1319, first reporter. Types live in the module header and reference types
    # from a header the module header includes. The source includes that header again,
    # after the module's own header.
    it 'compiles when the module header is included before its dependency' do
      @result = generate_partial(
        module_name: 'lm75b',
        header: <<~C,
          #ifndef LM75B_H
          #define LM75B_H
          #include "foundation.h"
          typedef struct {
              S16 os_over_temperature_deci_c;
              U8  pin_state;
          } lm75b_config_t;
          void lm75b_init(void);
          #endif
        C
        source: CFixtures.module_source( ['<string.h>', 'lm75b.h', 'foundation.h'] ),
        header_includes: ['foundation.h'],
        source_includes: ['<string.h>', 'lm75b.h', 'foundation.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Issue #1319, second reporter. The type lives in the source file instead, and
    # references a type from a header that source includes.
    it 'compiles when the type is declared in the source file' do
      @result = generate_partial(
        module_name: 'eventqueue',
        header: CFixtures.guarded_header( 'EVENTQUEUE_H', 'void eventqueue_push(void);' ),
        source: <<~C,
          #include "eventqueue.h"
          #include "foundation.h"
          typedef struct {
              Event_t test_event;
          } MyStruct_t;
        C
        source_includes: ['eventqueue.h', 'foundation.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # The order that happens to work today, kept so a fix is not mistaken for having
    # changed this case.
    it 'compiles when the dependency is included before the module header' do
      @result = generate_partial(
        module_name: 'lm75b',
        header: CFixtures.guarded_header( 'LM75B_H', 'typedef struct { S16 temp; } lm75b_t;' ),
        source: CFixtures.module_source( ['foundation.h', 'lm75b.h'] ),
        source_includes: ['foundation.h', 'lm75b.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # The property underneath both reports. A header that cannot be compiled on its own
    # is a liability wherever it is placed.
    it 'is self-contained, compiling with nothing included before it' do
      @result = generate_partial(
        module_name: 'lm75b',
        header: CFixtures.guarded_header( 'LM75B_H', 'typedef struct { S16 temp; } lm75b_t;' ),
        source: CFixtures.module_source( ['foundation.h', 'lm75b.h'] ),
        source_includes: ['foundation.h', 'lm75b.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      compile = compile_types_header_alone( @result )
      expect( compile.ok ).to be(true), "expected the types header to stand alone, got: #{compile.first_error}"
    end

    it 'carries the includes its own types depend on' do
      @result = generate_partial(
        module_name: 'lm75b',
        header: CFixtures.guarded_header( 'LM75B_H', 'typedef struct { S16 temp; } lm75b_t;' ),
        source: CFixtures.module_source( ['foundation.h', 'lm75b.h'] ),
        source_includes: ['foundation.h', 'lm75b.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      expect( @result.types_h_includes.join( "\n" ) ).to include('foundation.h')
    end
  end

  # ---------------------------------------------------------------------------
  context 'a types header alongside transitive re-inclusion' do
  # ---------------------------------------------------------------------------

    # Issue #1293. A later header reaches the real module header, which would declare the
    # same type a second time. The generated header's guard-spoofing #define has to land
    # first for that to be suppressed.
    it 'compiles when a later header transitively re-includes the real module header' do
      @result = generate_partial(
        module_name: 'alertmanager',
        header: <<~C,
          #ifndef ALERTMANAGER_H
          #define ALERTMANAGER_H
          typedef struct { int severity; } AlertEntry_t;
          #endif
        C
        source: CFixtures.module_source( ['alertmanager.h', 'facade.h'] ),
        source_includes: ['alertmanager.h', 'facade.h'],
        extra: {
          'facade.h' => CFixtures.guarded_header( 'FACADE_H', '#include "alertmanager.h"' )
        }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'emits the guard-spoofing define before anything it must suppress' do
      @result = generate_partial(
        module_name: 'alertmanager',
        header: CFixtures.guarded_header( 'ALERTMANAGER_H', 'typedef struct { int severity; } AlertEntry_t;' ),
        source: CFixtures.module_source( ['alertmanager.h', 'facade.h'] ),
        source_includes: ['alertmanager.h', 'facade.h'],
        extra: { 'facade.h' => CFixtures.guarded_header( 'FACADE_H', '#include "alertmanager.h"' ) }
      )

      body = @result.types_h.to_s
      spoof = body.index( '#define ALERTMANAGER_H' )
      first_include = body.index( '#include' )

      expect( spoof ).not_to be_nil, 'no guard-spoofing define was emitted at all'
      expect( spoof ).to be < (first_include || body.length)
    end

    # Both requirements at once, which is the case neither issue covers alone. The
    # module's types need a foreign header, and a later header re-includes the real
    # module header.
    it 'compiles when it must be both self-contained and early' do
      @result = generate_partial(
        module_name: 'alertmanager',
        header: <<~C,
          #ifndef ALERTMANAGER_H
          #define ALERTMANAGER_H
          #include "foundation.h"
          typedef struct { S16 level; } AlertEntry_t;
          #endif
        C
        source: CFixtures.module_source( ['alertmanager.h', 'facade.h', 'foundation.h'] ),
        header_includes: ['foundation.h'],
        source_includes: ['alertmanager.h', 'facade.h', 'foundation.h'],
        extra: {
          'foundation.h' => FOUNDATION_H,
          'facade.h' => CFixtures.guarded_header( 'FACADE_H', '#include "alertmanager.h"' )
        }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'macros the types depend on' do
  # ---------------------------------------------------------------------------

    it 'resolves an array size macro defined in the module header' do
      @result = generate_partial(
        module_name: 'queue',
        header: <<~C,
          #ifndef QUEUE_H
          #define QUEUE_H
          #define QUEUE_CAPACITY (16u)
          typedef struct { int slots[QUEUE_CAPACITY]; } queue_t;
          #endif
        C
        source: CFixtures.module_source( 'queue.h' ),
        source_includes: ['queue.h']
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Preprocessing preserves macro directives rather than expanding invocations, and keeps
    # only the lines belonging to the module. A macro defined in another header therefore
    # survives as an unexpanded name with its #define left behind, which is the same shape
    # as #1319 with a macro in the place of a type.
    it 'resolves an array size macro defined in another header' do
      @result = generate_partial(
        module_name: 'ring',
        header: <<~C,
          #ifndef RING_H
          #define RING_H
          #include "limits_cfg.h"
          typedef struct { int slot[RING_DEPTH]; } ring_t;
          #endif
        C
        source: CFixtures.module_source( 'ring.h' ),
        header_includes: ['limits_cfg.h'],
        source_includes: ['ring.h'],
        extra: { 'limits_cfg.h' => CFixtures.guarded_header( 'LIMITS_CFG_H', '#define RING_DEPTH 8' ) }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # The same gap reached through the module's own header rather than the source, which is
    # where a self-contained module header puts its dependency.
    it 'resolves a type named by a header the module header includes' do
      @result = generate_partial(
        module_name: 'stage',
        header: <<~C,
          #ifndef STAGE_H
          #define STAGE_H
          #include "modes.h"
          typedef struct { stage_mode_t mode; } stage_t;
          #endif
        C
        source: CFixtures.module_source( 'stage.h' ),
        header_includes: ['modes.h'],
        source_includes: ['stage.h'],
        extra: { 'modes.h' => CFixtures.guarded_header( 'MODES_H', 'typedef enum { IDLE, RUN } stage_mode_t;' ) }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'shapes that already work' do
  # ---------------------------------------------------------------------------

    it 'writes no types header for a module defining no types' do
      @result = generate_partial(
        module_name: 'plain',
        header: CFixtures.guarded_header( 'PLAIN_H', 'void plain_go(void);' ),
        source: CFixtures.module_source( 'plain.h', 'static int helper(void) { return 1; }' ),
        source_includes: ['plain.h']
      )

      expect( @result.types_h ).to be_nil
    end

    it 'compiles a type that depends on nothing outside the module' do
      @result = generate_partial(
        module_name: 'standalone',
        header: CFixtures.guarded_header( 'STANDALONE_H', 'typedef struct { int a; } standalone_t;' ),
        source: CFixtures.module_source( 'standalone.h' ),
        source_includes: ['standalone.h']
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'compiles a non-typedef aggregate definition' do
      @result = generate_partial(
        module_name: 'tagged',
        header: CFixtures.guarded_header( 'TAGGED_H', 'struct tagged { int a; };' ),
        source: CFixtures.module_source( 'tagged.h' ),
        source_includes: ['tagged.h']
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'replaces the module header rather than leaving both' do
      @result = generate_partial(
        module_name: 'widget',
        header: CFixtures.guarded_header( 'WIDGET_H', 'typedef struct { int a; } widget_t;' ),
        source: CFixtures.module_source( ['base.h', 'widget.h'] ),
        source_includes: ['base.h', 'widget.h'],
        extra: { 'base.h' => CFixtures.guarded_header( 'BASE_H' ) }
      )

      expect( @result.impl_h_includes.join( "\n" ) ).not_to include('"widget.h"')
      expect( @result.impl_h_index( 'ceedling_partial_widget_types.h' ) ).not_to be_nil
    end

    # Preprocessing settles a conditional before extraction sees anything, so only the
    # selected arm reaches the types header. Kept so that stays true.
    it 'carries only the selected arm of a conditionally defined type' do
      @result = generate_partial(
        module_name: 'cond',
        header: "#ifndef COND_H\n#define COND_H\n#if USE_WIDE\ntypedef unsigned long counter_t;\n#else\ntypedef unsigned char counter_t;\n#endif\n#endif\n",
        source: CFixtures.module_source( 'cond.h', 'static counter_t count;' ),
        source_includes: ['cond.h']
      )

      expect( @result.types_h.to_s ).to include('typedef unsigned char counter_t;')
      expect( @result.types_h.to_s ).not_to include('unsigned long')
    end

    # An aggregate carrying a declarator defines its type once, in the types header. The extern
    # and the definition both name it, since C treats two anonymous structs as unrelated types.
    it 'keeps one type for an aggregate defined inline on a variable' do
      @result = generate_partial(
        module_name: 'slotted',
        header: CFixtures.guarded_header( 'SLOTTED_H' ),
        source: CFixtures.module_source( 'slotted.h', 'static struct { int depth; } slot;' ),
        source_includes: ['slotted.h']
      )

      compile = compile_partial( @result, prelude: "#include \"ceedling_partial_slotted_impl.c\"\n" )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # A tag-only forward declaration is a type statement. Read as a variable, it would become
    # `extern struct node;`, an empty declaration with a storage class, which is a diagnostic in
    # its own right and an error under -Werror.
    it 'preserves a forward declaration as a forward declaration' do
      @result = generate_partial(
        module_name: 'fwd',
        header: CFixtures.guarded_header( 'FWD_H', 'struct node;', 'typedef struct node* node_ref_t;' ),
        source: CFixtures.module_source( 'fwd.h', 'struct node { int value; };', 'static node_ref_t head;' ),
        source_includes: ['fwd.h']
      )

      expect( @result.impl_h.to_s ).not_to include('extern struct node;')
    end
  end

  # ---------------------------------------------------------------------------
  context 'the mockable interface header' do
  # ---------------------------------------------------------------------------

    # CMock mocks the generated interface header in place of the real module header, so that
    # file carries the same extracted types the implementation header does. A module tested
    # and mocked in one test file puts both in a single translation unit, which is the whole
    # reason the types live in a third file.

    it 'carries the types header at the module header-s own list position' do
      @result = generate_partial(
        module_name: 'valve',
        header: CFixtures.guarded_header( 'VALVE_H', 'typedef struct { int port; } valve_t;' ),
        source: CFixtures.module_source( ['base.h', 'valve.h', 'trailer.h'] ),
        source_includes: ['base.h', 'valve.h', 'trailer.h'],
        extra: {
          'base.h' => CFixtures.guarded_header( 'BASE_H' ),
          'trailer.h' => CFixtures.guarded_header( 'TRAILER_H' )
        }
      )

      expect( @result.interface_h_index( 'base.h' ) ).to eq(0)
      expect( @result.interface_h_index( 'ceedling_partial_valve_types.h' ) ).to eq(1)
      expect( @result.interface_h_index( 'trailer.h' ) ).to eq(2)
    end

    it 'omits the module-s own header' do
      @result = generate_partial(
        module_name: 'valve',
        header: CFixtures.guarded_header( 'VALVE_H', 'typedef struct { int port; } valve_t;' ),
        source: CFixtures.module_source( 'valve.h' ),
        source_includes: ['valve.h']
      )

      expect( @result.interface_h_includes.join( "\n" ) ).not_to include('"valve.h"')
    end

    # The interface header declares; it must not define. A type definition reaching it would
    # be the second copy in the translation unit the implementation header already serves.
    it 'declares functions without restating the extracted types' do
      @result = generate_partial(
        module_name: 'valve',
        header: <<~C,
          #ifndef VALVE_H
          #define VALVE_H
          typedef struct { int port; } valve_t;
          void valve_open(valve_t* v);
          #endif
        C
        source: CFixtures.module_source( 'valve.h', 'void valve_open(valve_t* v) { (void)v; }' ),
        source_includes: ['valve.h']
      )

      expect( @result.interface_h ).to include('void valve_open(valve_t* v);')
      expect( @result.type_names( :interface_h ) ).not_to include('valve_t')
      expect( @result.type_names( :types_h ) ).to include('valve_t')
    end

    # A header-only module has no source to place its header, so its types header has no
    # position to take. It still has to come ahead of the prototypes that use its types.
    it 'compiles for a header-only module whose prototypes use its own types' do
      @result = generate_partial(
        module_name: 'gpio', source: nil, tests_expose: nil, mocks_expose: PartializerConfig::PUBLIC,
        header: <<~C,
          #ifndef GPIO_H
          #define GPIO_H
          #include <stdint.h>
          typedef enum { GPIO_IN, GPIO_OUT } gpio_dir_t;
          void gpio_set(uint32_t pin, gpio_dir_t dir);
          #endif
        C
        header_includes: ['<stdint.h>']
      )

      compile = compile_interface( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'compiles for a module whose source never includes its own header' do
      @result = generate_partial(
        module_name: 'valve', tests_expose: nil, mocks_expose: PartializerConfig::PUBLIC,
        header: CFixtures.guarded_header( 'VALVE_H', 'typedef struct { int port; } valve_t;', 'void valve_open(valve_t* v);' ),
        source: CFixtures.module_source( 'base.h', 'int valve_count(void) { return 0; }' ),
        source_includes: ['base.h'],
        extra: { 'base.h' => CFixtures.guarded_header( 'BASE_H' ) }
      )

      compile = compile_interface( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

  end

  # ---------------------------------------------------------------------------
  context 'names that resemble other names' do
  # ---------------------------------------------------------------------------

    # Matching a module to an include, or a guard to a macro, means comparing names. GH #1266
    # was exactly this going wrong: a macro whose name merely contained the include guard as a
    # substring was wrongly rejected. These cases hold the line on each comparison that
    # Partial generation performs.

    it 'replaces only the module-s own header, not a header whose name extends it' do
      @result = generate_partial(
        module_name: 'foo',
        header: CFixtures.guarded_header( 'FOO_H', 'typedef int foo_t;' ),
        source: CFixtures.module_source( ['foobar.h', 'foo.h', 'myfoo.h'] ),
        source_includes: ['foobar.h', 'foo.h', 'myfoo.h'],
        extra: {
          'foobar.h' => CFixtures.guarded_header( 'FOOBAR_H' ),
          'myfoo.h' => CFixtures.guarded_header( 'MYFOO_H' )
        }
      )

      includes = @result.impl_h_includes.join( "\n" )
      expect( includes ).to include('"foobar.h"')
      expect( includes ).to include('"myfoo.h"')
      expect( includes ).not_to include('"foo.h"')
      expect( @result.impl_h_index( 'ceedling_partial_foo_types.h' ) ).to eq(1)
    end

    it 'drops another partialized module without touching a near-named header' do
      @result = generate_partial(
        module_name: 'foo',
        header: CFixtures.guarded_header( 'FOO_H', 'typedef int foo_t;' ),
        source: CFixtures.module_source( ['foo.h', 'bar.h', 'barn.h'] ),
        source_includes: ['foo.h', 'bar.h', 'barn.h'],
        partials: other_partial( 'bar' ),
        extra: {
          'bar.h' => CFixtures.guarded_header( 'BAR_H' ),
          'barn.h' => CFixtures.guarded_header( 'BARN_H' )
        }
      )

      includes = @result.impl_h_includes.join( "\n" )
      expect( includes ).not_to include('"bar.h"')
      expect( includes ).to include('"barn.h"')
    end

    it 'carries a macro whose name extends the include guard' do
      @result = generate_partial(
        module_name: 'gated',
        header: <<~C,
          #ifndef GATED_H
          #define GATED_H
          #define GATED_H_LIMIT 8
          typedef struct { int slots[GATED_H_LIMIT]; } gated_t;
          #endif
        C
        source: CFixtures.module_source( 'gated.h' ),
        source_includes: ['gated.h']
      )

      expect( @result.defines( :types_h ) ).to include('GATED_H_LIMIT')

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    it 'keeps two types whose names share a prefix' do
      @result = generate_partial(
        module_name: 'kin',
        header: <<~C,
          #ifndef KIN_H
          #define KIN_H
          typedef int kin_t;
          typedef struct { kin_t id; } kin_type_t;
          typedef struct { kin_type_t inner; } kin_type_wrapper_t;
          #endif
        C
        source: CFixtures.module_source( 'kin.h' ),
        source_includes: ['kin.h']
      )

      expect( @result.type_names( :types_h ) ).to include('kin_t', 'kin_type_t', 'kin_type_wrapper_t')

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end

  # ---------------------------------------------------------------------------
  context 'a system header among the includes' do
  # ---------------------------------------------------------------------------

    # The first reporter's list opens with <string.h>, and the types header landed
    # immediately after it. Kept as its own case because a system header is the one
    # include that can never supply a project type.
    it 'compiles with a system header ahead of the module header' do
      @result = generate_partial(
        module_name: 'lm75b',
        header: CFixtures.guarded_header( 'LM75B_H', '#include "foundation.h"', 'typedef struct { U8 pin; } lm75b_t;' ),
        source: CFixtures.module_source( ['<string.h>', 'lm75b.h', 'foundation.h'] ),
        header_includes: ['foundation.h'],
        source_includes: ['<string.h>', 'lm75b.h', 'foundation.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Issue #1352. The module header's <stdint.h> returns at the header's line 3, the same
    # number as the source's second #define.
    it 'keeps adjacent source macros apart when a header line number matches' do
      @result = generate_partial(
        module_name: 'repro',
        header: CFixtures.guarded_header( 'REPRO_H', '#include <stdint.h>', 'uint32_t repro_sum(void);' ),
        source: CFixtures.module_source( 'repro.h', '#define REPRO_FIRST (1U)', '#define REPRO_SECOND (2U)' ),
        header_includes: ['<stdint.h>'],
        source_includes: ['repro.h']
      )

      expect( @result.defines( :impl_h ) ).to include('REPRO_FIRST', 'REPRO_SECOND')
      expect( @result.impl_h.lines.grep(/#\s*define.*#\s*define/) ).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  context 'what reconstitution leaves for extraction to read' do
  # ---------------------------------------------------------------------------

    # The reason an extracted type can name something no generated file declares. Preprocessing
    # follows every include, then keeps only the lines belonging to the module's own file, so a
    # type arriving from a dependency is discarded while a type *referring* to one survives. Every
    # other case in this file is a consequence of that, and nothing else asserts it directly.
    it 'keeps the module-s own lines and discards what its headers declared' do
      @result = generate_partial(
        module_name: 'lm75b',
        header: CFixtures.guarded_header( 'LM75B_H', '#include "foundation.h"', 'typedef struct { S16 temp; } lm75b_t;' ),
        source: CFixtures.module_source( 'lm75b.h' ),
        header_includes: ['foundation.h'],
        source_includes: ['lm75b.h'],
        extra: { 'foundation.h' => FOUNDATION_H }
      )

      # The module's own type survives, naming a type it no longer carries the definition of.
      expect( @result.pp_header ).to include('typedef struct { S16 temp; } lm75b_t;')
      expect( @result.pp_header ).not_to include('typedef signed short S16;')

      # The source file holds nothing of the header it included.
      expect( @result.pp_source ).not_to include('lm75b_t')
    end
  end

  # ---------------------------------------------------------------------------
  context 'the deliberate guard-spoof' do
  # ---------------------------------------------------------------------------

    # Today the spoof is an accident: the real header's own #define happens to precede the
    # first type definition and is carried along with the other macros. Nothing guarantees it
    # appears, and nothing guarantees it lands before a carried include. Both have to be
    # deliberate once the types header carries includes of its own, because a carried header
    # can transitively reach the real module header -- #1293, one level down.

    it 'emits the real header-s guard on purpose' do
      @result = generate_partial( **spoofed_module )

      expect( @result.defines( :types_h ) ).to include('SPOOFED_H')
    end

    it 'emits the spoof ahead of every carried include' do
      @result = generate_partial( **spoofed_module )

      spoof = @result.define_index( :types_h, 'SPOOFED_H' )
      first_include = @result.line_index( :types_h, /^\s*#include/ )

      expect( spoof ).not_to be_nil
      expect( first_include ).not_to be_nil
      expect( spoof ).to be < first_include
    end

    # A module defining no types gets no types header, so the spoof has nowhere to ride. The
    # implementation and interface headers have to carry it themselves, or suppression depends
    # on a module happening to declare a type.
    it 'emits the spoof even when the module defines no types' do
      @result = generate_partial(
        module_name: 'plainly',
        header: CFixtures.guarded_header( 'PLAINLY_H', 'void plainly_go(void);' ),
        source: CFixtures.module_source( 'plainly.h', 'void plainly_go(void) {}' ),
        source_includes: ['plainly.h']
      )

      expect( @result.types_h ).to be_nil
      expect( @result.defines( :impl_h ) ).to include('PLAINLY_H')
      expect( @result.defines( :interface_h ) ).to include('PLAINLY_H')
    end

    # Fallback preprocessing deliberately excludes the include guard from the macros it
    # recovers, so the carried spoof is absent there entirely. Reading the guard from the
    # original header rather than from a carried macro is what closes that gap.
    it 'emits the spoof under fallback preprocessing too' do
      @result = generate_partial( mode: :fallback, **spoofed_module )

      expect( @result.defines( :types_h ) ).to include('SPOOFED_H')
    end
  end

  # ---------------------------------------------------------------------------
  context 'a types header carrying its own dependencies' do
  # ---------------------------------------------------------------------------

    it 'carries a dependency the module header reaches' do
      @result = generate_partial(
        module_name: 'ring',
        header: CFixtures.guarded_header( 'RING_H', '#include "limits_cfg.h"', 'typedef struct { int slot[RING_DEPTH]; } ring_t;' ),
        source: CFixtures.module_source( 'ring.h' ),
        header_includes: ['limits_cfg.h'],
        source_includes: ['ring.h'],
        extra: { 'limits_cfg.h' => CFixtures.guarded_header( 'LIMITS_CFG_H', '#define RING_DEPTH 8' ) }
      )

      expect( @result.types_h_includes.join( "\n" ) ).to include('limits_cfg.h')
    end

    # The types header replaces the module's own header, so carrying that header back in would
    # defeat the spoof the same file emits.
    it 'never carries the module-s own header' do
      @result = generate_partial( **spoofed_module )

      expect( @result.types_h_includes.join( "\n" ) ).not_to include('"spoofed.h"')
    end

    # A dependency that is itself partialized and mocked must arrive as that module's generated
    # interface header, which carries its types. Pulling in the real header instead would put
    # the very content the other Partial replaced back into the translation unit.
    it 'redirects a mocked partialized dependency to its interface header' do
      @result = generate_partial(
        module_name: 'host',
        header: CFixtures.guarded_header( 'HOST_H', '#include "guest.h"', 'typedef struct { guest_handle_t h; } host_t;' ),
        source: CFixtures.module_source( 'host.h' ),
        header_includes: ['guest.h'],
        source_includes: ['host.h'],
        partials: other_partial( 'guest', mocked: true ),
        extra: { 'guest.h' => CFixtures.guarded_header( 'GUEST_H', 'typedef int guest_handle_t;' ) }
      )

      carried = @result.types_h_includes.join( "\n" )
      expect( carried ).to include('ceedling_partial_guest_interface.h')
      expect( carried ).not_to include('"guest.h"')
    end

    it 'drops a partialized dependency that is not mocked' do
      @result = generate_partial(
        module_name: 'host',
        header: CFixtures.guarded_header( 'HOST_H', '#include "guest.h"', 'typedef struct { int n; } host_t;' ),
        source: CFixtures.module_source( 'host.h' ),
        header_includes: ['guest.h'],
        source_includes: ['host.h'],
        partials: other_partial( 'guest' ),
        extra: { 'guest.h' => CFixtures.guarded_header( 'GUEST_H' ) }
      )

      carried = @result.types_h_includes.join( "\n" )
      expect( carried ).not_to include('"guest.h"')
      expect( carried ).not_to include('ceedling_partial_guest_interface.h')
    end
  end

  # ---------------------------------------------------------------------------
  context 'compositions of several mechanisms at once' do
  # ---------------------------------------------------------------------------

    # The minimal cases isolate one mechanism each. These prove the mechanisms compose, which
    # is the shape a real embedded project actually presents.

    it 'resolves several interdependent types spread across header and source' do
      @result = generate_partial(
        module_name: 'telemetry',
        header: <<~C,
          #ifndef TELEMETRY_H
          #define TELEMETRY_H
          #include "units.h"
          #include "clock.h"
          #define FRAME_SLOTS 6
          typedef struct { celsius_t reading; tick_t at; } sample_t;
          typedef struct { sample_t slots[FRAME_SLOTS]; } frame_t;
          #endif
        C
        source: <<~C,
          #include "telemetry.h"
          #include "status.h"
          typedef struct { frame_t frame; status_t status; } report_t;
          static report_t latest;
        C
        header_includes: ['units.h', 'clock.h'],
        source_includes: ['telemetry.h', 'status.h'],
        extra: {
          'units.h'  => CFixtures.guarded_header( 'UNITS_H', 'typedef short celsius_t;' ),
          'clock.h'  => CFixtures.guarded_header( 'CLOCK_H', 'typedef unsigned long tick_t;' ),
          'status.h' => CFixtures.guarded_header( 'STATUS_H', 'typedef enum { OK, BAD } status_t;' )
        }
      )

      expect( @result.type_names( :types_h ) ).to include('sample_t', 'frame_t', 'report_t')

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"

      standalone = compile_types_header_alone( @result )
      expect( standalone.ok ).to be(true), "expected the types header to stand alone, got: #{standalone.first_error}"
    end

    # A dependency three levels down still has to be reachable, because the carried include is
    # the one the module names rather than the one that ultimately declares the type.
    it 'resolves a type declared three headers deep' do
      @result = generate_partial(
        module_name: 'deep',
        header: CFixtures.guarded_header( 'DEEP_H', '#include "level1.h"', 'typedef struct { leaf_t leaf; } deep_t;' ),
        source: CFixtures.module_source( 'deep.h' ),
        header_includes: ['level1.h'],
        source_includes: ['deep.h'],
        extra: {
          'level1.h' => CFixtures.guarded_header( 'LEVEL1_H', '#include "level2.h"' ),
          'level2.h' => CFixtures.guarded_header( 'LEVEL2_H', '#include "level3.h"' ),
          'level3.h' => CFixtures.guarded_header( 'LEVEL3_H', 'typedef int leaf_t;' )
        }
      )

      standalone = compile_types_header_alone( @result )
      expect( standalone.ok ).to be(true), "expected the types header to stand alone, got: #{standalone.first_error}"
    end

    # Self-containment and the #1293 defence at once: the types header must carry a dependency
    # and still suppress the real module header a facade reaches transitively.
    it 'is self-contained while still suppressing a transitive re-inclusion' do
      @result = generate_partial(
        module_name: 'alertmanager',
        header: <<~C,
          #ifndef ALERTMANAGER_H
          #define ALERTMANAGER_H
          #include "foundation.h"
          typedef struct { S16 severity; } AlertEntry_t;
          #endif
        C
        source: CFixtures.module_source( ['alertmanager.h', 'facade.h'] ),
        header_includes: ['foundation.h'],
        source_includes: ['alertmanager.h', 'facade.h'],
        extra: {
          'foundation.h' => FOUNDATION_H,
          'facade.h' => CFixtures.guarded_header( 'FACADE_H', '#include "alertmanager.h"' )
        }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"

      standalone = compile_types_header_alone( @result )
      expect( standalone.ok ).to be(true), "expected the types header to stand alone, got: #{standalone.first_error}"
    end
  end

  # A guarded module with one dependency, used by the spoof cases that vary only by mode.
  def spoofed_module
    {
      module_name: 'spoofed',
      header: <<~C,
        #ifndef SPOOFED_H
        #define SPOOFED_H
        #include "foundation.h"
        typedef struct { S16 level; } spoofed_t;
        #endif
      C
      source: CFixtures.module_source( 'spoofed.h' ),
      header_includes: ['foundation.h'],
      source_includes: ['spoofed.h'],
      extra: { 'foundation.h' => FOUNDATION_H }
    }
  end

  # ---------------------------------------------------------------------------
  context 'function return types' do
  # ---------------------------------------------------------------------------

    # A Partial strips each selected function's storage class so a test can call it. Only the
    # storage class goes. Every word of the return type stays, and a qualifier is part of it.
    RETURN_TYPES_H = <<~C
      #ifndef SHAPES_H
      #define SHAPES_H
      struct point { int x; };
      typedef unsigned char octet_t;
      struct point *shapes_origin(void);
      unsigned long shapes_big(void);
      const char *shapes_name(void);
      octet_t *shapes_buffer(void);
      #endif
    C

    RETURN_TYPES_C = <<~C
      #include "shapes.h"
      static struct point origin;
      static const int table[2] = { 1, 2 };
      static octet_t buffer[4];
      struct point *shapes_origin(void) { return &origin; }
      unsigned long shapes_big(void) { return 4000000000UL; }
      const char *shapes_name(void) { return "shapes"; }
      octet_t *shapes_buffer(void) { return buffer; }
      static const int *shapes_table(void) { return table; }
    C

    def generate_shapes
      generate_partial(
        module_name: 'shapes', header: RETURN_TYPES_H, source: RETURN_TYPES_C,
        source_includes: ['shapes.h']
      )
    end

    it 'keeps every return type whole in the implementation header' do
      @result = generate_shapes

      expect( @result.impl_h ).to include( 'struct point *shapes_origin(void);' )
      expect( @result.impl_h ).to include( 'unsigned long shapes_big(void);' )
      expect( @result.impl_h ).to include( 'const char *shapes_name(void);' )
      expect( @result.impl_h ).to include( 'octet_t *shapes_buffer(void);' )
      expect( @result.impl_h ).to include( 'const int *shapes_table(void);' )
    end

    it 'keeps every return type whole in the implementation source' do
      @result = generate_shapes

      expect( @result.impl_c ).to include( 'struct point *shapes_origin(void) {' )
      expect( @result.impl_c ).to include( 'unsigned long shapes_big(void) {' )
      expect( @result.impl_c ).to include( 'const char *shapes_name(void) {' )
      expect( @result.impl_c ).to include( 'const int *shapes_table(void) {' )
      expect( @result.impl_c ).not_to match( /^static const int \*shapes_table/ )
    end

    it 'keeps every return type whole in the mockable interface' do
      @result = generate_shapes

      expect( @result.interface_h ).to include( 'struct point *shapes_origin(void);' )
      expect( @result.interface_h ).to include( 'const char *shapes_name(void);' )
    end

    # A dropped qualifier or type word still compiles in some shapes, so warnings count too
    it 'compiles the implementation source without a diagnostic' do
      @result = generate_shapes

      compile = compile_objects( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
      expect( compile.stderr ).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  context 'a variable the header declares and the source defines' do
  # ---------------------------------------------------------------------------

    # Both files name one variable. The implementation header declares it once, so a test
    # build that warns on redundant declarations stays clean.
    it 'declares the variable once in the implementation header' do
      @result = generate_partial(
        module_name: 'moded',
        header: CFixtures.guarded_header( 'MODED_H', 'extern int moded_mode;', 'int moded_get(void);' ),
        source: CFixtures.module_source( 'moded.h', 'int moded_mode = 3;', 'int moded_get(void) { return moded_mode; }' ),
        source_includes: ['moded.h']
      )

      expect( @result.impl_h.scan( 'extern int moded_mode;' ).size ).to eq(1)
    end
  end

  # ---------------------------------------------------------------------------
  context 'C shapes the extraction model does not yet carry' do
  # ---------------------------------------------------------------------------

    # Neither reported issue covers these, and none involves include ordering. Each survives
    # preprocessing, so each is extraction's own to answer. They share an origin with #1319
    # all the same: content is moved out of a module into generated files, and what travels
    # with it is decided by category rather than by what the relocated code actually needs.
    #
    # Each is marked pending against its own follow-on work. RSpec fails an example that
    # passes while pending, so every one of these is a live tripwire: the day extraction
    # learns the shape, the suite says so rather than staying quiet.

    # Preprocessing for Partials preserves macro directives rather than expanding them, so an
    # invocation reaches extraction intact. A bare invocation is then routed to the generated
    # source alone, since it may expand to a function definition that must exist in exactly
    # one object. A macro that expands to a typedef needs the opposite treatment, and the
    # container-generating macros in sys/queue.h and in hand-rolled X-macro tables are
    # exactly that shape.
    it 'declares a type created by a macro invocation' do
      pending 'a macro expanding to a typedef needs expansion to recognize -- follow-on work'

      @result = generate_partial(
        module_name: 'roster',
        header: CFixtures.guarded_header( 'ROSTER_H', '#define DECLARE_LIST(T) typedef struct { T* head; } T##_list_t;', 'DECLARE_LIST(int)' ),
        source: CFixtures.module_source( 'roster.h', 'static int_list_t active;' ),
        source_includes: ['roster.h']
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # Directives-only preprocessing passes both #define and #undef through, and extraction
    # keeps only #define. A macro the module deliberately scoped to a few lines therefore
    # becomes visible everywhere the generated headers reach, the test file included.
    it 'does not leak a macro the module undefines' do
      pending 'extraction keeps #define and discards #undef -- follow-on work'

      @result = generate_partial(
        module_name: 'scoped',
        header: CFixtures.guarded_header( 'SCOPED_H', '#define DEPTH 4', 'typedef int window_t[DEPTH];', '#undef DEPTH' ),
        source: CFixtures.module_source( 'scoped.h', 'static window_t recent;' ),
        source_includes: ['scoped.h']
      )

      expect( @result.types_h.to_s ).not_to include('#define DEPTH')
      expect( @result.impl_h.to_s ).not_to include('#define DEPTH')
    end

    # The guard-spoof is the real header's own #define, which survives preprocessing and is
    # carried only because it precedes the first type definition. A header guarded by
    # #pragma once contributes no #define at all -- the pragma does not survive reconstitution
    # either -- so the only macro available to carry is the synthetic guard on the
    # reconstituted file, which suppresses nothing real. #1293's duplicates return.
    it 'suppresses a real header guarded by #pragma once' do
      pending '#pragma once offers no macro to spoof -- its own follow-on PR'

      @result = generate_partial(
        module_name: 'onced',
        header: "#pragma once\ntypedef struct { int x; } onced_t;\n",
        source: CFixtures.module_source( 'onced.h', 'static onced_t state;' ),
        source_includes: ['onced.h']
      )

      compile = compile_partial( @result, prelude: "#include \"onced.h\"\n" )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end
  end


  # ---------------------------------------------------------------------------
  context "includes the source names after the module's header" do
  # ---------------------------------------------------------------------------

    # A later header that includes the module's header reaches only the spoofed guard, so it
    # finds the module's types and macros only in what a generated header writes ahead of it.
    SENSOR_LOG_H = <<~C
      #ifndef SENSOR_LOG_H
      #define SENSOR_LOG_H
      #include "sensor.h"
      void sensor_log_status(sensor_status_t status);
      #endif
    C

    # Issue #1402. The source's own type uses the header's type, so the types header holds both.
    it "compiles when a later header uses the module header's types" do
      @result = generate_partial(
        module_name: 'sensor',
        header: <<~C,
          #ifndef SENSOR_H
          #define SENSOR_H
          #include <stdint.h>
          typedef enum { SENSOR_OK, SENSOR_ERROR } sensor_status_t;
          sensor_status_t sensor_read(int32_t *value);
          #endif
        C
        source: <<~C,
          #include "sensor_config.h"
          #include "sensor.h"
          #include "sensor_log.h"
          #include <stdint.h>
          typedef struct { int32_t value; sensor_status_t status; } sensor_reading_t;
          sensor_status_t sensor_read(int32_t *value) {
            sensor_reading_t reading = { SENSOR_DEFAULT_VALUE, SENSOR_OK };
            *value = reading.value;
            sensor_log_status(reading.status);
            return reading.status;
          }
        C
        header_includes: ['<stdint.h>'],
        source_includes: ['sensor_config.h', 'sensor.h', 'sensor_log.h', '<stdint.h>'],
        extra: {
          'sensor_config.h' => CFixtures.guarded_header( 'SENSOR_CONFIG_H', '#define SENSOR_DEFAULT_VALUE 42' ),
          'sensor_log.h'    => SENSOR_LOG_H
        }
      )

      compile = compile_partial( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"

      alone = compile_types_header_alone( @result )
      expect( alone.ok ).to be(true), "expected the types header to compile alone, got: #{alone.first_error}"
    end

    # A module with no types gets no types header, so its implementation and interface headers
    # write its macros ahead of the later includes themselves
    it "compiles when a later header uses a macro of a module with no types" do
      @result = generate_partial(
        module_name: 'sensor',
        header: <<~C,
          #ifndef SENSOR_H
          #define SENSOR_H
          #define SENSOR_COUNT 4
          void sensor_read(void);
          #endif
        C
        source: <<~C,
          #include "sensor.h"
          #include "sensor_log.h"
          void sensor_read(void) {
            int log[SENSOR_COUNT] = { 0 };
            sensor_log_all(log);
          }
        C
        source_includes: ['sensor.h', 'sensor_log.h'],
        extra: {
          'sensor_log.h' => CFixtures.guarded_header( 'SENSOR_LOG_H', '#include "sensor.h"', 'void sensor_log_all(int log[SENSOR_COUNT]);' )
        }
      )

      expect( @result.types_h ).to be_nil
      compile = compile_both_headers( @result )
      expect( compile.ok ).to be(true), "expected a clean compile, got: #{compile.first_error}"
    end

    # The mocked module's interface header declares its types, so it stands where the real
    # header stood: ahead of the module's header, whose types use it
    it "keeps a mocked Partial's interface header ahead of the module's types" do
      @result = generate_partial(
        module_name: 'host',
        header: CFixtures.guarded_header( 'HOST_H', 'typedef struct { guest_handle_t h; } host_t;' ),
        source: CFixtures.module_source( ['guest.h', 'host.h', 'later.h'] ),
        source_includes: ['guest.h', 'host.h', 'later.h'],
        partials: other_partial( 'guest', mocked: true ),
        extra: {
          'guest.h' => CFixtures.guarded_header( 'GUEST_H', 'typedef int guest_handle_t;' ),
          'later.h' => CFixtures.guarded_header( 'LATER_H' )
        }
      )

      body = @result.types_h.to_s
      expect( body.index( 'ceedling_partial_guest_interface.h' ) ).to be < body.index( 'host_t;' )
      expect( body.index( '"later.h"' ) ).to be > body.index( 'host_t;' )
    end
  end

end
