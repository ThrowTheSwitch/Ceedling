# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/source/text_writer'

module Migration

  # The --report file: the log and summary as printed at the chosen verbosity, without
  # glyphs, then the interview transcript. UTF-8 with LF line endings on every platform.
  module ReportFile
    LEADING_GLYPH = /\A(\s*)[^\p{ASCII}\s•][\u{FE0F}]?\s+/

    INLINE = { '➡️' => '->', ' ⏩️' => ':', '✅' => 'ok', '❌' => 'failed', '⚠️' => '!' }.freeze

    def self.render(entries, verbosity:, transcript: [])
      lines = entries.select { |entry| entry.verbosity <= verbosity }.flat_map { |entry| entry.text.empty? ? [''] : entry.text.split( "\n", -1 ) }
      lines = lines.map { |line| plain( line ) }
      lines += interview( transcript ) unless transcript.empty?
      return "#{lines.join( "\n" ).rstrip}\n"
    end

    def self.write(path, text)
      TextWriter.write( path, text.encode( Encoding::UTF_8 ).b )
    end

    def self.plain(line)
      line = line.sub( LEADING_GLYPH, '\1' )
      return INLINE.reduce( line ) { |text, (glyph, word)| text.gsub( glyph, word ) }
    end

    def self.interview(transcript)
      items = transcript.map do |entry|
        how = entry[:defaulted] ? 'safe default' : entry[:source].to_s
        " • #{entry[:id]}: #{entry[:title]} -> #{entry[:answer].inspect} (#{how})"
      end
      return ['', 'Interview transcript'] + items
    end

    private_class_method :plain, :interview
  end
end
