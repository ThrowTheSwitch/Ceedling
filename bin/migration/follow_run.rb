# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/errors'
require 'migration/file_graph'
require 'migration/output_planner'
require 'migration/report/event'
require 'migration/report/file_report'

module Migration

  # --follow: the files a configuration enables as mixins, migrated too.
  #
  # Every referenced file is migrated before anything is written, so a cycle stops the run
  # with nothing written. Each child is then written beside itself and the parent's
  # references point to the migrated children, except with --in-place (names do not
  # change) or --dry-run (nothing is written). A child that cannot be migrated or written
  # is SKIPPED, with an action item in the parent, and the rest carry on.
  class FollowRun
    Child = Struct.new( :reference, :report, :planner, :run, keyword_init: true )

    # `build` makes [FileRun, OutputPlanner] for a child's Options; `printer` prints a
    # finished child's events and summary
    def initialize(options:, target_version:, reporter:, build:, printer:, file_wrapper:)
      @options = options
      @file_wrapper = file_wrapper
      @target_version = target_version
      @reporter = reporter
      @build = build
      @printer = printer
    end

    # The child reports, after the children are written and `parent` relinked to them
    def call(parent, parent_run)
      parent.followed = true
      @fates = {}
      children = discover( parent )
      Cycles.check!( parent, children, @file_wrapper )
      write_all( parent, children )
      parent.references.concat( @fates.sort.map( &:last ) )
      relink( parent, parent_run, children )
      return children.map( &:report )
    end

    private

    # Every overwrite question is asked before any child is written
    def write_all(parent, children)
      permitted = children.map { |child| !child.report.failed? && permit( parent, child ) }
      children.zip( permitted ).each { |child, permit| finish( parent, child, permit ) }
    end

    def discover(parent)
      children = FileGraph.references( parent.migrated.data, base_dir( parent ), @file_wrapper ).filter_map { |reference| child( parent, reference ) }
      return children.uniq { |child| File.expand_path( child.report.input ) }
    end

    def child(parent, reference)
      return skipped( parent, reference, reference.problem ) unless reference.problem.nil?
      raise CycleError.new( "#{parent.input} enables itself as a mixin (#{reference.text})" ) if same?( reference.filepath, parent.input )

      options = child_options( reference )
      run, planner = @build.call( options )
      prepare( parent, Child.new( reference: reference, report: child_report( options, planner ), planner: planner, run: run ) )
    end

    def child_report(options, planner)
      report = FileReport.new( input: options.input, output: planner.output_path, target_version: @target_version, dry_run: options.dry_run )
      @reporter.heading( report )
      return report
    end

    # The parent's options, for a child's file and its default output
    def child_options(reference)
      options = @options.dup
      options.input = FileGraph.display( reference.filepath )
      options.output = options.from = nil
      return options
    end

    # A child that fails here stays in the list, so its log and summary are printed
    def prepare(parent, child)
      child.run.prepare( child.report )
      return child
    rescue Migration::Error => e
      fail_child( parent, child, e )
      return child
    end

    def permit(parent, child)
      child.planner.permit!
      return true
    rescue Migration::Error => e
      fail_child( parent, child, e )
      return false
    end

    def finish(parent, child, permitted)
      write( parent, child ) if permitted
      @printer.call( child.report )
    end

    def write(parent, child)
      child.run.finish( child.report, child.planner )
      @fates[child.reference.index] = [child.reference.text, fate( child.report )]
    rescue Migration::Error => e
      fail_child( parent, child, e )
    end

    def fate(report)
      return report.written ? "migrated ⏩️ #{report.output}" : 'migrated (dry run: not written)'
    end

    def relink(parent, parent_run, children)
      return if @options.in_place

      written = children.select { |child| child.report.written }
      return if written.empty?

      renames = written.map { |child| [child.reference, FileGraph.renamed( child.reference, child.report.output, base_dir( parent ) )] }
      parent_run.relink( parent, renames )
    end

    def base_dir(parent)
      return File.dirname( File.expand_path( parent.input ) )
    end

    def fail_child(parent, child, error)
      child.report.failure ||= error.message
      child.report.events << FollowEvents.error( error )
      skipped( parent, child.reference, error.message )
    end

    def skipped(parent, reference, why)
      @fates[reference.index] = [reference.text, "skipped (#{why})"]
      parent.events << FollowEvents.skipped( parent, reference, why )
      return nil
    end

    def same?(one, other)
      return File.expand_path( one ) == File.expand_path( other )
    end
  end

  # The events --follow adds to a parent's and a child's reports
  module FollowEvents
    def self.error(error)
      lines = error.line.nil? ? nil : [error.line, error.line]
      return Event.new( label: 'ERROR', changed: false, lines: lines, path: [], change: error.message, rule: 'follow', dropped: [], relocated: [] )
    end

    def self.skipped(parent, reference, why)
      return Event.new( label: 'SKIPPED', changed: false, lines: lines( parent, reference ), path: [:mixins, :enabled, reference.index],
                        change: "Mixin #{reference.text} not migrated", reason: why,
                        action: "Migrate #{reference.text} on its own with `ceedling migrate`, or update it by hand.",
                        rule: 'follow', dropped: [], relocated: [] )
    end

    # Original lines of a reference, or nil when the migration wrote it (from :import)
    def self.lines(parent, reference)
      entry = parent.migrated.entry( [:mixins, :enabled, reference.index] )
      origin = entry.nil? ? nil : parent.origins[entry.first_line]
      return origin.nil? ? nil : [origin, origin]
    end

    private_class_method :lines
  end

  # Cycles among a parent and the children it enables: a parent named by a child, or
  # children naming each other. Either fails the run before anything is written. Paths in
  # a child resolve from the parent's directory, where Ceedling runs.
  module Cycles
    def self.check!(parent, children, file_wrapper)
      edges = graph( parent, children, file_wrapper )
      edges.each_key { |node| visit( node, edges, [] ) }
    end

    def self.graph(parent, children, file_wrapper)
      root = File.expand_path( parent.input )
      nodes = [root] + children.map { |child| path( child ) }
      edges = children.to_h { |child| [path( child ), targets( child, File.dirname( root ), file_wrapper ) & nodes] }
      return edges.merge( root => nodes.drop( 1 ) )
    end

    def self.path(child)
      return File.expand_path( child.report.input )
    end

    def self.targets(child, base_dir, file_wrapper)
      return [] if child.report.migrated.nil?

      return FileGraph.references( child.report.migrated.data, base_dir, file_wrapper ).filter_map( &:filepath )
    end

    def self.visit(node, edges, chain)
      raise CycleError.new( "Mixins form a cycle: #{(chain + [node]).map { |path| File.basename( path ) }.join( ' ➡️ ' )}" ) if chain.include?( node )

      ( edges[node] || [] ).each { |next_node| visit( next_node, edges, chain + [node] ) }
    end

    private_class_method :graph, :path, :targets, :visit
  end
end
