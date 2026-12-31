# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/reportinator'

# Explains a source that no test uses and that a coverage plugin could not compile.
#
# The Gcov and Bullseye plugins compile such sources so that their lines count as not
# covered. No test has ever built them, so the compile may lack settings that only the
# project's release build has. Any failure is a symptom, whatever the compiler says.
class UntestedSourceSpecialist

  LEAD = 'No test uses this source, so Ceedling compiled it by itself to count its lines as not covered.'.freeze
  NOTE = "It may need defines, flags, or platform symbols and headers that the test suite's own builds don't.".freeze

  # Each %<setting>s is the plugin's own :untested_sources
  OPTIONS = [
    'Give the source what it needs to compile, with :defines, :flags, :paths, or stand-in code.',
    'Set %<setting>s to `:list` to log untested sources without compiling them.',
    'Set %<setting>s to `:ignore` to leave them out entirely.'
  ].freeze

  # `inputs[:plugin]` is the plugin's section in the project file, such as :gcov
  def diagnoses()
    return [
      BuildStepDoctor::Diagnosis.new(
        name: :untested_source, steps: [:compile_untested], symptoms: //, examination: ->(kase) { guidance( kase.inputs[:plugin] ) }
      )
    ]
  end

  ### Private ###

  private

  def guidance(plugin)
    return Reportinator.generate_guidance(
      lead:    LEAD,
      notes:   NOTE,
      options: OPTIONS.map { |option| format( option, setting: ":#{plugin} ↳ :untested_sources" ) },
      closing: "See the docs for the #{plugin.to_s.capitalize} plugin."
    )
  end
end
