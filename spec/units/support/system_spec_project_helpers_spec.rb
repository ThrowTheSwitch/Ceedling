# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'system_spec_project_helpers'

# Specs for the pure steps of the helpers system specs share. A double stands in for the
# SystemContext, so nothing here touches the file system or a shell.
#
# The fuzz groups use random but repeatable inputs. Set SYSTEM_HELPERS_FUZZ_SEED to try
# others, and SYSTEM_HELPERS_FUZZ_RUNS for more of them. A failure names the seed.
describe SystemSpecProjectHelpers do
  include SystemSpecProjectHelpers

  def seed
    return Integer( ENV.fetch( 'SYSTEM_HELPERS_FUZZ_SEED', '3041' ) )
  end

  def runs
    return Integer( ENV.fetch( 'SYSTEM_HELPERS_FUZZ_RUNS', '200' ) )
  end

  let(:random) { Random.new( seed ) }

  let(:context) { double( 'SystemContext' ) }

  before(:each) { @c = context }

  # A build's summary as Ceedling prints it
  def summary(tested, passed)
    return "TESTED:  #{tested}\nPASSED:  #{passed}\nFAILED:  0\nIGNORED: 0\n"
  end

  describe '#build_passing' do
    def stub_build(output, status = 0)
      allow(context).to receive(:ceedling_build_exec).with( 'test:all' ).and_return( output )
      allow(context).to receive(:last_exit_status).and_return( status )
    end

    it 'passes on the exact count' do
      stub_build( summary( 3, 3 ) )

      expect { build_passing( 3 ) }.to_not raise_error
    end

    it 'expects one passed test by default' do
      stub_build( summary( 1, 1 ) )

      expect { build_passing }.to_not raise_error
    end

    it 'returns the build output' do
      stub_build( summary( 2, 2 ) )

      expect(build_passing( 2 )).to eq( summary( 2, 2 ) )
    end

    it 'reads output held in an object that is not a String' do
      wrapped = Struct.new( :text ) { def to_s = text; def to_str = text }.new( summary( 2, 2 ) )
      stub_build( wrapped )

      expect(build_passing( 2 )).to be( wrapped )
    end

    it 'runs the build once, for every test' do
      stub_build( summary( 1, 1 ) )

      build_passing

      expect(context).to have_received( :ceedling_build_exec ).with( 'test:all' ).once
    end

    it 'names the expected and found counts when they differ' do
      stub_build( summary( 3, 2 ) )

      expect { build_passing( 3 ) }.to raise_error( RSpec::Expectations::ExpectationNotMetError, /expected PASSED: 3, found PASSED: 2/i )
    end

    it 'keeps the whole output in the failure' do
      stub_build( summary( 3, 2 ) )

      expect { build_passing( 3 ) }.to raise_error( RSpec::Expectations::ExpectationNotMetError, /TESTED:  3.*IGNORED: 0/m )
    end

    it 'does not take a longer count for the expected one' do
      stub_build( summary( 10, 10 ) )

      expect { build_passing( 1 ) }.to raise_error( RSpec::Expectations::ExpectationNotMetError, /expected PASSED: 1, found PASSED: 10/i )
    end

    it 'names the lack of a count when the output has none' do
      stub_build( "no summary here\n" )

      expect { build_passing( 2 ) }.to raise_error( RSpec::Expectations::ExpectationNotMetError, /expected PASSED: 2, found PASSED: none/i )
    end

    it 'fails on a nonzero exit status before it counts, with the output' do
      stub_build( summary( 1, 1 ), 1 )

      expect { build_passing( 1 ) }.to raise_error( RSpec::Expectations::ExpectationNotMetError, /TESTED:  1/ )
    end

    describe 'with fuzzed counts and outputs' do
      # Output around the summary, and text that looks like a count without being one
      let(:noise) do [
        '', "\n", "Running tests\n", "PASSED\n", "PASSED:\n", "passed: 7\n", "XPASSED: 7\n", "PASSED:\tx\n",
        "\e[32mok\e[0m\n", "é😀\n", "FAILED:  0\n", "IGNORED: 0\n"
      ] end

      it 'passes exactly when the summary holds the expected count' do
        runs.times do |run|
          expected = random.rand( 0..200 )
          found    = random.rand( 0..200 )
          output   = noise.sample( random: random ) + summary( expected + found, found ) + noise.sample( random: random )
          stub_build( output )

          if found == expected
            expect { build_passing( expected ) }.to_not raise_error, "run #{run}, seed #{seed}"
          else
            expect { build_passing( expected ) }.to raise_error(
              RSpec::Expectations::ExpectationNotMetError, /expected PASSED: #{expected}, found PASSED: #{found}\b/i
            ), "run #{run}, seed #{seed}"
          end
        end
      end
    end
  end

  describe '#configure_include_paths' do
    before(:each) do
      allow(context).to receive(:remove_project_yml_option_for_test)
      allow(context).to receive(:merge_project_yml_for_test)
    end

    it 'removes the project file include paths before it merges the given ones' do
      configure_include_paths( 'src/', 'lib/' )

      expect(context).to have_received( :remove_project_yml_option_for_test ).with( :paths, :include ).ordered
      expect(context).to have_received( :merge_project_yml_for_test ).with( { :paths => { :include => ['src/', 'lib/'] } } ).ordered
    end

    it 'resets once and merges once' do
      configure_include_paths( 'a', 'b', 'c' )

      expect(context).to have_received( :remove_project_yml_option_for_test ).once
      expect(context).to have_received( :merge_project_yml_for_test ).once
    end

    it 'still resets when given no paths' do
      configure_include_paths

      expect(context).to have_received( :remove_project_yml_option_for_test ).with( :paths, :include ).ordered
      expect(context).to have_received( :merge_project_yml_for_test ).with( { :paths => { :include => [] } } ).ordered
    end

    describe 'with fuzzed paths' do
      let(:awkward) do [
        '', ' ', '.', '..', '../**', './inc/**', 'src', 'src/', 'a b', '+:src/**', '-:test/support',
        '/usr/include', 'é', '😀', "a\nb", '*', '{a,b}'
      ] end

      it 'merges the paths it is given, in order, after one reset' do
        runs.times do |run|
          paths = Array.new( random.rand( 0..6 ) ) { awkward.sample( random: random ) }
          calls = []
          allow(context).to receive(:remove_project_yml_option_for_test) { |*keys| calls << [:remove, keys] }
          allow(context).to receive(:merge_project_yml_for_test) { |settings| calls << [:merge, settings] }

          configure_include_paths( *paths )

          expect(calls).to eq( [[:remove, [:paths, :include]], [:merge, { :paths => { :include => paths } }]] ), "run #{run}, seed #{seed}"
        end
      end
    end
  end

  describe 'the test preambles' do
    it 'open a Unity test with its setup and teardown' do
      expect(UNITY_TEST_PREAMBLE).to eq( "#include \"unity.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n" )
    end

    it 'open a Partials test with the Ceedling header, which declares no setup or teardown' do
      expect(PARTIALS_TEST_PREAMBLE).to eq( "#include \"unity.h\"\n#include \"ceedling.h\"\n" )
    end

    it 'are frozen, so no test changes what the others build on' do
      expect(UNITY_TEST_PREAMBLE).to be_frozen
      expect(PARTIALS_TEST_PREAMBLE).to be_frozen
    end
  end
end
