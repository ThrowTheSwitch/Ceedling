# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/exceptions'
require 'ceedling/paths/collection_index'
require 'ceedling/paths/matchinator'

# Resolves a query -- a bare filename, a partial relative path, or a full/absolute
# path -- against a collection of full filepaths, treating however much path the
# query supplies as the thing to match, not merely a hint. A project may legitimately
# contain two files with the same name in different directories; this class is the
# one place that decides whether a given query is specific enough to mean exactly one
# of them, so no caller has to fall back on guessing.
class PathMatcher

  # The single file `query` identifies in `collection`, or nil if none does.
  # Raises a CeedlingException if `query` is insufficiently specific and more than
  # one file in `collection` matches it -- a query is never allowed to silently pick
  # a winner among genuinely ambiguous candidates.
  def self.match(query, collection)
    found = candidates(query, collection)

    case found.length
    when 0
      nil
    when 1
      found.first
    else
      raise CeedlingException.new(ambiguous_message(query, found))
    end
  end

  # As `.match`, but never raises. When more than one candidate matches, the winner
  # is simply the first entry in `collection`'s own order -- callers hand this method
  # a collection whose order already reflects real priority (e.g. a project's own
  # `:paths` configuration order, which mirrors the order a compiler's own search
  # paths would consult), so the earliest-listed candidate is the one a real build
  # would actually find first.
  #
  # Returns [winner, others] -- `winner` is the resolved file or nil; `others` is
  # every remaining candidate passed over, empty unless genuinely ambiguous, so a
  # caller can decide whether anything is worth telling the user about.
  def self.resolve(query, collection)
    found = candidates(query, collection)
    winner = found.first
    others = found[1..] || []
    return [winner, others]
  end

  # Every file in `collection` that `query` could refer to, in the collection's order.
  #
  # The project's collections come as a CollectionIndex, which finds a relative query's files
  # without reading every path. Any other list is read whole, which suits the short listing
  # of one test's own directories.
  def self.candidates(query, collection)
    indexed = collection.is_a?(CollectionIndex)
    return at_place(query, indexed ? collection.files.to_a : collection) if absolute?(query)
    return collection.trailing(query) if indexed

    query_segments = Matchinator.segments(query)
    collection.select { |candidate| ends_with?(Matchinator.segments(candidate), query_segments) }
  end

  # Collapses a `..` segment in `query` against `anchor`, a directory path in the
  # same representation as every other path this class handles (e.g. a test file's
  # own `File.dirname`) -- one anchor segment is popped per leading `..`, so the
  # result is an ordinary query ready for `.match`/`.resolve`/`.candidates` exactly as
  # if it had been written that way to begin with. Only the leading `..` segments that
  # climb above a relative anchor remain, naming a path outside it. A query with no `..` at
  # all is returned completely untouched, so this is a no-op for the overwhelming
  # majority of callers.
  #
  # `anchor: nil` means no file context exists to resolve against (e.g. a bare CLI
  # task name, which names no file of its own) -- a `..` there can't mean anything,
  # so it raises rather than silently mismatching or falling through to a confusing
  # "not found" further down. `anchor: ''` is different: it means the query is
  # already a complete, self-contained path that merely needs its own internal `..`
  # collapsed, not prefixed onto anything else -- the shape GCC itself produces for a
  # directory-relative quoted include, which is a full project-root-relative path
  # left uncanonicalized.
  #
  # An absolute query (including a Windows drive letter) is returned unchanged --
  # `candidates()`'s own `File.expand_path` comparison above already resolves `..`
  # correctly for those, so reprocessing one here as anchor-relative would be wrong,
  # not merely redundant.
  def self.resolve_relative(query, anchor: nil)
    return query if absolute?(query)

    query_segments = Matchinator.segments(query)
    return query unless query_segments.include?('..')

    require_anchor!(query, anchor)

    # Matchinator.segments drops the empty string a leading "/" splits off, so a Unix
    # absolute anchor's own "/"-ness has to be remembered separately here and
    # reapplied below -- otherwise the result quietly turns into a relative-looking
    # path carrying the same text minus its leading "/".
    absolute = anchor.start_with?('/')
    resolved = Matchinator.segments(anchor)
    query_segments.each { |segment| step(resolved, segment, query, absolute) }

    joined = resolved.join('/')
    absolute ? "/#{joined}" : joined
  end

  def self.require_anchor!(query, anchor)
    return unless anchor.nil?

    raise CeedlingException.new( "Relative path reference '..' in '#{query}' has no file context to resolve against here." )
  end
  private_class_method :require_anchor!

  # Applies one query segment to the segments resolved so far. A `..` beyond a relative
  # anchor's own segments names a directory above it, as a project's paths outside its own
  # root do (`../shared`), so it stays in the result. Nothing lies above an absolute
  # anchor's root.
  def self.step(resolved, segment, query, absolute)
    return resolved << segment if segment != '..'
    return resolved.pop if !resolved.empty? and resolved.last != '..'

    raise CeedlingException.new("Relative path reference '..' in '#{query}' climbs above the filesystem root.") if absolute

    resolved << '..'
  end
  private_class_method :step

  # Two filepaths correspond if the shorter one's path segments equal the longer
  # one's own trailing segments, exactly, in order -- checked without regard for
  # which side is shorter, since a query and a candidate can each be the more
  # specific one depending on how each was discovered.
  def self.correspond?(a, b)
    segments_a = Matchinator.segments(a)
    segments_b = Matchinator.segments(b)
    shorter, longer = segments_a.length <= segments_b.length ? [segments_a, segments_b] : [segments_b, segments_a]
    ends_with?(longer, shorter)
  end

  # What remains of `path` above `tail`'s segments: `.` when nothing does, and nil when
  # `path` doesn't end in `tail`. A leading `/`, `//` share, or drive letter stays.
  def self.strip_tail(path, tail)
    path_segments = Matchinator.segments(path)
    tail_segments = Matchinator.segments(tail)
    return nil if tail_segments.empty? or !ends_with?(path_segments, tail_segments)

    return rooted(path, path_segments[0...-tail_segments.length])
  end

  # `rest`, the segments of `path` that remain, joined under `path`'s own root
  def self.rooted(path, rest)
    drive = path[/\A[A-Za-z]:(?=[\\\/])/]
    return "#{drive}/#{rest.drop(1).join('/')}" if drive
    return "//#{rest.join('/')}" if path.match?(%r{\A[\\/]{2}[^\\/]})
    return "/#{rest.join('/')}" if path.start_with?('/', '\\')

    return rest.empty? ? '.' : rest.join('/')
  end
  private_class_method :rooted

  # A Unix absolute path or one beginning with a Windows drive letter
  def self.absolute?(path)
    path.start_with?('/') || path.match?( /\A[A-Za-z]:[\\\/]/ )
  end

  ### Private ###

  # The files at the absolute path `query`. On Windows, File.expand_path can respell a name as
  # the disk holds it, so both sides are expanded here rather than looked up by their text.
  def self.at_place(query, files)
    target = File.expand_path(query)
    return files.select { |candidate| File.expand_path(candidate) == target }
  end
  private_class_method :at_place

  # Whether a path's segments end with a query's, letter case included. A bare filename (one
  # segment) matches any candidate ending in that filename. A deeper query matches only a
  # candidate whose path ends the same way, not one that merely holds those segments somewhere.
  def self.ends_with?(path_segments, query_segments)
    return Matchinator.ends_with?(path_segments, query_segments, key: Matchinator::EXACT)
  end
  private_class_method :ends_with?

  def self.ambiguous_message(query, candidates)
    "Ambiguous file reference '#{query}' found. " \
    "Include more trailing path to distinguish among: #{candidates.join(', ')}"
  end
  private_class_method :ambiguous_message

end
