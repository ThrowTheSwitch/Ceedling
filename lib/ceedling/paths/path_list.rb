# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'rake/ext/string'
require 'ceedling/paths/listed_path'

# An ordered list of files that holds each one once. It reads like an Array of path text.
#
# `src/a.c`, `./src/a.c` and its absolute path name one place, so they are one entry here.
# The first spelling added is kept, where it was added. Adding the file again changes
# nothing. A path's place is worked out from its text, against the working directory at the
# time it is added. No symlink is followed, so two links to one file are two entries, and
# `link/../a.c` is `a.c` wherever `link` leads.
#
# A path is never read as a pattern, and none is left out for its name.
# `FileWrapper#path_list` makes a list from patterns.
#
# Opens no file, and depends on no DIY object or configuration, so plugins may use it. On
# Windows, Ruby may ask the disk how it spells a path's last segment.
class PathList

  include Enumerable

  # `paths` is an Array, another PathList, or anything that gives its entries by `each`
  def initialize(paths=[])
    # Each path by its place, in order, for a lookup by place
    @places = {}
    # The same paths as an Array, which copies far faster than a Hash gives its values
    @paths  = []
    add( entries_of( paths ) )
  end

  def <<(path)
    return concat( [path] )
  end

  # Adds nothing at all when any entry isn't a path. Every change comes through here, so
  # freezing the list is enough to stop them all. As with an Array, a frozen list refuses
  # even a change that would add nothing.
  def concat(*lists)
    raise ::FrozenError.new( "can't modify frozen PathList", receiver: self ) if frozen?

    return add( lists.flat_map { |paths| entries_of( paths ) } )
  end

  def each(&block)
    return enum_for( :each ) { size } unless block

    @paths.each( &block )
    return self
  end

  # Whether the list holds the file `path` names, by any spelling. False for what isn't a
  # path, whose place is nil.
  def include?(path)
    return @places.key?( ListedPath.place( path ) )
  end
  alias member? include?

  def size = @paths.size
  alias length size

  def empty? = @paths.empty?

  # As `Array#[]`, so a range gives a plain Array
  def [](*index) = @paths[*index]

  def last(*count) = @paths.last( *count )

  # A copy, so no caller can change the list through it. Ruby shares the copy's storage until
  # one of the two changes, so it costs next to nothing.
  def to_a
    return @paths.dup
  end
  # Lets a list join, flatten and splat as an Array does
  alias to_ary to_a

  def join(separator=nil) = @paths.join( separator )

  # The text a list gives the inline Ruby of a tool's arguments, each path an argument
  def to_s = join( ' ' )

  def inspect = "#<PathList #{@paths.inspect}>"

  # A new list with each path's extension changed as Rake's `String#ext` changes it. Files
  # that come to one name, as `a.c` and `a.s` do with `.o`, are one entry.
  def ext(extension='')
    return PathList.new( @paths.map { |path| path.ext( extension ) } )
  end

  # Each method from here to `-` gives a new PathList, made from the places already worked out

  def select
    return enum_for( :select ) { size } unless block_given?

    return derive( @places.select { |_place, path| yield( path ) } )
  end
  alias filter select

  def reject
    return enum_for( :reject ) { size } unless block_given?

    return derive( @places.reject { |_place, path| yield( path ) } )
  end

  def sort
    return derive( @places.sort_by { |_place, path| path } ) unless block_given?

    return derive( @places.sort { |(_, a), (_, b)| yield( a, b ) } )
  end

  def sort_by
    return enum_for( :sort_by ) { size } unless block_given?

    return derive( @places.sort_by { |_place, path| yield( path ) } )
  end

  # A list never repeats a file, so without a block this only copies
  def uniq
    return block_given? ? derive( @places.uniq { |_place, path| yield( path ) } ) : dup
  end

  def +(other)
    return dup.concat( other )
  end

  def -(other)
    gone = entries_of( other ).to_h
    return derive( @places.reject { |place, _path| gone.key?( place ) } )
  end

  # Entry by entry and by place, with another PathList or an Array. An entry of the Array
  # that isn't a path has no place, so it equals none.
  def ==(other)
    return places.keys == other.places.keys if other.is_a?( PathList )

    return other.is_a?( Array ) && other.size == size && places.keys == other.map { |path| ListedPath.place( path ) }
  end

  # An Array's hash knows nothing of places, so an equal Array is not `eql?`
  def eql?(other)
    return other.is_a?( PathList ) && self == other
  end

  def hash
    return [PathList, @places.keys].hash
  end

  protected

  attr_reader :places

  # Adds pairs of a place and a path, keeping the first path given for each place
  def add(entries)
    entries.each do |place, path|
      @paths << (@places[place] = path) unless @places.key?( place )
    end
    return self
  end

  private

  # A dup or a clone has storage of its own
  def initialize_copy(source)
    super
    @places = @places.dup
    @paths  = @paths.dup
  end

  def derive(entries)
    return PathList.new.add( entries )
  end

  # The place and text of each of `paths`. A lone path is refused, since it isn't a list.
  def entries_of(paths)
    return paths.places.to_a if paths.is_a?( PathList )
    raise ::ArgumentError, "#{paths.inspect} is not a list of paths" unless paths.respond_to?( :each ) && ListedPath.text_of( paths ).nil?

    return paths.enum_for( :each ).map { |path| ListedPath.of( path ) }
  end

end
