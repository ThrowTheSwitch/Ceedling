# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/errors'

module Interview

  # What every question shares: an identity, the words shown to a person, and two defaults.
  #
  # The two defaults answer different needs. `default` is the recommendation, taken when a
  # person presses Enter. `safe_default` is the conservative answer, taken when nobody can
  # answer at all: no terminal, a run told to assume answers, or a person who asked for
  # defaults for the rest. Keeping them apart lets a question recommend a bold choice to a
  # person while an unattended run stays cautious.
  #
  # Questions are immutable values, so a consumer can build them up front, share them, and
  # compare transcripts against them. Subclasses set their own state, then call `super`,
  # which checks both defaults and freezes the question.
  class Question

    attr_reader :id, :title, :context, :help, :default, :safe_default

    def initialize( id:, title:, context:, help:, default:, safe_default: )
      @id           = id
      @title        = title.to_s.dup.freeze
      @context      = frozen_lines( context )
      @help         = help.nil? ? nil : help.to_s.dup.freeze
      @default      = default
      @safe_default = safe_default
      check_default( default, 'default' )
      check_default( safe_default, 'safe_default' )
      freeze
    end

    # The value a person's typed reply stands for. An empty reply takes the recommendation.
    # Raises InvalidInput with a message fit to show the person.
    def parse( text )
      return interpret( text ) unless text.empty?
      raise InvalidInput, 'An answer is required.' if @default.nil?

      return @default
    end

    # The value a scripted answer stands for, held to the same rules as a typed reply
    def coerce( raw )
      return parse( raw.to_s )
    end

    private

    def frozen_lines( context ) = Array( context ).map { |line| line.to_s.dup.freeze }.freeze

    def check_default( value, name )
      return if valid_default?( value )

      raise ArgumentError, "Question '#{@id}' #{name} #{value.inspect} is not a valid answer"
    end

  end

end
