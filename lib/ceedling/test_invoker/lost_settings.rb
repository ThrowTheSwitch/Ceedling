# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/includes/settled_defaults'
require 'ceedling/paths/listed_path'

# Finds the macros that one compile defined for a mocked header and that the mock's copy of the
# header did not take, since it holds the header's own default (see SettledDefaults).
#
# Such a compile works, and the wrong value shows up only as a test that fails, or passes wrongly.
class LostSettings

  # `setter` defines `macro` as `value`, which is nil where it gives it more than one. The mock's copy
  # of `header` holds `kept`.
  Loss = Struct.new( :macro, :header, :kept, :setter, :value, keyword_init: true )

  # `copies` maps each mocked header that CMock read as preprocessed text to its mock's copy. The
  # block gives the defaults settled in such a copy.
  def initialize(file_wrapper, copies, &defaults)
    @file_wrapper = file_wrapper
    @copies       = copies
    @defaults     = defaults
    @parts        = {}
  end

  # `paths` are the files a compile read, in the order it opened them
  def among(paths)
    return @copies.flat_map do |header, copy|
      earlier = read_ahead( paths, header, copy )
      settled = earlier.empty? ? {} : @defaults.call( header, copy )
      next [] if settled.empty?

      ahead = directives_ahead( earlier, header )
      settled.filter_map { |macro, kept| loss( macro, kept, header, ahead ) }
    end
  end

  private

  # What the compile read ahead of a mock's copy of a header. Nothing counts where the real header is
  # among it, which leaves the copy empty by the include guard they share.
  def read_ahead(paths, header, copy)
    places = paths.map { |path| ListedPath.place( path ) }
    ahead  = places.index( ListedPath.place( copy ) )
    return [] if ahead.nil? or places.first( ahead ).include?( ListedPath.place( header ) )

    return paths.first( ahead )
  end

  # The directives that the compiler came to ahead of `header`, in order, as `[path, part]`. The
  # #includes of `paths` lead from the first through the rest. An #include of the header with some of
  # them unread is in a branch that is off, so the first with the fewest unread is taken.
  def directives_ahead(paths, header)
    unread, forced = apart( paths.drop( 1 ), named( paths ) )
    ahead = []
    found = []
    [*forced, paths.first].each do |path|
      replay( path, unread, ahead ) { |name| found << [unread.size, ahead.size] if name == filename( header ) }
    end

    return found.empty? ? [] : ahead.first( found.min.last )
  end

  # `paths` as `[name, path]`, where `names` has the filename, and apart from them those that no
  # #include names. A compiler flag brought those in ahead of all. But where some #include gives a
  # macro in place of a filename, that is what may bring them in.
  def apart(paths, names)
    return paths.map { |path| [( [filename( path ), :unnamed] & names ).first, path] }, [] if names.include?( :unnamed )

    known, forced = paths.partition { |path| names.include?( filename( path ) ) }
    return known.map { |path| [filename( path ), path] }, forced
  end

  # Each filename that an #include of `paths` gives, and :unnamed where one gives a macro
  def named(paths)
    return paths.flat_map { |path| parts( path ).filter_map( &:last ) }.uniq
  end

  def filename(path)
    return File.basename( path ).b
  end

  # Adds the parts of a file and of all it brings in to `ahead`. The block hears of each #include that
  # brings in none of `unread`.
  def replay(path, unread, ahead, &unfound)
    parts( path ).each do |part, name|
      ahead << [path, part]
      next if name.nil?

      at = unread.index { |other, _| other == name }
      at ? replay( unread.delete_at( at ).last, unread, ahead, &unfound ) : yield( name )
    end
  end

  def loss(macro, kept, header, ahead)
    setter, values = definition( macro, ahead )
    return nil if setter.nil? or values.any? { |value| SettledDefaults.same?( value, kept ) }

    return Loss.new(
      macro: macro, header: shown( header ), kept: readable( kept ), setter: shown( original( setter ) ),
      value: ( readable( values.first ) if values.size == 1 )
    )
  end

  # The first file of `ahead` to define a macro, and the values it gives. It decides the macro, since the files
  # after it give way or repeat it, unless one undefines it.
  def definition(macro, ahead)
    return ahead.reduce( nil ) do |found, (path, directives)|
      values = SettledDefaults.definitions( directives, macro )
      found  = nil if SettledDefaults.undefined?( directives, macro )
      found || ( [path, values] if values.any? )
    end
  end

  def parts(path)
    return @parts[path] ||= SettledDefaults.parts( SettledDefaults.directives( @file_wrapper.exist?( path ) ? @file_wrapper.read_binary( path ) : '' ) )
  end

  # A path as messages give it
  def shown(path)
    return path.delete_prefix( './' )
  end

  # Text read as bytes, for a message
  def readable(value)
    return value.dup.force_encoding( Encoding::UTF_8 ).scrub
  end

  # The header a path stands for, where it is the copy beside another mock
  def original(path)
    place = ListedPath.place( path )
    return @copies.find { |_, copy| ListedPath.place( copy ) == place }&.first || path
  end

end
