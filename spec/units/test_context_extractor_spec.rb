# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filename_extension'
require 'ceedling/test_context_extractor'
require 'ceedling/includes/includes'
require 'ceedling/includes/include_factory'
require 'ceedling/filesystem/test_build_layout'
require 'ceedling/parsing_parcels'
require 'ceedling/exceptions'
require 'ceedling/c_extractor/c_extractor_code_text'
require 'ceedling/c_extractor/c_extractor_preprocessing'
require 'ceedling/partials/partializer_config'
require 'ceedling/partials/partials'
require 'ceedling/filesystem/project_paths'


describe TestContextExtractor do
  before(:each) do

    # Paths resolve without the disk, as though no symlinks lay along them. ProjectPaths'
    # own spec covers resolving them.
    allow(ProjectPaths).to receive(:real_absolute) { |path| ProjectPaths.absolute( path ) }

    ## Mock injected dependencies

    # Use double() so we can mock needed methods that are added dynamically at startup
    @configurator = double( "Configurator" )
    # Not actually exercised in these test cases
    @file_wrapper = double( "FileWrapper" )
    @yaml_wrapper = double( "YamlWrapper" )

    # Ignore all logging calls
    loginator = instance_double( "Loginator" )
    allow(loginator).to receive(:log)
    allow(loginator).to receive(:log_list)

    ## Concrete injected dependencies
    @parsing_parcels = ParsingParcels.new()
    layout           = TestBuildLayout.new( {:configurator => @configurator, :file_wrapper => @file_wrapper} )
    @include_factory = IncludeFactory.new( {:configurator => @configurator, :test_build_layout => layout} )
    @file_path_utils = FilePathUtils.new( {:configurator => @configurator, :file_wrapper => @file_wrapper, :test_build_layout => layout } )

    code_text                 = CExtractorCodeText.new
    c_extractor_preprocessing = CExtractorPreprocessing.new({ c_extractor_code_text: code_text })
    @partializer_config       = PartializerConfig.new({ c_extractor_preprocessing: c_extractor_preprocessing })

    # Provide configurations
    mock_prefix = 'mock_'

    # Rely on defaults in Unity's test runner generator
    test_runner_config = {
      :cmdline_args => false,
      :mock_prefix => mock_prefix,
      :mock_suffix => '',
      :enforce_strict_ordering => false,
      :defines => [],
      :use_param_tests => false
    }

    allow(@configurator).to receive(:cmock_mock_prefix).and_return( mock_prefix )
    allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
    allow(@configurator).to receive(:cmock_mock_path).and_return( 'build/mocks' )
    allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new('.h') )
    allow(@configurator).to receive(:extension_source).and_return( FilenameExtension.new('.c') )
    allow(@configurator).to receive(:get_runner_config).and_return( test_runner_config )

    @extractor = described_class.new(
      {
        :configurator       => @configurator,
        :parsing_parcels    => @parsing_parcels,
        :include_factory    => @include_factory,
        :partializer_config => @partializer_config,
        :file_path_utils    => @file_path_utils,
        :file_wrapper       => @file_wrapper,
        :yaml_wrapper       => @yaml_wrapper,
        :loginator          => loginator
      }
    )
  end

  context "#lookup_all_header_includes_list" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_all_header_includes_list( "path" ) ).to eq []
    end
  end

  context "#lookup_all_header_includes_list" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_all_header_includes_list( "path" ) ).to eq []
    end
  end

  context "#lookup_include_paths_list" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_include_paths_list( "path" ) ).to eq []
    end
  end

  context "#lookup_source_includes_list" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_source_includes_list( "path" ) ).to eq []
    end
  end

  context "#lookup_build_directive_sources_list" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_build_directive_sources_list( "path" ) ).to eq []
    end
  end

  context "#lookup_test_cases" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_test_cases( "path" ) ).to eq []
    end
  end

  context "#lookup_test_runner_generator" do
    it "should provide no generator when no context extraction has occurred" do
      expect( @extractor.lookup_test_runner_generator( "path" ) ).to eq nil
    end
  end

  context "#lookup_mock_header_includes_list" do
    it "should provide empty list when no context extraction has occurred" do
      expect( @extractor.lookup_mock_header_includes_list( "path" ) ).to eq []
    end
  end

  # GH #1370 audit (G10): a TEST_INCLUDE_PATH() spelled another way gave its headers a
  # second spelling beside the collection's own
  context "#ingest_build_directive_include_paths" do
    it "records each path in the one spelling every collection uses" do
      @extractor.ingest_build_directive_include_paths( "path", ["./include/dir", "include\\other/", File.join( Dir.pwd, "inc" )] )

      expect( @extractor.lookup_include_paths_list( "path" ) ).to eq( ["include/dir", "include/other", "inc"] )
      expect( @extractor.lookup_all_include_paths ).to eq( ["include/dir", "include/other", "inc"] )
    end
  end

  context "#store_build_directives_cache and #load_build_directives_cache" do
    it "writes the currently known source files and include paths for a test file to the given cache filepath" do
      @extractor.ingest_build_directive_source_files( "path", ["extra.c"] )
      @extractor.ingest_build_directive_include_paths( "path", ["include/dir"] )

      expect(@yaml_wrapper).to receive(:dump).with(
        "cache/path.yml",
        { source_files: ["extra.c"], include_paths: ["include/dir"] }
      )

      @extractor.store_build_directives_cache( filepath: "path", cache_filepath: "cache/path.yml" )
    end

    it "makes previously cached source files and include paths available again, the same as a fresh scan would" do
      allow(@yaml_wrapper).to receive(:load).with("cache/path.yml").and_return(
        { source_files: ["extra.c"], include_paths: ["include/dir"] }
      )

      @extractor.load_build_directives_cache( filepath: "path", cache_filepath: "cache/path.yml" )

      expect( @extractor.lookup_build_directive_sources_list( "path" ) ).to eq( ["extra.c"] )
      expect( @extractor.lookup_include_paths_list( "path" ) ).to eq( ["include/dir"] )
    end

    it "treats a cache file holding only one of the two kinds of data as having none of the other" do
      allow(@yaml_wrapper).to receive(:load).with("cache/path.yml").and_return( { source_files: ["extra.c"] } )

      @extractor.load_build_directives_cache( filepath: "path", cache_filepath: "cache/path.yml" )

      expect( @extractor.lookup_build_directive_sources_list( "path" ) ).to eq( ["extra.c"] )
      expect( @extractor.lookup_include_paths_list( "path" ) ).to eq( [] )
    end

    it "treats an empty cache file as having neither kind of data" do
      allow(@yaml_wrapper).to receive(:load).with("cache/path.yml").and_return( nil )

      expect {
        @extractor.load_build_directives_cache( filepath: "path", cache_filepath: "cache/path.yml" )
      }.to_not raise_error

      expect( @extractor.lookup_build_directive_sources_list( "path" ) ).to eq( [] )
      expect( @extractor.lookup_include_paths_list( "path" ) ).to eq( [] )
    end
  end

  context "#collect_context" do
    it "should raise an execption for unknown symbol argument" do
      expect{ @extractor.collect_context( "path", StringIO.new(), :bad ) }.to raise_error( CeedlingException )
    end

    it "should find no #include or directive in a string" do
      contents = <<~'CONTENTS'
          #include "mock_a.h"
        void test_a(void) { f("// a\n#include <b.h>\n"); g("/* #include \"mock_c.h\" */ TEST_SOURCE_FILE(\"d.c\")"); }
      CONTENTS
      context = TestContextExtractor::Context

      @extractor.collect_context( "test/test_e.c", StringIO.new( contents ), context::INCLUDES, context::BUILD_DIRECTIVE_SOURCE_FILES )

      expect( @extractor.lookup_all_header_includes_list( "test/test_e.c" ).map( &:filename ) ).to eq( ['mock_a.h'] )
      expect( @extractor.lookup_build_directive_sources_list( "test/test_e.c" ) ).to eq( [] )
    end

    it "should find an #include only where it opens its line" do
      contents = %(#error use #include "a.h"\nchar* t = R"(#include "b.h")";\n  #include <c.h>\n\t# include "d.h"\n)

      @extractor.collect_context( "test/test_f.c", StringIO.new( contents ), TestContextExtractor::Context::INCLUDES )

      expect( @extractor.lookup_all_header_includes_list( "test/test_f.c" ).map( &:filename ) ).to contain_exactly( 'c.h', 'd.h' )
    end

    it "should find the #includes and directives beside comments, and none within" do
      contents = <<~CONTENTS
        /* http://a.b */
        #include "mock_a.h" /* the "real" one */
        /* #include "mock_gone.h"
           // */ #include "mock_b.h" /* c */
        //* a */ #include "mock_gone.h"
        TEST_SOURCE_FILE("src//d.c") // "e"
      CONTENTS
      context = TestContextExtractor::Context

      @extractor.collect_context( "test/test_c.c", StringIO.new( contents ), context::INCLUDES, context::BUILD_DIRECTIVE_SOURCE_FILES )

      expect( @extractor.lookup_mock_header_includes_list( "test/test_c.c" ).map( &:filename ) ).to eq( ['mock_a.h', 'mock_b.h'] )
      expect( @extractor.lookup_build_directive_sources_list( "test/test_c.c" ) ).to eq( ['src//d.c'] )
    end

    # A #include in a branch that is off, or a `..` spelling the mock search paths reach, both
    # build, so a climbing mock #include is read like any other
    it "resolves a mock #include that climbs with `..` against the test file's directory" do
      @extractor.collect_context( "test/test_c.c", StringIO.new( "#include \"../x/mock_foo.h\"\n" ), TestContextExtractor::Context::INCLUDES )

      expect( @extractor.lookup_mock_header_includes_list( "test/test_c.c" ) ).to eq( [MockInclude.new( 'x/mock_foo.h' )] )
    end

    # The two can mock different headers, which stage 2 tells apart through the search paths
    it "keeps a pathless mock #include beside a same-named one with a folder" do
      @extractor.collect_context( "test/test_c.c", StringIO.new( "#include \"mock_task.h\"\n#include \"other/mock_task.h\"\n" ), TestContextExtractor::Context::INCLUDES )

      expect( @extractor.lookup_mock_header_includes_list( "test/test_c.c" ).map(&:filepath) ).to eq( ['mock_task.h', 'other/mock_task.h'] )
    end

    it "keeps a non-mock #include that climbs with `..`, resolved against the test file's directory" do
      @extractor.collect_context( "test/test_c.c", StringIO.new( "#include \"../inc/x/foo.h\"\n" ), TestContextExtractor::Context::INCLUDES )

      expect( @extractor.lookup_all_header_includes_list( "test/test_c.c" ) ).to eq( [UserInclude.new( 'inc/x/foo.h' )] )
    end

    # collect_context() + lookup_all_header_includes_list() + lookup_mock_header_includes_list()
    it "should extract contents of #include directives" do
      filepath = "path/tests/test_file.c"
      
      # Complex comments tested in `clean_code_line()` test case
      file_contents = <<~CONTENTS
      #include "some_source.h"
      #include "more_source.h"

      #include  "some_source.h"          // Duplicate to be ignored

        #include "unity.h"

      #include "mock_File.h"
        #include "mock_another_file.h"
      #include  " mock_another_file.h "  // Duplicate to be ignored
      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::INCLUDES )

      result = @extractor.lookup_all_header_includes_list( filepath )
      expect( result.length ).to eq 5
      expect( result ).to match_array(
        [
          UserInclude.new('some_source.h'),
          UserInclude.new('more_source.h'),
          UserInclude.new('unity.h'),
          MockInclude.new('mock_File.h'),
          MockInclude.new('mock_another_file.h'),
        ]
      )

      result = @extractor.lookup_mock_header_includes_list( filepath )
      expect( result ).to match_array(
        [
          MockInclude.new('mock_File.h'),
          MockInclude.new('mock_another_file.h'),
        ]
      )
    end

    # collect_context() + lookup_all_header_includes_list() + lookup_mock_header_includes_list()
    it "should extract contents of partials configurations as #include directives" do
      filepath = "path/tests/test_file_with_partials.c"
      
      # Complex comments tested in `clean_code_line()` test case
      file_contents = <<~CONTENTS
      #include "some_source.h"
      // Partial confgurations
      #include TEST_PARTIAL_PUBLIC_MODULE(foo)
      #include TEST_PARTIAL_PRIVATE_MODULE(bar)
      #include MOCK_PARTIAL_PRIVATE_MODULE(noo)
      #include MOCK_PARTIAL_PUBLIC_MODULE(doo)

      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::PARTIALS_CONFIGURATION )

      expected_full = [
        UserInclude.new('ceedling_partial_foo_impl.h'),
        UserInclude.new('ceedling_partial_bar_impl.h'),
        MockInclude.new('mock_ceedling_partial_noo_interface.h'),
        MockInclude.new('mock_ceedling_partial_doo_interface.h')
      ]

      expected_mocks = [
        MockInclude.new('mock_ceedling_partial_noo_interface.h'),
        MockInclude.new('mock_ceedling_partial_doo_interface.h')
      ]

      result = @extractor.lookup_all_header_includes_list( filepath )
      expect( result ).to match_array( expected_full )

      result = @extractor.lookup_mock_header_includes_list( filepath )
      expect( result ).to match_array( expected_mocks )
    end

    # collect_context() + lookup_partials_config()
    it "should extract contents of partials configurations" do
      filepath = "path/tests/test_file_with_partials.c"

      file_contents = <<~CONTENTS
      // Partial configurations
      #include TEST_PARTIAL_PUBLIC_MODULE(foo)
      #include TEST_PARTIAL_PUBLIC_MODULE(foobar)
      #include TEST_PARTIAL_PRIVATE_MODULE(baz)
      #include TEST_PARTIAL_PRIVATE_MODULE(razmataz)
      #include MOCK_PARTIAL_PRIVATE_MODULE(foobar)
      #include MOCK_PARTIAL_PRIVATE_MODULE(hardyharhar)
      #include MOCK_PARTIAL_PUBLIC_MODULE(abc)
      #include MOCK_PARTIAL_PUBLIC_MODULE(abc_xyz)
      TEST_PARTIAL_CONFIG(foo, +add, -internal_helper)
      MOCK_PARTIAL_CONFIG(foobar, write, -debug_write)

      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::PARTIALS_CONFIGURATION )

      result = @extractor.lookup_partials_config( filepath )

      expect( result ).to be_a( Hash )
      expect( result.keys ).to contain_exactly('foo', 'foobar', 'baz', 'razmataz', 'hardyharhar', 'abc', 'abc_xyz')

      # Test-only modules
      expect( result['foo'].tests.type         ).to eq Partials::PUBLIC
      expect( result['foo'].tests.additions    ).to eq ['add']
      expect( result['foo'].tests.subtractions ).to eq ['internal_helper']
      expect( result['baz'].tests.type         ).to eq Partials::PRIVATE
      expect( result['razmataz'].tests.type    ).to eq Partials::PRIVATE

      # Module with both test and mock config
      expect( result['foobar'].tests.type         ).to eq Partials::PUBLIC
      expect( result['foobar'].mocks.type         ).to eq Partials::PRIVATE
      expect( result['foobar'].mocks.additions    ).to eq ['write']
      expect( result['foobar'].mocks.subtractions ).to eq ['debug_write']

      # Mock-only modules
      expect( result['hardyharhar'].mocks.type ).to eq Partials::PRIVATE
      expect( result['abc'].mocks.type         ).to eq Partials::PUBLIC
      expect( result['abc_xyz'].mocks.type     ).to eq Partials::PUBLIC
    end

    # collect_context() + lookup_build_directive_sources_list()
    it "should extract extra source files by build directive macros" do
      filepath = "path/tests/testfile.c"
      
      # Complex comments tested in `clean_code_line()` test case
      file_contents = <<~CONTENTS
      TEST_SOURE_FILE("bad_directive.c")              // Typo in macro name that blocks recognition

      TEST_SOURCE_FILE("a.c") TEST_SOURCE_FILE("b.c") // Repeated calls on same line

        TEST_SOURCE_FILE("path/baz.c")                // Leading whitespace to ignore
      TEST_SOURCE_FILE( "some\\path\\boo.c"  )        // Spaces in macro call + path separators to fix

      TEST_SOURCE_FILE()                              // Incomplete macro call that should be ignored
      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::BUILD_DIRECTIVE_SOURCE_FILES )

      expected = [
        'a.c',
        'b.c',
        'path/baz.c',
        'some/path/boo.c'
      ]

      expect( @extractor.lookup_build_directive_sources_list( filepath ) ).to eq expected
    end

    # collect_context() + lookup_include_paths_list()
    it "should extract extra header search paths by build directive macros" do
      filepath = "path/tests/testfile.c"
      
      # Complex comments tested in `clean_code_line()` test case
      file_contents = <<~CONTENTS
      TEST_INCLUE_PATH("bad_directive/")            // Typo in macro name that blocks recognition

      TEST_INCLUDE_PATH("a") TEST_INCLUDE_PATH("b") // Repeated calls on same line

        TEST_INCLUDE_PATH("this/path")              // Leading whitespace to ignore
      TEST_INCLUDE_PATH( "some\\dir\\path/"  )      // Spaces in macro call + path separators to fix

      TEST_INCLUDE_PATH()                           // Incomplete macro call that should be ignored
      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::BUILD_DIRECTIVE_INCLUDE_PATHS )

      expected = [
        'a',
        'b',
        'this/path',
        'some/dir/path'
      ]

      expect( @extractor.lookup_include_paths_list( filepath ) ).to eq expected
    end

    # collect_context() + lookup_all_include_paths()
    it "should extract extra header search paths for multiple files" do
      # First File
      filepath = "path/tests/testfile.c"
      
      # Complex comments tested in `clean_code_line()` test case
      file_contents = <<~CONTENTS
      TEST_INCLUDE_PATH("this/path")
      TEST_INCLUDE_PATH("some/other/path")
      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::BUILD_DIRECTIVE_INCLUDE_PATHS )

      # Second File
      filepath = "anotherfile.c"
      
      # Complex comments tested in `clean_code_line()` test case
      file_contents = <<~CONTENTS
      TEST_INCLUDE_PATH("more/paths")
      TEST_INCLUDE_PATH("yet/more/paths")
      TEST_INCLUDE_PATH("this/path")       // Duplicated from first file
      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::BUILD_DIRECTIVE_INCLUDE_PATHS )

      expected = [
        'this/path',
        'some/other/path',
        'more/paths',
        'yet/more/paths'
      ]

      expect( @extractor.lookup_all_include_paths() ).to eq expected
    end

    # collect_context() + lookup_test_cases()
    it "should extract test case names with line numbers" do
      filepath = "path/tests/testfile.c"
      
      # Comments exercised because test case extraction relies on Unity's generate_test_runner.rb.
      # Unity's Ruby code has its own handling of comments
      file_contents = <<~CONTENTS

      void test_this_function() {
        // TEST_ASSERT_TRUE( 1 == 1);
      }

      /*
        void test_this_other_function() {   // Ignored due to comment block
          TEST_ASSERT_FALSE( 0 == 1 );
        }
      */

       void   test_another_function( void )
      {
        // TEST_ASSERT_TRUE( 1 == 1);
      }

      void TestME() {                       // Ignored because of naming mismatch
        TEST_ASSERT_TRUE( 1 == 1);
      }

      // void test_somestuff(void) {        // Ignored due to comment lines
      //  // TEST_ASSERT_TRUE( 1 == 1);
      // }

      CONTENTS

      input = StringIO.new( file_contents )

      @extractor.collect_context( filepath, input, TestContextExtractor::Context::TEST_RUNNER_DETAILS )

      expected = [
        {:line_number =>  2, :test => 'test_this_function', :symbol => 'test_this_function'},
        {:line_number => 12, :test => 'test_another_function', :symbol => 'test_another_function'},
      ]

      expect( @extractor.lookup_test_cases( filepath ) ).to eq expected
    end

    it "should extract test cases when source file contains non-ASCII UTF-8 characters in comments" do
      filepath = "path/tests/test_file.c"

      file_contents = <<~CONTENTS
      // Copyright © 2024 Ünïcödé Corp. All rights reserved.
      void test_this_function(void) {}
      CONTENTS

      input = StringIO.new( file_contents )
      expect {
        @extractor.collect_context( filepath, input, TestContextExtractor::Context::TEST_RUNNER_DETAILS )
      }.not_to raise_error

      expected = [{ :line_number => 2, :test => 'test_this_function', :symbol => 'test_this_function' }]
      expect( @extractor.lookup_test_cases( filepath ) ).to eq expected
    end

    it "should extract partials configuration when source file contains non-ASCII UTF-8 characters in comments" do
      filepath = "path/tests/test_file_with_partials.c"

      file_contents = <<~CONTENTS
      // Partials config — © 2024 Ünïcödé Corp.
      #include TEST_PARTIAL_PUBLIC_MODULE(foo)
      CONTENTS

      input = StringIO.new( file_contents )
      expect {
        @extractor.collect_context( filepath, input, TestContextExtractor::Context::PARTIALS_CONFIGURATION )
      }.not_to raise_error

      result = @extractor.lookup_partials_config( filepath )
      expect( result ).to have_key( 'foo' )
    end

    {
      'a config macro that names no function'  => "#include TEST_PARTIAL_PUBLIC_MODULE(foo)\nTEST_PARTIAL_CONFIG(foo, )",
      'a config macro for no declared module'  => 'TEST_PARTIAL_CONFIG(foo, add)',
      'a module declared twice'                => "#include TEST_PARTIAL_PUBLIC_MODULE(foo)\n#include TEST_PARTIAL_PRIVATE_MODULE(foo)",
      'a module that selects no function'      => '#include TEST_PARTIAL_MODULE(foo)',
      'a module named by a path'               => '#include TEST_PARTIAL_PUBLIC_MODULE(drivers/foo)',
      'a directory that climbs'                => '#include TEST_PARTIAL_PUBLIC_MODULE_AT(../drivers, foo)'
    }.each do |mistake, macros|
      it "should name the test file ahead of the error for #{mistake}" do
        own_error = nil
        begin
          @partializer_config.extract_configs( macros )
        rescue CeedlingException => ex
          own_error = ex.message
        end

        expect {
          @extractor.collect_context( './test/test_foo.c', StringIO.new( macros ), TestContextExtractor::Context::PARTIALS_CONFIGURATION )
        }.to raise_error( CeedlingException, "'test/test_foo.c' can't be built. #{own_error}" )
      end
    end

  end

end
