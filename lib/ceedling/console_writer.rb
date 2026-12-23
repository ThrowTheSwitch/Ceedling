# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Writes text to the console, safely while other threads start programs.
#
# On Windows, Ruby points its own stdout and stderr at a program's pipes while it starts that
# program, then points them back. Text another thread writes to either at that moment lands
# in the program's captured output. A line of the log goes missing, or Ceedling reads it as a
# test executable's results.
#
# Ruby redirects only the descriptors numbered 1 and 2, so the text goes through a duplicate of
# the stream, whose number is always another. Ruby holds one lock from redirecting to pointing
# back, and holds it to duplicate a stream, so a duplicate always leads to the console.
module ConsoleWriter

  # Writes `text` to `stream` and delivers it at once. On Windows, a stream that leads to a
  # pipe is fully buffered, and text left in the buffer can be lost when Ceedling exits.
  #
  # A new duplicate for each write follows a stream that is reopened or replaced. An object
  # standing in for a stream, such as a StringIO, has no descriptor to redirect.
  def self.write(stream, text)
    return deliver( stream, text ) unless stream.is_a?( IO )

    copy = stream.dup
    begin
      deliver( copy, text )
    ensure
      copy.close
    end
  end

  def self.deliver(stream, text)
    stream.write( text )
    stream.flush
  end
  private_class_method :deliver

end
