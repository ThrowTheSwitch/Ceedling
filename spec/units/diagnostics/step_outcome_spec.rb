# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/step_outcome'

describe StepOutcome do
  def testable(filepath)
    return double( 'testable', filepath: filepath )
  end

  describe '.sentence' do
    {
      preprocess:       "'src/uart.c' did not preprocess.",
      compile:          "'src/uart.c' did not compile.",
      compile_untested: "'src/uart.c' did not compile for coverage.",
      assemble:         "'src/uart.c' did not assemble."
    }.each do |step, sentence|
      it "names the source of a failed #{step} step" do
        expect( described_class.sentence( step: step, inputs: { source: 'src/uart.c' } ) ).to eq( sentence )
      end

      it "says nothing of a failed #{step} step without a source to name" do
        [nil, {}, { source: nil }, { source: '' }, { source: " \n" }, { executable: 'a.out' }].each do |inputs|
          expect( described_class.sentence( step: step, inputs: inputs ) ).to be_nil
        end
      end
    end

    it 'names the test of a failed link step, ahead of its executable' do
      inputs = { testable: testable( 'test/test_uart.c' ), executable: 'build/test/out/test_uart.out' }

      expect( described_class.sentence( step: :link, inputs: inputs ) ).to eq( "The test executable for 'test/test_uart.c' did not link." )
    end

    it 'names the executable of a failed link step whose test has no name' do
      [nil, testable( nil ), testable( '' )].each do |test|
        inputs = { testable: test, executable: './build/test/out/test_uart.out' }
        expect( described_class.sentence( step: :link, inputs: inputs ) ).to eq( "'build/test/out/test_uart.out' did not link." )
      end
    end

    it 'says nothing of a failed link step with neither a test nor an executable to name' do
      [nil, {}, { testable: nil, executable: nil }, { testable: testable( ' ' ), executable: '' }, { source: 'src/uart.c' }].each do |inputs|
        expect( described_class.sentence( step: :link, inputs: inputs ) ).to be_nil
      end
    end

    it 'says nothing of a step it has no words for' do
      expect( described_class.sentence( step: :package, inputs: { source: 'src/uart.c' } ) ).to be_nil
    end

    it 'has words for every step the doctor knows' do
      inputs = { source: 'src/uart.c', executable: 'a.out' }

      expect( BuildStepDoctor::STEPS.map { |step| described_class.sentence( step: step, inputs: inputs ) } ).to all( start_with( "'" ) )
    end
  end

  describe '.of' do
    it 'quotes the file and says what became of it' do
      expect( described_class.of( 'test/test_uart.c', "can't be built." ) ).to eq( "'test/test_uart.c' can't be built." )
    end

    it 'leaves out a leading ./' do
      expect( described_class.of( './src/a.c', 'did not compile.' ) ).to eq( "'src/a.c' did not compile." )
      expect( described_class.of( '../src/a.c', 'did not compile.' ) ).to eq( "'../src/a.c' did not compile." )
    end

    it 'says nothing of a file without a name' do
      [nil, '', ' ', './'].each { |path| expect( described_class.of( path, 'did not compile.' ) ).to be_nil }
    end
  end

  describe '.ahead_of' do
    it 'puts the sentence on the first line of the text' do
      expect( described_class.ahead_of( "The output says why.\n\nFix it.\n", "'a.c' did not compile." ) ).to eq( "'a.c' did not compile. The output says why.\n\nFix it.\n" )
    end

    it 'leaves the text as it is without a sentence' do
      expect( described_class.ahead_of( "The output says why.\n", nil ) ).to eq( "The output says why.\n" )
    end
  end

  context 'with random steps and names' do
    let(:fuzz) { Fuzz.new( seed_var: 'STEP_OUTCOME_FUZZ_SEED', seed: 1227, runs_var: 'STEP_OUTCOME_FUZZ_RUNS', runs: 500 ) }

    def draw_name(random)
      return [nil, '', ' ', "\t\n", './'].sample( random: random ) if random.rand < 0.4

      return Array.new( random.rand( 1..4 ) ) { ['src', '..', '.', 'a b', "it's", 'µ', 'uart.c', '-x', '%s'].sample( random: random ) }.join( '/' )
    end

    def draw_inputs(random)
      return nil if random.rand < 0.1

      inputs = { source: draw_name( random ), executable: draw_name( random ), testable: [nil, testable( draw_name( random ) )].sample( random: random ) }
      return inputs.select { random.rand < 0.8 }
    end

    # A name that holds nothing to print
    def nameless?(name)
      return name.to_s.delete_prefix( './' ).strip.empty?
    end

    it 'names a file that the inputs hold, and otherwise leaves the text alone' do
      random = fuzz.random

      fuzz.each_run do
        step     = [*BuildStepDoctor::STEPS, :other].sample( random: random )
        inputs   = draw_inputs( random )
        sentence = described_class.sentence( step: step, inputs: inputs )
        text     = described_class.ahead_of( "Lead.\n", sentence )

        given = inputs.to_h
        names = { link: [given[:testable]&.filepath, given[:executable]], other: [] }.fetch( step, [given[:source]] )
        name  = names.find { |candidate| !nameless?( candidate ) }

        if name.nil?
          expect( text ).to eq( "Lead.\n" )
        else
          expect( text ).to include( "'#{name.delete_prefix( './' )}' did not " ).and end_with( ". Lead.\n" )
          expect( text ).not_to match( /''|'\s*'|\bnil\b/ )
        end
      end
    end
  end
end
