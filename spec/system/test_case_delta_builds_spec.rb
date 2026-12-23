# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

# A macro in a header can decide which test cases a test file has. The test may reach that
# header only through a file Ceedling generates: CMock's or FFF's copy of a mocked header, or
# a Partial. An edit that changes what the test reads through that file must then still give
# the test a new runner, since an old one never calls a test case the edit enables.
TEST_CASE_DELTA_HEADER = <<~C
  #ifndef FOO_H
  #define FOO_H
  #define LEVEL 1
  static inline int foo_twice(int x) { return 2 * x; }
  int foo_get(void);
  #endif
C

TEST_CASE_DELTA_SOURCE = <<~C
  #include "foo.h"
  int foo_get(void) { return 3; }
C

# The second test case exists, and fails, once the header sets LEVEL to 2
TEST_CASE_DELTA_CASES = <<~C
  void setUp(void) {}
  void tearDown(void) {}
  void test_first(void) { TEST_ASSERT_EQUAL_INT(1, 1); }
  #if LEVEL > 1
  void test_second(void) { TEST_FAIL_MESSAGE("enabled by the header"); }
  #endif
C

TEST_CASE_DELTA_MOCK_INCLUDES = "#include \"unity.h\"\n#include \"mock_foo.h\"\n".freeze

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "test_case_delta"

  # Builds a test holding `includes` and the given module, then makes the block's edit
  def edit_after_build(includes, config, header: TEST_CASE_DELTA_HEADER, source: TEST_CASE_DELTA_SOURCE, cases: TEST_CASE_DELTA_CASES)
    in_project do
      File.write( 'src/foo.h', header ) if header
      File.write( 'src/foo.c', source )
      File.write( 'test/test_foo.c', includes + cases )
      @c.merge_project_yml_for_test( { :project => { :use_mocks => true, :use_test_preprocessor => :all } } )
      @c.merge_project_yml_for_test( config )
      build_passing( 1 )

      yield
    end
  end

  def expect_enabled_test_case
    output = @c.ceedling_build_exec( 'test:all' )
    expect(@c.last_exit_status).to eq( 1 ), output
    expect(output).to match(/enabled by the header/)
  end

  # Expects an edit to the header to have the next build run the test case it enables
  def expect_new_test_case(includes, config)
    edit_after_build( includes, config ) do
      File.write( 'src/foo.h', TEST_CASE_DELTA_HEADER.sub( 'LEVEL 1', 'LEVEL 2' ) )
      expect_enabled_test_case
    end
  end

  it "runs a test case enabled by a mocked header that CMock copies" do
    expect_new_test_case( TEST_CASE_DELTA_MOCK_INCLUDES, { :cmock => { :treat_inlines => :include } } )
  end

  it "runs a test case enabled by a mocked header that CMock copies outside the build root" do
    expect_new_test_case( TEST_CASE_DELTA_MOCK_INCLUDES, { :cmock => { :treat_inlines => :include, :mock_path => 'mocks' } } )
  end

  it "runs a test case enabled by a faked header that FFF copies" do
    expect_new_test_case( TEST_CASE_DELTA_MOCK_INCLUDES, { :cmock => { :treat_inlines => :include }, :plugins => { :enabled => ['fff'] } } )
  end

  it "runs a test case enabled by the header of a tested Partial" do
    expect_new_test_case( PARTIALS_TEST_PREAMBLE + "#include TEST_PARTIAL_PUBLIC_MODULE(foo)\n", { :project => { :use_partials => true } } )
  end

  it "runs a test case enabled by the header of a mocked Partial" do
    expect_new_test_case( PARTIALS_TEST_PREAMBLE + "#include MOCK_PARTIAL_PUBLIC_MODULE(foo)\n", { :project => { :use_partials => true } } )
  end

  context "with a tested Partial" do
    let(:includes) { PARTIALS_TEST_PREAMBLE + "#include TEST_PARTIAL_ALL_MODULE(foo)\n" }
    let(:config)   { { :project => { :use_partials => true } } }

    it "runs a test case enabled by the source of a module with no header" do
      source = "#define LEVEL 1\nint foo_get(void) { return 3; }\n"

      edit_after_build( includes, config, header: nil, source: source ) do
        File.write( 'src/foo.c', source.sub( 'LEVEL 1', 'LEVEL 2' ) )
        expect_enabled_test_case
      end
    end

    it "runs a test case enabled by deleting the module's header" do
      cases = TEST_CASE_DELTA_CASES.sub( '#if LEVEL > 1', '#ifndef LEVEL' )

      edit_after_build( includes, config, source: "int foo_get(void) { return 3; }\n", cases: cases ) do
        File.delete( 'src/foo.h' )
        expect_enabled_test_case
      end
    end

    # The test reads the Partial's header, which a function's body is no part of
    it "leaves the test file alone when only a function's body changes" do
      includes = PARTIALS_TEST_PREAMBLE + "#include TEST_PARTIAL_PUBLIC_MODULE(foo)\n"

      edit_after_build( includes, config ) do
        File.write( 'src/foo.c', TEST_CASE_DELTA_SOURCE.sub( 'return 3', 'return 4' ) )
        expect(build_passing( 1 )).to match(/Skipping test file preprocessing for 1 test file/)
      end
    end
  end

  it "runs a test case enabled by a header that :cmock newly adds to every mock" do
    cases = TEST_CASE_DELTA_CASES.sub( '#if LEVEL > 1', '#ifdef EXTRA' )

    edit_after_build( TEST_CASE_DELTA_MOCK_INCLUDES, {}, cases: cases ) do
      File.write( 'src/extra.h', "#define EXTRA 1\n" )
      @c.merge_project_yml_for_test( { :cmock => { :includes => ['extra.h'] } } )
      expect_enabled_test_case
    end
  end
end
