# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'
require 'json'

##
## Each Test's Own Build Directories (GH #1439)
## ============================================
##
## A test is named by its path, so one test's name can continue another's, as
## test/test_c/test_x continues test/test_c. A test's mock or Partial may also lie in a
## folder named like the nested test. Each per-test directory closes the test's name with
## `_t_`, so the two never share one. Contract rows GEN-040 to GEN-044 and GEN-052 cover a
## test's mock or Partial in such a folder, a nested test beside its parent, coverage of
## both, every build directory and a release build. The examples below check what those
## rows don't record: the text of a generated mock, and the cache of an earlier layout.
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "test_layout"

  def build(task)
    output = @c.ceedling_build_exec( task )

    expect(@c.last_exit_status).to eq(0), output
    return output
  end

  def header(path, guard, declaration)
    write( path, "#ifndef #{guard}\n#define #{guard}\n#{declaration}\n#endif\n" )
  end

  # The test whose name continues test/test_c, beside test_c's own folder test_x
  def write_nested_test(body = "void test_b(void) {}\n")
    write( 'test/test_c/test_x.c', UNITY_TEST_PREAMBLE + body )
  end

  # test/test_c mocks a header in folder test_x
  def write_test_mocking_in_folder
    header( 'src/test_x/qux.h', 'QUX_H', 'int qux_read(void);' )
    write( 'test/test_c.c', UNITY_TEST_PREAMBLE + "#include \"test_x/mock_qux.h\"\n" \
                            "void test_a(void) { qux_read_ExpectAndReturn( 5 ); TEST_ASSERT_EQUAL_INT( 5, qux_read() ); }\n" )
  end

  # Two same-named headers: test_c mocks one by folder test_x, and the nested test the other bare
  it "keeps a nested test's mock apart from a same-named mock its parent places in a folder of that test's name" do
    in_project do
      configure_include_paths( 'src/' )
      write_test_mocking_in_folder
      header( 'src/qux.h', 'ROOT_QUX_H', 'int qux_other(void);' )
      write_nested_test( "#include \"mock_qux.h\"\n" \
                         "void test_b(void) { qux_other_ExpectAndReturn( 6 ); TEST_ASSERT_EQUAL_INT( 6, qux_other() ); }\n" )

      2.times { expect(build( 'test:all' )).to match(/PASSED:\s+2/) }

      expect(File.read( 'build/test/mocks/test/test_c/_t_/test_x/mock_qux.h' )).to include( 'qux_read_ExpectAndReturn' )
      expect(File.read( 'build/test/mocks/test/test_c/test_x/_t_/mock_qux.h' )).to include( 'qux_other_ExpectAndReturn' )
    end
  end

  # An earlier release placed each test's files at its name alone, and its cache holds that
  # layout's paths. Setting that cache aside rebuilds every test.
  it "rebuilds a build directory of the earlier layout without a clobber" do
    in_project do
      write_test_mocking_in_folder
      write_nested_test
      build( 'test:all' )

      write( 'build/test/mocks/test/test_c/test_x/mock_qux.h', "#error a mock of the earlier layout\n" )
      write( 'build/test/mocks/test/test_c/mock_qux.h', "#error a mock of the earlier layout\n" )
      Dir.glob( 'build/cache/.*.dep_cache.json' ).each do |path|
        File.write( path, JSON.generate( JSON.parse( File.read( path ) ).merge( 'schema_version' => 3 ) ) )
      end

      output = build( 'test:all' )

      expect(output).to match(/PASSED:\s+2/)
      expect(output).to match(/comes from an earlier Ceedling build layout, so this build rebuilds everything once/)
    end
  end

  # Gives each cache in build/cache a schema version an earlier release wrote
  def set_cache_schema(version, pattern = '.*.dep_cache.json')
    Dir.glob( File.join( 'build/cache', pattern ) ).each do |path|
      File.write( path, JSON.generate( JSON.parse( File.read( path ) ).merge( 'schema_version' => version ) ) )
    end
  end

  # A release build has no per-test directories, so the test layout leaves it as it was
  describe "a release build" do
    before do
      in_project do
        @c.merge_project_yml_for_test( { :project => { :release_build => true } } )
        header( 'src/_t_/foo.h', 'FOO_H', 'int foo(void);' )
        write( 'src/_t_/foo.c', "#include \"foo.h\"\nint foo(void) { return 0; }\n" )
        write( 'src/main.c', "#include \"foo.h\"\nint main(void) { return foo(); }\n" )
      end
    end

    it "keeps its cache from an earlier release, compiling nothing" do
      in_project do
        build( 'release' )
        set_cache_schema( 3, '.release.dep_cache.json' )

        output = build( 'release' )

        expect(output).to_not match(/earlier Ceedling build layout/)
        expect(output).to_not match(/^Compiling /)
      end
    end
  end
end
