# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'ceedling/filesystem/path_spellings'
require 'ceedling/filesystem/project_paths'
require 'ceedling/paths/listed_path'
require 'ceedling/paths/matchinator'

# Which file each quoted #include of one test's build reaches, as its compiler decides it: the
# file beside the including one first, then the search paths in order.
#
# A mock's copy of a header stands in for the real one through the search paths alone. So a real
# header beside the including file bypasses it.
#
# One instance answers for one list of search paths, and remembers each search.
class HeaderReach

  # `mock_copies` maps the place of each mocked header to the path of its mock's copy (see
  # ListedPath for places). `names` are the DirectoryNames of the search paths, and `places` the
  # DiskPlaces of every file. `includes_of` gives the quoted #include paths of a file. The block says
  # whether the mock's copy of the header at a place differs from it, and is asked only when needed.
  def initialize(search_paths:, mock_copies:, file_wrapper:, names:, places:, includes_of:, &differs)
    @search_paths, @mock_copies = search_paths, mock_copies
    @file_wrapper = file_wrapper
    @names        = names
    @places       = places
    @includes_of, @differs = includes_of, differs
    @copy_places  = mock_copies.each_value.to_set { |path| ListedPath.place( path ) }
    @copy_dirs    = @copy_places.to_set { |place| File.dirname( place ) }
    @mocked_names = mock_copies.each_key.to_set { |place| File.basename( place ) }
    @found        = {}
  end

  # The #include paths by which `file` bypasses a mock, each with the place of the mocked header
  # it reaches. None for a header CMock wrote beside a mock's copy, which reaches that copy.
  def bypasses(file)
    return {} if @copy_dirs.include?( File.dirname( ListedPath.place( file ) ) )

    # The name alone rules out most, at far less cost than a place
    texts = @includes_of.call( file ).select { |text| @mocked_names.include?( PathSpellings.key( File.basename( text ) ) ) }

    return texts.to_h { |text| [text, beside( file, text )] }.select { |text, _| !bypassed_copy( file, text ).nil? }
  end

  # Whether the mock's copy of the header at `place` differs from it. One that doesn't is better left
  # unread, since it can lack a setting that the header takes from the files around it.
  def copy_differs?(place)
    return @differs.nil? || @differs.call( place )
  end

  # The mock's copy that `file` bypasses by the #include path `text`, or nil. The search paths
  # would answer `text` with a mock's copy, if not always that one: two mocked headers can share a
  # name.
  def bypassed_copy(file, text)
    copy = @mock_copies[beside( file, text )]
    return copy.nil? || !@copy_places.include?( found_place( text ) ) ? nil : copy
  end

  # Whether the mock's copy of `header` misses a file that `header` read, or gets another in its place.
  # The copy has none of the header's neighbors, so the search paths answer for it. `listed` holds
  # the places of the files that a compile read. Another compile of the test can read more, so a file
  # it lacks counts where the copy gets another. A mocked neighbor is meant to differ. Where the
  # header has an #include that a macro names (`by_macro`), that one could mean any neighbor.
  def copy_misled?(header, listed, by_macro: false)
    copy   = @mock_copies.fetch( @places.of( header ) )
    shared = @includes_of.call( copy ) & @includes_of.call( header )
    return true if shared.any? { |text| misleads?( header, copy, text, listed ) }

    return by_macro && neighbors( header, listed ).any? { |place, text| found_place( text ) != place }
  end

  # Each path by which an #include finds `file` through the search paths. Empty for a header
  # reached only from beside it, or hidden by another of its name.
  def paths_to(file)
    place = @places.of( file )
    texts = @search_paths.filter_map { |dir| Matchinator.subpath_below( dir, file ) }.uniq

    return texts.reject( &:empty? ).select { |text| found_place( text ) == place }
  end

  # Whether a quoted #include of `file` names `other` from beside `file`
  def names?(file, other)
    return texts_naming( file, other ).any? { |text| beside( file, text ) == @places.of( other ) }
  end

  # The place `text` names from beside `file`
  def beside(file, text)
    return @places.of( path_beside( file, text ) )
  end

  # The place of the file that the #include path `text` in `file` reaches, or nil
  def reached(file, text)
    path = path_beside( file, text )
    return file?( path ) ? @places.of( path ) : found_place( text )
  end

  # The first file the search paths give for `text`, or nil
  def found(text)
    return @found[text] if @found.key?( text )

    dir = @search_paths.find { |path| @names.may_hold?( path, text ) && file?( File.join( path, text ) ) }
    return @found[text] = dir && File.join( dir, text )
  end

  # That file's place, or nil
  def found_place(text)
    path = found( text )
    return path && @places.of( path )
  end

  # Whether a compiler would open `path`. It passes over a directory.
  def file?(path)
    return @file_wrapper.exist?( path ) && !@file_wrapper.directory?( path )
  end

  private

  # Whether `text` gives the mock's `copy` of `header` another file than it gives `header`, or none
  # where a compile read that file
  def misleads?(header, copy, text, listed)
    meant, found = reached( header, text ), reached( copy, text )
    return false if meant.nil? || meant == found || !bypassed_copy( header, text ).nil?

    return !found.nil? || listed.key?( meant )
  end

  # The places in `listed` beside `file` or in a directory below, but for mocked headers. Each comes
  # with its path from there.
  def neighbors(file, listed)
    dir = "#{File.dirname( @places.of( file ) )}/"
    return listed.keys.select { |place| place.start_with?( dir ) && !@mock_copies.key?( place ) }.to_h { |place| [place, place.delete_prefix( dir )] }
  end

  # The quoted #include paths of `file` that end in the filename of `other`
  def texts_naming(file, other)
    name = PathSpellings.key( File.basename( other ) )
    return @includes_of.call( file ).select { |text| PathSpellings.key( File.basename( text ) ) == name }
  end

  def path_beside(file, text)
    return ProjectPaths.absolute?( text ) ? text : File.join( File.dirname( file ), text )
  end

end
