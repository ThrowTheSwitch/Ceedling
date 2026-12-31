# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'migration/rules/v1_0_0_plugins_lists'
require 'ceedling/interview/interview'

module Migration
  module V1_0_0
    module Plugins
      DEPENDENCIES = :dependencies

      # K12: 0.31's dependencies plugin listed :libraries with *_path keys. 1.0.0 lists :deps,
      # each with its paths under :paths. 0.31 found artifacts under the source path unless
      # told otherwise, and 1.0.0 under the build path, so a dependency with a build path of
      # its own names its artifact path.
      class K12 < Rule
        ID = 'K12'
        PATH = [DEPENDENCIES, :libraries].freeze
        PATH_KEYS = %i[source_path build_path artifact_path].freeze

        def apply(plan)
          libraries = plan.value( PATH )
          return unless libraries.is_a?( Array )
          return conflict( plan ) if plan.present?( [DEPENDENCIES, :deps] )

          RuleKit.where( plan, PATH, 'Restructure' ) do
            plan.restructure( PATH, libraries.map { |library| converted( library ) }, new_key: :deps,
                              reason: 'dependencies are listed in :deps, with their paths under :paths' )
          end
        end

        private

        def converted(library)
          return library unless library.is_a?( Hash )

          paths = paths( library )
          rest = library.reject { |key, _value| PATH_KEYS.include?( key ) }
          return rest if paths.empty?

          return rest.slice( :name ).merge( { paths: paths } ).merge( rest.except( :name ) )
        end

        def paths(library)
          source, build, artifact = library.values_at( *PATH_KEYS )
          artifact ||= source unless build.nil?
          return { source: source, build: build, artifact: artifact }.compact
        end

        def conflict(plan)
          plan.unmigrated( PATH, ':dependencies ↳ :libraries and :dependencies ↳ :deps both present', reason: 'Ceedling reads only :deps',
                           action: 'Move each :libraries entry into :deps by hand, its *_path keys under :paths.' )
        end
      end

      # K12: the subprojects plugin is gone. The dependencies plugin's :build_lib step builds
      # a library from sources the same way, given a little more to go on.
      class K12Subprojects < Rule
        ID = 'K12.subprojects'
        PATH = [:subprojects].freeze

        def apply(plan)
          return unless plan.present?( PATH )
          return conflict( plan ) if plan.present?( [DEPENDENCIES] )

          plan.decide( question( plan ) ) { |convert| convert ? converted( plan ) : left( plan ) }
        end

        private

        def question(plan)
          return Interview::Confirm.new(
            id: 'plugins.subprojects', title: 'Convert :subprojects to the dependencies plugin?',
            context: [plan.locate( PATH ),
                      'The subprojects plugin was replaced by dependencies. Each subproject can become a ' \
                      'dependency built by its :build_lib step; check the library name it is given.'],
            default: true, safe_default: false )
        end

        def converted(plan)
          deps = Array( plan.value( PATH + [:paths] ) ).grep( Hash ).map { |subproject| dependency( subproject ) }
          plan.restructure( PATH, { deps: deps }, new_key: DEPENDENCIES, reason: 'the subprojects plugin was replaced by dependencies' )
          enable( plan )
          plan.notice( [DEPENDENCIES], 'Check each converted dependency', reason: 'subprojects named no library file, and :build_lib builds from one source path',
                       action: 'Check each :deps entry’s :static_libraries name and :paths ↳ :source, and remove any :subprojects_* tools.' )
        end

        def dependency(subproject)
          sources = Array( subproject[:source] )
          root = subproject[:build_root]
          dependency = { name: subproject[:name], paths: { source: sources.first, build: root, artifact: root }.compact,
                         fetch: { method: :none }, build: [:build_lib],
                         artifacts: { static_libraries: ["#{subproject[:name]}.a"] } }
          dependency[:include] = subproject[:include] unless subproject[:include].nil?
          dependency[:defines] = subproject[:defines] unless subproject[:defines].nil?
          return dependency
        end

        def enable(plan)
          on = Plugins.enabled( plan ).include?( DEPENDENCIES.to_s )
          Lists.edit( plan, Plugins::ENABLED, reason: 'the subprojects plugin was replaced by dependencies', label: 'RENAMED' ) do |name|
            next nil unless name.to_s == 'subprojects'

            on ? Lists::REMOVE : DEPENDENCIES.to_s
          end
        end

        def left(plan)
          plan.warning( PATH, ':subprojects left as is', reason: 'the subprojects plugin was replaced by dependencies',
                        action: 'Convert :subprojects to :dependencies ↳ :deps, and enable dependencies in place of subprojects.' )
        end

        def conflict(plan)
          plan.unmigrated( PATH, ':subprojects left as is', reason: ':dependencies already exists',
                           action: 'Add each subproject to :dependencies ↳ :deps by hand, then remove :subprojects.' )
        end
      end
    end
  end
end
