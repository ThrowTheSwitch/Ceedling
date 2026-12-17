# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/errors'
require 'migration/edit/effects'
require 'migration/document/key_path'

module Migration

  # Proves a text edit did what its rule said it would. Each change declares its effect on
  # the data; the verifier applies those effects to the data loaded before the edit and
  # compares the result with the data loaded from the edited text. Any difference means an
  # edit landed in the wrong place, and the run stops before anything is written.
  module Verifier

    def self.check!(before:, effects:, after:, rule:)
      expected = Effect.apply( before, effects )
      return if expected == after

      path = difference( expected, after, [] ) || []
      raise VerificationError.new(
        "Internal error: rule #{rule} changed the configuration's text in a way that does not match its intended change, at #{KeyPath.render( path )}. Nothing was written."
      )
    end

    # The first key path at which two data structures differ, or nil if they are equal
    def self.difference(one, other, path)
      return nil if one == other
      return hash_difference( one, other, path ) if one.is_a?( Hash ) && other.is_a?( Hash )
      return array_difference( one, other, path ) if one.is_a?( Array ) && other.is_a?( Array ) && one.length == other.length

      return path
    end

    def self.hash_difference(one, other, path)
      return path unless one.keys.sort_by( &:to_s ) == other.keys.sort_by( &:to_s )

      key = one.keys.find { |k| one[k] != other[k] }
      return difference( one[key], other[key], path + [key] )
    end

    def self.array_difference(one, other, path)
      index = one.each_index.find { |i| one[i] != other[i] }
      return difference( one[index], other[index], path + [index] )
    end

    private_class_method :hash_difference, :array_difference
  end
end
