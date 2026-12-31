# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'etc'
require 'fileutils'
require 'json'
require_relative 'suites'
require_relative 'report'
require_relative 'page'

module ParallelSpecs

  # Runs one suite: its workers together, then the files that must run alone, then the
  # report. It keeps working when a worker fails, so one failure never hides another's
  # results.
  class Launcher

    # The worker count, unless a caller names another. One worker per processor: the
    # specs wait on Ceedling and the compiler, which keep a processor busy each.
    WORKERS_ENV = 'CEEDLING_SPEC_PROCESSES'

    def self.workers(env = ENV, processors: Etc.nprocessors)
      value = env[WORKERS_ENV].to_s
      return processors if value.strip.empty?

      count = Integer( value, 10, exception: false )
      raise ArgumentError, "#{WORKERS_ENV} must be a whole number of 1 or more, not '#{value}'" if count.nil? || count < 1

      return count
    end

    # `root` is the checkout to run in, whose earlier worker results are deleted.
    # `results_dir` receives the merged results, named as a serial run names them, and
    # `summary` is the file that GitHub shows on the run's page. Either may be nil or empty.
    def initialize(suite, workers:, format:, root:, results_dir: nil, summary: nil, shell: Kernel, out: $stdout)
      @suite       = suite
      @workers     = suite.workers( workers )
      @format      = format
      @root        = root
      @results_dir = results_dir unless results_dir.to_s.empty?
      @summary     = summary unless summary.to_s.empty?
      @shell       = shell
      @out         = out
    end

    # Whether every example passed and every unit ran once
    def run
      prepare
      started = now
      clean   = [parallel, serial].all?
      report  = Report.new(
        @suite, workers: worker_results, seconds: @suite.seconds( full( work_dir ) ), wall: now - started, clean_exit: clean
      )

      publish( report )
      return report.pass?
    end

    # The workers' own output, relative to the root, as the commands name it
    def work_dir
      return "tmp/parallel_specs/#{@suite.name}"
    end

    private

    def now
      return Process.clock_gettime( Process::CLOCK_MONOTONIC )
    end

    def full(path)
      return File.expand_path( path, @root )
    end

    # Results left by an earlier run would stand in for a worker that dies in this one
    def prepare
      FileUtils.rm_rf( full( work_dir ) )
      FileUtils.mkdir_p( full( work_dir ) )
      @suite.prepare
    end

    # With no files to share, parallel_tests would run every spec it can find
    def parallel
      return true if @workers.zero?

      return execute( @suite.env, @suite.command( @workers, @format, work_dir ) )
    end

    def serial
      files = @suite.serial_files
      return true if files.empty?

      return execute( {}, ['bundle', 'exec', 'rspec', '--format', @format, '--format', 'json', '--out', "#{work_dir}/serial.json", *files] )
    end

    def execute(env, command)
      return @shell.system( env, *command, chdir: @root )
    end

    # Every worker that should have reported, whether or not it did
    def worker_results
      names = (1..@workers).map { |number| ["worker #{number}", "worker-#{number}.json"] }
      names << ['serial', 'serial.json'] unless @suite.serial_files.empty?
      return names.to_h { |name, file| [name, read( full( File.join( work_dir, file ) ) )] }
    end

    # A worker killed while writing leaves an empty or broken file
    def read(path)
      return nil unless File.file?( path )

      return JSON.parse( File.read( path, encoding: 'UTF-8' ) )
    rescue JSON::ParserError
      return nil
    end

    def publish(report)
      show( Page.render( report ) )
      write( '.json', JSON.pretty_generate( report.merged ) )
      write( '-parallel.json', JSON.pretty_generate( report.metrics ) )
      runtimes = File.join( full( work_dir ), 'runtimes.log' )
      write( '-runtimes.log', File.read( runtimes ) ) if File.file?( runtimes )
    end

    # Flushed at once, or a piped stdout would hold it back past Rake's own error
    def show(markdown)
      @out.puts( '', markdown )
      @out.flush
      File.write( @summary, "#{markdown}\n", mode: 'a' ) unless @summary.nil?
    end

    # Writes one of the suite's results files, where CI collects them or beside the workers'
    def write(ending, text)
      results = full( @results_dir || work_dir )
      FileUtils.mkdir_p( results )
      File.write( File.join( results, "#{@suite.name}#{ending}" ), text )
    end

  end

end
