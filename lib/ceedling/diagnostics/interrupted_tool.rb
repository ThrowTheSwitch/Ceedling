# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/diagnostics/toolchain_output'

# Tells a tool that judged its input from one that the machine or a license stopped first.
#
# A compiler killed for memory says nothing of the source, and the same compile can work a moment
# later. Its failure is no reason to compile the source some other way.
module InterruptedTool

  # `timeout` reports the command it ended by this code. A shell reports one that it can't run, or
  # that a signal ended, by one from 126 up.
  FIRST_ABNORMAL_EXIT = 124

  # What a tool reports when the machine or a signal stops it. A crash of its own isn't among them,
  # since the same source can bring that on again.
  MACHINE_FAILURE = /
    \b(?:
      (?:killed|terminated|hangup|interrupt|limit\sexceeded)\s(?:signal|\(program) |
      out\sof\s(?:memory|heap\sspace) | memory\sexhausted | cannot\sallocate\smemory | unable\sto\sexecute\scommand |
      no\sspace\sleft\son\sdevice | not\senough\sspace\son\sthe\sdisk | disk\squota\sexceeded |
      too\smany\sopen\sfiles | input\/output\serror | resource\stemporarily\sunavailable
    )\b
  /xi

  # The same, or a license refused, in a line that names no place in the source
  STOP = Regexp.union( MACHINE_FAILURE, /\blicen[sc]es?\b/i )

  FATAL = /\bfatal\serror\b/i

  # Whether a ShellException tells of such a stop. A tool that never started has no result, and one
  # that a signal ended has no exit code.
  #
  # An error at a line of the source is a verdict on it, whatever the exit code, since a script
  # around a compiler can give any. Only a fatal one can tell of the machine, as where a compiler
  # can't write its output.
  def self.by?(failure)
    result = failure.shell_result
    return true if result.empty? or result.fetch( :exit_code, 1 ).nil?

    output = result[:output].to_s.scrub
    error  = ToolchainOutput.first_error( output )
    return error.match?( MACHINE_FAILURE ) && error.match?( FATAL ) if error

    return result.fetch( :exit_code, 1 ) >= FIRST_ABNORMAL_EXIT || ToolchainOutput.unplaced_lines( output ).any? { |line| line.match?( STOP ) }
  end

end
