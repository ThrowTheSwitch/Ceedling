# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for the command `rake mutation:run` gives mutant.
#
# These specs live under tools/ rather than spec/ because spec/ ships inside the gem
# for certification self-tests while tools/ is excluded from it. They need no mutant.
# Each loads a subject's file in a child Ruby through the command's own include and
# require lists, as mutant does before any spec loads.

require 'open3'
require 'rbconfig'
require_relative '../run_command'

describe MutationRunCommand do

  let(:checkout) { File.expand_path( '../../..', __dir__ ) }

  # Loads `file` in a child Ruby the way mutant does: each include appended to the load
  # path, then each require in order, then the file itself. The child's RUBYOPT holds only
  # Bundler, as mutant runs under `bundle exec`, so nothing else preloaded can make a load
  # pass. It gets no coverage suite, so the helper starts no SimpleCov run.
  def load_like_mutant(file)
    dirs   = described_class::INCLUDES.map { |dir| File.join( checkout, dir ) }
    script = ["$LOAD_PATH.concat( #{dirs.inspect} )", *(described_class::REQUIRES + [file]).map { |path| "require '#{path}'" }].join( '; ' )
    env    = { 'RUBYOPT' => '-rbundler/setup', 'CEEDLING_TEST_COVERAGE' => nil }
    return Open3.capture2e( env, RbConfig.ruby, '-e', script, chdir: checkout )
  end

  describe 'loading a subject before the specs' do
    # Each reaches a class built with the constructor gem. TestContextExtractor and
    # TestBuildPlanner also reach Unity's runner generator, and CliHelper lives in bin/.
    # The unit specs' helper puts all of these in reach.
    [
      'ceedling/filesystem/path_mirror',
      'ceedling/test_context_extractor',
      'ceedling/test_invoker/test_build_planner',
      'cli_helper'
    ].each do |file|
      it "loads #{file} as the unit specs do" do
        output, status = load_like_mutant( file )
        expect( status ).to be_success, output
      end
    end
  end

  describe '.build' do
    let(:command) { described_class.build( subject: 'PathMirror', file: 'ceedling/filesystem/path_mirror', specs: 'spec/units' ) }

    it 'requires the unit specs\' helper before the subject\'s file' do
      requires = command.scan( /--require (\S+)/ ).flatten
      expect( requires ).to eq( described_class::REQUIRES + ['ceedling/filesystem/path_mirror'] )
      expect( requires ).to include( 'spec_helper' )
    end

    it 'puts each include on the load path' do
      expect( command.scan( /--include (\S+)/ ).flatten ).to eq( described_class::INCLUDES )
    end

    it 'runs the named specs against the quoted subject' do
      expect( command ).to include( '--integration rspec --integration-argument spec/units' )
      expect( command ).to end_with( "-- 'PathMirror'" )
    end
  end

end
