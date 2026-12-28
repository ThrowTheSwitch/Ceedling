# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


module Migration

  # The migration's own glyphs, and their plain-text stand-ins for a console without
  # decorations and for the report file
  module Glyphs
    LEADING = /\A(\s*)[^\p{ASCII}\s•↳][\u{FE0F}]?\s+/

    INLINE = { '⇒' => '=>', '➡️' => '->', ' ⏩️' => ':', '⏩️' => '->', '✅' => 'ok', '❌' => 'failed', '⚠️' => '!' }.freeze

    # `line` without a leading glyph, and with inline glyphs as words
    def self.plain(line)
      line = line.sub( LEADING, '\1' )
      return INLINE.reduce( line ) { |text, (glyph, word)| text.gsub( glyph, word ) }
    end
  end
end
