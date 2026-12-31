# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'ceedling/filesystem/project_paths'
require 'ceedling/includes/quoted_includes'
require 'ceedling/paths/listed_path'

# Where copies of a test's headers stand below one directory, and how each copy spells its
# #includes there.
#
# The directory goes ahead of the search paths of `reach` (see HeaderReach). Each copy stands at a
# path by which those find its original, such as `drivers/helper.h`, so each #include that found
# the original through them finds the copy. The copy of a `near` header answers to its filename as
# well, ahead of any other header. A copy with no such path stands apart, in a directory of its own.
# Only another copy reads it there, by its full path.
#
# A copy reaches what its original does, but a mock's copy in place of a mocked header where the
# two differ, and in every case for a `near` header. It has none of its original's neighbors, so it
# names each by a path that the search paths find it by, or by its full path. The first keeps
# `__FILE__` in the neighbor what it is without a copy.
class HeaderCopyPlan

  # Holds the copies that stand apart, below a name that no #include is likely to start with
  APART = '_'.freeze

  # `copies` maps each header to its copy. `stand_ins` maps each other path that finds the header
  # to that header. A stand-in includes the copy, so that a header `#pragma once` guards is still
  # read once. `neighbors` maps the full path of each neighbor that a copy names to the path its
  # original gives it, as #respell finds them.
  attr_reader :copies, :stand_ins, :neighbors

  # Of the `near` headers with one filename, the last answers to it. The search paths don't find the
  # copies of `unsearched` headers, even where they find the headers. Only the copy of a `near`
  # header names that of an `astray` one. Any other names its original.
  def initialize(dir:, headers:, reach:, near: [], unsearched: [], astray: [])
    @dir, @reach, @near = dir, reach, near
    @astray = astray.map { |header| ListedPath.place( header ) }
    @copies, @stand_ins, @neighbors = {}, {}, {}
    @named = near.to_h { |header| [File.basename( header ), header] }
    headers.each { |header| place( header, answering( header, unsearched.include?( header ) ? [] : reach.paths_to( header ) ) ) }
    index_places()
    @lock = Mutex.new
  end

  # Runs the block that writes the planned files, the first time alone. A thread that comes
  # meanwhile waits for it.
  def write_once
    @lock.synchronize do
      next if @written

      yield
      @written = true
    end
  end

  # The content of a header's copy: `content` with each quoted path spelled for the copy's place
  def respell(header, content)
    return QuotedIncludes.respell( content ) do |text|
      ProjectPaths.absolute?( text ) ? text : spelling( header, text )
    end
  end

  private

  def index_places()
    @copies_by_place = @copies.to_h { |header, copy| [ListedPath.place( header ), ListedPath.absolute( copy )] }
    @taken           = { **@copies.invert, **@stand_ins }.to_h { |path, header| [ListedPath.place( path ), ListedPath.place( header )] }
  end

  # `paths` with the filename of `header` where that is its own, and without it where it is another's
  def answering(header, paths)
    name = File.basename( header )
    return paths if !@named.key?( name )

    return @named[name] == header ? paths | [name] : paths - [name]
  end

  # The copy takes the first of `paths`, and a stand-in each other. It stands apart without any, or
  # where another header of its name has that place.
  def place(header, paths)
    copy, *others = paths.map { |path| File.join( @dir, path ) }.reject { |path| @copies.value?( path ) || @stand_ins.key?( path ) }

    @copies[header] = copy || File.join( @dir, APART, @copies.length.to_s, File.basename( header ) )
    others.each { |path| @stand_ins[path] = header }
  end

  def spelling(header, text)
    mock_copy = @reach.bypassed_copy( header, text )
    return mock_spelling( header, text, mock_copy ) if mock_copy && replaces?( header, text )

    # A `..` stays, since after a symlink it leads elsewhere than its text does
    neighbor = File.join( ListedPath.absolute( File.dirname( header ) ), text )
    return neighbor_spelling( header, text, neighbor ) if @reach.file?( neighbor )

    return hidden?( header, text ) ? found_spelling( text ) || neighbor : text
  end

  # Whether the copy of `header` reads the mock's copy of the mocked header that `text` reaches
  def replaces?(header, text)
    return @near.include?( header ) || @reach.copy_differs?( @reach.beside( header, text ) )
  end

  # The search paths answer `text` with a mock's copy, if not always this one
  def mock_spelling(header, text, mock_copy)
    answered = !hidden?( header, text ) && @reach.found_place( text ) == ListedPath.place( mock_copy )
    return answered ? text : ListedPath.absolute( mock_copy )
  end

  def neighbor_spelling(header, text, neighbor)
    copy = neighbor_copy( header, text )
    return copy unless copy.nil?

    searched = @reach.paths_to( neighbor ).find { |path| !crowded?( header, path ) && !taken?( File.join( @dir, path ) ) }
    return searched unless searched.nil?

    @neighbors[neighbor] = File.join( File.dirname( header ), text )
    return neighbor
  end

  # The copy to name for the neighbor `text`, or nil
  def neighbor_copy(header, text)
    place = @reach.beside( header, text )
    return nil if @astray.include?( place ) && !@near.include?( header )

    return @copies_by_place[place]
  end

  # Names what the search paths give for `text`, past the copy that stands in its way. Nil for
  # nothing, which the copy must not find either.
  def found_spelling(text)
    found = @reach.found( text )
    return found && @copies_by_place.fetch( @reach.found_place( text ), ListedPath.absolute( found ) )
  end

  # Whether another header's copy or stand-in answers `text` for the copy ahead of what the search
  # paths of the build find
  def hidden?(header, text)
    owner = @taken[ListedPath.place( File.join( @dir, text ) )]
    return crowded?( header, text ) || ( !owner.nil? && owner != @reach.found_place( text ) )
  end

  # Whether one is where the copy's own directory looks for `text`
  def crowded?(header, text)
    return @taken.key?( @reach.beside( @copies[header], text ) )
  end

  # Whether a copy or a stand-in answers to `path` ahead of every search path
  def taken?(path)
    return @taken.key?( ListedPath.place( path ) )
  end

end
