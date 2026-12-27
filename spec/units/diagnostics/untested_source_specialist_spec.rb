# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/untested_source_specialist'

describe UntestedSourceSpecialist do
  before(:each) do
    @loginator = double( 'loginator', log: nil )

    nobody  = double( 'specialist', diagnoses: [] )
    @doctor = BuildStepDoctor.new(
      loginator: @loginator, header_collision_specialist: nobody, missing_symbol_specialist: nobody, duplicate_symbol_specialist: nobody,
      partial_name_specialist: nobody, include_depth_specialist: nobody, prerequisite_header_specialist: nobody,
      assembly_header_specialist: nobody, untested_source_specialist: described_class.new
    ).tap( &:setup )
  end

  def prescriptions(inputs, output: 'src/uart.c:1:1: error: anything', step: :compile_untested)
    return @doctor.diagnose( step: step, output: output, inputs: inputs )
  end

  def advice(key, plugin)
    return <<~TEXT
      No test uses this source, so Ceedling compiled it by itself to count its lines as not covered.

      NOTE: It may need defines, flags, or platform symbols and headers that the test suite's own builds don't.

      OPTIONS:
      1. Give the source what it needs to compile, with :defines, :flags, :paths, or stand-in code.
      2. Set :#{key} ↳ :untested_sources to `:list` to log untested sources without compiling them.
      3. Set :#{key} ↳ :untested_sources to `:ignore` to leave them out entirely.

      See the docs for the #{plugin} plugin.
    TEXT
  end

  { gcov: 'Gcov', bullseye: 'Bullseye' }.each do |key, plugin|
    it "names the source and the settings of the #{plugin} plugin" do
      expect( prescriptions( { source: 'src/uart.c', plugin: key } ) ).to eq( ["'src/uart.c' did not compile for coverage. #{advice( key, plugin )}"] )
    end
  end

  it 'logs its guidance as the doctor does for any failed step' do
    text = prescriptions( { source: 'src/uart.c', plugin: :gcov } ).first

    expect( @loginator ).to have_received( :log ).once.with( text, Verbosity::ERRORS, LogLabels::NOTICE )
  end

  # The doctor's debug note of a diagnosis that raises holds only its name
  it 'teaches one diagnosis, by a name of its own' do
    expect( described_class.new.diagnoses.map( &:name ) ).to eq( [:untested_source] )
  end

  it 'applies whatever the compiler said, nothing included' do
    ['', 'Killed'].each { |output| expect( prescriptions( { source: 'src/uart.c', plugin: :gcov }, output: output ).size ).to eq( 1 ) }
  end

  it 'leaves the compile of a tested source alone' do
    expect( prescriptions( { source: 'src/uart.c', plugin: :gcov }, step: :compile ) ).to eq( [] )
  end

  context 'with random sources and compiler output' do
    let(:fuzz) { Fuzz.new( seed_var: 'UNTESTED_SOURCE_FUZZ_SEED', seed: 1227, runs_var: 'UNTESTED_SOURCE_FUZZ_RUNS', runs: 300 ) }

    it 'gives the same advice with a source to name and without one' do
      random = fuzz.random

      fuzz.each_run do
        source      = [nil, '', ' ', 'src/a.c', './src/b c.c', "src/it's.c"].sample( random: random )
        key, plugin = { gcov: 'Gcov', bullseye: 'Bullseye' }.to_a.sample( random: random )
        output      = random.bytes( random.rand( 0..60 ) ).force_encoding( Encoding::UTF_8 )
        opening     = source.to_s.strip.empty? ? '' : "'#{source.delete_prefix( './' )}' did not compile for coverage. "

        expect( prescriptions( { source: source, plugin: key }, output: output ) ).to eq( [opening + advice( key, plugin )] )
      end
    end
  end
end
