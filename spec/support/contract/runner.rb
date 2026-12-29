# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'json'
require 'yaml'
require 'open3'
require 'fileutils'
require 'contract/contract'
require 'contract/loader'
require 'contract/tree_writer'
require 'contract/oracle'
require 'contract/report'
require 'worker_environment'

module Contract

  # Builds one row with this checkout's own Ceedling and reports each build step.
  #
  # Each variant, a mode of one leg, gets a fresh workspace. The row's tree is written
  # there with a project file merged over a minimal one, and `bin/ceedling` runs in a
  # subprocess with `:which_ceedling` naming this checkout and the probe plugin enabled.
  # After each build step the runner reads the probe's record, builds the report, and asks
  # the oracle about the tree as it then stands.
  class Runner

    # One build step's report, the compiler's answers for the tree it built, and the
    # oracle's search order with the tree's headers, for comparing orders
    # `args` and `cwd` are the Ceedling arguments before the task, and the directory it ran
    # in relative to the project root, as the step gave them.
    Build = Struct.new( :task, :args, :cwd, :report, :compiler, :search_order, :test_include_paths, :headers, :output, :probe, keyword_init: true )

    # One variant's builds. `skipped` gives the reason a variant could not run here.
    Result = Struct.new( :variant, :builds, :seconds, :skipped, keyword_init: true )

    IMPLICIT_DECLARATION = '-Werror=implicit-function-declaration'.freeze

    # The system specs' coverage boot, which starts SimpleCov in a child process
    COVERAGE_BOOT = File.join( CHECKOUT, 'spec', 'support', 'system', 'simplecov_boot.rb' ).freeze

    # The project file every row starts from
    BASE_PROJECT = {
      project: {
        build_root:            'build',
        use_mocks:             true,
        use_backtrace:         :none,
        which_ceedling:        CHECKOUT
      },
      paths: {
        test:   ['test/**'],
        source: ['src/**']
      },
      cmock: {
        mock_prefix: 'mock_'
      }
    }.freeze

    def initialize(row)
      @row = row
    end

    def run(variant)
      started = now
      reason  = skip_reason( variant.leg )
      return Result.new( variant: variant, builds: [], seconds: 0.0, skipped: reason ) unless reason.nil?

      builds = []
      Dir.mktmpdir( 'contract-probe' ) do |probe_root|
        install_probe( probe_root )

        Workspace.create do |workspace|
          tree    = @row.tree.dup
          project = project_for( variant, workspace, probe_root )
          oracle  = Oracle.new( project: project_for( variant, workspace, probe_root, expanded: false ), cc: variant.leg.cc || Contract.cc )
          objects = {}

          TreeWriter.write( workspace, tree )
          File.write( File.join( workspace.app, 'project.yml' ), project_yaml( project ) )

          steps_for( variant ).each do |step|
            case step.kind
            when 'build'
              builds << build( step, workspace, probe_root, tree, project, oracle, objects, builds.size + 1 )
            when 'clobber'
              ceedling( 'clobber', workspace, File.join( probe_root, 'clobber.json' ) )
            else
              tree = TreeWriter.apply( tree, step )
              step.kind == 'write' ? TreeWriter.write( workspace, step.arg ) : TreeWriter.delete( workspace, step.arg )
            end
          end
        end
      end

      return Result.new( variant: variant, builds: builds, seconds: now - started, skipped: nil )
    end

    # The project configuration a variant builds with, before it is written as YAML
    #
    # The oracle takes it unexpanded, since it expands `%{app}`, `%{far}` and `%{tools}` for its own
    # scratch workspace.
    def project_for(variant, workspace, probe_root, expanded: true)
      project = merge( BASE_PROJECT, @row.project )
      project = merge( project, variant.leg.project )
      project = merge( project, { project: { use_test_preprocessor: variant.mode.to_sym } } )

      # GCC 13 warns about an implicit declaration and GCC 14 rejects it. The error makes a
      # row's outcome the same on every compiler, after any flags the row sets itself.
      compile = project.dig( :flags, :test, :compile )
      unless compile.is_a?( Hash )
        project = merge( project, { flags: { test: { compile: Array( compile ) + [IMPLICIT_DECLARATION] } } } )
      end

      # A console report plugin turns Unity's own output off, and the report counts tests
      # from that output, so every row keeps it
      plugins = project[:plugins] || {}
      project[:plugins] = plugins.merge(
        load_paths:               [probe_root] + Array( plugins[:load_paths] ),
        enabled:                  ['contract_probe'] + @row.plugins + variant.leg.plugins + Array( plugins[:enabled] ),
        display_raw_test_results: true
      )

      return expanded ? expand( project, workspace ) : project
    end

    # The variables each `bin/ceedling` run adds to this process's environment. A run that
    # measures the system tier loads the system specs' coverage boot in each child, so the
    # rows count as system coverage, and keeps any options Ruby already has. RUBYOPT has
    # no quoting, so a boot path holding whitespace is refused here, by name. In a parallel
    # worker, the variables that mark it as one are unset, and Bundler's are put back.
    def child_env(record, env = ENV, boot = COVERAGE_BOOT)
      worker = WorkerEnvironment.removals( env ).merge( WorkerEnvironment.originals( env ) )
      vars   = { 'CONTRACT_PROBE_OUT' => record, 'CEEDLING_DECORATORS' => '0' }.merge( worker )
      return vars unless env['CEEDLING_TEST_COVERAGE'] == 'system'

      if boot.match?( /\s/ )
        raise "Contract rows cannot measure coverage from '#{boot}', since its path holds a space " \
              "and RUBYOPT cannot quote one. Run them from a checkout whose path has no spaces."
      end

      options = [worker.fetch( 'RUBYOPT', env['RUBYOPT'] ), "-r#{boot}"].reject { |option| option.to_s.empty? }
      return vars.merge( 'RUBYOPT' => options.join( ' ' ), 'CEEDLING_TEST_COVERAGE_ROOT' => CHECKOUT )
    end

    private

    def now
      return Process.clock_gettime( Process::CLOCK_MONOTONIC )
    end

    def skip_reason(leg)
      missing = leg.requires.reject { |tool| Contract.tool?( tool ) }
      missing << leg.cc if leg.cc && !Contract.tool?( leg.cc )
      return nil if missing.empty?

      return "leg #{leg.name} needs #{missing.uniq.join( ', ' )}, which this machine lacks"
    end

    def steps_for(variant)
      return variant.leg.steps || @row.steps
    end

    def install_probe(probe_root)
      lib = File.join( probe_root, 'contract_probe', 'lib' )
      FileUtils.mkdir_p( lib )
      FileUtils.cp( PROBE_FILE, File.join( lib, 'contract_probe.rb' ) )
    end

    def build(step, workspace, probe_root, tree, project, oracle, objects, ordinal)
      record = File.join( probe_root, "build-#{ordinal}.json" )
      args   = step.arguments.map { |arg| workspace.expand( arg ) }
      output, status = ceedling( step.arg, workspace, record, args: args, cwd: step.cwd )
      probe = File.file?( record ) ? JSON.parse( File.read( record ) ) : nil

      report = Report.build(
        probe:       probe,
        output:      output,
        status:      status,
        workspace:   workspace,
        tree:        tree,
        mock_prefix: project.dig( :cmock, :mock_prefix ).to_s,
        objects:     objects,
        build_root:  project.dig( :project, :build_root ).to_s,
        work:        step.cwd.nil? ? nil : workspace.locate( step.cwd ),
        listing:     step.listing?,
        messages:    step.messages?,
        results:     step.results?,
        directories: step.directories
      )

      return Build.new(
        task:         step.arg,
        args:         step.arguments,
        cwd:          step.cwd,
        report:       report,
        compiler:     oracle.resolve( tree, cwd: step.cwd ),
        search_order: oracle.order( tree, cwd: step.cwd ),
        test_include_paths: oracle.test_include_paths( tree ),
        headers:      oracle.headers( tree ),
        output:       output,
        probe:        probe
      )
    end

    # Runs bin/ceedling with `args` before the task, in the project root or in `cwd`, a
    # directory named from it. Decorations are off, so every platform logs the same text.
    def ceedling(task, workspace, record, args: [], cwd: nil)
      FileUtils.rm_f( record )
      command = [RbConfig.ruby, File.join( CHECKOUT, 'bin', 'ceedling' ), *args, task]
      dir     = cwd.nil? ? workspace.app : workspace.locate( cwd )
      out, err, status = Open3.capture3( child_env( record ), *command, chdir: dir )
      return (out + err).encode( 'UTF-8', invalid: :replace, undef: :replace ), status.exitstatus
    end

    # Hashes merge key by key. Any other value, a list included, replaces the one before.
    def merge(base, over)
      return base.merge( over ) do |_key, old, new|
        old.is_a?( Hash ) && new.is_a?( Hash ) ? merge( old, new ) : new
      end
    end

    def expand(value, workspace)
      case value
      when Hash   then value.to_h { |key, item| [key, expand( item, workspace )] }
      when Array  then value.map { |item| expand( item, workspace ) }
      when String then workspace.expand( value )
      else value
      end
    end

    # Psych writes Symbol keys and values in the `:key:` form a project file uses
    def project_yaml(project)
      return YAML.dump( project )
    end

  end

end
