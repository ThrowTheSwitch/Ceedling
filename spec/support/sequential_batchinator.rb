# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# A Batchinator stand-in that runs each item in turn on the calling thread, in place of
# the thread pool, and returns the block's results in input order as Batchinator#exec does.
class SequentialBatchinator
  def exec(things:, **_options)
    return things.to_a.map { |item| yield item }
  end
end
