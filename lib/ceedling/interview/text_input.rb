# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/question'

module Interview

  # A question answered with free text, optionally checked by a validator.
  #
  # The validator is any callable taking the reply and returning nil when it is acceptable
  # or a message saying why it is not. Both defaults must pass it, so a default can never
  # hand the consumer a value it would have refused from a person. A nil `safe_default`
  # means no answer is safe without a person, and an unattended run gets nil back.
  class TextInput < Question

    attr_reader :validator

    def initialize( id:, title:, default: nil, safe_default: nil, context: [], help: nil, validator: nil )
      @validator = validator
      super( id: id, title: title, context: context, help: help, default: default, safe_default: safe_default )
    end

    def kind() = :text

    private

    def valid_default?( value )
      return true if value.nil?

      return value.is_a?( String ) && problem_with( value ).nil?
    end

    def interpret( text )
      problem = problem_with( text )
      raise InvalidInput, problem unless problem.nil?

      return text
    end

    def problem_with( text )
      return nil if @validator.nil?

      return @validator.call( text )
    end

  end

end
