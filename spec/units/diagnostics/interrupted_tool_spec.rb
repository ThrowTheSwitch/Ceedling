# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/exceptions'
require 'ceedling/diagnostics/interrupted_tool'

describe InterruptedTool do
  def interrupted?(**result)
    return described_class.by?( ShellException.new( shell_result: { output: '', exit_code: 1, **result }, name: 'compiler' ) )
  end

  # A signal leaves no exit code, and a shell in between gives 128 and the signal's number
  it 'knows a compiler that a signal ended, or that no shell could run' do
    [nil, 124, 126, 127, 137, 139, 3_221_225_477].each { |code| expect( interrupted?( exit_code: code ) ).to be true }
    [1, 2, 4, 70, 123].each { |code| expect( interrupted?( exit_code: code ) ).to be false }
  end

  # A script around a compiler can give any failure an exit code of its own
  it 'takes a reported error in the source for the verdict, whatever the exit code' do
    [124, 126, 255].each { |code| expect( interrupted?( exit_code: code, output: 'src/a.h:3:8: error: redefinition of struct a' ) ).to be false }
    expect( interrupted?( exit_code: nil, output: 'src/a.h:3:8: error: redefinition of struct a' ) ).to be true
    expect( interrupted?( exit_code: 255, output: "\e[01m\e[Ksrc/a.h:3:8:\e[m\e[K \e[01;31m\e[Kerror: \e[m\e[Kredefinition" ) ).to be false
  end

  it 'knows a compiler that never started, which has no result' do
    expect( described_class.by?( ShellException.new( name: 'compiler', message: 'No such file or directory' ) ) ).to be true
  end

  # As a double of a result can be
  it 'takes a result with no exit code at all for an ordinary failure' do
    expect( described_class.by?( ShellException.new( shell_result: { output: 'a.c:1:1: error: x' }, name: 'compiler' ) ) ).to be false
  end

  it 'takes a result with no exit code for an ordinary failure where no line reports an error either' do
    expect( described_class.by?( ShellException.new( shell_result: { output: 'odd words' }, name: 'compiler' ) ) ).to be false
  end

  # The compiler stops there, but only for want of a file that the source names
  it 'takes a fatal error for a verdict on the source where it tells nothing of the machine' do
    expect( interrupted?( output: 'src/a.h:3:10: fatal error: b.h: No such file or directory' ) ).to be false
  end

  [
    'gcc: fatal error: Killed signal terminated program cc1',
    'gcc: fatal error: Terminated signal terminated program cc1',
    'gcc: fatal error: File size limit exceeded signal terminated program as',
    'gcc: internal compiler error: Killed (program cc1)',
    'cc1: out of memory allocating 65536 bytes after a total of 1 bytes',
    'src/a.c:9:1: fatal error: error writing to /tmp/ccx.s: No space left on device',
    'clang: error: unable to execute command: Killed',
    "In file included from a.c:1:\nvirtual memory exhausted: Cannot allocate memory\n",
    "a.c\r\nfatal error C1085: Cannot write compiler generated file: 'a.obj': There is not enough space on the disk.\r\n",
    'Fatal error[LMS001]: License check failed. Use the IAR License Manager to resolve the problem.',
    "error: A9555E: Failed to check out a licence.\n",
    "No licenses available for feature compiler\n",
    'src/a.c(3): fatal error C1060: compiler is out of heap space'
  ].each do |output|
    it("knows it from #{output.lines.last.strip.inspect}") { expect( interrupted?( output: output ) ).to be true }
  end

  [
    'src/a.h:3:8: error: redefinition of struct a',
    # Text of the source, which a compiler echoes
    "src/a.h:3:8: error: expected ';'\n    3 | // LICENSE: see the file\n",
    "src/a.h:3:8: error: expected ';'\n    3 | int x; // no space left on device\n",
    # A header can say anything in a message of its own
    "src/a.h:1:2: warning: #warning out of memory [-Wcpp]\nsrc/a.h:3:8: error: redefinition of struct a",
    "src/a.h:1:9: note: '#pragma message: input/output error'\ncc1: all warnings being treated as errors",
    'src/a.h:1:2: error: out of memory',
    # A path is no message
    "In file included from src/license/a.h:1:\n                 from a.c:1:\nsrc/b.h:3: odd words",
    # The same source brings this on again
    'gcc: internal compiler error: Segmentation fault signal terminated program cc1',
    '', nil
  ].each do |output|
    it("takes #{output.inspect} for a verdict on the source") { expect( interrupted?( output: output.to_s ) ).to be false }
  end
end
