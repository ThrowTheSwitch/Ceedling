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
require 'ceedling/tools/shell_quoting'

module Migration

  # Configuration changes Ceedling 1.2.3 made, and those on its way to the next release
  module V1_2_3
    Support = V1_2_0::Support

    # Each tool argument must close the quotes it opens since 1.2.3. A quoted string split
    # across entries, as `- -DMSG="a` then `- b"`, built the same command line joined.
    class SM_1 < Rule
      ID = 'SM-1'
      REASON = 'Ceedling refuses an argument that leaves a quote open since 1.2.3'

      def apply(plan)
        splits, unclosed = found( plan ).partition { |_path, span| span.last }
        unclosed.each { |path, span| unclosed( plan, path + [span.first] ) }
        return if splits.empty?

        plan.decide( question( plan, splits ) ) do |join|
          splits.each { |path, span| join ? joined( plan, path, span ) : left( plan, path, span ) }
        end
      end

      # Each open quote as [list path, [first, last]], last nil where nothing closes it
      def found(plan)
        return argument_lists( plan ).flat_map { |path| splits( plan.value( path ) ).map { |span| [path, span] } }
      end

      # Every tool's :arguments list: in :tools, :tools_<name> shortcuts, and command hooks
      def argument_lists(plan)
        roots = plan.value( [], {} ).keys.select { |key| key == :tools || key == :command_hooks || key.to_s.start_with?( 'tools_' ) }
        return roots.flat_map { |root| lists( plan.value( [root] ), [root] ) }
      end

      def lists(value, path)
        return [path] if path.last == :arguments && value.is_a?( Array )
        return value.flat_map { |key, child| lists( child, path + [key] ) } if value.is_a?( Hash )
        return value.each_with_index.flat_map { |child, index| lists( child, path + [index] ) } if value.is_a?( Array )

        return []
      end

      # [first, last] index of each run of string entries that opens a quote at its first
      # and closes it at its last, or [first, nil] where no later entry closes it
      def splits(list)
        spans = []
        index = 0
        while index < list.length
          last = open?( list[index] ) ? closing( list, index ) : nil
          spans << [index, last] if open?( list[index] )
          index = (last || index) + 1
        end
        return spans
      end

      def closing(list, first)
        (first + 1...list.length).each do |last|
          return nil unless list[last].is_a?( String )
          return last unless open?( list[first..last].join( ' ' ) )
        end
        return nil
      end

      def open?(entry)
        return entry.is_a?( String ) && !ShellQuoting.unclosed( entry, windows: false ).nil?
      end

      def joined(plan, path, span)
        first, last = span
        list = plan.value( path )
        plan.rewrite( path + [first], list[first..last].join( ' ' ), reason: "joined with #{last - first} entr#{last - first == 1 ? 'y' : 'ies'} after it; #{REASON}" )
        (first + 1..last).each { |index| plan.remove( path + [index], reason: "joined into #{KeyPath.render( path + [first] )}" ) }
      end

      def left(plan, path, span)
        first, last = span
        plan.warning( path + [first], "#{KeyPath.render( path + [first] )} opens a quote entry [#{last}] closes", reason: REASON,
                      action: "Join #{KeyPath.render( path )} entries [#{first}] through [#{last}] into one argument." )
      end

      def unclosed(plan, path)
        plan.warning( path, "#{KeyPath.render( path )} opens a quote no entry closes", reason: REASON,
                      action: "Close the quote in #{KeyPath.render( path )}." )
      end

      def question(plan, splits)
        return Interview::Confirm.new(
          id: 'tools.split_quotes', title: 'Join tool arguments that split a quoted string across entries?',
          context: splits.map { |path, span| "#{plan.locate( path + [span.first] )} through [#{span.last}]" } +
                   ['Since 1.2.3 each argument must close the quotes it opens. Joined, the entries build the ' \
                    'same command line as before.'],
          default: true, safe_default: false )
      end
    end

    # gcovr's :report_root defaults to :auto, the directory holding the project and every
    # source, and a root set explicitly must hold every source directory
    class SM_2 < Rule
      ID = 'SM-2'
      PATH = [:gcov, :gcovr, :report_root].freeze

      def apply(plan)
        return unless Support.plugin?( plan, 'gcov' )
        return explicit( plan ) if plan.present?( PATH ) || plan.indirect?( PATH )

        outside = Support.strings( plan, [:paths, :source] ).find { |_, entry| entry.sub( /\A[+-]:/, '' ).start_with?( '../', '/', '~' ) }
        return if outside.nil?

        plan.notice( outside.first, 'gcov reports now include sources outside the project',
                     reason: 'gcovr reports from the directory holding them all, which begins each report file name' )
      end

      def explicit(plan)
        return if plan.value( PATH ) == :auto

        plan.notice( PATH, "#{KeyPath.render( PATH )} #{plan.token( plan.value( PATH ) )} must hold every source directory",
                     reason: 'a root leaving one out stops the build since it defaults to :auto',
                     action: 'Remove :gcov ↳ :gcovr ↳ :report_root to let Ceedling choose, or make sure it holds every source directory.' )
      end
    end

    RULES = [SM_1, SM_2].freeze
  end
end
