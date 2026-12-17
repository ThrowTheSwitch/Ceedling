# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule'

module Migration

  # Rules that run last, after every version step, whatever the source era
  module Final

    # V1: `:project ↳ :ceedling_version` names the Ceedling the file was written for. When the
    # file has one it now names this Ceedling's release; a build with no release version (a
    # checkout or development build) leaves it alone. It is never added.
    class CeedlingVersion < Rule
      ID = 'V1'
      PATH = [:project, :ceedling_version].freeze

      def apply(plan)
        return unless plan.present?( PATH ) && !plan.indirect?( PATH )

        release = plan.context.release_version
        return plan.notice( PATH, "#{KeyPath.render( PATH )} left as is", reason: 'this Ceedling build has no release version' ) if release.nil?
        return if plan.value( PATH ).to_s == release

        plan.rewrite( PATH, release, reason: 'the file now targets this Ceedling' )
      end
    end

    # V2: a comment saying what produced the file, placed after any leading comment block
    # and document start marker so a file's own heading stays first
    class Provenance < Rule
      ID = 'V2'
      HEADER = '# Migrated by Ceedling %<version>s from %<file>s on %<date>s (ceedling migrate, beta)'
      EARLIER = /\A# Migrated by Ceedling \S+ from .* on \S+ \(ceedling migrate, beta\)\s*\z/

      # A file migrated before keeps one header, naming this migration
      def apply(plan)
        context = plan.context
        header = format( HEADER, version: context.target_version, file: context.input_name, date: context.date )
        earlier = earlier_line( plan.doc )
        return plan.add_comment( insertion_line( plan.doc ), [header], change: 'Provenance header comment' ) if earlier.nil?
        return if plan.doc.lines[earlier] == header

        plan.add_comment( earlier, [header], change: 'Provenance header comment updated', replace: 1 )
      end

      private

      def earlier_line(doc)
        return (0...insertion_line( doc )).find { |line| doc.lines[line].match?( EARLIER ) }
      end

      def insertion_line(doc)
        line = 0
        line += 1 while line < doc.lines.length && %i[comment directive].include?( doc.comments.kind( line ) )
        return line
      end
    end

    RULES = [CeedlingVersion, Provenance].freeze
  end
end
