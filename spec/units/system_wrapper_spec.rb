# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/system_wrapper'

describe SystemWrapper do
  before(:each) do
    @sys_wrapper = described_class.new
  end

  # Open3 stands in for the subprocess, so these characterize shell_capture3's own
  # contract: it is the sole place a subprocess's Process::Status is captured, and the one
  # thing downstream crash detection depends on entirely. Real subprocesses run through it in
  # spec/integration/tool_executor_spec.rb.
  def run(exit_status, boom:, stdout: '', stderr: '')
    status = instance_double( Process::Status, exitstatus: exit_status, success?: exit_status.zero? )
    allow(Open3).to receive(:capture3).with( 'probe --flag' ).and_return( [stdout, stderr, status] )
    return @sys_wrapper.shell_capture3( command: 'probe --flag', boom: boom )
  end

  # Portable across the whole CI platform matrix: asserts the regex classifies whatever
  # host this test actually happens to run on, rather than hardcoding an expected result.
  describe '.windows?' do
    it 'matches the actual host_os of the machine running this test' do
      expected = !!(RbConfig::CONFIG['host_os'] =~ /mswin|mingw|msys|ucrt/i)
      expect(SystemWrapper.windows?).to eq(expected)
    end
  end

  describe '.macos?' do
    it 'matches the actual host_os of the machine running this test' do
      expected = !!(RbConfig::CONFIG['host_os'] =~ /darwin/i)
      expect(SystemWrapper.macos?).to eq(expected)
    end
  end

  describe '#shell_capture3' do
    context 'boom: false (the default, and how test-fixture execution always runs)' do
      it 'forces exit_code to 0 even though the subprocess exited nonzero' do
        result = run( 3, boom: false )
        expect(result[:exit_code]).to eq(0)
      end

      it 'still relays the un-neutered Process::Status' do
        result = run( 3, boom: false )
        expect(result[:status]).not_to be_nil
        expect(result[:status].exitstatus).to eq(3)
        expect(result[:status].success?).to be false
      end

      it 'forces exit_code to 0 for a genuinely successful subprocess too' do
        result = run( 0, boom: false )
        expect(result[:exit_code]).to eq(0)
        expect(result[:status].success?).to be true
      end
    end

    context 'boom: true' do
      it 'surfaces the nonzero exit code' do
        result = run( 3, boom: true )
        expect(result[:exit_code]).to eq(3)
      end

      it 'reports 0 for a genuinely successful subprocess' do
        result = run( 0, boom: true )
        expect(result[:exit_code]).to eq(0)
      end

      it 'still relays the same Process::Status as boom: false does' do
        result = run( 3, boom: true )
        expect(result[:status].exitstatus).to eq(3)
      end
    end

    it 'combines stdout and stderr into :output while keeping each stream separately available' do
      result = run( 0, boom: false, stdout: 'out', stderr: 'err' )
      expect(result[:stdout]).to eq('out')
      expect(result[:stderr]).to eq('err')
      expect(result[:output]).to eq('outerr')
    end
  end
end
