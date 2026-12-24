# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Mocks/Partials Configuration Validation
## ==========================================
##
## A test file's own #includes are scanned for the mock and Partials naming
## conventions regardless of whether either feature is actually configured
## on for the project -- a test #including a Mock*.h header, or using a
## TEST_PARTIAL_*_MODULE()/MOCK_PARTIAL_*_MODULE() macro, with the
## corresponding project feature turned off is a real, loud configuration
## mistake (the test author almost certainly meant to enable the feature),
## not something to silently ignore or fail at some much later, harder to
## diagnose compile/link stage. The two settings that name a mock are checked
## earlier still, as the project loads.
##

PARTIAL_PATH_IN_MODULE_ARG_C = <<~C
  #include "unity.h"
  #include "ceedling.h"
  #include TEST_PARTIAL_PUBLIC_MODULE(drivers/uart/Config)

  void setUp(void) {}
  void tearDown(void) {}

  void test_dummy(void) { TEST_ASSERT_TRUE(1); }
C

MOCK_WITHOUT_CONFIG_C = <<~C
  #include "unity.h"
  #include "mock_foo.h"

  void setUp(void) {}
  void tearDown(void) {}

  void test_dummy(void) { TEST_ASSERT_TRUE(1); }
C

PARTIAL_WITHOUT_CONFIG_C = <<~C
  #include "unity.h"
  #include "ceedling.h"
  #include TEST_PARTIAL_PUBLIC_MODULE(Foo)

  void setUp(void) {}
  void tearDown(void) {}

  void test_dummy(void) { TEST_ASSERT_TRUE(1); }
C

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "mocks_partials_config"

  describe "Deployed as a gem" do

    describe "a test #including a mock while mocking is disabled" do
      before do
        in_project do
          @c.merge_project_yml_for_test({ :project => { :use_mocks => false } })
          File.write('test/test_mock_without_config.c', MOCK_WITHOUT_CONFIG_C)
        end
      end

      it "fails the build naming the offending test file and mock" do
        in_project do
          output = @c.ceedling_build_exec("test:all")
          expect(@c.last_exit_status).not_to eq(0)
          expect(output).to match(/not configured for mocking/)
          expect(output).to match(/test_mock_without_config\.c/)
          expect(output).to match(/mock_foo\.h/)
        end
      end
    end

    # A mock is told from any other header by its name, so with neither setting no build could
    # be trusted. The project stops at load, before any test is read.
    describe "a project with mocks on and neither a mock prefix nor a mock suffix" do
      before do
        in_project do
          @c.merge_project_yml_for_test({
            :project => { :use_mocks => true }, :cmock => { :mock_prefix => '', :mock_suffix => '' }
          })
          File.write('test/test_mock_without_config.c', MOCK_WITHOUT_CONFIG_C)
        end
      end

      it "stops at load, naming both settings and each way out" do
        in_project do
          output = @c.ceedling_build_exec("test:all")
          expect(@c.last_exit_status).not_to eq(0)
          # The mark between two settings is `>>` on Windows. Elsewhere it is `↳`, which
          # captured output leaves out, since it keeps only ASCII.
          expect(output).to match(/:cmock\W+:mock_prefix and :cmock\W+:mock_suffix are both empty/)
          expect(output).to match(/1\. Remove :cmock\W+:mock_prefix.*2\. Set :cmock\W+:mock_prefix.*3\. Set :cmock\W+:mock_suffix/m)
          expect(output).not_to match(/test_mock_without_config/)
        end
      end
    end

    describe "a test using a Partial while Partials are disabled (the project default)" do
      before do
        in_project do
          # Partials configuration macros are only scanned for when test
          # preprocessing is on -- off (:none) is this project's own default.
          @c.merge_project_yml_for_test({ :project => { :use_test_preprocessor => :all } })
          File.write('test/test_partial_without_config.c', PARTIAL_WITHOUT_CONFIG_C)
        end
      end

      it "fails the build naming the offending test file" do
        in_project do
          output = @c.ceedling_build_exec("test:all")
          expect(@c.last_exit_status).not_to eq(0)
          expect(output).to match(/not configured for Partials/)
          expect(output).to match(/test_partial_without_config\.c/)
        end
      end
    end

    # A path in the module argument expands with the Partials prefix on the first
    # directory rather than the filename, naming a file Ceedling never writes. Rejected
    # where the author can act on it, rather than reaching the compiler as a missing
    # include for a filename nobody typed.
    describe "a test naming a Partial module with a path in the module argument" do
      before do
        in_project do
          @c.merge_project_yml_for_test({
            :project => { :use_partials => true, :use_test_preprocessor => :all }
          })
          File.write('test/test_partial_path_in_module_arg.c', PARTIAL_PATH_IN_MODULE_ARG_C)
        end
      end

      it "fails the build naming the macro, the module, and the _AT form that replaces it" do
        in_project do
          output = @c.ceedling_build_exec("test:all")

          expect(@c.last_exit_status).not_to eq(0)
          expect(output).to match(/must not contain a path/)
          expect(output).to match(/TEST_PARTIAL_PUBLIC_MODULE_AT\(drivers\/uart, Config\)/)
        end
      end
    end
  end

end
