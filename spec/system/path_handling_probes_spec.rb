# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'
require 'tmpdir'
require 'json'

##
## Path Handling Through Real Builds (GH #1370 and the audit around it)
## ======================================================================
##
## Each example builds a project whose configuration names paths in a way the path
## handling audit found unsafe, and names the gap it probes. The project sits at `app/`
## within its own directory, so a `..` root reaches only that directory, never a
## neighboring project.
##

PROBE_TEST_PREAMBLE = "#include \"unity.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n"

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "path_probe"

  # Moves the fresh project into `app/` and runs the block from there
  def in_app
    in_project do
      FileUtils.mkdir_p( 'app' )
      FileUtils.mv( Dir.children( '.' ) - ['app'], 'app' )
      Dir.chdir( 'app' ) { yield File.expand_path( '..' ) }
    end
  end

  def write(path, content)
    FileUtils.mkdir_p( File.dirname( path ) )
    File.write( path, content )
  end

  # The report's setup: a vendor SDK far above the project, beside a `..` root
  it "G1 (#1370): mocks a header far outside the project beside a `..` root" do
    Dir.mktmpdir do |far|
      sdk = File.join( File.realpath( far ), 'deep', 'sdk', 'inc' )
      write( File.join( sdk, 'sdk.h' ), "int sdk_read(void);\n" )

      in_app do |parent|
        write( 'test/test_m.c', PROBE_TEST_PREAMBLE + "#include \"mock_sdk.h\"\nvoid test_reads(void) { sdk_read_ExpectAndReturn(3); TEST_ASSERT_EQUAL_INT(3, sdk_read()); }\n" )
        @c.merge_project_yml_for_test( { :paths => { :include => ['../**', sdk] } } )

        output = @c.ceedling_build_exec( "test:all" )

        expect(@c.last_exit_status).to eq(0), output
        expect(output).to match(/PASSED:\s+1/)
        expect(Dir.children( parent ) - ['app']).to be_empty
      end
    end
  end

  it "G4: links the source beside a header below a `./` include root" do
    in_app do
      write( 'include/drv/x.h', "int x_value(void);\n" )
      write( 'src/drv/x.c', "#include \"x.h\"\nint x_value(void) { return 7; }\n" )
      write( 'test/test_x.c', PROBE_TEST_PREAMBLE + "#include \"x.h\"\nvoid test_value(void) { TEST_ASSERT_EQUAL_INT(7, x_value()); }\n" )
      @c.merge_project_yml_for_test( { :project => { :use_test_preprocessor => :all }, :paths => { :include => ['./include/**'] } } )

      output = @c.ceedling_build_exec( "test:all" )

      expect(@c.last_exit_status).to eq(0), output
      expect(output).to match(/PASSED:\s+1/)
    end
  end

  it "G5: compiles both of two same-named sources below two roots into a release" do
    in_app do
      write( 'src/foo.c', "int foo_a(void) { return 1; }\n" )
      write( 'lib/foo.c', "int foo_b(void) { return 2; }\n" )
      write( 'src/main.c', "int foo_a(void);\nint foo_b(void);\nint main(void) { return foo_a() + foo_b() - 3; }\n" )
      @c.merge_project_yml_for_test( { :project => { :release_build => true }, :paths => { :source => ['src/**', 'lib/**'] } } )

      output = @c.ceedling_build_exec( "release" )

      expect(@c.last_exit_status).to eq(0), output
    end
  end

  # The mock search path for the header's mirrored directory reaches the #include as written.
  # Test preprocessing finds and places the mock by the #include anchored to the test file's
  # directory, as the text scan does.
  [:none, :tests, :all].each do |preprocessor|
    it "G14: builds a mock #include that climbs with `..`, keeping the mock below its test's mocks directory, under :use_test_preprocessor #{preprocessor}" do
      in_app do
        write( 'inc/x/foo.h', "int foo_read(void);\n" )
        write( 'test/test_c.c', PROBE_TEST_PREAMBLE + "#include \"../x/mock_foo.h\"\nvoid test_reads(void) { foo_read_ExpectAndReturn(5); TEST_ASSERT_EQUAL_INT(5, foo_read()); }\n" )
        @c.merge_project_yml_for_test( { :project => { :use_test_preprocessor => preprocessor }, :paths => { :include => ['inc/**'] } } )

        output = @c.ceedling_build_exec( "test:all" )

        expect(@c.last_exit_status).to eq(0), output
        expect(output).to match(/PASSED:\s+1/)
        expect(Dir.glob( 'build/test/mocks/test/test_c/**/mock_foo.h' )).to_not be_empty
        expect(Dir.children( 'build/test/mocks' )).to eq( ['test'] )
        expect(Dir.children( 'build/test/mocks/test' )).to eq( ['test_c'] )
      end
    end
  end

  # A test reaches a module's static functions by #including its source, which must not be
  # linked a second time from its own object
  it "links a test that #includes both a module's header and its source" do
    in_app do
      write( 'src/foo.h', "int foo(void);\n" )
      write( 'src/foo.c', "#include \"foo.h\"\nstatic int helper(void) { return 2; }\nint foo(void) { return helper() + 1; }\n" )
      write( 'test/test_foo.c', PROBE_TEST_PREAMBLE + "#include \"foo.h\"\n#include \"foo.c\"\nvoid test_helper(void) { TEST_ASSERT_EQUAL_INT(2, helper()); TEST_ASSERT_EQUAL_INT(3, foo()); }\n" )

      output = @c.ceedling_build_exec( "test:all" )

      expect(@c.last_exit_status).to eq(0), output
      expect(output).to match(/PASSED:\s+1/)
    end
  end

  # One file collected by one spelling and configured by another is one source
  it "builds with a `./` build root and Unity helper, which name files the collections spell otherwise" do
    in_app do
      write( 'src/calc.h', "int calc(int a);\n" )
      write( 'src/calc.c', "#include \"calc.h\"\n#include \"CException.h\"\nint calc(int a) { if (a < 0) { Throw(1); } return a + 1; }\n" )
      write( 'test/support/unity_helper.h', "#define UNITY_HELPER_VALUE 1\n" )
      write( 'test/support/unity_helper.c', "int unity_helper_value(void) { return 1; }\n" )
      write( 'test/test_calc.c', PROBE_TEST_PREAMBLE + "#include \"CException.h\"\n#include \"calc.h\"\nvoid test_calc(void) { TEST_ASSERT_EQUAL_INT(2, calc(1)); }\n" )
      @c.merge_project_yml_for_test( {
        :project => { :build_root => './build', :use_exceptions => true },
        :paths   => { :support => ['test/support'] },
        :cmock   => { :unity_helper_path => ['./test/support/unity_helper.h'] }
      } )

      output = @c.ceedling_build_exec( "test:all" )

      expect(@c.last_exit_status).to eq(0), output
      expect(output).to match(/PASSED:\s+1/)
    end
  end

  # A project file's relative paths resolve against the working directory, not the project
  # file's own directory
  it "G22: builds a project named by --project from another directory, with paths relative to that directory" do
    in_app do |parent|
      write( 'src/calc.c', "#include \"calc.h\"\nint calc(int a) { return a + 1; }\n" )
      write( 'src/calc.h', "int calc(int a);\n" )
      write( 'test/test_calc.c', PROBE_TEST_PREAMBLE + "#include \"calc.h\"\nvoid test_calc(void) { TEST_ASSERT_EQUAL_INT(2, calc(1)); }\n" )

      project = YAML.load_file( 'project.yml' )
      project[:project][:build_root] = 'app/build'
      project[:paths] = { :test => ['app/test/**'], :source => ['app/src/**'], :include => ['app/src/**'], :support => [] }
      File.write( 'project.yml', project.to_yaml )

      Dir.chdir( parent ) do
        output = @c.ceedling_build_exec( "--project app/project.yml test:all" )

        expect(@c.last_exit_status).to eq(0), output
        expect(output).to match(/PASSED:\s+1/)
        expect(Dir.exist?( 'app/build/test' )).to be true
      end
    end
  end

  # Ceedling refuses a build root holding the project's own directories
  it "G16: never lets clobber empty the project's own test directory" do
    in_app do
      write( 'test/test_keep.c', PROBE_TEST_PREAMBLE + "void test_it(void) {}\n" )
      @c.merge_project_yml_for_test( { :project => { :build_root => '.' } } )

      output = @c.ceedling_build_exec( "clobber" )

      expect(@c.last_exit_status).to_not eq(0)
      expect(output).to match( /:build_root => '\.' is the project directory or holds it/ )
      expect(File.exist?( 'test/test_keep.c' )).to be( true )
    end
  end

  # #1476 -- gcovr reports only files beneath its --root. gcovr 8.8 silently left a source
  # beside the project out of the report, and 8.9 stops on it, so the report itself is read
  # here, not the console.
  context "coverage of a source in a sibling directory outside the project" do
    include_context "requires gcovr", [7, 0]

    def write_sibling_source_project(parent, gcovr = {})
      write( File.join( parent, 'shared', 'src', 'calc.c' ), "#include \"calc.h\"\nint calc(int a) { return a + 1; }\n" )
      write( File.join( parent, 'shared', 'src', 'calc.h' ), "int calc(int a);\n" )
      write( 'test/test_calc.c', PROBE_TEST_PREAMBLE + "#include \"calc.h\"\nvoid test_calc(void) { TEST_ASSERT_EQUAL_INT(2, calc(1)); }\n" )
      @c.merge_project_yml_for_test( {
        :plugins => { :enabled => ['gcov'] },
        :paths   => { :source => ['../shared/src/**'], :include => ['../shared/src/**'] },
        :gcov    => { :reports => ['JSON'], :gcovr => gcovr }
      } )
    end

    def covered_lines_by_file
      report = JSON.parse( File.read( 'build/artifacts/gcov/gcovr/GcovCoverage.json' ) )
      return report['files'].to_h { |file| [file['file'].tr( '\\', '/' ), file['lines'].count { |line| line['count'] > 0 }] }
    end

    it "reports it from a root that holds it, by default" do
      in_app do |parent|
        write_sibling_source_project( parent )

        output = @c.ceedling_build_exec( "gcov:all" )

        expect(@c.last_exit_status).to eq(0), output
        expect(output).to match( /:report_root\s*\S*\s*Sources lie outside.*'\.\.'/ )
        expect(covered_lines_by_file).to include( 'shared/src/calc.c' => be > 0 ), output
      end
    end

    it "reports it from an explicit root that holds it" do
      in_app do |parent|
        write_sibling_source_project( parent, { :report_root => '..' } )

        output = @c.ceedling_build_exec( "gcov:all" )

        expect(@c.last_exit_status).to eq(0), output
        expect(covered_lines_by_file).to include( 'shared/src/calc.c' => be > 0 ), output
      end
    end

    it "stops before gcovr runs when an explicit root leaves it out" do
      in_app do |parent|
        write_sibling_source_project( parent, { :report_root => '.' } )

        output = @c.ceedling_build_exec( "gcov:all" )

        expect(@c.last_exit_status).to_not eq(0)
        expect(output).to match( /:report_root\s*\S*\s*'\.' does not hold every source directory.*'\.\.\/shared\/src'/m )
        expect(output).to_not match( /not in the subpath/ )
        expect(File.exist?( 'build/artifacts/gcov/gcovr/GcovCoverage.json' )).to be( false )
      end
    end
  end
end
