# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Interview

  # An interview stopped before every question had an answer.
  #
  # The consumer decides what stopping means: whether to discard partial work, report it,
  # or exit. The reason says why the interview stopped, so a consumer can choose an exit
  # code or wording without parsing the message.
  class Aborted < StandardError

    REASONS = %i[quit eof interrupt invalid_input].freeze

    MESSAGES = {
      quit:          'Interview ended at your request.',
      eof:           'Interview ended because input closed before an answer was given.',
      interrupt:     'Interview interrupted.',
      invalid_input: 'Interview ended after too many invalid answers in a row.'
    }.freeze

    attr_reader :reason, :question_id

    def initialize( reason, question_id: nil )
      raise ArgumentError, "Unknown interview abort reason #{reason.inspect}" unless REASONS.include?( reason )

      @reason      = reason
      @question_id = question_id
      super( MESSAGES[reason] )
    end

  end

  # A reply that does not answer the question. The message is shown to the person and the
  # question asked again; scripted answers turn it into an ArgumentError naming the question.
  class InvalidInput < StandardError; end

  # Raised by an interactive source when the person asks for safe defaults for the rest of
  # the interview. Session catches it and switches sources, so no source needs to know
  # about any other.
  class DefaultsRequested < StandardError; end

end
