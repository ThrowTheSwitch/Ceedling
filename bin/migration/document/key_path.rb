# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # A location in a configuration as an Array of Symbol / String keys and Integer sequence
  # indexes, rendered the way Ceedling's logging writes key paths everywhere else:
  # `:project ↳ :use_test_preprocessor`, with `[2]` for a sequence item.
  module KeyPath

    ARROW = ' ↳ '

    def self.render(path)
      return '(top level)' if path.empty?

      return path.map { |part| render_part( part ) }.join( ARROW )
    end

    def self.render_part(part)
      case part
      when Symbol  then ":#{part}"
      when Integer then "[#{part}]"
      else part.to_s
      end
    end

    # A Psych key scalar's value as the Ruby key safe_load produces for it. Ceedling writes
    # Symbol keys as plain `:name` scalars, and only plain scalars become Symbols. As in
    # Psych's ScalarScanner, `:'*'` and `:"*"` name the Symbol inside the quotes.
    def self.key_for(scalar)
      text = scalar.value
      return text unless scalar.plain && text.start_with?( ':' ) && text.length > 1

      quoted = text.match( /\A:(["'])(.*)\1/ )
      return quoted.nil? ? text[1..].to_sym : quoted[2].delete_prefix( ':' ).to_sym
    end

    # The token to write for a key: `:name` for a Symbol, the bare text for a String
    def self.key_token(key)
      return ":#{key}" if key.is_a?( Symbol )

      return key.to_s
    end
  end
end
