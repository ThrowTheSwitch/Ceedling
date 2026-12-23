# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/system_wrapper'

# Writes text to the console while other threads start programs.
#
# Text written straight to stdout can end up inside a program's captured output on Windows.
# To start a program there, Ruby points its own stdout and stderr at the program's pipes, then
# points them back. Whatever another thread writes to them in between goes to the pipes. The
# console loses a line, and Ceedling can take that line for a test executable's results.
#
# On Windows, text therefore goes through a duplicate of the stream. Ruby redirects only file
# descriptors 1 and 2, and a duplicate has a number of its own. It always leads to the
# console, because Ruby holds its global lock both while the streams are redirected and while
# it duplicates one. Other systems redirect in the new process alone, so they write to the
# stream itself.
module ConsoleWriter

  # The descriptors of stdout and stderr, which Ruby redirects
  REDIRECTED = [1, 2].freeze

  # Each stream's one duplicate, made at its first use. It leads where the stream led then, so
  # it does not follow a later `reopen` of the stream.
  @copies = {}.compare_by_identity
  @lock   = Mutex.new

  # Writes `text` to `stream` and delivers it at once. A stream that leads to a pipe is fully
  # buffered on Windows, and text left in the buffer can be lost when Ceedling exits.
  def self.write(stream, text)
    return deliver( stream, text ) unless redirected?( stream )

    # Text already waiting in the stream goes first
    stream.flush
    deliver( copy_of( stream ), newlines( stream, text ) )
  end

  # Whether Ruby points this stream at a program while starting it. An object that stands in
  # for a stream, such as a StringIO, has no descriptor to redirect.
  def self.redirected?(stream)
    return SystemWrapper.windows? && stream.is_a?( IO ) && REDIRECTED.include?( stream.fileno )
  end
  private_class_method :redirected?

  def self.copy_of(stream)
    return @lock.synchronize { @copies[stream] ||= duplicate( stream ) }
  end
  private_class_method :copy_of

  # Reopens a file object onto the stream. `IO#dup` instead sets the stream's position to where
  # it just was. Processes that share an output file share that position, so text another one
  # writes in between would be overwritten.
  def self.duplicate(stream)
    return File.open( File::NULL, 'w' ).reopen( stream )
  end
  private_class_method :duplicate

  # The text with the line endings the stream itself would write. Windows ends a line with a
  # carriage return and a newline, but on a pipe it does so only for descriptors 1 and 2.
  def self.newlines(stream, text)
    return text if stream.binmode? || !stream.stat.pipe?

    return text.gsub( "\n", "\r\n" )
  end
  private_class_method :newlines

  def self.deliver(stream, text)
    stream.write( text )
    stream.flush
  end
  private_class_method :deliver

end
