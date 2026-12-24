# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/path_matcher'

# The project's headers as one test searches them, those below its earlier search paths first.
#
# FileFinderHelper asks this for candidates, as it asks a HeaderSearch. Ranking costs a walk
# up each header's directories, so a lookup ranks only the headers it matched. The whole
# collection is ranked just for `all`, which a lookup needs only when nothing matched.
class PrioritizedHeaders

  # `index` holds the headers. The block ranks an Array of them, keeping its order within a rank.
  def initialize(index, &rank)
    @index = index
    @rank  = rank
  end

  # The headers `query` could name, the one to use first. The rank keeps ties in order, so this
  # gives what matching against the whole ranked collection would.
  def header_candidates(query)
    return @rank.call( PathMatcher.candidates( query, @index ) )
  end

  # Every header, ranked at the first call
  def all
    return @all ||= @rank.call( @index.files.to_a )
  end

  # Where a failed lookup looks for its name in another letter case. It names the first header
  # it finds, so these are ranked too.
  def hint_files(_query)
    return all
  end

end
