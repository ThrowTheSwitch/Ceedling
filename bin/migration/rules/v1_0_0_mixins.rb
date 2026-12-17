# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'

module Migration
  module V1_0_0

    # 0.31's :import section merged other project files into the project file. Mixins replace
    # it: the same files listed in :mixins ↳ :enabled merge the same way, later ones winning.
    module Mixins
      IMPORT = [:import].freeze
      MIXINS = [:mixins].freeze
      ENABLED = [:mixins, :enabled].freeze

      # What changes for the imported files themselves, said once before converting
      M3 = RuleKit.rule( 'M3' ) do |plan|
        next unless plan.present?( IMPORT ) && !Array( plan.value( IMPORT ) ).empty?

        each = plan.context&.follow ? 'Fold' : 'Migrate each imported file too, and fold'
        plan.notice( IMPORT, 'Imported files merge as mixins now',
                     reason: 'a mixin cannot list mixins of its own, and its list entries go ahead of the list it merges into',
                     action: "#{each} any :import inside one into :mixins ↳ :enabled here." )
      end

      # Converts :import to :mixins ↳ :enabled, keeping the files' order
      class ImportRule < Rule
        def apply(plan)
          RuleKit.where( plan, IMPORT, 'Conversion' ) do
            value = plan.value( IMPORT )
            next unless handles?( value )

            convert( plan, filepaths( value ) )
          end
        end

        private

        def convert(plan, files)
          return plan.remove( IMPORT, reason: 'it imports nothing' ) if files.empty?
          return conflict( plan ) if plan.present?( ENABLED ) || plan.indirect?( ENABLED )
          return plan.restructure( IMPORT, { enabled: files }, new_key: :mixins, reason: reason ) unless plan.present?( MIXINS )

          plan.add( ENABLED, files, reason: reason )
          plan.remove( IMPORT, reason: 'its files are listed in :mixins ↳ :enabled now' )
        end

        def conflict(plan)
          plan.unmigrated( IMPORT, ':import left as is', reason: ':mixins ↳ :enabled already exists',
                           action: 'Add the :import files to :mixins ↳ :enabled by hand, in order, then remove :import.' )
        end
      end

      # A list of project files
      class M1 < ImportRule
        ID = 'M1'

        def handles?(value) = value.is_a?( Array )

        def filepaths(value) = value.compact.map( &:to_s )

        def reason = ':import is replaced by mixins'
      end

      # A hash of names to project files. 0.31 used only the files, in order, and skipped a
      # name with no file, so the names have no meaning to keep.
      class M2 < ImportRule
        ID = 'M2'

        def handles?(value) = value.is_a?( Hash )

        def filepaths(value) = value.values.compact.map( &:to_s )

        def reason = ':import is replaced by mixins; its names were only labels'
      end

      RULES = [M3, M1, M2].freeze
    end
  end
end
