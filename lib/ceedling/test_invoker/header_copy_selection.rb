# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Picks the headers that a test gets copies of, so that its mocks answer.
#
# A mock substitutes a header only by way of search-path order. C's quote-include rule checks a
# file's own directory before any search path, so a header beside the mocked one reaches the real
# one, and slips past the mock silently. A copy elsewhere has no such neighbor, and its #include
# goes on to the search paths, which list the mock's copy of the header first.
#
# This is one level deep. A header that includes such a header by a quoted path still reaches the
# original.
class HeaderCopySelection

  # How a header gets past a mock: its `#include "text"` reaches the real header `mocked`. The
  # search paths find its copy by `searched`, or not at all where that is nil.
  # `leaves_bodies_out` says that the header reaches a mocked header whose mock's copy lacks
  # function bodies it has, whether that is `mocked` or another. A `near` header is in one directory
  # with `mocked`, and its copy answers to its filename. Its `text` is nil where it only seems to
  # reach the mocked header. The copy of an `astray` one can do harm, so the copy of a header that
  # isn't near names the original.
  Bypass = Struct.new( :text, :mocked, :searched, :leaves_bodies_out, :near, :astray, keyword_init: true )

  # `paths` holds each path the test's compile read, as spelled in its .d file. `mocked` maps the
  # place of each header the test mocks to its path, in the order of the test's mocks. The block
  # says how the mock's copy of a mocked header compares with it (see HeaderLookup::MockCopyTraits).
  def initialize(isolator:, reach:, paths:, mocked:, test_file:, &traits)
    @isolator = isolator
    @reach    = reach
    @paths    = paths
    @traits   = traits
    @listed   = paths.map { |path| [isolator.place_of( path ), path] }.uniq( &:first ).to_h
    @mocked   = mocked.select { |place, _| @listed.key?( place ) }
    @foremost = mocked.values.to_h { |real| [File.basename( real ), real] }.values
    @aside    = [*mocked.keys, isolator.place_of( test_file )]
  end

  # The headers to copy by step, each as `{ header => Bypass }`.
  #
  # `:near_copies` holds the near headers. `:every_copy` adds each other header that a copy gains
  # something for and can't lead to a wrong file. `:near_copies_by_name` holds the near headers
  # again, with no copy found by a longer path than its filename. A compile that reads a header by
  # such a path and from beside it then meets the original alone.
  def by_step
    near = near_headers.to_h { |header, real| [header, near_bypass( header, real )] }
    far  = far_headers.select { |header| leads_to_mocks?( header ) }.to_h { |header| [header, far_bypass( header )] }

    return { every_copy: readable( { **far, **marked( near, far ) } ), near_copies: near, near_copies_by_name: by_name( near ) }
  end

  private

  # The headers in one directory with a mocked one, both spelled alike in the .d file, that name it
  # in an #include, each with the first such. They follow the order of the test's mocks, since of
  # two copies with one filename the last answers to it. So of two mocked headers with one filename,
  # only the last has such neighbors. A copy beside the other could take a filename it has no use for.
  #
  # Their copies always answer to their filenames. A mock's copy of a neighbor, or a source beside
  # them that compiles from a copy of its own, has only that name to find them by. So each of these
  # copies reads the mock's copy of every mocked header, whatever that gains, and names every copy
  # beside it. A test, its sources and its mocks then all read one text by a filename.
  def near_headers
    @near_headers ||= ( @foremost & @paths ).each_with_object( {} ) do |real, near|
      naming( real ).each { |path| near[path] ||= real }
    end.reject { |header, _| @aside.include?( @isolator.place_of( header ) ) }
    return @near_headers
  end

  # The headers in the directory of `real` that name it in an #include
  def naming(real)
    dir, name = File.split( real )
    return @paths.select { |path| path != real && File.dirname( path ) == dir && @isolator.includes_by_name?( path, name ) }
  end

  # Each other header that reaches a mocked one past its mock
  def far_headers
    near = near_headers.map { |header, _| @isolator.place_of( header ) }
    @far_headers ||= @listed.except( *@aside, *near ).values.reject { |header| ways_past( header ).empty? }
    return @far_headers
  end

  # The copy answers to the search paths as well where that gains something and does no harm
  def near_bypass(header, real)
    ways       = ways_past( header )
    text, real = ways.rassoc( real ) || ways.first || [nil, real]
    gains      = ways.any? { |_, mocked| differs?( mocked ) }
    return Bypass.new(
      text: text, mocked: real, searched: gains && !astray.include?( header ) ? @reach.paths_to( header ).first : nil,
      leaves_bodies_out: leaves_bodies_out?( ways ), near: true, astray: false
    )
  end

  def far_bypass(header)
    ways       = ways_past( header )
    text, real = ways.first
    return Bypass.new( text: text, mocked: real, searched: @reach.paths_to( header ).first, leaves_bodies_out: leaves_bodies_out?( ways ) )
  end

  # `near`, with each astray header marked that one of the `far` headers names
  def marked(near, far)
    return near.to_h do |header, bypass|
      named = astray.include?( header ) && far.any? { |other, _| @reach.names?( other, header ) }
      [header, named ? Bypass.new( **bypass.to_h, astray: true ) : bypass]
    end
  end

  # The near headers whose copies could do harm. One leads to a wrong file, or reads a mock's copy
  # that is worse than the mocked header. A near header that names one of these does the same harm.
  def astray
    @astray ||= begin
      led, rest = near_headers.keys.partition { |header| !leads_to_mocks?( header ) || ways_past( header ).any? { |_, real| @traits.call( real ).worse? } }
      # One found here can lead a further one, and so joins the list being read
      led.each do |other|
        more, rest = rest.partition { |header| @reach.names?( header, other ) }
        led.concat( more )
      end
    end
    return @astray
  end

  # `near`, with each header found by its filename alone, from the copies as from any other file
  def by_name(near)
    return near.to_h do |header, bypass|
      searched = bypass.searched if @reach.paths_to( header ) == [File.basename( header )]
      [header, Bypass.new( **bypass.to_h, searched: searched )]
    end
  end

  # Each #include path by which `header` reaches a mocked header that its copy reads the mock's copy
  # of, with that mocked header
  def ways_past(header)
    ways = mocked_ways( header )
    return near_headers.key?( header ) ? ways : ways.select { |_, real| differs?( real ) }
  end

  # Each #include path by which `header` reaches a mocked header past its mock, with that one
  def mocked_ways(header)
    return @reach.bypasses( header ).filter_map { |text, place| [text, @mocked[place]] if @mocked.key?( place ) }
  end

  # Whether the mock's copy of `real` differs from it
  def differs?(real)
    return @reach.copy_differs?( @isolator.place_of( real ) )
  end

  # Whether a copy of `header` finds what the header does, but for the mocks' copies of the headers
  # it reaches past them, and those find what the mocked headers do. No copy can answer for an
  # #include that a macro names.
  def leads_to_mocks?(header)
    return false if @isolator.unquoted_includes?( header )

    return ways_past( header ).none? { |_, real| @reach.copy_misled?( real, @listed, by_macro: @isolator.unquoted_includes?( real ) ) }
  end

  def leaves_bodies_out?(ways)
    return ways.any? { |_, real| @traits.call( real ).leaves_bodies_out }
  end

  # Those of `headers` whose copies a compile can read. Most answer to a search path or a filename.
  # Any other is read only where a copy names it from beside its original.
  def readable(headers)
    read, hidden = headers.keys.partition { |header| headers[header].searched or headers[header].near }
    # One found here can name a further one, and so joins the list being read
    read.each do |header|
      named, hidden = hidden.partition { |other| @reach.names?( header, other ) }
      read.concat( named )
    end
    return headers.except( *hidden )
  end

end
