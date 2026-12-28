# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Integration coverage for the build step doctor against a real compiler's output.
#
# A diagnosis rests on two facts no double can supply: the words a real toolchain uses
# for an error, and the paths its output and its .d file name. Each case here compiles
# real C in a temporary directory, then hands the real output and .d file to the real
# doctor and specialists. The unit specs under spec/units/diagnostics/ own everything
# observable from fixed strings.

require 'spec_helper'
require 'spec_integration_helper'
require 'fileutils'
require 'tmpdir'
require 'open3'
require 'ceedling/constants'
require 'ceedling/filename_extension'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/dependencies/gcc_dependency_parser'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/test_invoker/test_substitutions'
require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/header_collision_specialist'
require 'ceedling/diagnostics/missing_symbol_specialist'
require 'ceedling/diagnostics/duplicate_symbol_specialist'
require 'ceedling/diagnostics/partial_name_specialist'
require 'ceedling/diagnostics/include_depth_specialist'
require 'ceedling/diagnostics/prerequisite_header_specialist'
require 'ceedling/diagnostics/assembly_header_specialist'
require 'ceedling/diagnostics/untested_source_specialist'

PROJECT_BUILD_VENDOR_UNITY_PATH      = 'build/vendor/unity'      unless defined?( PROJECT_BUILD_VENDOR_UNITY_PATH )
PROJECT_BUILD_VENDOR_CMOCK_PATH      = 'build/vendor/cmock'      unless defined?( PROJECT_BUILD_VENDOR_CMOCK_PATH )
PROJECT_BUILD_VENDOR_CEXCEPTION_PATH = 'build/vendor/cexception' unless defined?( PROJECT_BUILD_VENDOR_CEXCEPTION_PATH )

