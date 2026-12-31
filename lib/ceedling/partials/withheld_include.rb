# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/includes/includes'

module Partials
  # Stands in a generated header where the module's real header would be included, for one that
  # could answer wrongly there (see Partializer#searched_header).
  #
  # Leaving the real header out isn't enough. Another header may include it too, and nothing in
  # the module's own generated headers says what it holds. So the compile always stops.
  class WithheldInclude < UserInclude
    def to_s()
      return "#error \"The real header #{filename} can't be read beside this one\""
    end

    # It includes nothing, so no search path has to reach it
    def spelled_by(_search, **)
      return self
    end
  end
end
