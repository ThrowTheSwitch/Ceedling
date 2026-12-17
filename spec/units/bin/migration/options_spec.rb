# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'tmpdir'
require 'migration/options'

describe Migration::Options do
  around( :each ) do |example|
    Dir.mktmpdir do |dir|
      @input = File.join( dir, 'project.yml' )
      File.write( @input, ":project:\n" )
      example.run
    end
  end

  it 'reads flags from symbol or string keys' do
    options = described_class.build( { dry_run: true, 'yes' => true, verbosity: 4 }, @input )
    expect( options.dry_run ).to be( true )
    expect( options.yes ).to be( true )
    expect( options.in_place ).to be( false )
    expect( options.verbosity ).to eq( 4 )
  end

  it 'treats a bare --report as the default report path' do
    expect( described_class.build( { report: '' }, @input ).report ).to eq( '' )
    expect( described_class.build( { report: true }, @input ).report ).to eq( '' )
    expect( described_class.build( { report: 'log.txt' }, @input ).report ).to eq( 'log.txt' )
    expect( described_class.build( {}, @input ).report ).to be_nil
  end

  it 'reduces --from to an era' do
    expect( described_class.build( { from: '0.31.1' }, @input ).from ).to eq( '0.31' )
    expect( described_class.build( { from: '1.2' }, @input ).from ).to eq( '1.2' )
    expect( described_class.build( {}, @input ).from ).to be_nil
  end

  it 'refuses a --from it cannot migrate from' do
    expect { described_class.build( { from: '7.0' }, @input ) }.to raise_error( Migration::UsageError, /--from 7.0/ )
    expect { described_class.build( { from: 'old' }, @input ) }.to raise_error( Migration::UsageError )
  end

  it 'refuses --output with --in-place, and --follow with --in-place' do
    expect { described_class.build( { output: 'x.yml', in_place: true }, @input ) }.to raise_error( Migration::UsageError, /cannot be used together/ )
    expect { described_class.build( { follow: true, in_place: true }, @input ) }.to raise_error( Migration::UsageError, /--follow/ )
  end

  it 'refuses a missing input file' do
    expect { described_class.build( {}, "#{@input}.missing" ) }.to raise_error( Migration::UsageError, /was not found/ )
  end
end
