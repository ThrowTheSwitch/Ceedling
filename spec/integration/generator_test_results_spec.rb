# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'tmpdir'
require 'fileutils'
require 'unity_output_examples'
require 'ceedling/filename_extension'
require 'ceedling/generators/generator_test_results_sanity_checker'
require 'ceedling/generators/generator_test_results'
require 'ceedling/yaml_wrapper'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/constants'
require 'ceedling/config/configurator'

# GeneratorTestResults with a real YamlWrapper and FileWrapper: the result file it writes
# on disk, byte for byte against the golden files in spec/support/. Its unit spec holds the
# rest, with result files in memory.
describe 'GeneratorTestResults (integration)' do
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

    @file_wrapper = FileWrapper.new({
      :loginator    => @loginator,
      :verbosinator => double('verbosinator').as_null_object
    })
    @yaml_wrapper = YamlWrapper.new({ :file_wrapper => @file_wrapper })
    @sanity_checker = GeneratorTestResultsSanityChecker.new({
      :configurator => @configurator,
      :loginator    => @loginator
    })

    @generate_test_results = GeneratorTestResults.new({
      :configurator                          => @configurator,
      :generator_test_results_sanity_checker => @sanity_checker,
      :loginator                             => @loginator,
      :reportinator                          => @reportinator,
      :yaml_wrapper                          => @yaml_wrapper,
      :file_wrapper                          => @file_wrapper
    })

    @tmpdir = Dir.mktmpdir
    @tmp_out_file = File.join(@tmpdir, 'out.pass')
    @tmp_out_file_fail = File.join(@tmpdir, 'out.fail')
  end

  after(:each) do
    FileUtils.rm_rf(@tmpdir)
  end

  describe '#process_and_write_results' do
    it 'handles a normal test output' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => NORMAL_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file)).to eq(IO.read('spec/support/test_example.pass'))
    end

    it 'handles a normal test output with time' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => NORMAL_OUTPUT,
          :time => 0.01234,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file)).to eq(IO.read('spec/support/test_example_with_time.pass'))
    end

    it 'handles a normal test output with ignores' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => IGNORE_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file)).to eq(IO.read('spec/support/test_example_ignore.pass'))
    end

    it 'handles a normal test output with failures' do
      allow(@configurator).to receive(:extension_testfail).and_return(FilenameExtension.new('.fail'))
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => FAIL_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file_fail)).to eq(IO.read('spec/support/test_example.fail'))
    end

    it 'handles color (ANSI) test output for passing tests' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => COLOR_NORMAL_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file)).to eq(IO.read('spec/support/test_example.pass'))
    end

    it 'handles color (ANSI) test output for ignored tests' do
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => COLOR_IGNORE_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file)).to eq(IO.read('spec/support/test_example_ignore.pass'))
    end

    it 'handles color (ANSI) test output for failing tests' do
      allow(@configurator).to receive(:extension_testfail).and_return(FilenameExtension.new('.fail'))
      @generate_test_results.process_and_write_results(
        { :executable => 'test_example.out',
          :output => COLOR_FAIL_OUTPUT,
          :result_file => @tmp_out_file,
          :test_file => 'some/place/test_example.c'
        }
      )
      expect(IO.read(@tmp_out_file_fail)).to eq(IO.read('spec/support/test_example.fail'))
    end
  end
end
