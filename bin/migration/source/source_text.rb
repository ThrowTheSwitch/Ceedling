# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/errors'

module Migration

  # A configuration file's text as UTF-8 lines without terminators, plus everything needed
  # to write it back the way it was found: byte order mark, encoding, line ending style, and
  # whether the file ended with a line ending.
  #
  # Reading never depends on Encoding.default_external, so a file reads the same on every
  # platform and under every locale.
  class SourceText

    BOMS = {
      utf8:    "\xEF\xBB\xBF".b,
      utf16le: "\xFF\xFE".b,
      utf16be: "\xFE\xFF".b
    }.freeze

    BOM_ENCODINGS = {
      utf8:    Encoding::UTF_8,
      utf16le: Encoding::UTF_16LE,
      utf16be: Encoding::UTF_16BE
    }.freeze

    # Tried in order for bytes that are not UTF-8. ISO-8859-1 defines every byte, so it
    # always succeeds, and Windows-1252 comes first because it is what editors on Windows
    # actually produce.
    FALLBACK_ENCODINGS = [Encoding::Windows_1252, Encoding::ISO_8859_1].freeze

    LINE_BREAK = /\r\n|\r|\n/

    attr_reader :lines, :bom, :encoding, :eol, :final_newline, :mixed_eol_lines, :first_invalid_line

    def self.read(bytes)
      bytes = bytes.dup.force_encoding( Encoding::BINARY )
      bom = BOMS.keys.find { |name| bytes.start_with?( BOMS[name] ) }
      bytes = bytes.byteslice( BOMS[bom].bytesize..-1 ) unless bom.nil?

      text, encoding, invalid_line = decode( bytes, bom )
      return new( text: text, bom: bom, encoding: encoding, first_invalid_line: invalid_line )
    end

    def self.decode(bytes, bom)
      return [transcode( bytes, BOM_ENCODINGS[bom] ), BOM_ENCODINGS[bom], nil] if [:utf16le, :utf16be].include?( bom )

      utf8 = bytes.dup.force_encoding( Encoding::UTF_8 )
      return [utf8, Encoding::UTF_8, nil] if utf8.valid_encoding?

      return [fallback( bytes ), FALLBACK_ENCODINGS.find { |enc| decodable?( bytes, enc ) }, first_invalid_utf8_line( bytes )]
    end

    def self.transcode(bytes, encoding)
      return bytes.dup.force_encoding( encoding ).encode( Encoding::UTF_8 )
    rescue EncodingError
      raise ParseError.new( "The file starts with a #{encoding} byte order mark but is not valid #{encoding} text" )
    end

    def self.fallback(bytes)
      encoding = FALLBACK_ENCODINGS.find { |enc| decodable?( bytes, enc ) }
      return bytes.dup.force_encoding( encoding ).encode( Encoding::UTF_8 )
    end

    def self.decodable?(bytes, encoding)
      bytes.dup.force_encoding( encoding ).encode( Encoding::UTF_8 )
      return true
    rescue EncodingError
      return false
    end

    def self.first_invalid_utf8_line(bytes)
      bytes.split( "\n".b ).each_with_index do |line, index|
        return index + 1 unless line.dup.force_encoding( Encoding::UTF_8 ).valid_encoding?
      end
      return nil
    end

    private_class_method :decode, :transcode, :fallback, :decodable?, :first_invalid_utf8_line

    def initialize(text:, bom: nil, encoding: Encoding::UTF_8, first_invalid_line: nil)
      @bom = bom
      @encoding = encoding
      @first_invalid_line = first_invalid_line
      analyze_line_endings( text )
      split_lines( text )
    end

    # The text with every line ending normalized to "\n"
    def text
      return '' if @lines.empty?

      return @lines.join( "\n" ) + (@final_newline ? "\n" : '')
    end

    # True when the bytes were not UTF-8 and had to be read as a legacy encoding
    def transcoded?
      return !@first_invalid_line.nil?
    end

    def mixed_eol?
      return !@mixed_eol_lines.empty?
    end

    # The same file metadata around different lines, which is what an edited document is
    def with_lines(lines)
      copy = dup
      copy.instance_variable_set( :@lines, lines.dup.freeze )
      copy.instance_variable_set( :@final_newline, @final_newline || (@lines.empty? && !lines.empty?) )
      return copy
    end

    private

    # The dominant line ending is restored on write. Lines ending any other way are recorded
    # (1-based) so the user can be told they were normalized.
    def analyze_line_endings(text)
      endings = text.scan( LINE_BREAK )
      counts = endings.tally
      @eol = ["\n", "\r\n", "\r"].max_by { |eol| [counts.fetch( eol, 0 ), eol == "\n" ? 1 : 0] }
      @mixed_eol_lines = endings.each_index.reject { |i| endings[i] == @eol }.map { |i| i + 1 }.freeze
    end

    def split_lines(text)
      lines = text.split( LINE_BREAK, -1 )
      @final_newline = lines.length > 1 && lines.last.empty?
      lines.pop if @final_newline || lines == ['']
      @lines = lines.freeze
    end
  end
end
