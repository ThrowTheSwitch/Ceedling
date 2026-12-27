# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/paths/listed_path'

# The place of each path (see ListedPath), checked on the disk where its text can mislead.
#
# A `..` after a link to a directory leads out of the directory the link names, and not back to
# the one that holds the link. Text alone then takes two files for one.
#
# Remembers each answer for the whole command. One instance serves every thread.
class DiskPlaces

  # A `..` with a directory's name somewhere ahead of it, which may be a link's
  CLIMB = %r{[^/.][^/]*/(?:.*/)?\.\./} unless const_defined?(:CLIMB, false)

  def initialize(file_wrapper)
    @file_wrapper = file_wrapper
    @places = {}
    @lock   = Mutex.new
  end

  # The path's place, or its own text where that place holds another file
  def of(path)
    return ListedPath.place( path ) unless path.valid_encoding? and path.match?( CLIMB )

    known = @lock.synchronize { @places[path] }
    return known || locate( path ).tap { |place| @lock.synchronize { @places[path] = place } }
  end

  private

  def locate(path)
    place = ListedPath.place( path )
    here, there = [path, place].map { |name| @file_wrapper.stat( name ) }
    return here.nil? || same?( here, there ) ? place : path
  end

  def same?(here, there)
    return !there.nil? && [here.dev, here.ino] == [there.dev, there.ino]
  end

end
