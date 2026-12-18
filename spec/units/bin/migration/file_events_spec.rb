# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/file_events'
require 'migration/source/source_text'
require 'migration/version_detector'
require 'migration/verify/config_checker'

describe Migration::FileEvents do
  include MigrationHelper

  describe '.source' do
    it 'notices mixed line endings, naming the first and last line normalized' do
      events = described_class.source( Migration::SourceText.read( ":a: 1\n:b: 2\r\n:c: 3\n:d: 4\r\n:e: 5\n" ) )
      expect( events.map( &:label ) ).to eq( ['NOTICE'] )
      expect( events.first.lines ).to eq( [2, 4] )
      expect( events.first.reason ).to eq( "2 line(s) normalized to the file's usual ending" )
    end

    it 'notices a file read in a legacy encoding' do
      events = described_class.source( Migration::SourceText.read( ":a: caf\xE9\n".b ) )
      expect( events.map( &:change ) ).to eq( ['Read as Windows-1252; it is not UTF-8'] ).or eq( ['Read as ISO-8859-1; it is not UTF-8'] )
    end

    it 'says nothing about a plain UTF-8 file' do
      expect( described_class.source( Migration::SourceText.read( ":a: 1\n" ) ) ).to eq( [] )
    end
  end

  describe '.hint' do
    let( :doc ) { migration_document( ":project:\n  :ceedling_version: 1.2.0\n  :use_test_preprocessor: TRUE\n" ) }

    it 'notices a :ceedling_version that disagrees with the configuration, at its line' do
      era = Migration::SourceEra.new( era: '0.31', source: :fingerprints, evidence: [], hint: '1.2' )
      event = described_class.hint( doc, era ).first
      expect( event.lines ).to eq( [2, 2] )
      expect( event.change ).to eq( ':project ↳ :ceedling_version names 1.2, but the configuration is 0.31' )
    end

    it 'says nothing when they agree' do
      era = Migration::SourceEra.new( era: '1.2', source: :hint, evidence: [], hint: '1.2' )
      expect( described_class.hint( doc, era ) ).to eq( [] )
    end
  end

  describe '.check' do
    it 'makes check errors warnings with an action, and check warnings notices' do
      check = Migration::CheckResult.new( status: :problems, problems: [['ERROR', 'bad'], ['WARNING', 'odd']] )
      events = described_class.check( check )
      expect( events.map( &:label ) ).to eq( %w[WARNING NOTICE] )
      expect( events.map( &:action? ) ).to eq( [true, false] )
      expect( described_class.check( nil ) ).to eq( [] )
    end
  end
end
