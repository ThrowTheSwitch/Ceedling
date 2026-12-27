# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Headers Found Through Search Paths as the Compiler Finds Them
## =============================================================
##
## A test's #include names a header by its path below a search path, and the compiler
## joins each search path with that path in turn. Ceedling finds a mock's header, and
## checks a test's plain #includes, the same way, so a search path need not list every
## directory below it.
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "header_search"

  # Merging adds to a list, so the new project's own include paths are removed first.
  # Include paths come only through `include_paths`, since `extra` merges onto them.
  def configure(include_paths, preprocessor, extra = {})
    configure_include_paths( *include_paths )
    @c.merge_project_yml_for_test( { :project => { :use_test_preprocessor => preprocessor } }.merge( extra ) )
  end

  # A preprocessed test's mock keeps the #include the test wrote. A header of the path its
  # mirrored place would name, below an earlier search path, is a different header.
  it "mocks and includes the header a preprocessed test's #include names, not one of its mirrored path in an earlier search path" do
    in_project do
      write( 'test/support/hal/foo.h', CFixtures.mockable_header( 'fake_read' ) )
      write( 'inc/hal/foo.h', CFixtures.mockable_header( 'foo_read' ) )
      write( 'test/test_c.c', CFixtures.test_file( 'mock_foo.h', body: "void test_reads(void) { foo_read_ExpectAndReturn(5); TEST_ASSERT_EQUAL_INT(5, foo_read()); }\n" ) )
      configure( ['inc/**'], :all, { :paths => { :support => ['test/support'] } } )

      build_passing
      expect(File.read( 'build/test/mocks/test/test_c/_t_/hal/mock_foo.h' )).to include( 'foo_read' )
    end
  end

  # The compiler joins a mock's #include with each search path in order, under test
  # preprocessing as without it
  [:none, :all].each do |preprocessor|
    it "mocks the header a mock's folder joins to first under :use_test_preprocessor #{preprocessor}" do
      in_project do
        write( 'test/support/hal/foo.h', CFixtures.mockable_header( 'fake_read' ) )
        write( 'inc/hal/foo.h', CFixtures.mockable_header( 'foo_read' ) )
        write( 'test/test_c.c', CFixtures.test_file( 'hal/mock_foo.h', body: "void test_reads(void) { fake_read_ExpectAndReturn(5); TEST_ASSERT_EQUAL_INT(5, fake_read()); }\n" ) )
        configure( ['inc/**'], preprocessor, { :paths => { :support => ['test/support'] } } )

        build_passing
      end
    end
  end

  it "mocks a header by a folder below a search path without naming the mock by it" do
    in_project do
      write( 'src/drivers/foo.h', CFixtures.mockable_header( 'foo_read' ) )
      write( 'test/test_c.c', CFixtures.test_file( 'drivers/mock_foo.h', body: "void test_reads(void) { foo_read_ExpectAndReturn(5); TEST_ASSERT_EQUAL_INT(5, foo_read()); }\n" ) )

      configure( ['src'], :none, { :cmock => { :mock_name_include_folder => false } } )
      expect(build_passing).to include( "Added search path 'src/drivers/'" )
    end
  end

  # A header only :files ↳ :include supplies sits in no search path's directory. The
  # directory a test's #include implies for it joins that test's search paths, last.
  describe "a header only :files supplies" do
    SENSOR_TEST = "void test_reads(void) { sensor_read_ExpectAndReturn(42); TEST_ASSERT_EQUAL_INT(42, sensor_read()); }\n"

    def sensor_project(include_line, include_paths: ['.'], files: ['+:src/**/*.h'], preprocessor: :none, treat_inlines: :exclude)
      write( 'src/path/to/sensor.h', CFixtures.mockable_header( 'sensor_read' ) )
      write( 'test/test_c.c', CFixtures.test_file( body: include_line + "\n" + SENSOR_TEST ) )
      configure( include_paths, preprocessor, { :files => { :include => files }, :cmock => { :treat_inlines => treat_inlines } } )
    end

    [:none, :mocks, :all].each do |preprocessor|
      [:exclude, :include].each do |treat_inlines|
        context "with :use_test_preprocessor #{preprocessor} and :treat_inlines #{treat_inlines}" do
          it "mocks it through the folder its #include names below a search path" do
            in_project do
              sensor_project( '#include "src/path/to/mock_sensor.h"', preprocessor: preprocessor, treat_inlines: treat_inlines )
              expect(build_passing).to_not include( 'Added search path' )
            end
          end

          it "mocks it by its bare name through the directory its #include implies" do
            in_project do
              sensor_project( '#include "mock_sensor.h"', preprocessor: preprocessor, treat_inlines: treat_inlines )
              expect(build_passing).to include(
                "Added search path 'src/path/to/' for 'test/test_c.c' after every configured search path, so \"sensor.h\" reaches 'src/path/to/sensor.h'."
              )
            end
          end
        end
      end
    end

    it "mocks it through its folder when no search path reaches that folder, through the directory it is measured from" do
      in_project do
        write( 'inc/other.h', CFixtures.mockable_header( 'other' ) )
        sensor_project( '#include "src/path/to/mock_sensor.h"', include_paths: ['inc'] )
        expect(build_passing).to include( "Added search path './' for 'test/test_c.c'" )
      end
    end

    it "mocks it through a folder that starts at a search path, through the directory that folder is measured from" do
      in_project do
        sensor_project( '#include "src/path/to/mock_sensor.h"', include_paths: ['src'] )
        expect(build_passing).to include( "Added search path './' for 'test/test_c.c'" )
      end
    end

    it "includes it in the runner through the directory its #include implies" do
      in_project do
        write( 'src/path/to/sensor_types.h', "typedef int sensor_value_t;\n" )
        sensor_project( "#include \"sensor_types.h\"\n#include \"mock_sensor.h\"\nvoid test_type(void) { sensor_value_t v = 3; TEST_ASSERT_EQUAL_INT(3, v); }",
                        files: ['+:src/**/*.h'] )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to eq(0), output
        expect(output).to match(/PASSED:\s+2/)
      end
    end

    it "never lets the directory it adds shadow a configured header" do
      in_project do
        write( 'inc/config.h', "#define CONFIG_MAGIC 1\n" )
        write( 'src/path/to/config.h', "#define CONFIG_MAGIC 2\n" )
        sensor_project( "#include \"config.h\"\n#include \"mock_sensor.h\"\nvoid test_config(void) { TEST_ASSERT_EQUAL_INT(1, CONFIG_MAGIC); }",
                        include_paths: ['inc'], files: ['+:src/path/to/sensor.h'] )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to eq(0), output
        expect(output).to match(/PASSED:\s+2/)
      end
    end

    it "can't be mocked once a subtractive entry removes it" do
      in_project do
        sensor_project( '#include "mock_sensor.h"', files: ['+:src/**/*.h', '-:src/path/to/sensor.h'] )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to_not eq(0)
        expect(output).to include( 'Found no file `sensor.h` in search paths.' )
      end
    end

    # The compiler rejects such an #include, and so does the build
    it "adds no search path for an #include that spells a search path's own directory into it" do
      in_project do
        write( 'src/x.h', "#define X_MAGIC 3\n" )
        write( 'test/test_c.c', CFixtures.test_file( 'src/x.h', body: "void test_x(void) { TEST_ASSERT_EQUAL_INT(3, X_MAGIC); }\n" ) )
        configure( ['src'], :none )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to_not eq(0)
        expect(output).to_not include( 'Added search path' )
      end
    end
  end

  # glibc's socket.h sits in a multiarch directory of forwarding headers that GCC searches
  # on its own
  describe "a system header below a multiarch directory" do
    before(:each) do
      multiarch = `gcc -print-multiarch 2>#{File::NULL}`.strip
      @multiarch_dir = "/usr/include/#{multiarch}"
      skip "no glibc sys/socket.h below a multiarch directory" if multiarch.empty? or !File.exist?( File.join( @multiarch_dir, 'sys/socket.h' ) )
    end

    SOCKET_TEST = "void test_socket(void) { socket_ExpectAndReturn(1, 2, 3, 4); TEST_ASSERT_EQUAL_INT(4, socket(1, 2, 3)); }\n"

    def socket_project(include_line, include_paths:, files: [], preprocessor: :all, cmock: {})
      write( 'test/test_c.c', CFixtures.test_file( '<errno.h>', body: include_line + "\n" + SOCKET_TEST ) )
      configure( include_paths, preprocessor, { :files => { :include => files }, :cmock => { :treat_externs => :include }.merge( cmock ) } )
    end

    def socket_header
      return File.join( @multiarch_dir, 'sys/socket.h' )
    end

    it "mocks it by its subdirectory below the multiarch directory a search path lists" do
      in_project do
        socket_project( '#include "sys/mock_socket.h"', include_paths: [@multiarch_dir] )
        build_passing
      end
    end

    it "mocks it by its subdirectory through the directory its #include implies, when only :files lists it" do
      in_project do
        socket_project( '#include "sys/mock_socket.h"', include_paths: ['test'], files: [File.join( @multiarch_dir, 'sys/socket.h' )] )
        # Ceedling spells a path outside the project from the working directory
        expect(build_passing).to match( /Added search path '[^']*#{Regexp.escape( @multiarch_dir )}\/' for 'test\/test_c\.c'/ )
      end
    end

    # A failed lookup stops the build in stage 2 without test preprocessing, and later with it
    [:none, :all].each do |preprocessor|
      it "adds no search path for its bare name, and its error at :use_test_preprocessor #{preprocessor} names the #include that reaches it" do
        in_project do
          socket_project( '#include "mock_socket.h"', include_paths: ['test'], files: [socket_header], preprocessor: preprocessor )

          output = @c.ceedling_build_exec( "test:all" )
          expect(@c.last_exit_status).to_not eq(0)
          expect(output).to include(
            "Found no file `socket.h` in search paths. `#include \"mock_socket.h\"` in test/test_c.c needs search path '#{@multiarch_dir}/sys'. " \
            "Because this search path is outside the working directory and could cause shadowing of other headers, " \
            "Ceedling won't add the full search path. Instead, reference the parent folder, as in `#include \"sys/mock_socket.h\"`."
          )
          expect(output).to_not include( 'Added search path' )
        end
      end
    end

    # Captured output loses the option's arrow under a locale without UTF-8
    def naming_option(text)
      return Regexp.new( Regexp.escape( text ).gsub( Regexp.escape( ':cmock ↳ ' ) ) { ':cmock\s*\S*\s*' } )
    end

    it "names the option a mock without its folder needs in its error" do
      in_project do
        socket_project( '#include "sys/mock_socket.h"', include_paths: ['test'], files: [socket_header], cmock: { :mock_name_include_folder => false } )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to_not eq(0)
        expect(output).to match( naming_option(
          "Found no file `sys/socket.h` in search paths. `#include \"sys/mock_socket.h\"` in test/test_c.c needs search path '#{@multiarch_dir}/sys', " \
          "since its mock writes `#include \"socket.h\"` with :cmock ↳ :mock_name_include_folder disabled."
        ) )
        expect(output).to match( naming_option( 'Instead, enable :cmock ↳ :mock_name_include_folder and reference the parent folder' ) )
      end
    end

    # The lookup tries each header extension, and its error names the last
    it "explains a plain #include's bare name in its error with more than one header extension" do
      in_project do
        write( 'test/test_c.c', CFixtures.test_file( 'socket.h', body: "void test_nothing(void) { TEST_ASSERT_EQUAL_INT(1, 1); }\n" ) )
        configure( ['test'], :none, { :files => { :include => [socket_header] }, :extension => { :header => ['.h', '.hpp'] } } )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to_not eq(0)
        expect(output).to include(
          "Found no file `socket.hpp` in search paths. `#include \"socket.h\"` in test/test_c.c needs search path '#{@multiarch_dir}/sys'."
        )
      end
    end

    # Stage 2 reads the #include from the file's text, and only a failed lookup reports it
    it "says nothing of a bare name test preprocessing removes" do
      in_project do
        write( 'test/test_c.c', UNITY_TEST_PREAMBLE + "#ifdef NEVER_DEFINED\n#include \"mock_socket.h\"\n#endif\n" \
                                "void test_nothing(void) { TEST_ASSERT_EQUAL_INT(1, 1); }\n" )
        configure( ['test'], :all, { :files => { :include => [socket_header] } } )

        expect(build_passing).to_not include( 'needs search path' )
      end
    end

    it "can't mock it by its subdirectory through /usr/include alone" do
      skip "this system links sys/socket.h into /usr/include itself" if File.exist?( '/usr/include/sys/socket.h' )

      in_project do
        socket_project( '#include "sys/mock_socket.h"', include_paths: ['/usr/include'] )

        output = @c.ceedling_build_exec( "test:all" )
        expect(@c.last_exit_status).to_not eq(0)
        expect(output).to include( 'Found no file `sys/socket.h` in search paths.' )
      end
    end
  end

  # The runner includes a header by the text that reaches it, which only a text read
  # of the generated file can show. The contract rows hold the rest: what a generated file reaches.
  describe "a generated file's #includes" do
    # A quoted #include looks beside the test file first, and the test's own compile finds that
    # header. A header there that no search path reaches is another header than the search paths'
    # of the same name, so the runner includes it by its absolute path.
    it "include in the runner the header beside the test, never one of its name a search path finds" do
      in_project do
        write( 'test/drivers/foo.h', CFixtures.guarded_header( 'TFOO_H', '#define WHICH 1' ) )
        write( 'src/drivers/foo.h', CFixtures.guarded_header( 'SFOO_H', '#define WHICH 2' ) )
        write( 'src/other.h', CFixtures.mockable_header( 'other_read' ) )
        write( 'test/test_b.c', CFixtures.test_file( 'drivers/foo.h', 'mock_other.h', body: "void test_b(void) { TEST_ASSERT_EQUAL_INT(1, WHICH); }\n" ) )

        configure( ['src/'], :none )
        @c.remove_project_yml_option_for_test( :paths, :test )
        @c.merge_project_yml_for_test( { :paths => { :test => ['test/'] } } )
        build_passing

        runner = File.readlines( Dir.glob( 'build/test/runners/**/test_b_runner.c' ).first ).select { |line| line.include?( 'foo.h' ) }
        expect(runner).to eq( ["#include \"#{File.expand_path( 'test/drivers/foo.h' )}\"\n"] )
      end
    end

    # Ceedling generates a Partial's header into the build root, where the compiler's -I reaches
    # it by its filename. The runner names it so, never by its absolute path.
    [:none, :mocks, :all].each do |preprocessor|
      it "include in the runner a Partial's generated header by its filename under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/calc.h', CFixtures.guarded_header( 'CALC_H', 'int calc(int a);' ) )
          write( 'src/calc.c', CFixtures.module_source( 'calc.h', 'static int twice(int a) { return 2 * a; }', 'int calc(int a) { return twice( a ) + 1; }' ) )
          write( 'test/test_calc.c', CFixtures.test_file( 'TEST_PARTIAL_ALL_MODULE(calc)', body: "void test_twice(void) { TEST_ASSERT_EQUAL_INT(6, twice( 3 )); }\n", preamble: :partials ) )

          configure( ['src'], preprocessor, { :project => { :use_test_preprocessor => preprocessor, :use_partials => true } } )
          build_passing

          runner = File.readlines( Dir.glob( 'build/test/runners/**/test_calc_runner.c' ).first ).select { |line| line.include?( 'ceedling_partial_calc_impl.h' ) }
          expect(runner).to eq( ["#include \"ceedling_partial_calc_impl.h\"\n"] )
        end
      end
    end
  end

  # CMock writes its copy of a header beside the mock with :treat_inlines :include. The mock
  # directory is a search path, but never one a real header is found through.
  it "mocks a header from the project, never from CMock's copy of it, on later builds" do
    in_project do
      write( 'src/foo.h', CFixtures.mockable_header( 'foo_read' ) )
      write( 'test/test_c.c', CFixtures.test_file( 'mock_foo.h', body: "void test_reads(void) { foo_read_ExpectAndReturn(5); TEST_ASSERT_EQUAL_INT(5, foo_read()); }\n" ) )

      configure( ['src'], :none, { :cmock => { :treat_inlines => :include } } )
      build_passing
      expect(build_passing).to_not include( 'may use the wrong file' )

      write( 'src/foo.h', CFixtures.mockable_header( 'foo_read', 'foo_more' ) )
      write( 'test/test_c.c', CFixtures.test_file( 'mock_foo.h', body: "void test_reads(void) { foo_more_ExpectAndReturn(6); TEST_ASSERT_EQUAL_INT(6, foo_more()); }\n" ) )
      build_passing
    end
  end

  # CMock's copy of a header outlives a switch to :exclude unless it is removed
  it "sees an edit to a mocked header after :treat_inlines changes from :include to :exclude" do
    in_project do
      header = ->(k) { CFixtures.guarded_header( 'FOO_H', "#define FOO_K #{k}", 'static inline int foo_peek(void) { return FOO_K; }', 'int foo_read(void);' ) }
      test   = ->(k) { CFixtures.test_file( 'drivers/mock_foo.h', body: "void test_k(void) { TEST_ASSERT_EQUAL_INT(#{k}, FOO_K); }\n" ) }

      write( 'src/drivers/foo.h', header.( 1 ) )
      write( 'test/test_c.c', test.( 1 ) )
      configure( ['src/**'], :mocks, { :cmock => { :treat_inlines => :include } } )
      build_passing

      configure( ['src/**'], :mocks, { :cmock => { :treat_inlines => :exclude } } )
      build_passing
      expect(Dir.glob( 'build/test/mocks/**/foo.h' )).to be_empty

      write( 'src/drivers/foo.h', header.( 2 ) )
      write( 'test/test_c.c', test.( 2 ) )
      build_passing
    end
  end

  # A fake of a header's inline function would collide with the header's own definition. Under
  # :treat_inlines :include a fake includes the header's inline-free copy beside it, as a mock does.
  describe "an FFF fake under :treat_inlines :include" do
    header = CFixtures.guarded_header( 'FOO_H', 'static inline int foo_peek(void) { return 7; }', 'int foo_read(void);' )
    test   = CFixtures.test_file( 'drivers/mock_foo.h', body: "void test_reads(void) { foo_read_fake.return_val = 3; foo_peek_fake.return_val = 9; " \
             "TEST_ASSERT_EQUAL_INT(3, foo_read()); TEST_ASSERT_EQUAL_INT(9, foo_peek()); }\n" )

    [:none, :mocks].each do |preprocessor|
      it "fakes a header's inline function under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foo.h', header )
          write( 'test/test_c.c', test )

          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => :include }, :plugins => { :enabled => ['fff'] } } )
          build_passing
        end
      end

      # A search path listing only the header's own directory reaches it by its filename alone
      it "fakes the inline function of a header its search path reaches by its filename under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foo.h', header )
          write( 'test/test_c.c', test )

          configure( ['src/drivers/**'], preprocessor, { :cmock => { :treat_inlines => :include }, :plugins => { :enabled => ['fff'] } } )
          build_passing
        end
      end
    end
  end

  # A test's mock root stays on its search path. A copy of a header the test no longer mocks
  # would shadow the header from there.
  describe "a header a test stops mocking under :treat_inlines :include" do
    header = ->(k) { CFixtures.guarded_header( 'FOO_H', "#define FOO_K #{k}", 'int foo_read(void);' ) }
    test   = ->(k, includes) { CFixtures.test_file( *includes, body: "void test_k(void) { TEST_ASSERT_EQUAL_INT(#{k}, FOO_K); }\n" ) }

    [[:none, [], ['drivers/mock_bar.h']], [:mocks, [], ['drivers/mock_bar.h']], [:tests, [], ['drivers/mock_bar.h']],
     [:all, [], ['drivers/mock_bar.h']], [:none, [], []], [:all, [], []],
     [:none, ['fff'], ['drivers/mock_bar.h']], [:all, ['fff'], ['drivers/mock_bar.h']]].each do |preprocessor, plugins, kept|
      remaining = kept.empty? ? 'no mock' : (plugins.empty? ? 'another mock' : 'another FFF fake')

      it "sees an edit to the header beside #{remaining} under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foo.h', header.( 1 ) )
          write( 'src/drivers/bar.h', CFixtures.mockable_header( 'bar_read' ) )
          write( 'test/test_c.c', test.( 1, ['drivers/mock_foo.h', 'drivers/mock_bar.h'] ) )
          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => :include }, :plugins => { :enabled => plugins } } )
          build_passing

          write( 'src/drivers/foo.h', header.( 2 ) )
          write( 'test/test_c.c', test.( 2, ['drivers/foo.h'] + kept ) )
          build_passing
        end
      end
    end

    # CMock names a mock and its copy with the header's own extension
    [:none, :all].each do |preprocessor|
      it "sees an edit to a header with another extension under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foox.hpp', header.( 1 ) )
          write( 'src/drivers/bar.h', CFixtures.mockable_header( 'bar_read' ) )
          write( 'test/test_c.c', test.( 1, ['drivers/mock_foox.hpp', 'drivers/mock_bar.h'] ) )
          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => :include }, :extension => { :header => ['.h', '.hpp'] } } )
          build_passing
          expect(build_passing).to_not include( 'Generating mock for' )

          write( 'src/drivers/foox.hpp', header.( 2 ) )
          write( 'test/test_c.c', test.( 2, ['drivers/foox.hpp', 'drivers/mock_bar.h'] ) )
          build_passing
        end
      end
    end

    # An FFF fake names its files as CMock names a mock's, with the header's own extension
    [:none, :all].each do |preprocessor|
      it "sees an edit to a header with another extension beside an FFF fake under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foox.hpp', header.( 1 ) )
          write( 'src/drivers/bar.h', CFixtures.mockable_header( 'bar_read' ) )
          write( 'test/test_c.c', test.( 1, ['drivers/mock_foox.hpp', 'drivers/mock_bar.h'] ) )
          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => :include }, :extension => { :header => ['.h', '.hpp'] }, :plugins => { :enabled => ['fff'] } } )
          build_passing
          expect(build_passing).to_not include( 'Generating mock for' )

          write( 'src/drivers/foox.hpp', header.( 2 ) )
          write( 'test/test_c.c', test.( 2, ['drivers/foox.hpp', 'drivers/mock_bar.h'] ) )
          build_passing
        end
      end
    end

    # A mock of a header with another extension leaves the same-named source in place, however
    # the test reaches the .h header that source implements
    it "links a named source beside a mock of a header with another extension whose stem another header shares" do
      in_project do
        write( 'src/drivers/foox.hpp', CFixtures.guarded_header( 'FOOX_HPP', '#define FOOX_K 1', 'int foox_read(void);' ) )
        write( 'src/drivers/foox.h', CFixtures.guarded_header( 'FOOX_H', 'int foox_c_api(void);' ) )
        write( 'src/drivers/foox.c', CFixtures.module_source( 'foox.h', 'int foox_c_api(void) { return 5; }' ) )
        write( 'src/drivers/bar.h', CFixtures.guarded_header( 'BAR_H', '#include "foox.h"' ) )
        write( 'test/test_c.c', CFixtures.test_file( 'drivers/bar.h', 'drivers/mock_foox.hpp', body: "TEST_SOURCE_FILE(\"src/drivers/foox.c\")\n" \
                                "void test_k(void) { TEST_ASSERT_EQUAL_INT(1, FOOX_K); TEST_ASSERT_EQUAL_INT(5, foox_c_api()); }\n" ) )
        configure( ['src/**'], :none, { :extension => { :header => ['.h', '.hpp'] } } )
        build_passing
      end
    end

    # Stage 4 places a stand-in for the mock under the extension the test's #include names
    it "places a stand-in for a mock of a header with another extension that the preprocessor reads under :use_test_preprocessor tests" do
      in_project do
        write( 'src/drivers/foox.hpp', header.( 1 ) )
        write( 'test/test_c.c', test.( 1, ['drivers/mock_foox.hpp'] ) )
        configure( ['src/**'], :tests, { :extension => { :header => ['.h', '.hpp'] } } )
        expect(build_passing).to_not include( 'Ceedling uses fallback preprocessing for it' )

        write( 'test/test_c.c', test.( 1, ['drivers/mock_foox.hpp'] ) + "// edited\n" )
        expect(build_passing).to_not include( 'Ceedling uses fallback preprocessing for it' )
      end
    end

    # Stage 4 sees the test's #includes before any mock is planned. A rebuild generates nothing.
    it "generates no mock again on a rebuild after the test stops mocking a header under :use_test_preprocessor all" do
      in_project do
        write( 'src/drivers/foo.h', header.( 1 ) )
        write( 'src/drivers/bar.h', CFixtures.mockable_header( 'bar_read' ) )
        write( 'test/test_c.c', test.( 1, ['drivers/mock_foo.h', 'drivers/mock_bar.h'] ) )
        configure( ['src/**'], :all, { :cmock => { :treat_inlines => :include } } )
        build_passing

        write( 'test/test_c.c', test.( 1, ['drivers/foo.h', 'drivers/mock_bar.h'] ) )
        build_passing
        expect(build_passing).to_not include( 'Generating mock for' )
      end
    end

    # Only the preprocessor names a mock whose #include a macro computes
    it "generates no mock again on a rebuild for a mock only the preprocessor names under :use_test_preprocessor all" do
      in_project do
        write( 'src/drivers/widget.h', CFixtures.guarded_header( 'WIDGET_H', 'int widget_read(void);' ) )
        write( 'test/test_c.c', UNITY_TEST_PREAMBLE + "#define WIDGET_MOCK \"drivers/mock_widget.h\"\n#include WIDGET_MOCK\n" \
                                "void test_w(void) { widget_read_ExpectAndReturn(7); TEST_ASSERT_EQUAL_INT(7, widget_read()); }\n" )
        configure( ['src/**'], :all, { :cmock => { :treat_inlines => :include } } )
        build_passing

        expect(build_passing).to_not include( 'Generating mock for' )
      end
    end

    # A same-named mock in another folder names no copy but its own
    it "sees an edit to a header the test stops mocking beside a same-named mock under :use_test_preprocessor all" do
      in_project do
        write( 'src/a/drivers/foo.h', CFixtures.guarded_header( 'AFOO_H', 'int fa_read(void);' ) )
        write( 'src/b/drivers/foo.h', header.( 1 ) )
        write( 'test/test_c.c', test.( 1, ['a/drivers/mock_foo.h', 'b/drivers/mock_foo.h'] ) )
        configure( ['src/**'], :all, { :cmock => { :treat_inlines => :include } } )
        build_passing

        write( 'src/b/drivers/foo.h', header.( 2 ) )
        write( 'test/test_c.c', test.( 2, ['a/drivers/mock_foo.h', 'b/drivers/foo.h'] ) )
        build_passing
      end
    end

    # The text names a mock the preprocessor no longer reaches
    it "sees an edit to a header a test's conditional #include stops mocking under :use_test_preprocessor all" do
      in_project do
        write( 'src/cfg.h', CFixtures.guarded_header( 'CFG_H', '#define USE_MOCK 1' ) )
        write( 'src/drivers/foo.h', header.( 1 ) )
        write( 'src/drivers/bar.h', CFixtures.mockable_header( 'bar_read' ) )
        conditional = ->(k) { UNITY_TEST_PREAMBLE + "#include \"cfg.h\"\n#include \"drivers/mock_bar.h\"\n#if USE_MOCK\n" \
                                "#include \"drivers/mock_foo.h\"\n#else\n#include \"drivers/foo.h\"\n#endif\n" \
                                "void test_k(void) { TEST_ASSERT_EQUAL_INT(#{k}, FOO_K); }\n" }
        write( 'test/test_c.c', conditional.( 1 ) )
        configure( ['src/**'], :all, { :cmock => { :treat_inlines => :include } } )
        build_passing

        write( 'src/cfg.h', CFixtures.guarded_header( 'CFG_H', '#define USE_MOCK 0' ) )
        write( 'src/drivers/foo.h', header.( 2 ) )
        write( 'test/test_c.c', conditional.( 2 ) )
        build_passing
      end
    end

    # CMock's own #include text reaches only its copy where a search path lists only the header's
    # own directory. Stage 4 reads a stand-in for the mock while its copy is set aside.
    [:tests, :all].each do |preprocessor|
      it "collects a rebuilt test's #includes through a mock whose header only its copy reaches by CMock's text under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foo.h', CFixtures.guarded_header( 'FOO_H', '#define FOO_K 1', 'static inline int foo_peek(void) { return 7; }', 'int foo_read(void);' ) )
          test_file = UNITY_TEST_PREAMBLE + "#include \"drivers/mock_foo.h\"\n#if FOO_K == 2\nTEST_SOURCE_FILE(\"nothere.c\")\n#endif\n" \
                      "void test_r(void) { foo_read_ExpectAndReturn(3); TEST_ASSERT_EQUAL_INT(3, foo_read()); }\n"
          write( 'test/test_c.c', test_file )
          configure( ['src/drivers/**'], preprocessor, { :cmock => { :treat_inlines => :include } } )
          build_passing

          write( 'test/test_c.c', test_file + "// edited\n" )
          expect(build_passing).to_not include( 'Ceedling uses fallback preprocessing for it' )
        end
      end
    end

    # A mocked header decides which other mocks the test needs, as stage 4 reads it
    it "sees an edit to a mocked header that decides the test's other mocks under :use_test_preprocessor all" do
      in_project do
        cfg  = ->(on) { CFixtures.guarded_header( 'CFG_H', "#{on ? '' : '//'}#define TWO_ON", 'int cfg_read(void);' ) }
        write( 'src/cfg.h', cfg.( false ) )
        write( 'src/two.h', CFixtures.mockable_header( 'two_read' ) )
        write( 'test/test_c.c', UNITY_TEST_PREAMBLE + "#include \"mock_cfg.h\"\n#ifdef TWO_ON\n#include \"mock_two.h\"\n#endif\n" \
                                "void test_t(void) {\n#ifdef TWO_ON\n  two_read_ExpectAndReturn(4); TEST_ASSERT_EQUAL_INT(4, two_read());\n#endif\n}\n" )
        configure( ['src/**'], :all, { :cmock => { :treat_inlines => :include } } )
        build_passing

        write( 'src/cfg.h', cfg.( true ) )
        build_passing
      end
    end

    # A header named with the mock prefix is reached through another header, since the test's
    # own #include of it would name a mock
    it "sees an edit to a header whose name starts with the mock prefix" do
      in_project do
        motor = ->(k) { CFixtures.guarded_header( 'MOTOR_H', "#define MOTOR_K #{k}", 'int motor_read(void);' ) }

        write( 'src/drivers/motor.h', motor.( 1 ) )
        write( 'src/drivers/bar.h', CFixtures.mockable_header( 'bar_read' ) )
        write( 'src/app/wrap.h', CFixtures.include_line( 'drivers/motor.h' ) )
        write( 'test/test_c.c', CFixtures.test_file( 'drivers/mmotor.h', 'drivers/mbar.h', body: "void test_k(void) { TEST_ASSERT_EQUAL_INT(1, MOTOR_K); }\n" ) )
        configure( ['src/**'], :none, { :cmock => { :mock_prefix => 'm', :treat_inlines => :include } } )
        build_passing

        write( 'src/drivers/motor.h', motor.( 2 ) )
        write( 'test/test_c.c', CFixtures.test_file( 'app/wrap.h', 'drivers/mbar.h', body: "void test_k(void) { TEST_ASSERT_EQUAL_INT(2, MOTOR_K); }\n" ) )
        build_passing
      end
    end

    # Mock preprocessing reaches the header through the mock root too
    it "preprocesses a remaining mock's header with the edited header it includes under :use_test_preprocessor mocks" do
      in_project do
        bar  = "#ifndef BAR_H\n#define BAR_H\n#include \"drivers/foo.h\"\n#if FOO_K == 1\nint bar_one(void);\n#else\nint bar_two(void);\n#endif\n"
        call = ->(fn, k) { "void test_k(void) { #{fn}_ExpectAndReturn(#{k}); TEST_ASSERT_EQUAL_INT(#{k}, #{fn}()); }\n" }

        write( 'src/drivers/foo.h', header.( 1 ) )
        write( 'src/drivers/bar.h', bar + "#endif\n" )
        write( 'test/test_c.c', CFixtures.test_file( 'drivers/mock_foo.h', 'drivers/mock_bar.h', body: call.( 'bar_one', 1 ) ) )
        configure( ['src/**'], :mocks, { :cmock => { :treat_inlines => :include } } )
        build_passing

        write( 'src/drivers/foo.h', header.( 2 ) )
        write( 'src/drivers/bar.h', bar + "int bar_more(void);\n#endif\n" )
        write( 'test/test_c.c', CFixtures.test_file( 'drivers/foo.h', 'drivers/mock_bar.h', body: call.( 'bar_two', 2 ) ) )
        build_passing
      end
    end
  end

  # Mock preprocessing reads a mocked header's own #includes as the compiler does, through the
  # project's headers. An edit to one of those headers alone changes what the mock declares.
  describe "a header a mocked header includes" do
    foo  = ->(k) { CFixtures.guarded_header( 'FOO_H', "#define FOO_K #{k}", 'int foo_read(void);' ) }
    bar  = ->(extra) { "#ifndef BAR_H\n#define BAR_H\n#include \"drivers/foo.h\"\n#if FOO_K == 1\nint bar_one(void);\n#else\nint bar_two(void);\n#endif\n" \
                       "#{extra}#endif\n" }
    test = ->(mocks, fn, k) { CFixtures.test_file( *mocks.map { |name| "drivers/#{name}" },
                                                    body: "void test_k(void) { #{fn}_ExpectAndReturn(#{k}); TEST_ASSERT_EQUAL_INT(#{k}, #{fn}()); }\n" ) }

    # A rebuild with nothing changed preprocesses and generates no mock
    def rebuild_skips_mocks(count)
      output = build_passing
      expect(output).to_not include( 'Generating mock for' )
      expect(output).to include( "Skipping mock preprocessing for #{count} #{count == 1 ? 'mock' : 'mocks'} (nothing changed)" )
    end

    [:mocks, :all].product( [:include, :exclude] ).each do |preprocessor, treat_inlines|
      it "regenerates a mock after an edit to that header alone under :use_test_preprocessor #{preprocessor} and :treat_inlines #{treat_inlines}" do
        in_project do
          write( 'src/drivers/foo.h', foo.( 1 ) )
          write( 'src/drivers/bar.h', bar.( '' ) )
          write( 'test/test_c.c', test.( ['mock_bar.h'], 'bar_one', 1 ) )
          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => treat_inlines } } )
          build_passing

          write( 'src/drivers/foo.h', foo.( 2 ) )
          write( 'test/test_c.c', test.( ['mock_bar.h'], 'bar_two', 2 ) )
          build_passing
          rebuild_skips_mocks( 1 )
        end
      end
    end

    # A build records the headers its mock preprocessing entered, so the build after it finds each mock current
    [:mocks, :all].each do |preprocessor|
      it "preprocesses no mock in the first rebuild after a fresh build under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foo.h', foo.( 1 ) )
          write( 'src/drivers/bar.h', bar.( '' ) )
          write( 'test/test_c.c', test.( ['mock_bar.h'], 'bar_one', 1 ) )
          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => :include } } )
          build_passing

          output = build_passing
          expect(output).to_not include( 'Preprocessing header file for follow-on mock handling' )
          expect(output).to include( 'Skipping mock preprocessing for 1 mock (nothing changed)' )
        end
      end
    end

    # CMock writes its copy of a mocked header beside the mock. A mock generated after stage 9
    # puts its copy in step with the header.
    [:mocks, :all].each do |preprocessor|
      it "regenerates a mock from that header, never another mock's copy of it, under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/foo.h', foo.( 1 ) )
          write( 'src/drivers/bar.h', bar.( '' ) )
          write( 'test/test_c.c', test.( ['mock_foo.h', 'mock_bar.h'], 'bar_one', 1 ) )
          configure( ['src/**'], preprocessor, { :cmock => { :treat_inlines => :include } } )
          build_passing

          write( 'src/drivers/foo.h', foo.( 2 ) )
          write( 'src/drivers/bar.h', bar.( "int bar_extra(void);\n" ) )
          write( 'test/test_c.c', test.( ['mock_foo.h', 'mock_bar.h'], 'bar_two', 2 ) )
          build_passing
          rebuild_skips_mocks( 2 )
        end
      end
    end
  end

  # Partials are generated before mocks are preprocessed, so a mocked header can include one
  # as the compiler finds it.
  describe "a Partial header a mocked header includes" do
    [:mocks, :all].product( [:include, :exclude] ).each do |preprocessor, treat_inlines|
      it "is found by mock preprocessing under :use_test_preprocessor #{preprocessor} and :treat_inlines #{treat_inlines}" do
        in_project do
          write( 'src/drivers/foo.h', CFixtures.mockable_header( 'foo_read' ) )
          write( 'src/drivers/foo.c', CFixtures.module_source( 'foo.h', 'int foo_read(void) { return 1; }' ) )
          write( 'src/drivers/bar.h', CFixtures.guarded_header( 'BAR_H', '#include "ceedling_partial_foo_impl.h"', 'int bar_one(void);' ) )
          write( 'test/test_c.c', CFixtures.test_file( 'TEST_PARTIAL_PUBLIC_MODULE(foo)', 'drivers/mock_bar.h', preamble: :partials,
                                  body: "void test_a(void) { bar_one_ExpectAndReturn(1); TEST_ASSERT_EQUAL_INT(1, bar_one()); TEST_ASSERT_EQUAL_INT(1, foo_read()); }\n" ) )

          configure( ['src/**'], preprocessor, { :project => { :use_test_preprocessor => preprocessor, :use_partials => true },
                                                 :cmock => { :treat_inlines => treat_inlines } } )
          build_passing
        end
      end
    end
  end

  # FFF replaces CMock, writing a different file from the same configuration
  it "regenerates a mock when the FFF plugin is turned on or off" do
    in_project do
      cmock_test = CFixtures.test_file( 'mock_led.h', body: "void test_level(void) { led_level_ExpectAndReturn(3); TEST_ASSERT_EQUAL_INT(3, led_level()); }\n" )
      fff_test   = CFixtures.test_file( 'mock_led.h', body: "void test_level(void) { led_level_fake.return_val = 3; TEST_ASSERT_EQUAL_INT(3, led_level()); }\n" )

      write( 'src/led.h', CFixtures.mockable_header( 'led_level' ) )
      write( 'test/test_c.c', cmock_test )
      configure( ['src'], :none )
      build_passing
      without_fff = File.read( 'project.yml' )

      write( 'test/test_c.c', fff_test )
      @c.merge_project_yml_for_test( { :plugins => { :enabled => ['fff'] } } )
      build_passing

      write( 'test/test_c.c', cmock_test )
      File.write( 'project.yml', without_fff )
      build_passing
    end
  end
end
