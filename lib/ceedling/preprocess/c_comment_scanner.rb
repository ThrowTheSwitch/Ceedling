# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/c_comments'

class CCommentScanner

  PRESERVE_LINES = :preserve_lines unless const_defined?( :PRESERVE_LINES )
  COMPACT = :compact unless const_defined?( :COMPACT )

  # Describes a single C comment found within source or preprocessor text.
  #
  # position      - Byte offset of the first comment character (the leading /)
  # byte_count    - Byte count of the complete comment text. Named byte_count and
  #                 not length so it cannot shadow Struct#length, which reports the
  #                 number of members and would otherwise disagree with #size.
  # lines_removed - Number of \n characters within the comment text; equals the
  #                 number of source lines eliminated when the comment is replaced
  #                 by a single space (e.g. a // comment with no continuation → 0;
  #                 a /* ... */ comment spanning 3 physical lines → 2)
  CommentInfo = Struct.new(:position, :byte_count, :lines_removed, keyword_init: true) do
    def initialize(position: nil, byte_count: nil, lines_removed: 0)
      super
    end
  end unless const_defined?(:CommentInfo, false)


  # Given the Array<CommentInfo> from scan, return a copy of
  # content with every comment replaced according to mode:
  #
  #   :compact (default) — every comment replaced by a single space character.
  #   :preserve_lines    — single-line comments (lines_removed == 0) replaced by a
  #                        single space; multi-line comments replaced by
  #                        lines_removed newlines so the total line count is unchanged.
  #
  # Array<CommentInfo> is processed in descending position order (i.e. backwards)
  # to ensure each comment removal does not disturb earlier comments in the content
  # with respect to `CommentInfo` details.
  def remove(content, comment_infos, mode: COMPACT)
    # comment_infos positions and lengths are byte offsets.  String#[] on a text-encoded string uses character
    # indexing, which diverges from byte indexing when non-ASCII characters appear
    # before a comment.  Working on a binary (ASCII-8BIT) copy keeps indexing
    # byte-accurate throughout.
    orig_encoding = content.encoding
    result = content.b

    # Process in descending position order so earlier byte positions remain valid
    comment_infos.sort_by { |info| -info.position }.each do |info|
      replacement = ' '
      if (mode == PRESERVE_LINES && info.lines_removed > 0)
        replacement = "\n" * info.lines_removed
      end

      result[info.position, info.byte_count] = replacement
    end

    # Re-tag the encoding without converting bytes.  Only ASCII delimiters were
    # removed and only ASCII characters were inserted, so all remaining multi-byte
    # sequences are intact and the byte content is valid in the original encoding.
    return result.force_encoding(orig_encoding)
  end

  # Scan an IO stream (File or StringIO) and return all C comments found.
  # Returns an Array<CommentInfo> in ascending position order.
  #
  # Records:
  #   - // single-line comments (with optional backslash continuation lines)
  #   - /* ... */ block comments (including multiline; unterminated at EOF)
  def scan(io:)
    # Binary, since positions are byte offsets and the text may be in any encoding
    content  = io.read.b
    comments = []

    CComments.each( content ) do |from, to, _closed|
      comments << CommentInfo.new(
        position:      from,
        byte_count:    to - from,
        lines_removed: content[from...to].count( "\n" )
      )
    end

    return comments
  end

end
