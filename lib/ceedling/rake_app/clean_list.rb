# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The files a clean task removes, held as patterns and read from the disk at each use.
#
# A Rakefile fills the list as it loads, before a build in the same run has made the files to
# remove. So nothing read from the disk is kept, and each use sees the files there are.
#
# A file deleted by mistake can't be got back. So an argument that is no path or pattern raises
# before the list changes, and the list answers no Array method that would edit a copy.
#
# A path is text here, and two spellings of one file are two paths. That lets the list hold a
# name whose bytes aren't valid in its encoding, which must be removed like any other.
class CleanList

  include Enumerable

  # What makes a pattern of text. Text with none of these is one path, on the disk or not.
  WILDCARD = /[*?\[{]/

  # As a shell matches: `*` stops at a `/`, and `{a,b}` is either one
  MATCH_FLAGS = File::FNM_PATHNAME | File::FNM_EXTGLOB

  def initialize(file_wrapper)
    @file_wrapper = file_wrapper

    # Callables, in the order added. Each of `@sources` gives paths, and each of `@exclusions`
    # says whether it matches one. A change replaces the Array and never edits it. So a copy of
    # the list shares both safely, and a frozen list refuses every change.
    @sources    = []
    @exclusions = []
  end

  # Adds patterns, and paths that hold no wildcard
  def include(*patterns)
    @sources += texts_of( patterns ).map { |text| wildcard?( text ) ? pattern_source( text ) : path_source( text ) }
    return self
  end
  alias add include

  # Adds paths, reading no character in one as a wildcard
  def <<(*paths)
    @sources += texts_of( paths ).map { |text| path_source( text ) }
    return self
  end
  alias push <<
  alias concat <<

  # Leaves out every path that a path, a pattern, a Regexp or the block matches, whether the
  # path was added before this call or after
  def exclude(*patterns, &block)
    @exclusions += patterns.flatten.map { |pattern| exclusion( pattern ) } + [block].compact
    return self
  end

  def clear_exclude
    @exclusions = []
    return self
  end

  # The whole list is read before the block sees the first path, so the block may delete
  def each(&block)
    return enum_for( :each ) { size } unless block

    to_a.each( &block )
    return self
  end

  # Frozen, paths included. An edit to this copy would leave the list as it was, and the file
  # that the edit meant to keep would be deleted.
  def to_a
    paths = @sources.flat_map( &:call ).uniq
    return paths.reject { |path| excluded?( path ) }.each( &:freeze ).freeze
  end
  # Lets FileUtils and Array methods take the list as they take an Array
  alias to_ary to_a

  def to_s
    return to_a.join( ' ' )
  end

  def size
    return to_a.size
  end
  alias length size

  def empty?
    return to_a.empty?
  end

  # Ruby's error for a method this class lacks shows this text. The default would print all
  # that the file wrapper holds.
  def inspect
    return "#<#{self.class}>"
  end

  private

  def excluded?(path)
    return @exclusions.any? { |exclusion| exclusion.call( path ) }
  end

  def pattern_source(pattern)
    return -> { @file_wrapper.directory_listing( pattern ) }
  end

  def path_source(path)
    return -> { [path] }
  end

  # A Regexp raises on text whose bytes aren't valid, so it sees the path with those replaced
  def exclusion(pattern)
    return ->(path) { path.scrub.match?( pattern ) } if pattern.is_a?( Regexp )

    text = text_of( pattern )
    return ->(path) { File.fnmatch?( text, path, MATCH_FLAGS ) } if wildcard?( text )

    return ->(path) { path == text }
  end

  def wildcard?(text)
    return text.scrub.match?( WILDCARD )
  end

  # Flattening opens an Array at any depth, and whatever else answers `to_ary`
  def texts_of(entries)
    return entries.flatten.map { |entry| text_of( entry ) }
  end

  # The text of a String, or of what stands for a path as a File and a Pathname do. It is a
  # frozen copy, so a caller's later edit to its own String changes nothing here.
  def text_of(entry)
    text = entry.respond_to?( :to_path ) ? entry.to_path : entry
    text = text.to_str if text.respond_to?( :to_str )
    raise ::ArgumentError, "#{entry.inspect} is not a path or a pattern" unless nameable?( text )

    return String.new( text ).freeze
  end

  # Whether text can name a file or match one. A wide encoding can't be compared with a path
  # from the disk, and no name holds a null.
  def nameable?(text)
    return text.is_a?( String ) && text.encoding.ascii_compatible? && !text.include?( "\0" )
  end

end
