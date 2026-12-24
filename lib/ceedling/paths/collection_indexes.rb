# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/paths/collection_index'
require 'ceedling/paths/path_list'

# The index of each file collection its owner looks files up in, built at the first lookup
# and again once the collection has changed.
#
# A collection is a list the rest of Ceedling may append to or replace, so each request
# compares the collection with the paths its index was built from. That costs microseconds
# for thousands of files, since an unchanged entry is the very same String. It misses a path
# String edited in place, and a change of working directory, which nothing makes between
# lookups.
#
# Build threads share one of these. A request that finds a current index takes no lock.
class CollectionIndexes

  # An index beside the collection's paths as they were when it was built
  Entry = Struct.new( :index, :paths )

  def initialize
    @lock = Mutex.new
    # By identity, since two collections with equal files can later part ways. Frozen and
    # replaced whole, so a thread reads it safely while another adds to it.
    @entries = {}.compare_by_identity.freeze
  end

  # The index of `collection`, an Array or a Rake FileList. A thread that waited for the
  # lock looks again, so threads asking at once build one index.
  def of(collection)
    return current( collection ) || @lock.synchronize { current( collection ) || build( collection ) }
  end

  private

  def current(collection)
    entry = @entries[collection]
    return entry.index if !entry.nil? && entry.paths == collection.to_a

    return nil
  end

  # Index and paths come from one copy, so they always agree
  def build(collection)
    paths    = collection.to_a.dup.freeze
    index    = CollectionIndex.new( PathList.new( paths ) )
    @entries = @entries.dup.tap { |entries| entries[collection] = Entry.new( index, paths ).freeze }.freeze

    return index
  end

end
