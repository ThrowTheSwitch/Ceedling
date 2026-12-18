# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/edit'

module Migration

  # Raised by an edit operation that cannot be made safely in text. The rule that asked for
  # it reports the configuration as unmigrated instead.
  class Unsupported < StandardError; end

  # Which lines removing an entry takes out of the text.
  #
  # An entry that is its parent's only child takes its parent with it, up to the top level,
  # because a section with nothing left in it would load as null rather than as empty.
  # Comment lines directly above an entry, indented at least as far, go with it: a comment
  # there describes the entry. Every comment removed is reported, so none is lost silently.
  # A blank line left doubled by the removal is removed too, and so are blank lines that
  # would be left trailing at the end of the file.
  class Removal
    attr_reader :path, :first_line, :last_line

    # `keep` is a path whose sections must stay, even emptied: a move's destination
    def initialize(doc, path, keep: nil)
      @doc = doc
      @keep = keep
      @path = cascade( path )
      entry = @doc.entry( @path )
      raise Unsupported.new( "#{entry} does not occupy whole lines of its own" ) unless Removal.whole_lines?( doc, entry )

      @first_line, @last_line = span( leading_line( entry ), entry.last_line )
      Removal.bare_ending!( doc, @first_line - 1 ) if @last_line == doc.lines.length - 1
    end

    def edit
      return LinesEdit.new( first_line: @first_line, last_line: @last_line, lines: [] )
    end

    # The comments the removal takes out of the file, as [line, comment] pairs
    def comments
      return @doc.comments.comments_within( @first_line, @last_line )
    end

    def cascaded?
      return @path.length < @path_requested_length
    end

    # True when an entry starts and ends its own lines: nothing but indentation before it,
    # nothing but a comment after it. Such an entry can be removed or moved line by line.
    def self.whole_lines?(doc, entry)
      return false if entry.nil?

      before = doc.lines[entry.first_line][0...entry.indent]
      return before.strip.empty? && trailing_text( doc, entry ).strip.empty? && !in_flow?( doc, entry )
    end

    # What follows an entry on its last line, short of any comment
    def self.trailing_text(doc, entry)
      after = doc.lines[entry.last_line][entry.end_column..].to_s
      comment = doc.comments.comment_column( entry.last_line )
      return after unless comment && comment >= entry.end_column

      return after[0...(comment - entry.end_column)]
    end
    private_class_method :trailing_text

    # A block scalar ending a file with no final newline loads without a trailing newline.
    # A line added after it, or the lines after it removed, would change its value.
    def self.bare_ending!(doc, line)
      return if doc.source.final_newline || line.negative?
      return unless doc.index.entries.each_value.any? { |entry| entry.block_scalar? && entry.last_line == line }

      raise Unsupported.new( 'the block scalar ending the file has no final newline, which an edit after it would add or remove' )
    end

    def self.in_flow?(doc, entry)
      parent = doc.entry( entry.parent_path )
      return !parent.nil? && parent.flow?
    end

    private

    def cascade(path)
      @path_requested_length = path.length
      path = path[0...-1] while path.length > 1 && sole_child?( path ) && !kept?( path[0...-1] )
      return path
    end

    # The first comment line directly above `entry` that goes with it, or its own first line
    def leading_line(entry)
      return @doc.comments.leading_lines( entry.first_line, entry.indent ).first || entry.first_line
    end

    def kept?(section)
      return !@keep.nil? && @keep[0...section.length] == section
    end

    # A mapping that also merges keys in with `<<:` is not emptied by losing its one entry
    def sole_child?(path)
      parent = path[0...-1]
      return @doc.children( parent ).length == 1 && !@doc.index.merges.include?( parent )
    end

    def span(first, last)
      return [first, collapse_blank( first, last )] unless tail?( last )

      first -= 1 while first.positive? && blank?( first - 1 )
      return [first, @doc.lines.length - 1]
    end

    # True when nothing but blank lines follows `last`, or nothing but a document end
    # marker would be left, which does not load alone
    def tail?(last)
      following = ((last + 1)...@doc.lines.length)
      return true if following.all? { |line| blank?( line ) }

      return following.all? { |line| blank?( line ) || @doc.lines[line].rstrip == '...' } && @doc.children( [] ).length == 1
    end

    def blank?(line)
      return @doc.lines[line].strip.empty?
    end

    def collapse_blank(first, last)
      blank_before = first.zero? || @doc.lines[first - 1].strip.empty?
      blank_after = last + 1 < @doc.lines.length && @doc.lines[last + 1].strip.empty?
      return blank_before && blank_after ? last + 1 : last
    end
  end
end
