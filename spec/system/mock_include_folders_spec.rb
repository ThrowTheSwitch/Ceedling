# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Mocks Named by the Folders Their #includes Spell
## ================================================
##
## CMock names a mock by the folder its #include names, and the compiler reaches the mock
## through that #include as written. Mock generation, stand-ins, compiled sources and search
## paths must all agree on where each mock lives (the path handling audit around GH #1370).
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "mock_folders"

  def build(include_paths, preprocessor: :none)
    @c.merge_project_yml_for_test( { :project => { :use_test_preprocessor => preprocessor }, :paths => { :include => include_paths } } )
    output = @c.ceedling_build_exec( "test:all" )

    expect(@c.last_exit_status).to eq(0), output
    expect(output).to match(/PASSED:\s+1/)
  end

  # Test preprocessing finds each mock at its place below its mirror root, which can carry
  # folders the test's #include never wrote. A mock keeps the name its #include gives it, so a
  # test calling a mock's own functions calls them by that name in every preprocessing mode.
  context "named by its #include in every preprocessing mode" do
    # Two #includes of one header's mock give it one mock, named by the one with more path
    [:none, :mocks, :tests, :all].each do |preprocessor|
      it "gives one header one mock when two #includes name it under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'rtos/include/task.h', "int task_run(int x);\n" )
          write( 'test/test_c.c', UNITY_TEST_PREAMBLE + "#include \"mock_task.h\"\n#include \"include/mock_task.h\"\n" \
                                  "void test_run(void) { task_run_ExpectAndReturn(1, 2); TEST_ASSERT_EQUAL_INT(2, task_run(1)); include_mock_task_Verify(); }\n" )

          build( ['rtos/**'], preprocessor: preprocessor )
        end
      end
    end

    # Neither folder reaches the other's mock, so each spelling keeps a file to reach
    [:tests, :all].each do |preprocessor|
      it "builds a test that names one header's mock by two folders under :use_test_preprocessor #{preprocessor}" do
        in_project do
          write( 'src/drivers/task.h', "int task_run(int x);\n" )
          write( 'test/test_c.c', UNITY_TEST_PREAMBLE + "#include \"drivers/mock_task.h\"\n#include \"src/drivers/mock_task.h\"\n" \
                                  "void test_run(void) { task_run_ExpectAndReturn(1, 2); TEST_ASSERT_EQUAL_INT(2, task_run(1)); }\n" )

          build( ['src/**'], preprocessor: preprocessor )
        end
      end
    end
  end
end
