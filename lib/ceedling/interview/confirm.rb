# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/question'

module Interview

  # A yes-or-no question. Its answer is true or false.
  class Confirm < Question

    YES = %w[y yes].freeze
    NO  = %w[n no].freeze

    def initialize( id:, title:, context: [], help: nil, default: true, safe_default: false )
      super( id: id, title: title, context: context, help: help, default: default, safe_default: safe_default )
    end

    def kind() = :confirm

    # Scripts may give the answer as a boolean as well as the words a person would type
    def coerce( raw )
      return raw if [true, false].include?( raw )

      return parse( raw.to_s.strip )
    end

    private

    def valid_default?( value ) = [true, false].include?( value )

    def interpret( text )
      word = text.downcase
      return true if YES.include?( word ) || word == 'true'
      return false if NO.include?( word ) || word == 'false'

      raise InvalidInput, "'#{text}' is not an answer. Type y or n."
    end

  end

end
