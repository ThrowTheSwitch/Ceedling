# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'

# The names in each directory, listed once and remembered.
#
# A search tries every #include in every search path, and most tries ask the disk for a file that
# isn't there. A listing rules those out without asking again.
#
# Ask once every file the search paths can hold is there, since a later one goes unseen. One
# instance serves every thread.
class DirectoryNames

  # Names a file system may answer by another spelling: accents composed or not, Windows' short
  # names, and a dot or a blank it drops from the end. `.` and `..` are among them.
  RESPELLED = /[^[:ascii:]]|~|[. ]\z/ unless const_defined?(:RESPELLED, false)

  def initialize(file_wrapper)
    @file_wrapper = file_wrapper
    @names = {}
    @lock  = Mutex.new
  end

  # Whether `dir` may hold what the relative path `text` names. False only where no entry of the
  # directory has the path's first name, in any letter case.
  def may_hold?(dir, text)
    # A `\` is a separator on Windows and part of a name elsewhere
    return true if !text.valid_encoding? or text.include?( '\\' )

    name = text[%r{[^/]+}]
    return true if name.nil? or name.match?( RESPELLED )

    names = names_in( dir )
    return names.nil? || names.include?( name.downcase )
  end

  private

  # A directory's names, or nil for one that can't be listed and may hold anything
  def names_in(dir)
    known = @lock.synchronize { @names.fetch( dir, :unknown ) }
    return known unless known == :unknown

    names = list( dir )
    return @lock.synchronize { @names[dir] = names }
  end

  def list(dir)
    return @file_wrapper.directory_entries( dir ).to_set { |name| name.b.downcase }
  rescue Errno::ENOENT, Errno::ENOTDIR
    return Set.new
  rescue SystemCallError
    return nil
  end

end
