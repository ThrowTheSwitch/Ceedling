# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/file_wrapper'
require 'migration/options'

describe Migration::Options do
  before( :each ) do
    @input = '/w/project.yml'
    @file_wrapper = instance_double( 'FileWrapper' )
    allow( @file_wrapper ).to receive( :exist? ) { |path| path == @input }
    allow( @file_wrapper ).to receive( :directory? ).and_return( false )
  end

  it 'reads flags from symbol or string keys' do
    options = described_class.build( { dry_run: true, 'yes' => true, verbosity: 4 }, @input, @file_wrapper )
    expect( options.dry_run ).to be( true )
    expect( options.yes ).to be( true )
    expect( options.in_place ).to be( false )
    expect( options.verbosity ).to eq( 4 )
  end

  it 'treats a bare --report as the default report path' do
    expect( described_class.build( { report: '' }, @input, @file_wrapper ).report ).to eq( '' )
    expect( described_class.build( { report: true }, @input, @file_wrapper ).report ).to eq( '' )
    expect( described_class.build( { report: 'log.txt' }, @input, @file_wrapper ).report ).to eq( 'log.txt' )
    expect( described_class.build( {}, @input, @file_wrapper ).report ).to be_nil
  end

  it 'reduces --from to an era' do
    expect( described_class.build( { from: '0.31.1' }, @input, @file_wrapper ).from ).to eq( '0.31' )
    expect( described_class.build( { from: '1.2' }, @input, @file_wrapper ).from ).to eq( '1.2' )
    expect( described_class.build( {}, @input, @file_wrapper ).from ).to be_nil
  end

  it 'refuses a --from it cannot migrate from' do
    expect { described_class.build( { from: '7.0' }, @input, @file_wrapper ) }.to raise_error( Migration::UsageError, /--from 7.0/ )
    expect { described_class.build( { from: 'old' }, @input, @file_wrapper ) }.to raise_error( Migration::UsageError )
  end

  it 'refuses --output with --in-place, and allows --follow with --in-place' do
    expect { described_class.build( { output: 'x.yml', in_place: true }, @input, @file_wrapper ) }.to raise_error( Migration::UsageError, /cannot be used together/ )
    expect( described_class.build( { follow: true, in_place: true }, @input, @file_wrapper ).follow ).to be( true )
  end

  it 'refuses a missing input file, or a directory' do
    expect { described_class.build( {}, "#{@input}.missing", @file_wrapper ) }.to raise_error( Migration::UsageError, /was not found/ )
    allow( @file_wrapper ).to receive( :directory? ).with( @input ).and_return( true )
    expect { described_class.build( {}, @input, @file_wrapper ) }.to raise_error( Migration::UsageError, /was not found/ )
  end
end