describe 'BuildStepDoctor (integration)' do
  def self.compiler_available?(compiler)
    Open3.capture2e( compiler, '--version' )[1].success?
  rescue StandardError
    false
  end

  before(:each) do
    @root = Dir.mktmpdir

    loginator    = @loginator = double( 'loginator' )
    verbosinator = double( 'verbosinator', should_output?: false )
    allow( loginator ).to receive( :log )
    @logged = []
    allow( loginator ).to receive( :log ).with( anything, Verbosity::ERRORS, LogLabels::NOTICE ) { |msg, *_| @logged << msg }
    @warned = []
    allow( loginator ).to receive( :log ).with( anything, Verbosity::COMPLAIN ) { |msg, *_| @warned << msg }

    configurator = double(
      'configurator',
      project_build_vendor_ceedling_path: 'build/vendor/ceedling', project_use_mocks: true,
      project_use_partials: false, project_use_test_preprocessor_tests: true,
      cmock_mock_prefix: 'mock_', cmock_mock_suffix: '', extension_object: FilenameExtension.new( '.o' )
    )

    file_wrapper  = FileWrapper.new( loginator: loginator, verbosinator: verbosinator )
    substitutions = TestSubstitutions.new( configurator: configurator )

    @doctor = BuildStepDoctor.new(
      loginator:                   loginator,
      header_collision_specialist: HeaderCollisionSpecialist.new(
        configurator: configurator, test_substitutions: substitutions, gcc_dependency_parser: GccDependencyParser.new, file_wrapper: file_wrapper
      ),
      missing_symbol_specialist:   MissingSymbolSpecialist.new( configurator: configurator, file_wrapper: file_wrapper ),
      duplicate_symbol_specialist: DuplicateSymbolSpecialist.new( configurator: configurator ),
      partial_name_specialist:     PartialNameSpecialist.new( configurator: configurator, file_wrapper: file_wrapper ),
      include_depth_specialist:    IncludeDepthSpecialist.new( file_wrapper: file_wrapper ),
      prerequisite_header_specialist: PrerequisiteHeaderSpecialist.new( configurator: configurator ),
      assembly_header_specialist:  AssemblyHeaderSpecialist.new( test_substitutions: substitutions, file_wrapper: file_wrapper ),
      untested_source_specialist:  UntestedSourceSpecialist.new
    ).tap( &:setup )

    @testable = TestInvokerTypes::Testable.new( name: 'a_test', paths: { build: File.join( @root, 'build' ), mocks: File.join( @root, 'build', 'mocks' ) } )
  end

  after(:each) do
    FileUtils.rm_rf( @root )
  end

  def write(relative, text)
    path = File.join( @root, relative )
    FileUtils.mkdir_p( File.dirname( path ) )
    File.write( path, text )
    path
  end

  # Compiles `source` with `-MMD`, as Ceedling's default test compiler does, and returns
  # the output of a compilation that must fail
  def compile_failing(compiler, source, includes:)
    deps   = File.join( @root, 'a_test.d' )
    args   = includes.map { |dir| "-I#{File.join( @root, dir )}" }
    output, status = Open3.capture2e( compiler, *args, '-MMD', '-MF', deps, '-c', source, '-o', File.join( @root, 'a_test.o' ) )

    expect( status.success? ).to be( false ), "expected #{compiler} to fail on #{source}, but it compiled:\n#{output}"
    [output, deps]
  end

  # Expands `source` with `-E`, as Ceedling's full preprocessor does, and returns the output of an
  # expansion that must fail
  def preprocess_failing(compiler, source, includes:)
    args   = includes.map { |dir| "-I#{File.join( @root, dir )}" }
    output, status = Open3.capture2e( compiler, *args, '-E', source, '-o', File.join( @root, 'a_test.i' ) )

    expect( status.success? ).to be( false ), "expected #{compiler} to fail on #{source}, but it expanded:\n#{output}"
    output
  end

  # Compiles each source to an object, then links them, returning the output of a link
  # that must fail and the objects it linked
  def link_failing(compiler, *sources)
    objects = sources.map do |source|
      object = source.sub( /\.c\z/, '.o' )
      output, status = Open3.capture2e( compiler, '-c', source, '-o', object )
      expect( status.success? ).to be( true ), "#{compiler} failed to compile #{source}:\n#{output}"
      object
    end

    output, status = Open3.capture2e( compiler, *objects, '-o', File.join( @root, 'a_test.out' ) )
    expect( status.success? ).to be( false ), "expected #{compiler} to fail linking, but it linked:\n#{output}"
    [output, objects]
  end

  def diagnose_link(output, objects)
    @doctor.diagnose( step: :link, output: output, inputs: { testable: @testable, objects: objects } )
  end

  def diagnose_compile(output, deps)
    @doctor.diagnose( step: :compile, output: output, inputs: { testable: @testable, dependencies: deps } )
  end

  # Hands over a compile that fails with header copies, as one the build got past without them.
  # Returns the output.
  def diagnose_repaired(compiler, source, copied:, includes:)
    @testable.filepath = 'test/a_test.c'
    output, deps = compile_failing( compiler, source, includes: includes )
    inputs = { testable: @testable, source: source, dependencies: deps, copied: copied, copies_kept: false }
    @doctor.diagnose( step: :compile, outcome: :repaired, output: output, inputs: inputs )
    return output
  end

  # Guidance for a failure that stops the build would mislead where the build goes on
  it 'answers a repaired step with one diagnosis alone, which answers no other outcome' do
    diagnoses = @doctor.instance_variable_get( :@diagnoses )
    outcomes  = diagnoses.to_h { |diagnosis| [diagnosis.name, diagnosis.outcomes] }

    expect( outcomes.size ).to be > 1
    expect( outcomes.delete( :rejected_header_copies ) ).to eq( [:repaired] )
    expect( outcomes.values.uniq ).to eq( [[:failure]] )
  end

  %w[gcc clang].each do |compiler|
    context "compiling with #{compiler}" do
      before(:each) do
        skip "#{compiler} is not installed or not in PATH" unless self.class.compiler_available?( compiler )
      end

      it 'explains two neighboring headers that define one struct' do
        write( 'include/a.h', "struct shared { int a; };\n" )
        write( 'include/b.h', "struct shared { int b; };\n" )
        write( 'include/c.h', "int unrelated;\n" )
        source = write( 'test/a_test.c', "#include \"a.h\"\n#include \"b.h\"\n#include \"c.h\"\n" )

        diagnose_compile( *compile_failing( compiler, source, includes: ['include'] ) )

        expect( @logged.size ).to eq( 1 )
        expect( @logged.first ).to include( "involving 'b.h' and 'a.h'.", "the directory '#{File.join( @root, 'include' )}/'" )
        expect( @logged.first ).not_to include( 'c.h' )
      end

      it 'explains a mocked header whose real content also reaches the compilation' do
        gpio = write( 'library/gpio.h', "struct gpio { int pin; };\n" )
        # The definitions differ, since C23 lets an identical struct be redefined
        write( 'mocks/mock_gpio.h', "struct gpio { int line; };\n" )
        write( 'library/driverlib.h', "#include \"gpio.h\"\n" )
        source = write( 'test/a_test.c', "#include \"mock_gpio.h\"\n#include \"driverlib.h\"\n" )

        @testable.mocks = { gpio: TestInvokerTypes::MockDetails.new( name: 'gpio', source: gpio, partial: false ) }

        diagnose_compile( *compile_failing( compiler, source, includes: ['mocks', 'library'] ) )

        expect( @logged ).to include( a_string_including( "'gpio.h'", "'#{gpio}'" ) )
        expect( @logged ).not_to include( a_string_including( 'shares the directory' ) )
      end

      # A copy names its original through #line, so the output gives both arrivals one path
      it 'explains a header read twice, as a copy and as the original, that the build repaired' do
        helper = write( 'src/drivers/helper.h', "#pragma once\nstruct helper { int x; };\nenum { HELPER_ONE = 1 };\n" )
        write( 'src/drivers/util.h', "#pragma once\n#include \"helper.h\"\n" )
        write( 'copies/helper.h', "#line 1 \"#{helper}\"\n#{File.read( helper )}" )
        source = write( 'src/app.c', "#include \"helper.h\"\n#include \"util.h\"\n" )

        output = diagnose_repaired( compiler, source, copied: { helper => 'helper.h' }, includes: ['copies', 'src/drivers'] )

        first = output.lines.map( &:strip ).find { |line| line.include?( ': error: ' ) }
        expect( @warned ).to eq( [
          "'test/a_test.c' may call real inline functions in place of their mocks. '#{source}' does not compile with the header copies " \
          "that keep them out of this test, so Ceedling built it without the copies.\n\n" \
          "HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals. Its output appears to report one header read twice, " \
          "as a copy and as the original. Its first error was: #{first}\n\n" \
          "Give '#{helper}' an include guard: #ifndef, #define on the next line, and #endif at the end of the file. " \
          "'#pragma once' does not match a copy with its original. The guard keeps the one read first, and only the copy reaches the mock. " \
          "In the file that did not compile, #include this header as <helper.h>, ahead of any header that includes it.\n"
        ] ), "from #{compiler}'s output:\n#{output}"
        # Clang on Windows joins a header found beside its includer with a backslash
        expect( first.tr( '\\', '/' ) ).to start_with( "#{helper}:" )
        expect( @logged ).to eq( [] )
      end

      # The source has a fault of its own, so the originals fail as well
      it 'explains a header read twice where the build stops' do
        # An enumerator can't be defined twice. C23 lets an identical struct be redefined.
        helper = write( 'src/drivers/helper.h', "#pragma once\nenum { HELPER_ONE = 1 };\n" )
        write( 'src/drivers/util.h', "#pragma once\n#include \"helper.h\"\n" )
        write( 'copies/helper.h', "#line 1 \"#{helper}\"\n#{File.read( helper )}" )
        source = write( 'src/app.c', "#include \"helper.h\"\n#include \"util.h\"\nbroken;\n" )

        output, deps = compile_failing( compiler, source, includes: ['copies', 'src/drivers'] )
        @doctor.diagnose( step: :compile, output: output, inputs: { testable: @testable, source: source, dependencies: deps, copied: { helper => 'helper.h' } } )

        expect( @logged.size ).to eq( 1 ), "expected one prescription from #{compiler}'s output:\n#{output}"
        expect( @logged.first ).to start_with( "'#{source}' did not compile. The compiler output appears to report '#{helper}' read twice" )
      end

      it 'explains an assembly source that finds no header beside a mocked one' do
        mocked = write( 'src/hal/port.h', "int port(void);\n" )
        write( 'src/hal/fast_util.h', "#define UTIL 1\n" )
        source = write( 'src/asm/fast.S', "#include \"fast_util.h\"\n" )
        @testable.mocks = { port: TestInvokerTypes::MockDetails.new( name: 'port', filepath: mocked, path: File.dirname( mocked ), source: mocked, input: mocked, partial: false ) }

        output, = compile_failing( compiler, source, includes: [] )
        @doctor.diagnose( step: :assemble, output: output, inputs: { testable: @testable, source: source } )

        expect( @logged.size ).to eq( 1 ), "expected one prescription from #{compiler}'s output:\n#{output}"
        expect( @logged.first ).to end_with( "Add '#{File.join( @root, 'src/hal' )}/' to :paths ↳ :include.\n" )
      end

      it 'explains a header copy that can\'t reach a file its original reaches, which the build repaired' do
        write( 'src/drivers/limits/local.h', "#define LOCAL 1\n" )
        helper = write( 'src/drivers/helper.h', "#pragma once\n#include \"limits/local.h\"\n" )
        write( 'copies/helper.h', "#line 1 \"#{helper}\"\n#{File.read( helper )}" )
        source = write( 'src/app.c', "#include \"helper.h\"\n" )

        output = diagnose_repaired( compiler, source, copied: { helper => 'helper.h' }, includes: ['copies'] )

        first = output.lines.map( &:strip ).find { |line| line.include?( ' error: ' ) }
        expect( @warned ).to eq( [
          "'test/a_test.c' may call real inline functions in place of their mocks. '#{source}' does not compile with the header copies " \
          "that keep them out of this test, so Ceedling built it without the copies.\n\n" \
          "HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals. Its first error was: #{first}\n"
        ] ), "from #{compiler}'s output:\n#{output}"
        expect( first ).to start_with( "#{helper}:2:" )
        expect( @logged ).to eq( [] )
      end

      it 'explains a forwarding header whose own directory comes first in the search paths' do
        forwarding = write( 'esp32/freertos/timers.h', "#include <timers.h>\n" )
        kernel     = write( 'kernel/timers.h', "int xTimerStart(int t);\n" )
        source     = write( 'test/a_test.c', "#include \"timers.h\"\n" )
        includes   = ['esp32/freertos', 'kernel']

        output, = compile_failing( compiler, source, includes: includes )
        search_paths = includes.map { |dir| File.join( @root, dir ) }
        @doctor.diagnose( step: :compile, output: output, inputs: { testable: @testable, search_paths: search_paths } )

        expect( @logged.size ).to eq( 1 ), "expected one prescription from #{compiler}'s output:\n#{output}"
        expect( @logged.first ).to include( "'#{forwarding}' includes <timers.h>", "'#{kernel}' is later in the search paths." )
      end

      it 'explains a symbol no linked object defines' do
        test = write( 'build/a_test.c', "int gpio_init(void);\nint main(void) { return gpio_init(); }\n" )

        diagnose_link( *link_failing( compiler, test ) )

        expect( @logged.size ).to eq( 1 )
        expect( @logged.first ).to start_with( 'The linker output appears to report missing symbols.' )
      end

      it 'names an inline function that a mock left out' do
        header = write( 'src/gpio.h', "extern inline int gpio_init(void) { return 1; }\n" )
        copy   = write( 'build/mocks/gpio.h', "extern int gpio_init(void);\n" )
        mock   = write( 'build/mocks/mock_gpio.c', "#include \"mock_gpio.h\"\n" )
        test   = write( 'build/a_test.c', "#include \"mocks/gpio.h\"\nint main(void) { return gpio_init(); }\n" )

        output, objects = link_failing( compiler, test )
        @doctor.diagnose( step: :link, output: output, inputs: { testable: @testable, objects: objects, mocked_headers: { header => [copy, mock] } } )

        expect( @logged.size ).to eq( 1 )
        expect( @logged.first ).to include( "This test mocks '#{header}', and CMock left its inline function gpio_init() out of the mock." )
      end

      it 'gives no missing-symbols guidance for a symbol defined twice' do
        test  = write( 'build/a_test.c', "int gpio_init(void) { return 0; }\nint main(void) { return gpio_init(); }\n" )
        other = write( 'build/gpio.c', "int gpio_init(void) { return 1; }\n" )

        diagnose_link( *link_failing( compiler, test, other ) )

        expect( @logged ).not_to include( a_string_including( 'missing symbols' ) )
        expect( @logged.size ).to eq( 1 )
        expect( @logged.first ).to start_with( 'The linker output appears to report a symbol defined more than once.' )
        expect( @logged.first ).not_to include( 'links both' )
      end

      it 'names a mock linked beside the source it stands in for' do
        test   = write( 'build/a_test.c', "int gpio_init(void);\nint main(void) { return gpio_init(); }\n" )
        mock   = write( 'build/mock_gpio.c', "int gpio_init(void) { return 0; }\n" )
        source = write( 'build/gpio.c', "int gpio_init(void) { return 1; }\n" )

        diagnose_link( *link_failing( compiler, test, mock, source ) )

        expect( @logged.size ).to eq( 1 )
        expect( @logged.first ).to include( "This test links both 'mock_gpio.o' and 'gpio.o'" )
      end

      # FreeRTOS guards nearly every public header against inclusion before FreeRTOS.h
      it 'explains a header to be mocked that guards against inclusion before a prerequisite header' do
        guarded = write( 'rtos/include/task.h', "#ifndef INC_FREERTOS_H\n    #error \"include FreeRTOS.h must appear in source files before include task.h\"\n#endif\nvoid vTaskDelay(int ticks);\n" )

        output = preprocess_failing( compiler, guarded, includes: ['rtos/include'] )
        @doctor.diagnose( step: :preprocess, output: output, inputs: { role: :mock, source: guarded, search_paths: [] } )

        expect( @logged.size ).to eq( 1 ), "expected one prescription from #{compiler}'s output:\n#{output}"
        expect( @logged.first ).to include( "an #error directive in '#{guarded}'", "before 'FreeRTOS.h'.", '`-include FreeRTOS.h`' )
      end

      it 'explains a header to be mocked whose included header guards against inclusion before a prerequisite header' do
        guarded = write( 'rtos/include/task.h', "#ifndef INC_FREERTOS_H\n    #error \"include FreeRTOS.h must appear in source files before include task.h\"\n#endif\n" )
        queue   = write( 'rtos/include/queue.h', "#include \"task.h\"\n" )

        output = preprocess_failing( compiler, queue, includes: ['rtos/include'] )
        @doctor.diagnose( step: :preprocess, output: output, inputs: { role: :mock, source: queue, search_paths: [] } )

        expect( @logged.size ).to eq( 1 ), "expected one prescription from #{compiler}'s output:\n#{output}"
        expect( @logged.first ).to include( "an #error directive in '#{guarded}'" )
      end

      it 'gives no prerequisite guidance for the expansion of a test file' do
        write( 'rtos/include/task.h', "#ifndef INC_FREERTOS_H\n    #error \"include FreeRTOS.h must appear in source files before include task.h\"\n#endif\n" )
        source = write( 'test/test_task.c', "#include \"task.h\"\n" )

        output = preprocess_failing( compiler, source, includes: ['rtos/include'] )
        @doctor.diagnose( step: :preprocess, output: output, inputs: { role: :test, source: source, search_paths: [] } )

        expect( @logged ).to eq( [] )
      end

      it 'explains a generated mock whose header guards against inclusion before a prerequisite header' do
        guarded = write( 'rtos/include/task.h', "#ifndef INC_FREERTOS_H\n    #error \"include FreeRTOS.h must appear in source files before include task.h\"\n#endif\nvoid vTaskDelay(int ticks);\n" )
        write( 'build/mocks/mock_task.h', "#include \"task.h\"\n" )
        source = write( 'build/mocks/mock_task.c', "#include \"mock_task.h\"\n" )

        output, = compile_failing( compiler, source, includes: ['build/mocks', 'rtos/include'] )
        @doctor.diagnose( step: :compile, output: output, inputs: { source: source, testable: @testable } )

        expect( @logged.size ).to eq( 1 ), "expected one prescription from #{compiler}'s output:\n#{output}"
        expect( @logged.first ).to include( "/mock_task.c' did not compile. ", "an #error directive in '#{guarded}', which the generated mock includes" )
        expect( @logged.first ).to end_with( "Add 'FreeRTOS.h' to :cmock ↳ :includes_h_pre_orig_header, so the generated mock includes it before the header.\n" )
      end

      it 'gives no prerequisite guidance for a test file that includes a guarded header first' do
        write( 'rtos/include/task.h', "#ifndef INC_FREERTOS_H\n    #error \"include FreeRTOS.h must appear in source files before include task.h\"\n#endif\n" )
        source = write( 'test/test_task.c', "#include \"task.h\"\n" )

        output, = compile_failing( compiler, source, includes: ['rtos/include'] )
        @doctor.diagnose( step: :compile, output: output, inputs: { source: source, testable: @testable } )

        expect( @logged ).to eq( [] )
      end

      it 'prescribes nothing for an error that is no collision' do
        write( 'include/a.h', "int a;\n" )
        write( 'include/b.h', "int b;\n" )
        source = write( 'test/a_test.c', "#include \"a.h\"\n#include \"b.h\"\nint f(void) { return undeclared; }\n" )

        diagnose_compile( *compile_failing( compiler, source, includes: ['include'] ) )

        expect( @logged ).to eq( [] )
      end
    end
  end

  # A test file whose Partials macro builds a name nothing declares, compiled against the real
  # ceedling.h. The compiler reports the built name, which the specialist recognizes.
  context "a Partials macro naming nothing, with Partials enabled" do
    before(:each) do
      configurator = double( 'configurator', project_use_partials: true )
      nobody       = double( 'specialist', diagnoses: [] )
      file_wrapper = FileWrapper.new( loginator: double( 'loginator' ).as_null_object, verbosinator: double( 'verbosinator', should_output?: false ) )

      @doctor = BuildStepDoctor.new(
        loginator: @loginator, header_collision_specialist: nobody, missing_symbol_specialist: nobody,
        duplicate_symbol_specialist: nobody, partial_name_specialist: PartialNameSpecialist.new( configurator: configurator, file_wrapper: file_wrapper ),
        include_depth_specialist: nobody, prerequisite_header_specialist: nobody, assembly_header_specialist: nobody, untested_source_specialist: nobody
      ).tap( &:setup )
    end

    def compile_test(compiler, body)
      source = write( 'test/a_test.c', "#include \"ceedling.h\"\n#{body}" )
      output, status = Open3.capture2e(
        compiler, "-I#{File.expand_path( '../../lib/ceedling', __dir__ )}", '-DCEEDLING_PARTIALS_PREFIX=ceedling_partial_', '-c', source, '-o', File.join( @root, 'a_test.o' )
      )
      expect( status.success? ).to be( false ), "expected #{compiler} to fail on #{source}, but it compiled:\n#{output}"

      @doctor.diagnose( step: :compile, output: output, inputs: { testable: @testable, source: source } )
    end

    before(:each) { @testable = TestInvokerTypes::Testable.new( name: 'a_test', filepath: File.join( @root, 'test', 'a_test.c' ), paths: {} ) }

    %w[gcc clang].each do |compiler|
      context "compiling with #{compiler}" do
        before(:each) do
          skip "#{compiler} is not installed or not in PATH" unless self.class.compiler_available?( compiler )
        end

        it 'explains a promoted variable PARTIAL_LOCAL_VAR() misspells' do
          compile_test( compiler, "int f(void) { return PARTIAL_LOCAL_VAR(tick, cnt); }\n" )

          expect( @logged.size ).to eq( 1 )
          expect( @logged.first ).to include( 'PARTIAL_LOCAL_VAR() builds' )
        end

        it 'explains a type PARTIAL_TYPE() misspells' do
          compile_test( compiler, "int f(void) { PARTIAL_TYPE(ticker, ctx) copy; return sizeof( copy ); }\n" )

          expect( @logged.size ).to eq( 1 )
          expect( @logged.first ).to include( 'PARTIAL_TYPE() or PARTIAL_LOCAL_TYPE() names' )
        end

        it 'prescribes nothing for an ordinary undeclared name' do
          compile_test( compiler, "int f(void) { return undeclared; }\n" )

          expect( @logged ).to eq( [] )
        end
      end
    end
  end
end
