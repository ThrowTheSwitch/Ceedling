# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Comments Beside the Lines Ceedling Reads
## ========================================
##
## Ceedling finds a test's #includes, its build directives and its test cases by reading the
## file's text without its comments. Taking code for a comment loses a mock or a source, and the
## build fails with a missing file or symbol. So one test file here holds what is easily misread:
## `//` in a comment block, quotes in a comment, code after the end of a block, and `//` or a
## directive in a string.
##
## The build runs with test preprocessing off, where the text is all Ceedling has, and with it
## on, where the text still gives each test case its line.
##

COMMENTED_TEST_C = <<~C
  #include "unity.h"
  /* See http://example.com */
  #include "mock_sensor.h" /* the "fake" one */
  /* The module
     under test */ #include "meter.h" /* and no mock */
  //* #include "mock_missing.h" */ #include "mock_missing.h"

  TEST_SOURCE_FILE("src//scale.c") // the "scale"

  void setUp(void) {}
  void tearDown(void) {}

  /* A reading in tens, as specified at
     http://example.com/meter */
  void test_meter_scales(void)
  {
    sensor_read_ExpectAndReturn(2);
    TEST_ASSERT_EQUAL_INT(20, meter_read());
    TEST_ASSERT_EQUAL_CHAR('/', "// A meter\\n#include <missing.h>\\n"[0]);
  }
C

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "comments_in_tests"

  describe "Deployed as a gem" do
    before do
      in_project do
        File.write( 'src/sensor.h', "#ifndef SENSOR_H\n#define SENSOR_H\nint sensor_read(void);\n#endif\n" )
        File.write( 'src/meter.h', "#ifndef METER_H\n#define METER_H\nint meter_read(void);\n#endif\n" )
        File.write( 'src/meter.c', "#include \"meter.h\"\n#include \"sensor.h\"\nint scale(int value);\nint meter_read(void) { return scale(sensor_read()); }\n" )
        File.write( 'src/scale.c', "int scale(int value);\nint scale(int value) { return value * 10; }\n" )
        File.write( 'test/test_meter.c', COMMENTED_TEST_C )
      end
    end

    [:none, :all].each do |preprocessing|
      it "finds the mock, the sources and the test case's line, with test preprocessing #{preprocessing}" do
        in_project do
          @c.merge_project_yml_for_test( { :project => { :use_test_preprocessor => preprocessing } } )

          output = @c.ceedling_build_exec( "test:all" )
          expect( @c.last_exit_status ).to eq( 0 ), output
          expect( output ).to match( /PASSED:\s+1/ )

          line   = COMMENTED_TEST_C.lines.index( "void test_meter_scales(void)\n" ) + 1
          runner = Dir['build/test/runners/**/test_meter_runner.c'].first
          expect( File.read( runner ) ).to include( "line_num = #{line};" )
        end
      end
    end
  end
end
