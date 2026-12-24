# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/paths/listed_path'
require 'ceedling/paths/matchinator'
require 'ceedling/paths/path_list'

# The files of one list, found by name or by place without reading through the list.
#
# A build looks up many files in lists of thousands. An index reads its list once, as it is
# built, and a lookup then considers only the files that share the name it asks for. Every
# answer keeps the list's order, since the first of several matches wins.
#
# An index never changes, so build threads share one freely. It opens no file. Letter case
# counts in every lookup, on Windows too.
class CollectionIndex

  # The files indexed, as a frozen PathList
  attr_reader :files

  # Takes a PathList alone. It holds each file once, so no file is its own rival in a lookup.
  def initialize(list)
    raise ::ArgumentError, "A CollectionIndex is built from a PathList, not #{list.class}" unless list.is_a?( PathList )

    # A copy, so a later change to the caller's list never parts the files from the maps
    @files    = list.dup.freeze
    @by_name  = @files.group_by { |file| Matchinator.segments( file ).last }.freeze
    @by_place = @files.to_h { |file| [ListedPath.absolute( file ), file] }.freeze
    freeze
  end

  # Every file whose path ends with the segments of `text`. Any path ends with no segments,
  # so text such as `./` gives every file.
  def trailing(text)
    tail = Matchinator.segments( text )
    return @files.to_a if tail.empty?

    return @by_name.fetch( tail.last, [] ).select { |file| Matchinator.ends_with?( Matchinator.segments( file ), tail, key: Matchinator::EXACT ) }
  end

  # The file at exactly the place `path` names, spelled as the list spells it, or nil
  def exact(path)
    return @by_place[ListedPath.absolute( path )]
  end

  # Where a failed lookup looks for its name in another letter case. FileFinderHelper asks
  # this of whatever it searched, a HeaderSearch included.
  def hint_files(_text)
    return @files
  end

end
