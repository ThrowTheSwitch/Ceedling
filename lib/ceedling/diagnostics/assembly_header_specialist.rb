# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/toolchain_output'
require 'ceedling/reportinator'

# Explains an assembly source that finds no header beside one its test mocks.
#
# Such a header can be in use all over the test's C code, which reaches it from beside it or by a
# longer path. An assembly source in another directory that names it by its filename alone has only
# the search paths.
class AssemblyHeaderSpecialist

  constructor :test_substitutions, :file_wrapper

  def diagnoses()
    return [
      BuildStepDoctor::Diagnosis.new(
        name: :assembly_header, steps: [:assemble], symptoms: ToolchainOutput::MISSING_FILE, examination: method( :examine )
      )
    ]
  end

  ### Private ###

  private

  def examine(kase)
    asker, name = ToolchainOutput.missing_file( kase.output )
    return nil if name.nil?

    dirs = mocked_directories( kase.inputs[:testable] ).select { |path| @file_wrapper.exist?( File.join( path, name ) ) }
    return dirs.empty? ? nil : prescription( kase.inputs[:source], asker, name, dirs )
  end

  def mocked_directories(testable)
    return @test_substitutions.real_headers( testable ).values.map { |header| File.dirname( header.delete_prefix( './' ) ) }.uniq
  end

  # `asker` is the file with the #include, which the source can bring in. The output doesn't tell which
  # of several headers of one name it means.
  def prescription(source, asker, name, dirs)
    headers = dirs.map { |dir| "'#{File.join( dir, name )}'" }.join( ' or ' )

    return Reportinator.generate_guidance(
      lead:    "'#{source}' did not assemble. The output appears to report that '#{asker.delete_prefix( './' )}' has an #include of '#{name}' " \
               "that finds no header. If so, it may mean #{headers}.",
      causes:  "An #include finds a header beside the file that names it, or through this test's search paths.",
      options: dirs.map { |dir| "Add '#{dir}/' to :paths ↳ :include." }
    )
  end
end
