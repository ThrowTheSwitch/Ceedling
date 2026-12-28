# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/generators/generator_helper'

# Minimal Unity test-statistics footer that satisfies PATTERNS::TEST_STDOUT_STATISTICS.
VALID_STATS_OUTPUT = "\n---------\n2 Tests 0 Failures 0 Ignored\nOK\n"

describe GeneratorHelper do

  before(:each) do
    @loginator = double('loginator').as_null_object

    @helper = described_class.new({ :loginator => @loginator })

    # A minimal status double for shell_result[:status].
    @ok_status = double('status', termsig: nil, signaled?: false, exitstatus: 0, success?: true)
  end


  # ---------------------------------------------------------------------------
  # Helper: build a shell_result hash
  # ---------------------------------------------------------------------------
  # `success` left unspecified derives from `termsig`/`exitstatus` the way a real
  # Process::Status would -- signaled or nonzero-exit is never success. Callers that
  # need an inconsistent combination (a status that looks successful despite a nonzero
  # exit, exercised nowhere here) can still pass `success:` explicitly.
  def shell_result(output: VALID_STATS_OUTPUT, stderr: '', termsig: nil, exitstatus: 0, success: nil)
    success = (termsig.nil? && exitstatus == 0) if success.nil?
    status = double(
      'status', termsig: termsig, signaled?: !termsig.nil?, exitstatus: exitstatus, success?: success
    )
    { :output => output, :stderr => stderr, :status => status }
  end


  describe '#test_crash?' do

    context 'signal death (any signal, not just SIGSEGV)' do
      it 'returns true when the process was terminated by signal 11 (SIGSEGV)' do
        result = shell_result(termsig: 11)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end

      it 'returns true when the process was terminated by signal 6 (SIGABRT) -- e.g. UBSan/ASan halt_on_error' do
        result = shell_result(termsig: 6)
        # output still has stats, stderr is empty → only the signal check matters here
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end
    end

    context 'a clean summary contradicted by the real exit status' do
      it 'returns true when 0 failures are reported but the real process exited nonzero and unsignaled' do
        # e.g. LeakSanitizer detecting a leak during teardown, after every test case
        # already printed and Unity's own summary already looked clean.
        result = shell_result(output: VALID_STATS_OUTPUT, exitstatus: 1, success: false)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end

      it 'returns false when a nonzero real exit is consistent with Unity reporting real failures' do
        failing_output = "\n---------\n2 Tests 1 Failures 0 Ignored\nFAIL\n"
        result = shell_result(output: failing_output, exitstatus: 1, success: false)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be false
      end

      it 'returns false when 0 failures are reported and the real process exited successfully' do
        result = shell_result(output: VALID_STATS_OUTPUT, exitstatus: 0, success: true)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be false
      end
    end


    context 'missing Unity test statistics in output' do
      it 'returns true when output contains no test-result footer' do
        result = shell_result(output: "some partial output with no stats\n")
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end

      it 'returns false when output contains a valid Unity statistics footer' do
        result = shell_result(output: VALID_STATS_OUTPUT)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be false
      end
    end


    context 'segfault detection in STDERR' do
      it 'returns true when stderr reports a segfault unrelated to the test file' do
        # The segfault line does not begin with the test filename → flagged as a crash.
        result = shell_result(stderr: "Segmentation fault (core dumped)\n")
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end

      it 'returns true for case-insensitive segfault variants' do
        result = shell_result(stderr: "SEGMENTATION FAULT at 0xDEADBEEF\n")
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end

      it 'returns false when stderr is empty' do
        result = shell_result(stderr: '')
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be false
      end

      it 'returns false when stderr contains a segfault line attributed to the test file' do
        # Unity reports test-case failures that mention the source file by name.
        # A line starting with the test filename is a handled test failure, not a crash.
        # The negative lookahead in the regex must suppress the crash flag in this case.
        stderr = "test_foo.c:10:test_segv_case:FAIL: Segmentation fault\n"
        result = shell_result(stderr: stderr)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be false
      end

      it 'returns true when stderr has both an attributed failure line and a bare segfault line' do
        # If there is a bare OS-level segfault *in addition to* a Unity-attributed line,
        # the crash is real and should be flagged.
        stderr = "test_foo.c:10:test_segv_case:FAIL: assertion failed\n" \
                 "Segmentation fault (core dumped)\n"
        result = shell_result(stderr: stderr)
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be true
      end
    end


    context 'clean execution' do
      it 'returns false for fully passing output with no stderr' do
        result = shell_result(output: VALID_STATS_OUTPUT, stderr: '')
        expect( @helper.test_crash?('test_foo.c', 'test_foo.out', result) ).to be false
      end
    end

  end


  describe '#log_test_results_crash' do
    let(:shell_result) { { output: '' } }

    def notice(backtrace, **options)
      logged = nil
      allow(@loginator).to receive(:log) { |message, *_| logged = message }
      @helper.log_test_results_crash( 'build/test_a.out', shell_result, backtrace, **options )
      return logged
    end

    it 'explains a crash with no output in the guidance layout' do
      expect(notice( :none )).to eq( <<~NOTICE )
        'build/test_a.out' seems to have crashed, likely terminating early due to a bad code reference. It produced no output, including no final test result counts.

        POSSIBLE CAUSES:
        • Bad memory access
        • Stack overflow
        • Heap error
        • Bad branch in source or test code

        Consider configuring :project ↳ :use_backtrace to help find the cause (see documentation).
      NOTICE
    end

    it 'says so when the output holds no final test result counts' do
      shell_result[:output] = "starting\n"

      expect(notice( :gdb )).to start_with(
        "'build/test_a.out' seems to have crashed, likely terminating early due to a bad code reference. " \
        "It produced some output but no final test result counts.\n\nPOSSIBLE CAUSES:\n"
      )
    end

    it 'adds nothing to the lead when the output holds final test result counts' do
      shell_result[:output] = VALID_STATS_OUTPUT

      expect(notice( :gdb )).to eq( <<~NOTICE )
        'build/test_a.out' seems to have crashed, likely terminating early due to a bad code reference.

        POSSIBLE CAUSES:
        • Bad memory access
        • Stack overflow
        • Heap error
        • Bad branch in source or test code
      NOTICE
    end

    it 'closes with the :gdb advice for :simple backtraces' do
      expect(notice( :simple )).to end_with(
        "• Bad branch in source or test code\n\n" \
        "Consider configuring :project ↳ :use_backtrace to use the :gdb option to find the cause (see documentation).\n"
      )
    end

    it 'suggests backtraces when there are none' do
      expect(notice( :none )).to include( 'Consider configuring :project ↳ :use_backtrace to help find the cause' )
    end

    it 'suggests :gdb backtraces over :simple ones' do
      expect(notice( :simple )).to include( 'to use the :gdb option' )
    end

    it 'suggests nothing more for :gdb backtraces' do
      expect(notice( :gdb )).not_to include( 'Consider configuring' )
    end

    # A fixture tool that runs its own reruns falls back from :gdb to :simple
    it 'suggests nothing more for :simple backtraces when :gdb can\'t be used' do
      expect(notice( :simple, gdb_unavailable: true )).not_to include( 'Consider configuring' )
    end
  end


  describe 'a crash whose executable is not known' do
    it 'reads as a sentence without its path' do
      logged = []
      allow(@loginator).to receive(:log) { |message, *_| logged << message }

      @helper.log_test_results_crash( nil, { output: '' }, :gdb )
      @helper.log_explained_crash( '', { heading: nil, cause: 'Bad thing', details: [] } )

      expect(logged.first).to start_with( 'The test executable seems to have crashed, likely terminating early' )
      expect(logged.last).to eq( "The test executable crashed.\n> Bad thing\n" )
    end
  end


  describe '#log_explained_crash' do
    def notice(explanation)
      logged = nil
      allow(@loginator).to receive(:log) { |message, *_| logged = message }
      @helper.log_explained_crash( 'build/test_a.out', explanation )
      return logged
    end

    it 'states the cause and its details on their own lines' do
      explanation = { heading: 'was stopped by a sanitizer finding', cause: 'ASan heap-buffer-overflow at a.c:8', details: ['Boom log: x.log'] }
      expect(notice( explanation )).to eq( "'build/test_a.out' was stopped by a sanitizer finding.\n> ASan heap-buffer-overflow at a.c:8\n> Boom log: x.log\n" )
    end

    it 'says the executable crashed when the plugin gives no heading' do
      expect(notice( { heading: nil, cause: 'Bad thing', details: [] } )).to eq( "'build/test_a.out' crashed.\n> Bad thing\n" )
    end

    it 'logs as a crash error' do
      notice( { heading: nil, cause: 'Bad thing', details: [] } )
      expect(@loginator).to have_received(:log).with( anything, Verbosity::ERRORS, LogLabels::CRASH )
    end
  end

end
