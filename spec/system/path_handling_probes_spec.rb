# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'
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

  # Ceedling refuses a build root holding the project's own directories
  it "G16: never lets clobber empty the project's own test directory" do
    in_app do
      write( 'test/test_keep.c', UNITY_TEST_PREAMBLE + "void test_it(void) {}\n" )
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
      write( 'test/test_calc.c', UNITY_TEST_PREAMBLE + "#include \"calc.h\"\nvoid test_calc(void) { TEST_ASSERT_EQUAL_INT(2, calc(1)); }\n" )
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
        expect(output).to match( /:report_root\s*\S*\s*\S*:auto\S* chose '\.\.\/'/ )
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
        expect(output).to match( /:report_root\s*\S*\s*'\.' leaves source directories outside it.*'\.\.\/shared\/src'/m )
        expect(output).to_not match( /not in the subpath/ )
        expect(File.exist?( 'build/artifacts/gcov/gcovr/GcovCoverage.json' )).to be( false )
      end
    end
  end

  # A directory's or a file's name alone never leaves it out of the build
  context "sources in directories that version control systems name" do
    def configure_paths(lists)
      lists.each_key { |list| @c.remove_project_yml_option_for_test( :paths, list ) }
      @c.merge_project_yml_for_test( { :paths => lists } )
    end

    it "builds a source below a directory named CVS" do
      in_project do
        write( 'vendor/CVS/src/calc.c', CFixtures.module_source( 'calc.h', 'int calc(void) { return 7; }' ) )
        write( 'inc/calc.h', CFixtures.mockable_header( 'calc' ) )
        write( 'test/test_calc.c', CFixtures.test_file( 'calc.h', body: "void test_calc(void) { TEST_ASSERT_EQUAL_INT( 7, calc() ); }\n" ) )
        configure_paths( { :source => ['vendor/CVS/src'], :include => ['inc'] } )

        pending 'a collection must leave out no file for its name'
        build_passing( 1 )
      end
    end

    # `cvs edit` keeps a copy of each file it opens in CVS/Base/, here with stale text that
    # would fail a test or repeat a definition
    it "leaves out the copies below CVS/ that a `-:` entry in each list names" do
      in_project do
        write( 'src/main.c', "#include \"calc.h\"\nint main(void) { return calc(); }\n" )
        write( 'src/calc.c', CFixtures.module_source( 'calc.h', 'int calc(void) { return 0; }' ) )
        write( 'src/calc.h', CFixtures.mockable_header( 'calc' ) )
        write( 'sup/help.c', "int help(void) { return 0; }\n" )
        write( 'test/test_calc.c', CFixtures.test_file( 'calc.h', body: "int help(void);\nvoid test_calc(void) { TEST_ASSERT_EQUAL_INT( 0, calc() + help() ); }\n" ) )
        write( 'src/CVS/Base/calc.c', "int calc(void) { return 1; }\n" )
        write( 'sup/CVS/Base/help.c', "int help(void) { return 1; }\n" )
        write( 'test/CVS/Base/test_calc.c', CFixtures.test_file( body: "void test_calc(void) { TEST_FAIL(); }\n" ) )
        configure_paths( { :test => ['test/**', '-:**/CVS'], :source => ['src/**', '-:**/CVS'], :support => ['sup/**', '-:**/CVS'], :include => ['src'] } )
        @c.merge_project_yml_for_test( { :project => { :release_build => true } } )

        expect(build_passing( 1 )).to_not match( %r{CVS/Base} )

        output = @c.ceedling_build_exec( 'release' )
        expect(@c.last_exit_status).to eq(0), output.to_s
        expect(output).to_not match( %r{CVS/Base} )
      end
    end
  end
end
