# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'in_memory_file_wrapper'
require 'unity_output_examples'
require 'ceedling/filename_extension'
require 'ceedling/generators/generator_test_results_sanity_checker'
require 'ceedling/generators/generator_test_results'
require 'ceedling/yaml_wrapper'
require 'ceedling/constants'
require 'ceedling/config/configurator'

TEST_OUT_FILE = 'out.pass'
TEST_OUT_FILE_FAIL = 'out.fail'


# Result files are written and read in memory. What a written result file holds, compared
# with the golden files in spec/support/, is in spec/integration/generator_test_results_spec.rb.
describe GeneratorTestResults do
  before(:each) do
    # Stub logging dependencies — all log/progress calls are silently ignored in tests
    @loginator = double('loginator')
    allow(@loginator).to receive(:log)

    @reportinator = double('reportinator')
    allow(@reportinator).to receive(:generate_progress).and_return('')

    @configurator = Configurator.new({
      :configurator_setup   => nil,
      :configurator_builder => nil,
      :configurator_plugins => nil,
      :config_walkinator    => nil,
      :yaml_wrapper         => nil,
      :system_wrapper       => nil,
      :loginator            => @loginator,
      :reportinator         => @reportinator,
      :ruby_expandinator    => nil
    })

    # Configurator generates its `extension_*` accessors at runtime from flattened
    # project config (:extension ↳ :testfail). These examples never run
    # Configurator#build, so the method does not exist for partial-double verification
    # to find, even though it is perfectly real in a running build. Declared on this
    # instance so the stubs below stay verified rather than silently unchecked.
    def @configurator.extension_testfail; end

    @results_dir = File.expand_path( '/no/such/results' )
    @file_wrapper = InMemoryFileWrapper.new( {}, directories: [@results_dir] )
    @yaml_wrapper = YamlWrapper.new({ :file_wrapper => @file_wrapper })
    @sanity_checker = GeneratorTestResultsSanityChecker.new({
      :configurator => @configurator,
      :loginator    => @loginator
    })

    @generate_test_results = described_class.new({
      :configurator                          => @configurator,
      :generator_test_results_sanity_checker => @sanity_checker,
      :loginator                             => @loginator,
      :reportinator                          => @reportinator,
      :yaml_wrapper                          => @yaml_wrapper,
      :file_wrapper                          => @file_wrapper
    })

    @tmp_out_file = File.join(@results_dir, TEST_OUT_FILE)
    @tmp_out_file_fail = File.join(@results_dir, TEST_OUT_FILE_FAIL)
  end

  describe '#read_cached_results' do
    before(:each) do
      allow(@configurator).to receive(:extension_testfail).and_return(FilenameExtension.new('.fail'))
    end

    it 'returns the parsed .pass file when only a passing result is cached' do
      @yaml_wrapper.dump( @tmp_out_file, { :counts => { :failed => 0 } } )

      cached = @generate_test_results.read_cached_results( @tmp_out_file )

      expect( cached[:result_file] ).to eq( @tmp_out_file )
      expect( cached[:results] ).to eq( { :counts => { :failed => 0 } } )
    end

    it 'returns the parsed .fail file when a failing result is cached, even though the .pass base path was asked for' do
      @yaml_wrapper.dump( @tmp_out_file_fail, { :counts => { :failed => 1 } } )

      cached = @generate_test_results.read_cached_results( @tmp_out_file )

      expect( cached[:result_file] ).to eq( @tmp_out_file_fail )
      expect( cached[:results] ).to eq( { :counts => { :failed => 1 } } )
    end

    it 'returns nil when neither a cached .pass nor .fail file exists' do
      expect( @generate_test_results.read_cached_results( @tmp_out_file ) ).to be_nil
    end
  end

  describe '#process_and_write_results' do
    it 'raises on an empty input' do
      expect{
        @generate_test_results.process_and_write_results(
          { :executable => 'test_example.out',
            :output => '',
            :result_file => @tmp_out_file,
            :test_file => 'some/place/test_example.c'
          }
        )
      }.to raise_error( /Could not parse/i )
    end

    it 'raises on mangled test output' do
      expect{
        @generate_test_results.process_and_write_results(
          { :executable => 'test_example.out',
            :output => MANGLED_OUTPUT,
            :result_file => @tmp_out_file,
            :test_file => 'some/place/test_example.c'
          }
        )
      }.to raise_error( /Could not parse/i )
    end

    it 'returns :results key containing parsed counts' do
      result = @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => NORMAL_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(result).to have_key(:results)
      expect(result[:results][:counts]).to include(:failed => 0)
    end

    it 'handles color (ANSI) output combined with per-test timing' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => COLOR_TIMED_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      result = @yaml_wrapper.load(@tmp_out_file)
      expect(result[:counts][:passed]).to eq(2)
      expect(result[:successes][0][:unity_test_time]).to be_within(0.001).of(0.0015)
      expect(result[:successes][1][:unity_test_time]).to be_within(0.001).of(0.0003)
    end

    it 'extracts per-test timing when UNITY_INCLUDE_EXEC_TIME is enabled' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => TIMED_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      result = @yaml_wrapper.load(@tmp_out_file)
      expect(result[:counts][:passed]).to eq(2)
      expect(result[:successes][0][:unity_test_time]).to be_within(0.0001).of(0.0015)
      expect(result[:successes][1][:unity_test_time]).to be_within(0.0001).of(0.0003)
    end

    it 'separates passes, failures, and ignores from a mixed-result run' do
      allow(@configurator).to receive(:extension_testfail).and_return(FilenameExtension.new('.fail'))
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => MIXED_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      result = @yaml_wrapper.load(@tmp_out_file_fail)
      expect(result[:counts]).to eq({ :total => 4, :passed => 2, :failed => 1, :ignored => 1 })
      expect(result[:successes].map { |s| s[:test] }).to eq(['test_one', 'test_four'])
      expect(result[:failures][0][:test]).to eq('test_two')
      expect(result[:failures][0][:message]).to eq('Expected 2 Was 3')
      expect(result[:ignores][0][:test]).to eq('test_three')
    end
  end

  describe '#create_crash_failure' do
    let(:test_cases) { [{ test: 'test_x', line_number: 4 }] }

    it 'fails each test case as a crash of the test executable' do
      result = @generate_test_results.create_crash_failure( 'test_a.c', { output: '' }, test_cases )
      expect(result[:output]).to include( 'test_a.c:4:test_x:FAIL: Test executable crashed' )
    end

    # A plugin that recognized the crash names its cause in place of the generic message
    it 'fails each test case with a given message' do
      result = @generate_test_results.create_crash_failure( 'test_a.c', { output: '' }, test_cases, message: 'ASan heap-buffer-overflow at src/a.c:9' )
      expect(result[:output]).to include( 'test_a.c:4:test_x:FAIL: ASan heap-buffer-overflow at src/a.c:9' )
    end
  end

  describe '#filter_test_cases' do
    let(:test_cases) do
      [
        { :test => 'test_init',          :line_number => 10 },
        { :test => 'test_process_valid', :line_number => 20 },
        { :test => 'test_process_error', :line_number => 30 },
        { :test => 'test_shutdown',      :line_number => 40 }
      ]
    end

    it 'returns all cases when no filter is set' do
      allow(@configurator).to receive(:include_test_case).and_return('')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      expect(@generate_test_results.filter_test_cases(test_cases)).to eq(test_cases)
    end

    it 'keeps only cases matching --test_case substring' do
      allow(@configurator).to receive(:include_test_case).and_return('process')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      result = @generate_test_results.filter_test_cases(test_cases)
      expect(result.map { |tc| tc[:test] }).to eq(['test_process_valid', 'test_process_error'])
    end

    it 'keeps only the exact case when --test_case is a full name' do
      allow(@configurator).to receive(:include_test_case).and_return('test_init')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      result = @generate_test_results.filter_test_cases(test_cases)
      expect(result.map { |tc| tc[:test] }).to eq(['test_init'])
    end

    it 'removes cases matching --exclude_test_case substring' do
      allow(@configurator).to receive(:include_test_case).and_return('')
      allow(@configurator).to receive(:exclude_test_case).and_return('process')
      result = @generate_test_results.filter_test_cases(test_cases)
      expect(result.map { |tc| tc[:test] }).to eq(['test_init', 'test_shutdown'])
    end

    it 'does not modify the original array' do
      allow(@configurator).to receive(:include_test_case).and_return('test_init')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      original = test_cases.dup
      @generate_test_results.filter_test_cases(test_cases)
      expect(test_cases).to eq(original)
    end

    it 'returns empty array when include filter matches nothing' do
      allow(@configurator).to receive(:include_test_case).and_return('test_nonexistent')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      expect(@generate_test_results.filter_test_cases(test_cases)).to be_empty
    end

    it 'applies include then exclude when both filters are set' do
      allow(@configurator).to receive(:include_test_case).and_return('process')
      allow(@configurator).to receive(:exclude_test_case).and_return('error')
      result = @generate_test_results.filter_test_cases(test_cases)
      expect(result.map { |tc| tc[:test] }).to eq(['test_process_valid'])
    end

    it 'supports regex syntax in --test_case for intentional pattern matching' do
      # Users may intentionally provide regex syntax to match multiple cases at once.
      # e.g. 'process_(valid|error)' selects both process variants.
      allow(@configurator).to receive(:include_test_case).and_return('process_(valid|error)')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      result = @generate_test_results.filter_test_cases(test_cases)
      expect(result.map { |tc| tc[:test] }).to eq(['test_process_valid', 'test_process_error'])
    end

    it 'raises CeedlingException when --test_case contains an invalid regex' do
      # An invalid regex raises RegexpError at match time; the fix wraps this in a
      # CeedlingException with a descriptive message.
      allow(@configurator).to receive(:include_test_case).and_return('(*invalid')
      allow(@configurator).to receive(:exclude_test_case).and_return('')
      expect { @generate_test_results.filter_test_cases(test_cases) }
        .to raise_error(CeedlingException, /Invalid --test_case regex/)
    end

    it 'raises CeedlingException when --exclude_test_case contains an invalid regex' do
      allow(@configurator).to receive(:include_test_case).and_return('')
      allow(@configurator).to receive(:exclude_test_case).and_return('(*invalid')
      expect { @generate_test_results.filter_test_cases(test_cases) }
        .to raise_error(CeedlingException, /Invalid --exclude_test_case regex/)
    end
  end
end
