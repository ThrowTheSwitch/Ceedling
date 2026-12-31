# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Integration coverage for #include extraction and reconciliation.
#
# Each example lays a small C source tree on disk, runs the real GCC preprocessor
# through the real Preprocessinator graph, and asserts the reconciled + sanitized
# include list. No `ceedling` build runs; the only external dependency is `gcc`.
#
# `mode:` selects the path a real build would take:
#   :accurate -- preprocessing enabled, GCC's -fdirectives-only line markers drive
#                user/system categorization
#   :fallback -- no directives-only stream; categorization comes from scanning the
#                original file text with #if/#ifdef tracking
# On a toolchain whose `gcc` ignores -fdirectives-only (older Apple Clang releases),
# :accurate is unavailable and those examples assert against :fallback instead. Every
# toolchain CI runs supports it, so an example covering the fallback forces it.

require 'spec_helper'
require 'spec_integration_helper'
require 'fixtures/c_fixtures'

describe 'Includes extraction (integration)' do
  include_context 'requires gcc'

  before(:all) { @accurate = directives_only_supported? }

  # Runs one fixture through the harness and returns the rendered `#include ...` lines.
  # `search_subdirs` adds further -I roots (each joined to the fixture dir);
  # `fallback: true` forces the text-scan path even where the accurate one is available.
  def extracted(tree, entry, defines: [], fallback: false, search_subdirs: [], bare_tool: DEFAULT_TEST_BARE_INCLUDES_PREPROCESSOR_TOOL)
    with_source_tree(tree) do |dir|
      harness = build_includes_harness(dir, bare_tool: bare_tool)
      list = harness.reconcile(
        file: File.join(dir, entry), defines: defines,
        search_paths: [dir, *search_subdirs.map { |s| File.join(dir, s) }],
        fallback: fallback || !@accurate
      )
      list.map(&:to_s)
    end
  end

  # --- Basics ------------------------------------------------------------

  # A build runs from the project root with project-relative paths, so a header on an
  # include path above that root, such as `:paths` ↳ `:include: [../shared]` or a
  # dependency beside the project, reaches GCC's line markers as `../shared/...`
  it 'extracts a user include from a search path above the project root' do
    tree = {
      'proj/src/value.c' => CFixtures.module_source( 'shared.h', 'int value(void) { return SHARED; }' ),
      'shared/shared.h'  => CFixtures.guarded_header( 'SHARED_H', '#define SHARED 3' )
    }

    result = with_source_tree( tree ) do |dir|
      Dir.chdir( File.join( dir, 'proj' ) ) do
        build_includes_harness( '.' ).reconcile( file: 'src/value.c', search_paths: ['src', '../shared'], fallback: !@accurate ).map( &:to_s )
      end
    end

    expect(result).to eq( ['#include "shared.h"'] )
  end

  it 'extracts a single literal user include' do
    tree = {
      'widget.c' => CFixtures.module_source( 'widget.h', 'int w(void){return 0;}' ),
      'widget.h' => CFixtures.guarded_header( 'WIDGET_H', 'int w(void);' )
    }
    expect(extracted(tree, 'widget.c')).to eq(['#include "widget.h"'])
  end

  it 'orders system includes ahead of user includes' do
    tree = {
      'gadget.c' => CFixtures.module_source( ['gadget.h', '<stddef.h>'], 'size_t g(void){return 0;}' ),
      'gadget.h' => CFixtures.guarded_header( 'GADGET_H', 'size_t g(void);' )
    }
    result = extracted(tree, 'gadget.c')
    expect(result).to include('#include <stddef.h>', '#include "gadget.h"')
    expect(result.index { |s| s.start_with?('#include <') })
      .to be < result.index('#include "gadget.h"')
  end

  it 'categorizes an include by GCC search-path origin, not by bracket vs quote punctuation' do
    # Characterization: a project header pulled in with `<...>` (resolved via -I, not a
    # standard search path) comes back rendered as a user include -- the accurate pass
    # keys on where GCC found the header, not on how the directive was written.
    tree = {
      'gadget.c'    => CFixtures.module_source( '<gadget_hw.h>', 'int g(void){return 0;}' ),
      'gadget_hw.h' => CFixtures.guarded_header( 'GADGET_HW_H', '#define GADGET_REG 0x40' )
    }
    expect(extracted(tree, 'gadget.c')).to eq(['#include "gadget_hw.h"'])
  end

  it 'emits a standard-library header once though its resolution wrapper chain enters it twice' do
    # GCC's own <stdint.h> is a wrapper that does #include_next <stdint.h>, so the SYSTEM
    # line-marker pass reports the name at two distinct paths. Both would be written as
    # the same #include line.
    tree = {
      'clock.c' => CFixtures.module_source( '<stdint.h>', 'uint8_t c(void){return 0;}' )
    }
    expect(extracted(tree, 'clock.c')).to eq(['#include <stdint.h>'])
  end

  it 'returns nothing for a file with no includes' do
    tree = { 'solo.c' => %(int s(void) { return 0; }\n) }
    expect(extracted(tree, 'solo.c')).to eq([])
  end

  it 'does not promote a transitively-included header to a top-level include' do
    tree = {
      'thing.c'      => CFixtures.module_source( 'thing.h', 'int t(void){return 0;}' ),
      'thing.h'      => CFixtures.guarded_header( 'THING_H', '#include "thing_impl.h"', 'int t(void);' ),
      'thing_impl.h' => CFixtures.guarded_header( 'THING_IMPL_H', '#define THING_IMPL 1' )
    }
    expect(extracted(tree, 'thing.c')).to eq(['#include "thing.h"'])
  end

  # --- Conditional guards -------------------------------------------------

  it 'keeps a conditional literal include guarded by a project define (guard true)' do
    tree = {
      'widget.c' => <<~C,
        #ifdef PROJECT_FLAG
        #include "flag_extra.h"
        #endif
        int w(void) { return FLAG_EXTRA_MACRO; }
      C
      'flag_extra.h' => CFixtures.guarded_header( 'FLAG_EXTRA_H', '#define FLAG_EXTRA_MACRO (3)' )
    }
    expect(extracted(tree, 'widget.c', defines: ['PROJECT_FLAG'])).to eq(['#include "flag_extra.h"'])
  end

  it 'keeps a conditional literal include whose guard depends on a sibling-header macro (#1223)' do
    tree = {
      'feature.c' => <<~C,
        #include "feature_config.h"
        #if FEATURE_LEVEL > 1
        #include "feature_extra.h"
        #endif
        int f(void) { return FEATURE_EXTRA_MACRO; }
      C
      'feature_config.h' => CFixtures.guarded_header( 'FEATURE_CONFIG_H', '#define FEATURE_LEVEL (2)' ),
      'feature_extra.h'  => CFixtures.guarded_header( 'FEATURE_EXTRA_H', '#define FEATURE_EXTRA_MACRO (7)' )
    }
    expect(extracted(tree, 'feature.c')).to contain_exactly(
      '#include "feature_config.h"', '#include "feature_extra.h"'
    )
  end

  it 'drops a sibling-macro-guarded conditional include when the accurate pass evaluates the guard false' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    tree = {
      'feature.c' => <<~C,
        #include "feature_config.h"
        #if FEATURE_LEVEL > 9
        #include "feature_extra.h"
        #endif
        int f(void) { return 0; }
      C
      'feature_config.h' => CFixtures.guarded_header( 'FEATURE_CONFIG_H', '#define FEATURE_LEVEL (2)' ),
      'feature_extra.h'  => CFixtures.guarded_header( 'FEATURE_EXTRA_H', '#define FEATURE_EXTRA_MACRO (7)' )
    }
    expect(extracted(tree, 'feature.c')).to eq(['#include "feature_config.h"'])
  end

  # A file defining the macro its own #if / #elif / #else include choice tests
  INCLUDES_BAND_TREE = {
    'radio.c' => <<~C,
      #define BAND 2
      #if BAND == 1
      #include "band_lo.h"
      #elif BAND == 2
      #include "band_mid.h"
      #else
      #include "band_hi.h"
      #endif
      int r(void) { return BAND_MID_MACRO; }
    C
    'band_lo.h'  => CFixtures.guarded_header( 'BAND_LO_H', '#define BAND_LO_MACRO 1' ),
    'band_mid.h' => CFixtures.guarded_header( 'BAND_MID_H', '#define BAND_MID_MACRO 2' ),
    'band_hi.h'  => CFixtures.guarded_header( 'BAND_HI_H', '#define BAND_HI_MACRO 3' )
  }.freeze

  it 'selects the taken branch of an #if / #elif / #else include choice' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate

    expect(extracted(INCLUDES_BAND_TREE, 'radio.c')).to eq(['#include "band_mid.h"'])
  end

  # The fallback evaluator can't evaluate a comparison, so it treats `#if BAND == 1` as
  # taken and every later branch as not, and it never sees the file's own #define. Forced
  # here, since every toolchain CI runs supports the accurate path.
  it 'takes the first branch of an #if / #elif / #else choice it cannot evaluate, in fallback' do
    expect(extracted(INCLUDES_BAND_TREE, 'radio.c', fallback: true)).to eq(['#include "band_lo.h"'])
  end

  # --- Spelling / rendering ------------------------------------------------

  it 'tolerates unusual but legal directive whitespace' do
    tree = {
      'ws.c' => "#   include \"ws.h\"\n\t#\tinclude <stddef.h>\nsize_t f(void){return 0;}\n",
      'ws.h' => CFixtures.guarded_header( 'WS_H', 'size_t f(void);' )
    }
    result = extracted(tree, 'ws.c')
    expect(result).to include('#include "ws.h"')
    expect(result.any? { |s| s.start_with?('#include <') }).to be true
  end

  # --- Mocks -------------------------------------------------------------

  it 'drops a real header when its mock is also included (mock supersedes)' do
    tree = {
      'consumer.c'   => CFixtures.module_source( ['sensor.h', 'mock_sensor.h'], 'int c(void){return 0;}' ),
      'sensor.h'      => CFixtures.guarded_header( 'SENSOR_H', 'int sensor_read(void);' ),
      'mock_sensor.h' => CFixtures.guarded_header( 'MOCK_SENSOR_H', 'int sensor_read(void);' )
    }
    result = extracted(tree, 'consumer.c')
    expect(result.any? { |s| s.include?('mock_sensor.h') }).to be true
    expect(result.any? { |s| s =~ %r{(^|/)sensor\.h"} }).to be false
  end

  # --- Degenerate / resilience ---------------------------------------------

  it 'ignores an #include that appears only inside a comment or a string literal' do
    tree = {
      'noise.c' => <<~C,
        /* #include "commented.h" */
        // #include "commented_too.h"
        const char *s = "#include \\"stringy.h\\"";
        #include "real.h"
        int n(void) { return 0; }
      C
      'real.h' => CFixtures.guarded_header( 'REAL_H', 'int n(void);' )
    }
    expect(extracted(tree, 'noise.c')).to eq(['#include "real.h"'])
  end

  it 'yields an empty list when the source file has no resolvable includes and no deps' do
    tree = { 'bare.c' => %(int b(void) { return 0; }\n) }
    expect(extracted(tree, 'bare.c')).to eq([])
  end

  # --- More guard shapes -----------------------------------------------

  it 'handles #ifdef, #ifndef, and #if defined() guards consistently' do
    tree = {
      'guards.c' => <<~C,
        #ifdef HAVE_A
        #include "a.h"
        #endif
        #ifndef HAVE_A
        #include "not_a.h"
        #endif
        #if defined(HAVE_B)
        #include "b.h"
        #endif
        int g(void) { return A_MACRO + B_MACRO; }
      C
      'a.h'   => CFixtures.guarded_header( 'A_H', '#define A_MACRO 1' ),
      'not_a.h' => CFixtures.guarded_header( 'NOT_A_H', '#define A_MACRO 0' ),
      'b.h'   => CFixtures.guarded_header( 'B_H', '#define B_MACRO 2' )
    }
    result = extracted(tree, 'guards.c', defines: ['HAVE_A', 'HAVE_B'])
    expect(result).to contain_exactly('#include "a.h"', '#include "b.h"')
  end

  it 'keeps a single entry for an include-guarded header pulled in twice' do
    tree = {
      'twice.c' => CFixtures.module_source( ['shared.h', 'shared.h'], 'int t(void){return SHARED_MACRO;}' ),
      'shared.h' => CFixtures.guarded_header( 'SHARED_H', '#define SHARED_MACRO 5' )
    }
    expect(extracted(tree, 'twice.c')).to eq(['#include "shared.h"'])
  end

  # --- Path / search-path shapes -----------------------------------------

  it 'renders a subdir-qualified quoted include by basename alone when nothing else in the file collides with it' do
    # The reconciled list records which header a file includes, not how to reach
    # it. A file generated from it spells each header for itself as the test's
    # search paths reach it (Include#spelled_by), so the basename here loses
    # nothing. A collision below keeps more path, since a basename alone would
    # name only one of the colliding headers.
    tree = {
      'app.c'          => CFixtures.module_source( 'drivers/uart.h', 'int a(void){return UART_BAUD;}' ),
      'drivers/uart.h' => CFixtures.guarded_header( 'DRIVERS_UART_H', '#define UART_BAUD 115200' )
    }
    expect(extracted(tree, 'app.c')).to eq(['#include "uart.h"'])
  end

  it 'renders a ..-relative include by basename alone when nothing else in the file collides with it' do
    tree = {
      'test/foo.c'      => CFixtures.module_source( '../common/helper.h', 'int f(void){return HELPER_VALUE;}' ),
      'common/helper.h' => CFixtures.guarded_header( 'COMMON_HELPER_H', '#define HELPER_VALUE 5' )
    }
    expect(extracted(tree, 'test/foo.c')).to eq(['#include "helper.h"'])
  end

  it 'keeps two headers that share a basename in different directories distinct, disambiguated by their own real paths' do
    tree = {
      'app.c'        => CFixtures.module_source( ['hw/config.h', 'app/config.h'], 'int a(void){return HW_CFG + APP_CFG;}' ),
      'hw/config.h'  => CFixtures.guarded_header( 'HW_CONFIG_H', '#define HW_CFG 1' ),
      'app/config.h' => CFixtures.guarded_header( 'APP_CONFIG_H', '#define APP_CFG 2' )
    }
    expect(extracted(tree, 'app.c')).to contain_exactly(
      '#include "hw/config.h"', '#include "app/config.h"'
    )
  end

  # A pathless #include and one naming a folder reach two headers of one name, in either
  # order (#1426). Fallback keeps each as written.
  [false, true].each do |fallback|
    [%w[config.h app/config.h], %w[app/config.h config.h]].each do |order|
      it "keeps a pathless #include beside a same-named one with a folder, #{order.join(' then ')}#{fallback ? ', in fallback' : ''}" do
        tree = {
          'lib/motor.h'      => CFixtures.guarded_header( 'MOTOR_H', *order.map { |text| CFixtures.include_line( text ) }, 'int motor_run(void);' ),
          'src/hw/config.h'  => CFixtures.guarded_header( 'HW_CONFIG_H', 'typedef int hw_t;' ),
          'lib/app/config.h' => CFixtures.guarded_header( 'APP_CONFIG_H', 'typedef int app_t;' )
        }

        expected = (fallback or !@accurate) ? ['#include "config.h"', '#include "app/config.h"'] : ['#include "hw/config.h"', '#include "app/config.h"']
        expect(extracted(tree, 'lib/motor.h', fallback: fallback, search_subdirs: ['src/hw', 'lib'])).to contain_exactly( *expected )
      end
    end
  end

  it 'grows the disambiguating suffix past one directory level when two colliding paths still share it' do
    tree = {
      'app.c' => CFixtures.module_source( ['sensors/adc/config.h', 'drivers/adc/config.h'], 'int a(void){return S_CFG + D_CFG;}' ),
      'sensors/adc/config.h' => CFixtures.guarded_header( 'SENSORS_ADC_CONFIG_H', '#define S_CFG 1' ),
      'drivers/adc/config.h' => CFixtures.guarded_header( 'DRIVERS_ADC_CONFIG_H', '#define D_CFG 2' )
    }
    expect(extracted(tree, 'app.c')).to contain_exactly(
      '#include "sensors/adc/config.h"', '#include "drivers/adc/config.h"'
    )
  end

  it 'composes a non-colliding subdir include (basename-only) with a colliding one (disambiguated) in the same file' do
    tree = {
      'src/app.c'         => <<~C,
        #include "drivers/uart.h"
        #include "hw/config.h"
        #include "local/config.h"
        int a(void) { return UART_BAUD + HW_CFG + LOCAL_CFG; }
      C
      'src/drivers/uart.h' => CFixtures.guarded_header( 'DRIVERS_UART_H', '#define UART_BAUD 115200' ),
      'src/hw/config.h'    => CFixtures.guarded_header( 'HW_CONFIG_H', '#define HW_CFG 1' ),
      'src/local/config.h' => CFixtures.guarded_header( 'LOCAL_CONFIG_H', '#define LOCAL_CFG 2' )
    }
    expect(extracted(tree, 'src/app.c')).to contain_exactly(
      '#include "uart.h"', '#include "hw/config.h"', '#include "local/config.h"'
    )
  end

  it 'drops a subdirectory-qualified real header when its mock is also included' do
    # The mock-supersedes filter matches by filename (Includes.sanitize!), unaffected
    # by the real header's own directory nesting -- it's dropped before basename
    # collision/disambiguation ever come into play.
    tree = {
      'consumer.c'       => CFixtures.module_source( ['drivers/sensor.h', 'mock_sensor.h'], 'int c(void){return 0;}' ),
      'drivers/sensor.h' => CFixtures.guarded_header( 'SENSOR_H', 'int sensor_read(void);' ),
      'mock_sensor.h'    => CFixtures.guarded_header( 'MOCK_SENSOR_H', 'int sensor_read(void);' )
    }
    result = extracted(tree, 'consumer.c')
    expect(result.any? { |s| s.include?('mock_sensor.h') }).to be true
    expect(result.any? { |s| s =~ %r{(^|/)sensor\.h"} }).to be false
  end

  # --- Partial-source shape ----------------------------------------------

  it 'reconciles a partial-source file with several top-level includes plus a conditional one' do
    tree = {
      'module.c' => <<~C,
        #include "types.h"
        #include "module.h"
        #ifdef WITH_LOGGING
        #include "log.h"
        #endif
        #include "bus.h"
        int m(void) { return 0; }
      C
      'types.h'  => CFixtures.guarded_header( 'TYPES_H', 'typedef int word;' ),
      'module.h' => CFixtures.guarded_header( 'MODULE_H', 'int m(void);' ),
      'log.h'    => CFixtures.guarded_header( 'LOG_H', 'void logmsg(void);' ),
      'bus.h'    => CFixtures.guarded_header( 'BUS_H', 'void bus_send(void);' )
    }
    result = extracted(tree, 'module.c', defines: ['WITH_LOGGING'])
    expect(result).to eq(
      ['#include "types.h"', '#include "module.h"', '#include "log.h"', '#include "bus.h"']
    )
  end

  # --- Fallback specifics ----------------------------------------------

  it 'keeps a conditional literal include on the forced text-scan path' do
    # With fallback forced, categorization comes from scanning the file text with
    # #if/#ifdef tracking -- a project-define guard still resolves correctly.
    tree = {
      'ff.c' => <<~C,
        #ifdef ENABLE_X
        #include "x.h"
        #endif
        int f(void) { return X_MACRO; }
      C
      'x.h' => CFixtures.guarded_header( 'X_H', '#define X_MACRO 9' )
    }
    expect(extracted(tree, 'ff.c', defines: ['ENABLE_X'], fallback: true)).to eq(['#include "x.h"'])
  end

  # --- Computed (macro-target) includes (#1267) ------------------------

  # Every fixture here uses the standard stringize dance to build a header name from a
  # macro argument: STR2/STR turn `dev_extra` into `"dev_extra.h"`, so
  # `#include PICK(dev_extra)` is an #include whose target only exists after macro
  # expansion -- invisible to a literal text scan.
  COMPUTED = <<~C
    #define STR2(x) #x
    #define STR(x) STR2(x)
    #define PICK(name) STR(name.h)
  C

  # The header whose macro guards a computed #include, and the header that #include reaches
  INCLUDES_DEVICE_HEADERS = {
    'device_config.h' => CFixtures.guarded_header( 'DEVICE_CONFIG_H', '#define DEVICE_COUNT 2' ),
    'device_extra.h'  => CFixtures.guarded_header( 'DEVICE_EXTRA_H', '#define DEVICE_EXTRA_MACRO (42)' )
  }.freeze

  it 'resolves a computed #include guarded by a sibling-header macro (the #1267 shape)' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 1
        #include PICK(device_extra)
        #endif
        int w(void) { return DEVICE_EXTRA_MACRO; }
      C
      **INCLUDES_DEVICE_HEADERS
    }
    expect(extracted(tree, 'widget.c')).to contain_exactly(
      '#include "device_config.h"', '#include "device_extra.h"'
    )
  end

  it 'does not resolve a computed #include whose guard the accurate pass evaluates false' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 9
        #include PICK(device_extra)
        #endif
        int w(void) { return 0; }
      C
      **INCLUDES_DEVICE_HEADERS
    }
    expect(extracted(tree, 'widget.c')).to eq(['#include "device_config.h"'])
  end

  it 'keeps a single entry for an unguarded computed #include the bare pass already resolves' do
    # No guard: the bare gcc pass sees the same-file STR/PICK macros (a -D define is
    # visible even in the isolated copy) and -MG makes the missing header phony, so it
    # already lands in `bare`. The computed-include path adds it too; dedup by filename
    # keeps exactly one.
    tree = {
      'widget.c' => <<~C,
        #{COMPUTED}
        #include PICK(solo_device)
        int w(void) { return 0; }
      C
      'solo_device.h' => CFixtures.guarded_header( 'SOLO_DEVICE_H', 'int sd(void);' )
    }
    expect(extracted(tree, 'widget.c')).to eq(['#include "solo_device.h"'])
  end

  it 'resolves each of two adjacent computed #includes by its own guard' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 1
        #include PICK(dev_on)
        #endif
        #if DEVICE_COUNT > 9
        #include PICK(dev_off)
        #endif
        int w(void) { return DEV_ON_MACRO; }
      C
      'device_config.h' => CFixtures.guarded_header( 'DEVICE_CONFIG_H', '#define DEVICE_COUNT 2' ),
      'dev_on.h'  => CFixtures.guarded_header( 'DEV_ON_H', '#define DEV_ON_MACRO 1' ),
      'dev_off.h' => CFixtures.guarded_header( 'DEV_OFF_H', '#define DEV_OFF_MACRO 0' )
    }
    expect(extracted(tree, 'widget.c')).to contain_exactly(
      '#include "device_config.h"', '#include "dev_on.h"'
    )
  end

  it 'resolves a computed #include that targets a project header with bracket syntax' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #define BR(x) <x.h>
        #if DEVICE_COUNT > 1
        #include BR(bracket_device)
        #endif
        int w(void) { return BRACKET_DEVICE_MACRO; }
      C
      'device_config.h'  => CFixtures.guarded_header( 'DEVICE_CONFIG_H', '#define DEVICE_COUNT 2' ),
      'bracket_device.h' => CFixtures.guarded_header( 'BRACKET_DEVICE_H', '#define BRACKET_DEVICE_MACRO 7' )
    }
    # Rendered as a user include: reconciliation keys on where GCC found the header
    # (a project -I path), not on the directive's punctuation -- same as the literal
    # bracket-vs-quote characterization above.
    expect(extracted(tree, 'widget.c')).to contain_exactly(
      '#include "device_config.h"', '#include "bracket_device.h"'
    )
  end

  it 'resolves a sibling-macro-guarded computed #include split across a backslash continuation' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    # GCC's -fdirectives-only attributes a consumed multi-line directive's own entering
    # marker to its LAST physical line, not its first -- computed_include_source_lines
    # now reports that same last line (ParsingParcels#code_lines_with_num's 3rd yielded
    # value), so the two agree.
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 1
        #include \\
          PICK(device_extra)
        #endif
        int w(void) { return DEVICE_EXTRA_MACRO; }
      C
      **INCLUDES_DEVICE_HEADERS
    }
    expect(extracted(tree, 'widget.c')).to contain_exactly(
      '#include "device_config.h"', '#include "device_extra.h"'
    )
  end

  it 'resolves the same shape split across a 3-physical-line continuation' do
    skip 'accurate (-fdirectives-only) path unavailable on this toolchain' unless @accurate
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 1
        #include \\
          PICK( \\
          device_extra)
        #endif
        int w(void) { return DEVICE_EXTRA_MACRO; }
      C
      **INCLUDES_DEVICE_HEADERS
    }
    expect(extracted(tree, 'widget.c')).to contain_exactly(
      '#include "device_config.h"', '#include "device_extra.h"'
    )
  end

  it 'still does not resolve a backslash-continued computed #include on the forced text-scan path' do
    # Same documented fallback limitation as the single-line shape below: no
    # directives-only stream exists in fallback to correlate against at all.
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 1
        #include \\
          PICK(device_extra)
        #endif
        int w(void) { return 0; }
      C
      **INCLUDES_DEVICE_HEADERS
    }
    expect(extracted(tree, 'widget.c', fallback: true)).to eq(['#include "device_config.h"'])
  end

  it 'does not resolve a sibling-macro-guarded computed #include on the forced text-scan path' do
    # Documented limitation: fallback has no directives-only stream to correlate
    # against, so a computed #include behind a guard the text scan can't evaluate is
    # left out. The literal sibling header is still found.
    tree = {
      'widget.c' => <<~C,
        #include "device_config.h"
        #{COMPUTED}
        #if DEVICE_COUNT > 1
        #include PICK(device_extra)
        #endif
        int w(void) { return 0; }
      C
      **INCLUDES_DEVICE_HEADERS
    }
    expect(extracted(tree, 'widget.c', fallback: true)).to eq(['#include "device_config.h"'])
  end

  # The text scan stands in for a failed gcc pass, and the accurate pass still decides
  it 'gives the same list when the gcc bare pass fails' do
    tree = {
      'widget.c' => %(#include "widget.h"\n#ifdef NEVER_DEFINED\n#include "unused.h"\n#endif\nint w(void){return 0;}\n),
      'widget.h' => CFixtures.guarded_header( 'WIDGET_H', 'int w(void);' ),
      'unused.h' => CFixtures.guarded_header( 'UNUSED_H' )
    }
    expect(extracted(tree, 'widget.c', bare_tool: IntegrationSpecHelpers::FAILING_BARE_TOOL)).to eq( extracted(tree, 'widget.c') )
  end

  it 'falls back per file when the directives-only pass cannot resolve an include' do
    # The directives-only tool has no -MG, so an unresolvable #include makes that pass
    # exit non-zero; generate_directives_only_output returns nil and this one file
    # drops to the text-scan path, which still captures the literal directive.
    tree = {
      'missing.c' => CFixtures.module_source( ['absent.h', 'present.h'], 'int m(void){return 0;}' ),
      'present.h' => CFixtures.guarded_header( 'PRESENT_H', 'int p(void);' )
    }
    result = extracted(tree, 'missing.c')
    expect(result).to include('#include "present.h"')
    expect(result).to include('#include "absent.h"')
  end
end
