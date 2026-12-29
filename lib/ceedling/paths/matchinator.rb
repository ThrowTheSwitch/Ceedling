# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/path_spellings'
require 'ceedling/filesystem/project_paths'

# How one path matches another: by whole segments, at its end or below a directory.
#
# Paths compared as text answer wrongly. `build2/x` begins with `build`, and `drivers/xuart`
# ends with `uart`, yet neither names the other's directory. Code that needs a trailing match
# or a containment test asks for it here.
#
# Each comparison takes the rule for letter case as `key`, a function from text to text that
# leaves `/` alone. Pure functions over strings that read no disk and resolve no symlink,
# with no dependency on DIY or configuration, so the launcher in bin/ shares them.
module Matchinator

  # Letter case as the running platform's paths take it: folded on Windows only
  KEY   = PathSpellings.method( :key )
  # Letter case always counts
  EXACT = ->(text) { text }
  # Letter case never counts
  FOLD  = ->(text) { text.downcase }

  # A path's segments, split at either separator. `.` and empty segments name no directory,
  # so they drop. `..` stays, so a caller that wants it resolved resolves it first.
  def self.segments(path)
    return path.to_s.split( %r{[\\/]} ).reject { |segment| segment.empty? || segment == '.' }
  end

  # Whether `segments` ends with the segments `tail`. For a caller comparing one tail with
  # many paths, which splits the tail once.
  def self.ends_with?(segments, tail, key: KEY)
    return false if tail.length > segments.length

    last = segments.last( tail.length )
    return true if last == tail

    # A search asks this of every file collected, so an exact comparison maps nothing
    return !key.equal?( EXACT ) && last.map( &key ) == tail.map( &key )
  end

  # Whether `path` ends with the segments of `text`, as any path does with no text
  def self.trailing?(path, text, key: KEY)
    return ends_with?( segments( path ), segments( text ), key: key )
  end

  # The segments two paths have in common at their ends, in path order
  def self.shared_ending(path, other)
    pairs = segments( path ).reverse.zip( segments( other ).reverse )
    return pairs.take_while { |ours, theirs| ours == theirs }.map( &:first ).reverse
  end

  # Whether `dir` is `path` or a directory above it
  def self.contains?(dir, path, key: KEY)
    return !subpath_below( dir, path, key: key ).nil?
  end

  # The path from `dir` down to `path`: '' for `dir` itself, or nil when `path` doesn't lie
  # below it. In the letter case of `path`. Never holds `..`, and is never absolute.
  #
  # Absolute spellings hold no `.`, `..` or doubled `/`, so their text compares by whole
  # segments once the directory ends in a `/`. That costs far less than splitting both.
  def self.subpath_below(dir, path, key: KEY)
    full  = ProjectPaths.absolute( path )
    base  = key.call( ProjectPaths.absolute( dir ) )
    keyed = key.call( full )
    return '' if keyed == base

    # A filesystem root already ends in its `/`
    prefix = base.end_with?( '/' ) ? base : "#{base}/"
    return nil unless keyed.start_with?( prefix )

    # Folding case can change a text's length, so the result is cut by the count of `/`,
    # which a key leaves alone, rather than at the prefix's length
    return full.split( '/', prefix.count( '/' ) + 1 ).last
  end

  # Whether `path` is one Ceedling generates, below any of `generated_roots`. A nil root,
  # as for a feature turned off, is no root. Read as a path it would name the working
  # directory, which holds the whole project.
  def self.generated?(path, generated_roots, key: KEY)
    return generated_roots.compact.any? { |root| contains?( root, path, key: key ) }
  end

end
