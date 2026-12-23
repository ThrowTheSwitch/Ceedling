# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'rbconfig'

# The contract harness's own constants say where rows live and where their timings go
$LOAD_PATH.unshift( File.expand_path( '../../spec/support', __dir__ ) )
require 'contract/contract'
require 'contract/shard'
require 'worker_environment'

# Runs the slow spec suites in several processes at once, called workers, and merges what
# they report. Dev tooling: the gem leaves tools/ out, and the serial Rake tasks beside
# these need none of it.
module ParallelSpecs

  ROOT = File.expand_path( '../..', __dir__ ).freeze

  # Joins the arguments every worker's RSpec takes. parallel_tests puts each worker's
  # number in place of `$TEST_ENV_NUMBER`.
  def self.rspec_options(format, work_dir)
    return ['--format', format, '--format', 'json', '--out', "#{work_dir}/worker-$TEST_ENV_NUMBER.json"]
  end

  # The system specs, divided by file.
  #
  # Each example changes its process's working directory and environment, so no two can
  # share a process. Nearly all can share a machine.
  class SystemSuite

    # Spec files that cannot share the machine, each with its reason. They run one at a
    # time once the workers finish.
    SERIAL = {
      'spec/system/build_record_spec.rb' => "writes build_info.yml and GIT_COMMIT_SHA in the root that every worker's Ceedling reads"
    }.freeze

    # Names one part of the files, such as `1/2`, for a CI leg that spreads them over
    # several machines
    PART_ENV = 'CEEDLING_SYSTEM_SPECS_PART'.freeze

    RUNTIME_LOGGER = 'ParallelTests::RSpec::RuntimeLogger'.freeze

    # The part's number and the count of parts, or nil to run every file
    def self.part(env = ENV)
      value = env[PART_ENV].to_s
      return nil if value.empty?

      number, count = value.match( %r{\A(\d+)/(\d+)\z} )&.captures&.map { |text| Integer( text, 10 ) }
      return [number, count] if number&.between?( 1, count )

      raise ArgumentError, "#{PART_ENV} must name one part of several, such as 1/2, not '#{value}'"
    end

    def initialize(root: ROOT, platform: Contract.platform, serial_files: SERIAL.keys, part: self.class.part)
      @root     = root
      @platform = platform
      @alone    = serial_files
      @part     = part
    end

    def name
      return 'system'
    end

    # What must run exactly once: every spec file, or this part's
    def units
      files = Dir.glob( 'spec/system/**/*_spec.rb', base: @root )
      return files if @part.nil?

      number, count = @part
      times         = recorded
      average       = times.empty? ? 1 : times.values.sum / times.size
      mine          = Contract::Shard.deal( files, count ) { |file| times.fetch( file, average ) }[number - 1]
      raise ArgumentError, "part #{number}/#{count} of the system specs holds no files" if mine.empty?

      return mine
    end

    # Those of the files here that cannot share the machine
    def serial_files
      return @alone & units
    end

    # The spec file an example came from. Its `file_path` would name a shared example's
    # own file, where its ID always names the file that ran it.
    def unit(example)
      return example['id'][%r{\A(?:\./)?([^\[]+)}, 1]
    end

    def env
      return {}
    end

    # How many workers can start when `count` are asked for. Each needs a file of its own.
    def workers(count)
      return [count, (units - serial_files).size].min
    end

    def command(workers, format, work_dir)
      options = ParallelSpecs.rspec_options( format, work_dir ) + ['--format', RUNTIME_LOGGER, '--out', "#{work_dir}/runtimes.log"]
      return [
        'bundle', 'exec', 'parallel_rspec', '-n', workers.to_s, '--first-is-1', '--serialize-stdout', '--combine-stderr',
        *grouping, '-o', options.join( ' ' ), '--', *(units - serial_files)
      ]
    end

    # Nothing outside the worker directory holds an earlier run's times
    def prepare; end

    # Each file's seconds, from the log the workers share
    def seconds(work_dir)
      return ParallelSpecs.read_seconds( File.join( work_dir, 'runtimes.log' ), RUNTIME )
    end

    private

    # One file and its seconds, as the logger writes them
    RUNTIME = /\A(.+):([\d.]+(?:e-\d+)?)\z/
    private_constant :RUNTIME

    def runtime_log
      return "tools/parallel_specs/runtimes/#{@platform}.log"
    end

    # Each file's seconds from an earlier CI run on this platform
    def recorded
      return ParallelSpecs.read_seconds( File.join( @root, runtime_log ), RUNTIME )
    end

    # Files are dealt out by the times an earlier CI run recorded on this platform, or by
    # size where none are. A file the log does not name counts as average.
    def grouping
      return ['--group-by', 'filesize'] unless File.file?( File.join( @root, runtime_log ) )

      return ['--group-by', 'runtime', '--runtime-log', runtime_log, '--allowed-missing', '100']
    end

  end

  # The contract rows, all in one spec file, which picks each worker's rows itself. The
  # harness's own specs need no splitting and run after the rows.
  class ContractSuite

    ROWS_SPEC = 'spec/contract/contract_rows_spec.rb'.freeze

    def initialize(root: ROOT, platform: Contract.platform, out_dir: Contract.out_dir)
      @root     = root
      @platform = platform
      @out_dir  = out_dir
    end

    def name
      return 'contract'
    end

    # What must run exactly once: every row, and every spec file of the harness
    def units
      return Dir.glob( 'spec/contract/rows/*.yml', base: @root ).map { |path| File.basename( path, '.yml' ) } + serial_files
    end

    # The row an example checks, or else the spec file it came from
    def unit(example)
      return example['full_description'][/\AContract rows (\S+)/, 1] || example['id'][%r{\A(?:\./)?([^\[]+)}, 1]
    end

    def serial_files
      return Dir.glob( 'spec/contract/**/*_spec.rb', base: @root ) - [ROWS_SPEC]
    end

    # Each worker takes its own rows, and gives Ceedling the Bundler this process has: none,
    # unless the parallel run itself started under `bundle exec`
    def env(current = ENV)
      split = { Contract::Shard::SPLIT_ENV => '1' }
      return split if current['RUBYOPT'].to_s.include?( 'bundler/setup' )

      return split.merge( WorkerEnvironment::OUTSIDE_BUNDLER => '1' )
    end

    # Every worker asked for starts, even one left with no rows
    def workers(count)
      return count
    end

    def command(workers, format, work_dir)
      rspec = ['bundle', 'exec', 'rspec', *ParallelSpecs.rspec_options( format, work_dir ), ROWS_SPEC]
      return [
        'bundle', 'exec', 'parallel_test', '-n', workers.to_s, '--first-is-1', '--serialize-stdout', '--combine-stderr',
        '-e', rspec.join( ' ' )
      ]
    end

    # An earlier run with more workers would leave timings this run never replaces
    def prepare
      timings.each { |path| File.delete( path ) }
    end

    # Each row's seconds. The workers' timings files are joined into the one file a serial
    # run writes.
    def seconds(_work_dir)
      all = timings.map { |path| ParallelSpecs.read_seconds( path, /\A(\S+)\s+([\d.]+)s\z/ ) }.reduce( {}, :merge )
      all.delete( 'total' )
      return all if all.empty?

      File.write( File.join( @out_dir, "timings-#{@platform}.txt" ), Contract::Shard.timings_text( all.sort.to_h ) )
      return all
    end

    private

    def timings
      return Dir.glob( "timings-#{@platform}-*.txt", base: @out_dir ).map { |name| File.join( @out_dir, name ) }
    end

  end

  # Names and seconds from a file with one of each per line, as `pattern` captures them.
  # A run that broke off early leaves no file.
  def self.read_seconds(path, pattern)
    return {} unless File.file?( path )

    lines = File.read( path, encoding: 'UTF-8' ).lines.map { |line| pattern.match( line.chomp ) }
    return lines.compact.to_h { |match| [match[1], Float( match[2] )] }
  end

end
