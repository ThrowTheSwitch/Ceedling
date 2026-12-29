# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'merginator'
require 'recursive_merger'
require 'ceedling/reportinator'
require 'fuzz'

describe Merginator do
  before(:each) do
    @merginator = described_class.new(
      {
        # Use real Reportinator for `generate_config_walk()`
        :reportinator => Reportinator.new()
      }
    )
  end

  context "#merge" do
    it "should merge non-overlapping configuration sections" do
      warnings = []

      config = {
        :foo => :bar
      }

      mixin = {
        :bar => :baz
      }

      expected = {
        :foo => :bar,
        :bar => :baz
      }

      # Successful merge
      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq true

      # Expected `deep_merge!()` result
      expect( config ).to eq expected

      # No warnings
      expect( warnings ).to eq []
    end
  end

  context "#merge" do
    it "should merge overlapping configuration sections" do
      warnings = []

      config = {
        :foo => ['bar'],
        :bar => {
          :baz => 'baz'
        }
      }

      mixin = {
        :foo => ['baz'],
        :bar => {
          :foo => 'foo'
        }
      }

      expected = {
        :foo => ['baz', 'bar'],  # mixin list prepended before config list
        :bar => {
          :baz => 'baz',
          :foo => 'foo'
        }
      }

      # Successful merge
      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq true

      expect( config ).to eq expected

      # No warnings
      expect( warnings ).to eq []
    end
  end

  context "#merge" do
    it "prepends mixin single value into config list" do
      warnings = []

      config = {
        :foo => ['bar', 'baz'],
        :empty => [],
        :eclectic => ['a', :b]
      }

      mixin = {
        :foo => 'bad',
        :empty => :not,
        :eclectic => {:d => 'd'}
      }

      expected = {
        :foo => ['bad', 'bar', 'baz'],        # mixin single value prepended before config list
        :empty => [:not],                      # mixin single value into empty list
        :eclectic => [{:d => 'd'}, 'a', :b]  # mixin hash-as-value prepended before config list
      }

      # Successful merge
      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq true

      expect( config ).to eq expected

      # No warnings because merging any mixin value into a config list is allowed
      expect( warnings ).to eq []
    end
  end

  context "#merge" do
    it "prepends mixin list before config list for general list merges" do
      warnings = []

      config = {paths: {include: ['project/include']}}
      mixin  = {paths: {include: ['mixin/include']}}

      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq true

      # Mixin include path appears first — searched before project include path
      expect( config[:paths][:include] ).to eq(['mixin/include', 'project/include'])
      expect( warnings ).to eq []
    end
  end

  context "#merge" do
    it "appends mixin :tools arguments to preserve compiler flag override order" do
      warnings = []

      config = {tools: {test_compiler: {arguments: ['-O2']}}}
      mixin  = {tools: {test_compiler: {arguments: ['-O0']}}}

      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq true

      # -O0 must appear AFTER -O2 so the compiler honours the override
      expect( config[:tools][:test_compiler][:arguments] ).to eq(['-O2', '-O0'])
      expect( warnings ).to eq []
    end
  end

  context "#merge" do
    it "should complain about incompatible merges" do
      warnings = []

      config = {
        :a => {
          :b => {
            :c => 'c',
            :d => ['d'],
            :e => :e,
            :f => {},
          }
        }
      }

      # We cannot merge an array into a primitive (only the other way around)
      mixin = {
        :a => {
          :b => {
            :c => ['c'],
            :d => 'e',
            :e => { :g => 1 },
            :f => []
          }
        }
      }

      expected = {
        :a => {
          :b => {
            :c => ['c'],
            :d => ['e', 'd'],
            :e => { :g => 1 },
            :f => []
          }
        }
      }

      # Merging happens but validating it for lack of conflicts fails
      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq false

      expect( config ).to eq expected

      # A list takes any value, so `:d` draws no warning
      expect( warnings.size ).to eq 3
      expect( warnings[0] ).to match( /\AAt :a.+:b.+:c, the project configuration has `"c"` and the mixin has a list\.\z/ )
      expect( warnings[1] ).to match( /configuration has `:e` and the mixin has a group of settings\./ )
      expect( warnings[2] ).to match( /configuration has a group of settings and the mixin has a list\./ )
    end

    it "should look past the settings only one side has" do
      warnings = []

      expect( @merginator.merge( config: { :only => 1, :a => 'a', :b => 1 }, mixin: { :b => ['b'], :more => 1 }, warnings: warnings ) ).to eq false

      expect( warnings ).to contain_exactly( /:b, the project configuration has `1`/ )
    end

    it "should say that a key with nothing after it has no value" do
      warnings = []

      expect( @merginator.merge( config: { :a => nil, :b => 1 }, mixin: { :a => { :c => 1 }, :b => nil }, warnings: warnings ) ).to eq false

      expect( warnings[0] ).to match( /configuration has no value and the mixin has a group of settings\./ )
      expect( warnings[1] ).to match( /configuration has `1` and the mixin has no value\./ )
    end

    # One setting can take values of several Ruby classes, such as a count of threads or `:auto`
    [[true, false], [false, true], [4, :auto], [:auto, 4], [1, 1.5], ['gcc', :gcc], [false, :gdb], ['1', 1]].each do |config_value, mixin_value|
      it "should replace #{config_value.inspect} with #{mixin_value.inspect} without a warning at any depth" do
        warnings = []
        config   = { :a => config_value, :b => { :c => { :d => config_value } } }

        expect( @merginator.merge( config: config, mixin: { :a => mixin_value, :b => { :c => { :d => mixin_value } } }, warnings: warnings ) ).to eq true

        expect( config ).to eq( { :a => mixin_value, :b => { :c => { :d => mixin_value } } } )
        expect( warnings ).to eq []
      end
    end

    it "should complain when only one side is a single value" do
      [[false, nil], [nil, 4], [false, { :b => 1 }], [{ :b => 1 }, 'b'], [true, [true]], ['a', ['a']]].each do |config_value, mixin_value|
        warnings = []

        expect( @merginator.merge( config: { :a => config_value }, mixin: { :a => mixin_value }, warnings: warnings ) ).to eq false
        expect( warnings.size ).to eq 1
      end
    end
  end

  # A merge complains exactly when a setting's two values are of different kinds
  context "#merge with random settings" do
    let(:values_by_kind) do
      {
        single: [true, false, '', 'true', 'a', :a, :on, 0, 42, 1.5],
        none:   [nil],
        list:   [[], [true], ['a']]
      }
    end

    let(:fuzz) { Fuzz.new( seed_var: 'MERGINATOR_FUZZ_SEED', seed: 20261227, runs_var: 'MERGINATOR_FUZZ_RUNS', runs: 300 ) }

    it "should complain once for each pair of different kinds, and always take the mixin's single value" do
      random = fuzz.random

      fuzz.each_run do
        expected = []
        config, mixin = {}, {}

        (1..random.rand( 1..6 )).each do |index|
          key             = :"key#{index}"
          kinds           = Array.new( 2 ) { values_by_kind.keys.sample( random: random ) }
          values          = kinds.map { |kind| values_by_kind[kind].sample( random: random ) }
          nested          = random.rand( 2 ).zero?
          config[key]     = nested ? { :in => values[0] } : values[0]
          mixin[key]      = nested ? { :in => values[1] } : values[1]
          # A list takes any value into itself
          expected << key if kinds.uniq.size > 1 and kinds[0] != :list
        end

        warnings = []
        merged   = Marshal.load( Marshal.dump( config ) )
        valid    = @merginator.merge( config: merged, mixin: mixin, warnings: warnings )

        expect( valid ).to eq( expected.empty? )
        expect( warnings.map { |warning| warning[/key\d/].to_sym } ).to eq( expected )
        config.each { |key, value| expect( merged[key] ).to eq( mixin[key] ) unless [value, value.is_a?( Hash ) ? value[:in] : nil].any?( Array ) }
      end
    end
  end

  context "#merge" do
    it "should merge representative project configuration and mixin" do
      warnings = []

      config = {
        :project => {
          :build_root => 'build',
          :test_file_prefix => 'Test'
        },
        :defines => {
          :test => {
            :* => [
              'SIMULATE',
              'TEST'
            ]
          }
        },
        :plugins => {
          :enabled => [
            'report_tests_pretty_stdout',
            'report_tests_log_factory'
          ]
        }
      }

      mixin = {
        :project => {
          :test_threads => 4,
          :compile_threads => 4
        },
        :defines => {
          :test => {
            :* => ['PROJECT_FEATURE_X']
          }
        },
        :plugins => {
          :enabled => [
            'module_generator',
            'command_hooks'
          ]
        }
      }

      expected = {
        :project => {
          :build_root => 'build',
          :test_file_prefix => 'Test',
          :test_threads => 4,
          :compile_threads => 4
        },
        :defines => {
          :test => {
            :* => [
              'PROJECT_FEATURE_X',  # mixin define prepended — appears first
              'SIMULATE',
              'TEST'
            ]
          }
        },
        :plugins => {
          :enabled => [
            'module_generator',    # mixin plugins prepended — appear first
            'command_hooks',
            'report_tests_pretty_stdout',
            'report_tests_log_factory'
          ]
        }
      }

      # Successful merge
      expect( @merginator.merge( config:config, mixin:mixin, warnings:warnings ) ).to eq true

      expect( config ).to eq expected

      # No warnings
      expect( warnings ).to eq []
    end
  end

end
