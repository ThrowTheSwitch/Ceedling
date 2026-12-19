# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Conditional mock #includes
## ==========================
##
## With test preprocessing, the preprocessor decides a test's mocks and test cases, and
## a macro from a header can change them. Preprocessing is skipped when nothing it read
## changed, so it must count those headers among what it read. Two shapes show it:
##
## - A mock chosen by a macro its other mock's header defines. The macro is visible
##   only through that header, which the mock's stand-in includes. After only the
##   header enables another module, the next build mocks that module too.
## - A test case a header's macro enables. After only the header enables it, the
##   next build runs it.
##
## Assets: assets/fixtures/tests_with_conditional_mocks/
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "cond_mock"

  before(:all) { @directives_only = directives_only_supported? }

  CONDITIONAL_MOCKS_FIXTURE = 'tests_with_conditional_mocks'.freeze

  def prepare(files, mode)
    in_project do
      files.each { |file| copy_fixture( "#{CONDITIONAL_MOCKS_FIXTURE}/#{file}", File.dirname( file ) ) }
      @c.merge_project_yml_for_test(
        :project => { :use_test_preprocessor => mode },
        :cmock   => { :mock_prefix => 'mock_' }
      )
    end
  end

  def build
    output = nil
    in_project { output = @c.ceedling_build_exec( 'test:all' ) }
    return output
  end

  describe "a mock chosen by a macro its other mock's header defines" do
    let(:files) { %w[src/MyModuleConfig.h src/MyModulePart1.h src/MyModulePart2.h src/Case_02.h src/Case_02.c test/test_Case_02.c] }

    # Stage 4's preprocessing is skipped when nothing it read changed, so it must count
    # the mocked header among what it read
    it "builds again with :all preprocessing after only the header enables another module" do
      skip 'gcc ignores -fdirectives-only, so the scanned #includes are never reconciled' unless @directives_only
      prepare( files, :all )

      output = build
      expect(@c.last_exit_status).to eq( 0 ), output

      in_project do
        config = File.read( 'src/MyModuleConfig.h' ).sub( '//#define MODULE_2_ENABLED', '#define MODULE_2_ENABLED' )
        File.write( 'src/MyModuleConfig.h', config )
      end

      output = build
      expect(@c.last_exit_status).to eq( 0 ), output
      expect(output).to match( /PASSED:\s+1/ )

      # The runner initializes and verifies the newly enabled module's mock
      in_project do
        expect(File.read( 'build/test/runners/test/test_Case_02_runner.c' )).to include( 'mock_MyModulePart2' )
      end
    end
  end

  # Test file preprocessing is skipped when nothing it read changed, so it must count
  # the headers the test includes among what it read
  describe "a test case a header's macro enables" do
    it "runs after only the header enables it, with :all preprocessing" do
      skip 'gcc ignores -fdirectives-only, so the scanned #includes are never reconciled' unless @directives_only
      prepare( %w[src/FeatureConfig.h test/test_FeatureConfig.c], :all )

      output = build
      expect(output).to match( /TESTED:\s+1/ ), output

      in_project do
        File.write( 'src/FeatureConfig.h', File.read( 'src/FeatureConfig.h' ).sub( '//#define FEATURE_X', '#define FEATURE_X' ) )
      end

      output = build
      expect(@c.last_exit_status).to eq( 0 ), output
      expect(output).to match( /TESTED:\s+2/ )
    end
  end

end
