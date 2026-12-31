# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Interview

  # One question's answer and where it came from.
  #
  # Consumers report answers differently depending on whether a person chose them, so the
  # value alone is not enough. `defaulted` is true only when the question's safe default was
  # taken because nobody could answer; pressing Enter to accept a recommendation is a choice.
  class Answer

    SOURCES = %i[user default scripted].freeze

    attr_reader :question_id, :value, :defaulted, :source

    def initialize( question_id:, value:, defaulted:, source: )
      raise ArgumentError, "Unknown answer source #{source.inspect}" unless SOURCES.include?( source )

      @question_id = question_id
      @value       = value
      @defaulted   = defaulted ? true : false
      @source      = source
      freeze
    end

    def defaulted?() = @defaulted

  end

end
