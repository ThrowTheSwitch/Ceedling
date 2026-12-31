# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Whether text is an SPDX license expression, by its grammar.
#
# Licenses reach a document from other builds, and a malformed one makes both formats
# invalid. Only the grammar is checked here: whether an identifier is on SPDX's list
# needs that list, which the schema validation after generation has.
#
#   expression := and-term { OR and-term }
#   and-term   := with-term { AND with-term }
#   with-term  := atom [ WITH identifier ]
#   atom       := identifier[+] | LicenseRef-x | DocumentRef-x:LicenseRef-y | ( expression )
#
# The operators are matched in capitals only, as the serializers match them.
module Sbom
  module License

    TOKEN = /\(|\)|[A-Za-z0-9.:+-]+/
    OPERATORS = %w[AND OR WITH].freeze
    IDENTIFIER = /\A(?:[A-Za-z0-9.-]+\+?|(?:DocumentRef-[A-Za-z0-9.-]+:)?LicenseRef-[A-Za-z0-9.-]+)\z/

    module_function

    def expression?(text)
      return false unless text.is_a?( String ) && text.match?( /\A[A-Za-z0-9.:+() -]+\z/ )

      tokens = text.scan( TOKEN )
      position = parse_or( tokens, 0 )
      !position.nil? && position == tokens.size
    end

    # Each returns the position after what it read, or nil where the grammar breaks
    def parse_or(tokens, position)
      position = parse_and( tokens, position )
      while position && tokens[position] == 'OR'
        position = parse_and( tokens, position + 1 )
      end
      position
    end

    def parse_and(tokens, position)
      position = parse_with( tokens, position )
      while position && tokens[position] == 'AND'
        position = parse_with( tokens, position + 1 )
      end
      position
    end

    def parse_with(tokens, position)
      position = parse_atom( tokens, position )
      return position unless position && tokens[position] == 'WITH'

      identifier?( tokens[position + 1] ) ? position + 2 : nil
    end

    def parse_atom(tokens, position)
      token = tokens[position]
      return position + 1 if identifier?( token )
      return nil unless token == '('

      inner = parse_or( tokens, position + 1 )
      inner && tokens[inner] == ')' ? inner + 1 : nil
    end

    def identifier?(token)
      !token.nil? && !OPERATORS.include?( token ) && token.match?( IDENTIFIER )
    end

  end
end
