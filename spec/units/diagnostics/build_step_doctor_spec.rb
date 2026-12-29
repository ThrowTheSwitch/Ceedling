# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/diagnostics/build_step_doctor'

describe BuildStepDoctor do

  def specialist(*diagnoses)
    double( 'specialist', diagnoses: diagnoses )
  end

  def doctor_with(*diagnoses, others: [])
    @loginator = double( 'loginator' )
    allow( @loginator ).to receive( :log )

    described_class.new(
      loginator:                   @loginator,
      header_collision_specialist: specialist( *diagnoses ),
      missing_symbol_specialist:   specialist( *others ),
      duplicate_symbol_specialist: specialist,
      partial_name_specialist:     specialist,
      include_depth_specialist:    specialist,
      prerequisite_header_specialist: specialist,
      assembly_header_specialist:  specialist,
      untested_source_specialist:  specialist
    )
  end

  def diagnosis(name, steps: [:compile], outcomes: [:failure], symptoms: /boom/, &examination)
    BuildStepDoctor::Diagnosis.new(
      name: name, steps: steps, outcomes: outcomes, symptoms: symptoms,
      examination: examination || ->(_case) { "#{name} prescription" }
    )
  end

  it 'logs a matching diagnosis\'s prescription at ERRORS as a notice and returns it' do
    doctor = doctor_with( diagnosis( :first ) )

    expect( doctor.diagnose( step: :compile, output: 'a boom here', inputs: {} ) ).to eq( ['first prescription'] )
    expect( @loginator ).to have_received( :log ).with( 'first prescription', Verbosity::ERRORS, LogLabels::NOTICE )
  end

  it 'opens every prescription for a failed step with the file that failed' do
    doctor  = doctor_with( diagnosis( :one ), diagnosis( :two ), diagnosis( :linking, steps: [:link] ) )
    notices = ["'src/a.c' did not compile. one prescription", "'src/a.c' did not compile. two prescription"]

    expect( doctor.diagnose( step: :compile, output: 'boom', inputs: { source: 'src/a.c' } ) ).to eq( notices )
    notices.each { |notice| expect( @loginator ).to have_received( :log ).with( notice, Verbosity::ERRORS, LogLabels::NOTICE ) }

    inputs = { testable: double( 'testable', filepath: 'test/test_a.c' ), executable: 'build/test_a.out' }
    expect( doctor.diagnose( step: :link, output: 'boom', inputs: inputs ) ).to eq( ["The test executable for 'test/test_a.c' did not link. linking prescription"] )
  end

  it 'leaves a prescription as written when no file is known' do
    doctor = doctor_with( diagnosis( :one ) )

    [nil, {}, { source: nil }, { source: '' }].each do |inputs|
      expect( doctor.diagnose( step: :compile, output: 'boom', inputs: inputs ) ).to eq( ['one prescription'] )
    end
  end

  # Nothing failed in the end, so its specialist says what did happen
  it 'leaves a prescription for a repaired step or a warning as written' do
    doctor = doctor_with( diagnosis( :mild, outcomes: [:repaired, :warning] ) )

    [:repaired, :warning].each do |outcome|
      expect( doctor.diagnose( step: :compile, outcome: outcome, output: 'boom', inputs: { source: 'src/a.c' } ) ).to eq( ['mild prescription'] )
    end
  end

  it 'examines nothing when the symptoms are absent' do
    examined = false
    doctor = doctor_with( diagnosis( :quiet ) { |_case| examined = true; 'x' } )

    expect( doctor.diagnose( step: :compile, output: 'all fine', inputs: {} ) ).to eq( [] )
    expect( examined ).to be false
    expect( @loginator ).not_to have_received( :log )
  end

  it 'examines only diagnoses for the case\'s step' do
    doctor = doctor_with( diagnosis( :compiling ), diagnosis( :linking, steps: [:link] ) )

    expect( doctor.diagnose( step: :link, output: 'boom', inputs: {} ) ).to eq( ['linking prescription'] )
  end

  it 'examines only diagnoses for the case\'s outcome' do
    doctor = doctor_with( diagnosis( :failing ), diagnosis( :warning, outcomes: [:warning] ) )

    expect( doctor.diagnose( step: :compile, outcome: :warning, output: 'boom', inputs: {} ) ).to eq( ['warning prescription'] )
  end

  # No label goes with it, since COMPLAIN gives a message its WARNING label
  it 'logs the prescription for a repaired step at COMPLAIN, with no label of its own' do
    doctor = doctor_with( diagnosis( :mended, outcomes: [:repaired] ) )

    expect( doctor.diagnose( step: :compile, outcome: :repaired, output: 'boom', inputs: {} ) ).to eq( ['mended prescription'] )
    expect( @loginator ).to have_received( :log ).once.with( 'mended prescription', Verbosity::COMPLAIN )
  end

  it 'logs the prescription for a warning as a notice, as it does for a failure' do
    doctor = doctor_with( diagnosis( :warning, outcomes: [:warning] ) )

    doctor.diagnose( step: :compile, outcome: :warning, output: 'boom', inputs: {} )

    expect( @loginator ).to have_received( :log ).once.with( 'warning prescription', Verbosity::ERRORS, LogLabels::NOTICE )
  end

  it 'examines a repaired step only for a diagnosis that covers one, and its failure only for one that covers that' do
    doctor = doctor_with( diagnosis( :failing ), diagnosis( :mended, outcomes: [:repaired] ) )

    expect( doctor.diagnose( step: :compile, outcome: :repaired, output: 'boom', inputs: {} ) ).to eq( ['mended prescription'] )
    expect( doctor.diagnose( step: :compile, output: 'boom', inputs: {} ) ).to eq( ['failing prescription'] )
  end

  it 'lets the build go on when the examination of a repaired step raises' do
    doctor = doctor_with( diagnosis( :broken, outcomes: [:repaired] ) { |_case| raise 'examination bug' } )

    expect( doctor.diagnose( step: :compile, outcome: :repaired, output: 'boom', inputs: {} ) ).to eq( [] )
    expect( @loginator ).to have_received( :log ).once.with( a_string_including( 'broken', 'examination bug' ), Verbosity::DEBUG )
  end

  it 'examines a case whose output is empty when the symptoms match anything' do
    doctor = doctor_with( diagnosis( :any, outcomes: [:repaired], symptoms: // ) )

    expect( doctor.diagnose( step: :compile, outcome: :repaired, output: '', inputs: {} ) ).to eq( ['any prescription'] )
  end

  it 'prescribes for every matching diagnosis, across specialists, in registration order' do
    doctor = doctor_with( diagnosis( :one ), diagnosis( :two ), others: [diagnosis( :three )] )

    expect( doctor.diagnose( step: :compile, output: 'boom', inputs: {} ) ).to eq(
      ['one prescription', 'two prescription', 'three prescription']
    )
  end

  it 'matches when any of several symptoms appears' do
    doctor = doctor_with( diagnosis( :either, symptoms: [/gcc wording/, /iar wording/] ) )

    expect( doctor.diagnose( step: :compile, output: 'Error[Pe101]: iar wording', inputs: {} ) ).to eq( ['either prescription'] )
  end

  it 'hands the examination a case holding the step, outcome, output, symptom match, and inputs' do
    seen = nil
    doctor = doctor_with( diagnosis( :curious, symptoms: /b(o+)m/ ) { |kase| seen = kase; nil } )

    doctor.diagnose( step: :compile, output: 'a boom', inputs: { source: 'a.c' } )

    expect( seen.step ).to eq( :compile )
    expect( seen.outcome ).to eq( :failure )
    expect( seen.output ).to eq( 'a boom' )
    expect( seen.symptoms[1] ).to eq( 'oo' )
    expect( seen.inputs ).to eq( { source: 'a.c' } )
  end

  it 'accepts an examination that prescribes nothing, one prescription, or several' do
    doctor = doctor_with(
      diagnosis( :none ) { |_case| nil },
      diagnosis( :one ) { |_case| 'single' },
      diagnosis( :many ) { |_case| ['first', 'second'] }
    )

    expect( doctor.diagnose( step: :compile, output: 'boom', inputs: {} ) ).to eq( ['single', 'first', 'second'] )
    expect( @loginator ).to have_received( :log ).with( anything, Verbosity::ERRORS, LogLabels::NOTICE ).exactly( 3 ).times
  end

  it 'goes on to the other diagnoses when an examination raises, logging the error at DEBUG' do
    doctor = doctor_with( diagnosis( :broken ) { |_case| raise 'examination bug' }, diagnosis( :sound ) )

    expect( doctor.diagnose( step: :compile, output: 'boom', inputs: {} ) ).to eq( ['sound prescription'] )
    expect( @loginator ).to have_received( :log ).with( a_string_including( 'broken', 'examination bug' ), Verbosity::DEBUG )
  end

  it 'refuses a diagnosis for an unknown step' do
    expect { doctor_with( diagnosis( :typo, steps: [:compiel] ) ) }.to raise_error( ::ArgumentError, /compiel/ )
  end

  it 'refuses a diagnosis for an unknown outcome' do
    expect { doctor_with( diagnosis( :typo, outcomes: [:fail] ) ) }.to raise_error( ::ArgumentError, /fail/ )
  end

  it 'refuses to diagnose an unknown step or outcome' do
    doctor = doctor_with( diagnosis( :fine ) )

    expect { doctor.diagnose( step: :linking, output: 'boom', inputs: {} ) }.to raise_error( ::ArgumentError, /linking/ )
    expect { doctor.diagnose( step: :link, outcome: :error, output: 'boom', inputs: {} ) }.to raise_error( ::ArgumentError, /error/ )
  end

  # A compiler echoes source lines as they are, in whatever encoding the source has
  it 'examines output that holds a byte of another encoding' do
    doctor = doctor_with( diagnosis( :any ) )

    expect( doctor.diagnose( step: :compile, output: "\xB0 boom", inputs: {} ) ).to eq( ['any prescription'] )
  end

  it 'treats missing output as no symptoms' do
    doctor = doctor_with( diagnosis( :any ) )

    expect( doctor.diagnose( step: :compile, output: nil, inputs: {} ) ).to eq( [] )
  end

  describe '#attend' do
    def tool_failure(output)
      ShellException.new( shell_result: { exit_code: 1, output: output }, name: 'gcc' )
    end

    it 'returns what the step returns and diagnoses nothing when it succeeds' do
      doctor = doctor_with( diagnosis( :any ) )

      expect( doctor.attend( step: :compile, inputs: {} ) { :built } ).to eq( :built )
      expect( @loginator ).not_to have_received( :log )
    end

    it 'diagnoses a tool failure with its output and the step and inputs given, then raises the same failure' do
      seen    = nil
      doctor  = doctor_with( diagnosis( :curious, steps: [:preprocess] ) { |kase| seen = kase; 'guidance' } )
      failure = tool_failure( 'a boom' )

      expect { doctor.attend( step: :preprocess, inputs: { source: 'a.c' } ) { raise failure } }.to raise_error( failure )
      expect( [seen.step, seen.output, seen.inputs] ).to eq( [:preprocess, 'a boom', { source: 'a.c' }] )
      expect( @loginator ).to have_received( :log ).with( "'a.c' did not preprocess. guidance", Verbosity::ERRORS, LogLabels::NOTICE )
    end

    it 'refuses an unknown step before running the step' do
      doctor = doctor_with( diagnosis( :any ) )
      ran    = false

      expect { doctor.attend( step: :preprocces, inputs: {} ) { ran = true } }.to raise_error( ::ArgumentError, /preprocces/ )
      expect( ran ).to be false
    end

    it 'leaves any other error undiagnosed' do
      doctor = doctor_with( diagnosis( :any ) )

      expect { doctor.attend( step: :compile, inputs: {} ) { raise 'boom' } }.to raise_error( RuntimeError, 'boom' )
      expect( @loginator ).not_to have_received( :log )
    end
  end
end
