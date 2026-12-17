# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/question'

module Interview

  # A question answered by picking one of a fixed list of options.
  #
  # Options are `[value, label]` pairs. The value is what the consumer gets back; the label
  # is what a person reads. A person picks by number or by typing the value itself, and a
  # script names the value, matched by its string form so Symbols and Strings both work.
  class Choice < Question

    attr_reader :options

    def initialize( id:, title:, options:, default:, safe_default:, context: [], help: nil )
      @options = freeze_options( id, options )
      super( id: id, title: title, context: context, help: help, default: default, safe_default: safe_default )
    end

    def kind() = :choice

    # The 1-based position of an option's value, as a person sees it numbered
    def number_of( value )
      return @options.index { |option_value, _label| option_value == value } + 1
    end

    # Scripts name an option's value; a number is not accepted, since it would silently
    # pick a different option if the list were ever reordered
    def coerce( raw )
      return match_value( raw.to_s.strip ) || raise( InvalidInput, "'#{raw}' is not one of #{value_list}." )
    end

    private

    def freeze_options( id, options )
      pairs = Array( options ).map { |pair| check_pair( id, pair ) }
      raise ArgumentError, "Choice '#{id}' needs at least one option" if pairs.empty?

      return pairs.freeze
    end

    def check_pair( id, pair )
      raise ArgumentError, "Choice '#{id}' option #{pair.inspect} is not a [value, label] pair" unless pair.is_a?( Array ) && pair.size == 2

      return [pair[0], pair[1].to_s.dup.freeze].freeze
    end

    def valid_default?( value ) = @options.any? { |option_value, _label| option_value == value }

    def interpret( text )
      value = number_value( text ) || match_value( text )
      return value unless value.nil?

      raise InvalidInput, "'#{text}' is not a choice. Type a number from #{range_text}."
    end

    def number_value( text )
      return nil unless text.match?( /\A\d+\z/ )

      return @options[text.to_i - 1]&.first if text.to_i.positive?
    end

    def match_value( text )
      return @options.find { |option_value, _label| option_value.to_s == text }&.first
    end

    def range_text() = @options.size == 1 ? '1' : "1-#{@options.size}"

    def value_list() = @options.map { |option_value, _label| option_value.to_s }.join( ', ' )

  end

end
