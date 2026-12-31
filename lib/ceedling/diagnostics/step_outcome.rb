# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The sentence that opens a message about a failure: which file failed, and how.
#
# A tool's output seldom names the file that Ceedling gave it, and never the test. The
# sentence is left out where no file is known, so the text after it must read well alone.
module StepOutcome

  # How each step fails, said of the file the tool was given
  FAILURES = {
    preprocess:       'did not preprocess.',
    compile:          'did not compile.',
    compile_untested: 'did not compile for coverage.',
    assemble:         'did not assemble.',
    link:             'did not link.'
  }.freeze

  # The sentence for a failed build step, from the inputs it ran with, or nil
  def self.sentence(step:, inputs:)
    inputs = inputs.to_h
    return linked( inputs ) if step == :link

    return FAILURES.key?( step ) ? of( inputs[:source], FAILURES[step] ) : nil
  end

  # What became of a file, or nil for a file without a name
  def self.of(path, outcome)
    path = path.to_s.delete_prefix( './' )
    return path.strip.empty? ? nil : "'#{path}' #{outcome}"
  end

  # A text whose first line opens with the sentence, if there is one
  def self.ahead_of(text, sentence)
    return [sentence, text].compact.join( ' ' )
  end

  # A test is what its developer knows an executable by
  def self.linked(inputs)
    test = of( inputs[:testable]&.filepath, FAILURES[:link] )
    return test ? "The test executable for #{test}" : of( inputs[:executable], FAILURES[:link] )
  end
  private_class_method :linked
end
