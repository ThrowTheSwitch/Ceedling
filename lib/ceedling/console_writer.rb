# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Writes text to the console while other threads start programs.
#
# Text written straight to stdout can end up inside a program's captured output on Windows.
# To start a program there, Ruby points its own stdout and stderr at the program's pipes, then
# points them back. Whatever another thread writes to them in between goes to the pipes. The
# console loses a line, and Ceedling can take that line for a test executable's results.
#
# A duplicate of the stream is safe to write to. Ruby redirects only file descriptors 1 and 2,
# and a duplicate has a number of its own. It also always leads to the console, because Ruby
# holds its global lock both while the streams are redirected and while it duplicates one.
#
# Everything that prints during a build uses this, through Loginator or directly.
module ConsoleWriter

  # Writes `text` to `stream` and delivers it at once. A stream that leads to a pipe is fully
  # buffered on Windows, and text left in the buffer can be lost when Ceedling exits.
  #
  # Each write makes its own duplicate, so it follows a stream that has been reopened or
  # replaced. An object standing in for a stream, such as a StringIO, has no descriptor to
  # redirect and takes the text itself.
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
