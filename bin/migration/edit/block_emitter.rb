# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'psych'

module Migration

  # Writes data as YAML lines in Ceedling's house style, fitted to the file it goes into:
  # Symbol keys as `:name:`, block mappings and sequences indented the way the file indents
  # them, booleans spelled the way the file spells them, and strings unquoted unless YAML
  # would read them as something other than the same string.
  class BlockEmitter

    def initialize(style)
      @style = style
    end

    # Lines for `key: value` with the key at column `indent`
    def entry(key, value, indent)
      head = "#{' ' * indent}#{key_token( key )}:"
      return ["#{head} #{flow( value )}"] if inline?( value )
      return ["#{head} #{scalar( value )}".rstrip] unless value.is_a?( Hash ) || value.is_a?( Array )

      return [head] + nested( value, indent )
    end

    # The lines of a block collection that is the value of a key at column `indent`. An
    # item's collection passes a second indent, one for each kind, so both land after its dash.
    def nested(value, indent, sequence_indent = indent)
      return mapping( value, indent + @style.indent_width ) if value.is_a?( Hash )

      return sequence( value, sequence_indent + @style.sequence_indent )
    end

    # Lines for `- value` with the dash at column `indent`
    def item(value, indent)
      dash = "#{' ' * indent}- "
      return ["#{dash}#{flow( value )}"] if inline?( value ) || (value.is_a?( Array ) && flowable?( value ))
      return ["#{dash}#{scalar( value )}".rstrip] unless value.is_a?( Hash ) || value.is_a?( Array )

      return item_block( value, dash, indent + 2 )
    end

    # A block collection opening on its dash's line, its lines at `column`
    def item_block(value, dash, column)
      first, *rest = nested( value, column - @style.indent_width, column - @style.sequence_indent )
      return ["#{dash}#{first.lstrip}"] + rest
    end

    # True when `value` can be written in flow style. libyaml rejects a `:symbol` anywhere
    # inside a flow collection, so a value holding one must be written as a block.
    def flowable?(value)
      case value
      when Hash  then value.all? { |key, item| !key.is_a?( Symbol ) && flowable?( item ) }
      when Array then value.all? { |item| flowable?( item ) }
      else !value.is_a?( Symbol )
      end
    end

    def mapping(hash, indent)
      return hash.flat_map { |key, value| entry( key, value, indent ) }
    end

    def sequence(array, indent)
      return array.flat_map { |value| item( value, indent ) }
    end

    # A single-line flow rendering, for flow collections the file already writes that way
    def flow(value)
      case value
      when Hash  then "{#{value.map { |key, item| "#{key_token( key )}: #{flow( item )}" }.join( ', ' )}}"
      when Array then "[#{value.map { |item| flow( item ) }.join( ', ' )}]"
      else scalar( value, flow: true )
      end
    end

    def key_token(key)
      return ":#{key}" if key.is_a?( Symbol )

      return scalar( key.to_s, flow: true )
    end

    def scalar(value, flow: false)
      case value
      when nil         then flow ? '~' : ''
      when true, false then @style.boolean( value )
      when Symbol      then ":#{value}"
      when String      then string( value, flow )
      else value.to_s
      end
    end

    private

    # Empty collections have no block form
    def inline?(value)
      return (value.is_a?( Hash ) || value.is_a?( Array )) && value.empty?
    end

    def string(text, flow)
      return text if plain?( text, flow )
      # Single quotes read best, unless the text holds them and nothing double quotes escape
      return double_quoted( text ) if text.match?( /[[:cntrl:]]/ ) || (text.include?( "'" ) && !text.match?( /["\\]/ ))

      return "'#{text.gsub( "'", "''" )}'"
    end

    # Plain only when YAML reads the same text back as a String: not a number, boolean,
    # null, or `:symbol`, and nothing YAML treats as syntax
    def plain?(text, flow)
      return false unless plain_candidate?( text, flow )

      node = parse_plain( text )
      return false if node.nil? || node.value != text

      return node.tag.nil? && node.anchor.nil? && string_scalar?( text )
    end

    def plain_candidate?(text, flow)
      return false if text.empty? || text != text.strip || text.match?( /[[:cntrl:]]/ )

      return !(flow && text.match?( /[,\[\]{}]/ ))
    end

    def parse_plain(text)
      node = Psych.parse( "- #{text}" )&.root&.children&.first
      return node.is_a?( Psych::Nodes::Scalar ) && node.plain ? node : nil
    rescue Psych::SyntaxError
      return nil
    end

    def string_scalar?(text)
      return false if text.start_with?( ':' )

      return Psych::ScalarScanner.new( Psych::ClassLoader.new ).tokenize( text ).is_a?( String )
    end

    def double_quoted(text)
      escaped = text.gsub( /[\\"]/ ) { |char| "\\#{char}" }.gsub( "\n", '\\n' ).gsub( "\t", '\\t' ).gsub( "\r", '\\r' )
      return "\"#{escaped}\""
    end
  end
end
