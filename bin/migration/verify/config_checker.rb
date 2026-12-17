# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'open3'
require 'rbconfig'

module Migration

  # What `ceedling check` made of the migrated file:
  #  - status:   :passed, :problems, or :not_run
  #  - problems: [label, message] pairs, label 'ERROR' or 'WARNING' as check printed them
  #  - command:  the command line run, for --debug
  #  - ruby_replacement: whether --ruby-replacement was passed
  CheckResult = Struct.new( :status, :problems, :command, :ruby_replacement, :reason, keyword_init: true ) do
    def passed?
      return status == :passed
    end
  end

  # Runs `ceedling check --skip-tool-checks` on a migrated file in a child process, from the
  # input's directory so relative paths and mixins resolve as they will for the user. Tool
  # executables are never looked for: the file is judged, not this machine.
  #
  # A check never stops a migration. Its problems become events and lower the confidence.
  class ConfigChecker
    FINDING = /\A(ERROR|WARNING|EXCEPTION):\s*(.+)\z/

    # `launcher` is the command that starts this Ceedling, as an Array
    def initialize(launcher:, runner: Open3.method( :capture2e ))
      @launcher = launcher
      @runner = runner
    end

    def self.launcher(ceedling_root)
      return [RbConfig.ruby, File.join( ceedling_root, 'bin', 'ceedling' )]
    end

    # `ruby_replacement` when the file still holds `#{…}`, which check would otherwise reject
    def check(filepath, ruby_replacement:)
      command = @launcher + ['check', '--skip-tool-checks', '--project', File.basename( filepath )]
      command << '--ruby-replacement' if ruby_replacement
      output, status = @runner.call( { 'CEEDLING_DECORATORS' => '0' }, *command, chdir: File.dirname( File.expand_path( filepath ) ) )
      return result( output, status.success?, command, ruby_replacement )
    rescue SystemCallError => e
      return CheckResult.new( status: :not_run, problems: [], command: command, ruby_replacement: ruby_replacement, reason: e.message )
    end

    private

    def result(output, success, command, ruby_replacement)
      problems = findings( output )
      status = success && problems.none? { |label, _message| label == 'ERROR' } ? :passed : :problems
      problems = [['ERROR', 'it failed without saying why']] if status == :problems && problems.empty?
      return CheckResult.new( status: status, problems: problems, command: command, ruby_replacement: ruby_replacement )
    end

    # [label, message] for each problem printed. The closing EXCEPTION line only repeats
    # that validation failed, so it counts only when nothing more specific was printed.
    def findings(output)
      found = output.to_s.each_line.filter_map { |line| line.strip.match( FINDING )&.captures }
      specific = found.reject { |label, _message| label == 'EXCEPTION' }
      return specific unless specific.empty?

      return found.map { |_label, message| ['ERROR', message] }
    end
  end
end
