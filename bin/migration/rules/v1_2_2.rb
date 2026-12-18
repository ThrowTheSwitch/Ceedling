# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'migration/rules/rule_kit'
require 'migration/rules/v1_2_0_support'
require 'migration/document/key_path'
require 'ceedling/interview/interview'

module Migration

  # Configuration changes Ceedling 1.2.2 made, chiefly to how paths are read
  module V1_2_2
    Support = V1_2_0::Support

    # A build root that is empty, the project directory, or above it is refused since
    # 1.2.2: `clobber` empties its test and release trees. Judged from the text, as an
    # absolute path cannot be compared with a project whose place is unknown here.
    class S122_1 < Rule
      ID = 'S122-1'
      PATH = [:project, :build_root].freeze
      PROBLEM = 'Name a directory of its own below the project, such as build.'

      def self.refused?(root)
        segments = root.to_s.strip.tr( '\\', '/' ).split( '/' ).reject { |segment| segment.empty? || segment == '.' }
        return segments.all?( '..' )
      end

      def apply(plan)
        RuleKit.where( plan, PATH, 'Value change' ) do
          root = plan.value( PATH )
          next unless S122_1.refused?( root )

          plan.decide( question( plan ) ) { |choice| chosen( plan, choice, root ) }
        end
      end

      def chosen(plan, choice, root)
        return set( plan, 'build' ) if choice == 'build'
        return plan.decide( directory ) { |dir| set( plan, dir ) } if choice == 'other'

        plan.warning( PATH, "#{KeyPath.render( PATH )} #{plan.token( root.to_s )} left as is", reason: 'Ceedling refuses it since 1.2.2',
                      action: "Set :project ↳ :build_root to a directory below the project. #{PROBLEM}" )
      end

      def set(plan, dir)
        plan.rewrite( PATH, dir, reason: 'a build root holding the project is refused, since clobber would empty it' )
      end

      def question(plan)
        return Interview::Choice.new(
          id: 'project.build_root', title: 'The build root holds the project. Change :project ↳ :build_root?',
          context: [plan.locate( PATH ),
                    'Since 1.2.2 Ceedling refuses a build root that is empty, the project directory, or above it, ' \
                    'because `clobber` empties the build root\'s test and release trees.'],
          options: [['build', "Use 'build'"], ['other', 'Enter another directory'], ['leave', 'Leave as is (refused)']],
          default: 'build', safe_default: 'leave' )
      end

      def directory
        return Interview::TextInput.new(
          id: 'project.build_root.path', title: 'Build root directory', default: 'build', safe_default: 'build',
          validator: ->(text) { S122_1.refused?( text ) ? PROBLEM : nil } )
      end
    end

    # :paths and :files entries adding a directory inside the build root are warned of, and
    # never collect the directories Ceedling creates there
    S122_2_BUILD_ROOT = RuleKit.rule( 'S122-2.build_root' ) do |plan|
      root = plan.value( [:project, :build_root] ).to_s.strip.delete_prefix( './' ).chomp( '/' )
      next if S122_1.refused?( root ) || root.start_with?( '/' )

      [:paths, :files].flat_map { |section| Support.strings( plan, [section] ) }.each do |path, entry|
        dir = entry.delete_prefix( '+:' ).delete_prefix( './' )
        next if entry.start_with?( '-:' ) || !(dir == root || dir.start_with?( "#{root}/" ))

        plan.notice( path, "#{KeyPath.render( path )} #{plan.token( entry )} lies in the build root",
                     reason: 'Ceedling warns of it and leaves out the directories it creates there' )
      end
    end

    S122_2_SUBTRACTIVE = RuleKit.rule( 'S122-2.subtractive' ) do |plan|
      Support.strings( plan, [:paths] ).each do |path, entry|
        next unless entry.start_with?( '-:' )

        plan.notice( path, "#{KeyPath.render( path )} #{plan.token( entry )} removes the directories below it too",
                     reason: 'since 1.2.2; an entry naming one of them more closely keeps it' )
      end
    end

    # A leading ~ names the home directory since 1.2.2, not a directory called ~
    S122_2_HOME = RuleKit.rule( 'S122-2.home' ) do |plan|
      Support.strings( plan, [] ).each do |path, text|
        next unless text.sub( /\A[+-]:/, '' ).start_with?( '~' ) && V1_2_2.path_setting?( path )

        plan.notice( path, "#{KeyPath.render( path )} #{plan.token( text )} starts with ~", reason: 'it names your home directory since 1.2.2' )
      end
    end

    S122_2_LIBRARIES = RuleKit.rule( 'S122-2.libraries' ) do |plan|
      path = [:paths, :libraries]
      next unless plan.present?( path )

      plan.notice( path, "#{KeyPath.render( path )} gives -L the directories its entries collect",
                   reason: 'since 1.2.2, not the entries as written, so globs and -: entries apply' )
    end

    S122_2_RELEASE_OUTPUT = RuleKit.rule( 'S122-2.release_output' ) do |plan|
      path = [:release_build, :output]
      output = plan.value( path )
      next unless output.is_a?( String ) && (output.start_with?( '/', '\\', '~' ) || output.match?( /\A[A-Za-z]:/ ))

      plan.notice( path, "#{KeyPath.render( path )} #{plan.token( output )} is the release itself",
                   reason: 'since 1.2.2 an absolute :output names the release, with its map file beside it' )
    end

    # The settings 1.2.2 reads as paths
    def self.path_setting?(path)
      return true if [:paths, :files, :mixins, :dependencies].include?( path.first )

      key = path.reverse.find { |segment| segment.is_a?( Symbol ) }.to_s
      return key.end_with?( '_path', '_paths', 'build_root' ) || key == 'executable'
    end

    RULES = [S122_1, S122_2_BUILD_ROOT, S122_2_SUBTRACTIVE, S122_2_HOME, S122_2_LIBRARIES, S122_2_RELEASE_OUTPUT].freeze
  end
end
