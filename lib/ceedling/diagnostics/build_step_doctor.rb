# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/diagnostics/step_outcome'

# Explains a failed build step from its output and inputs (see DOCTOR.md).
#
# Specialists teach the doctor diagnoses. A diagnosis names the steps and outcomes it
# covers, the symptoms its output must show, and an examination that decides whether
# the case is really its own. Every diagnosis that applies writes a prescription, so
# one failure can draw several. The doctor opens each with the file that failed, and logs
# it at ERRORS as a notice. The failure is still raised, so guidance never takes the place
# of the tool's own error.
#
# The `:repaired` outcome is a failed step that the build got past another way. No error
# is raised for it, but the build's result may not be what the user expects. The doctor
# logs its guidance at COMPLAIN, as a warning.
#
# The doctor gathers its diagnoses once, in setup, and only reads them afterward. That
# is what lets every compilation thread share one doctor without a lock. Adding a
# diagnosis after setup would break it.
class BuildStepDoctor
  # Build steps a diagnosis may cover. Compilation, assembly, linking, and the full expansions of a test
  # file and of a header to be mocked are connected, since none of them has a fallback. The
  # other preprocessor runs fail by design and fall back, so none of them is.
  # `:compile_untested` is a coverage plugin's compile of a source that no test uses.
  STEPS    = [:preprocess, :compile, :compile_untested, :assemble, :link].freeze
  OUTCOMES = [:failure, :warning, :repaired].freeze

  # What a specialist teaches the doctor. `symptoms` is a Regexp, or several, any of
  # which marks the case as a candidate. `examination` takes a Case and returns a
  # prescription, several, or nil when the case is not this diagnosis's after all.
  Diagnosis = Struct.new( :name, :steps, :outcomes, :symptoms, :examination, keyword_init: true ) do
    def initialize(outcomes: [:failure], **fields)
      super
    end

    # The first symptom match, or nil
    def symptom_in(output)
      Array( symptoms ).each do |symptom|
        match = symptom.match( output )
        return match if match
      end
      nil
    end
  end

  # One failure as the doctor sees it. `symptoms` is the diagnosis's MatchData, and
  # `inputs` holds whatever the step ran with, such as its tool, source, and search paths.
  Case = Struct.new( :step, :outcome, :output, :symptoms, :inputs, keyword_init: true )

  constructor :loginator, :header_collision_specialist, :missing_symbol_specialist, :duplicate_symbol_specialist, :partial_name_specialist,
              :include_depth_specialist, :prerequisite_header_specialist, :assembly_header_specialist, :untested_source_specialist

  def setup()
    specialists = [
      @header_collision_specialist, @missing_symbol_specialist, @duplicate_symbol_specialist, @partial_name_specialist,
      @include_depth_specialist, @prerequisite_header_specialist, @assembly_header_specialist, @untested_source_specialist
    ]

    @diagnoses = specialists.flat_map( &:diagnoses ).freeze
    @diagnoses.each { |diagnosis| check_scope( diagnosis.steps, diagnosis.outcomes, diagnosis.name ) }
  end

  # Logs every prescription the case draws, and returns them. The output is scrubbed, since a
  # compiler echoes source lines in the source's own encoding and no Regexp reads a broken one.
  def diagnose(step:, output:, inputs:, outcome: :failure)
    check_scope( [step], [outcome], 'diagnosis request' )
    return [] if output.nil?

    output        = output.scrub
    prescriptions = @diagnoses.flat_map do |diagnosis|
      next [] unless diagnosis.steps.include?( step ) && diagnosis.outcomes.include?( outcome )

      examine( diagnosis, output: output, step: step, outcome: outcome, inputs: inputs )
    end
    prescriptions = name_the_file( prescriptions, step, inputs ) if outcome == :failure

    return prescriptions.each { |prescription| log( prescription, outcome ) }
  end

  # Runs a step's block, and diagnoses a tool failure it raises before raising it again. The
  # step is checked first, so a typo can't replace a real failure with its own error.
  def attend(step:, inputs:)
    check_scope( [step], [:failure], 'attend request' )

    return yield
  rescue ShellException => e
    diagnose( step: step, output: e.shell_result[:output], inputs: inputs )
    raise
  end

  ### Private ###

  private

  # An examination that raises is a bug in guidance, never a reason to hide the build's
  # real failure. It is noted for debugging, and the other diagnoses still run.
  def examine(diagnosis, output:, **case_fields)
    match = diagnosis.symptom_in( output )
    return [] if match.nil?

    return Array( diagnosis.examination.call( Case.new( output: output, symptoms: match, **case_fields ) ) ).compact
  rescue StandardError => e
    @loginator.log( "Diagnosis #{diagnosis.name} failed to examine its case: #{e.class}: #{e.message}", Verbosity::DEBUG )
    return []
  end

  # Opens each prescription with the file that failed. What became of a file in any other outcome
  # is for the specialist to say.
  def name_the_file(prescriptions, step, inputs)
    sentence = StepOutcome.sentence( step: step, inputs: inputs )
    return prescriptions.map { |prescription| StepOutcome.ahead_of( prescription, sentence ) }
  end

  # COMPLAIN gives a message its WARNING label
  def log(prescription, outcome)
    return @loginator.log( prescription, Verbosity::COMPLAIN ) if outcome == :repaired

    return @loginator.log( prescription, Verbosity::ERRORS, LogLabels::NOTICE )
  end

  def check_scope(steps, outcomes, name)
    unknown = (steps - STEPS) + (outcomes - OUTCOMES)
    return if unknown.empty?

    raise ::ArgumentError, "#{name} names unknown build steps or outcomes: #{unknown.join( ', ' )}"
  end
end
