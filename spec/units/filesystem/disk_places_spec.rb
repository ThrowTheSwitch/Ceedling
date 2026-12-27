# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'tmpdir'
require 'ceedling/filesystem/disk_places'

describe DiskPlaces do
  let(:file_wrapper) { double( 'FileWrapper' ) }
  let(:places)       { described_class.new( file_wrapper ) }

  # Files by the number of each on the disk
  def disk(numbers)
    allow(file_wrapper).to receive(:stat) do |path|
      number = numbers[path] || numbers.find { |name, _| ListedPath.place( name ) == path && name !~ /\.\./ }&.last
      number && double( 'Stat', dev: 1, ino: number )
    end
  end

  it 'gives the place of a path that climbs out of an ordinary directory' do
    disk( 'src/drivers/../foo.h' => 7, 'src/foo.h' => 7 )
    expect( places.of( 'src/drivers/../foo.h' ) ).to eq( ListedPath.place( 'src/foo.h' ) )
  end

  # `src/link` names `vendor/a`, so the `..` leads to `vendor`
  it 'keeps apart two files that a link gives one text' do
    disk( 'src/link/../foo.h' => 8, 'src/foo.h' => 7 )

    expect( places.of( 'src/link/../foo.h' ) ).to eq( 'src/link/../foo.h' )
    expect( places.of( 'src/foo.h' ) ).to eq( ListedPath.place( 'src/foo.h' ) )
  end

  it 'keeps a file apart from a place that holds none' do
    disk( 'src/link/../foo.h' => 8 )
    expect( places.of( 'src/link/../foo.h' ) ).to eq( 'src/link/../foo.h' )
  end

  it 'gives the place of a file that is not there' do
    disk( 'src/foo.h' => 7 )
    expect( places.of( 'src/link/../foo.h' ) ).to eq( ListedPath.place( 'src/foo.h' ) )
  end

  it 'asks the disk once for each path that climbs' do
    disk( {} )
    2.times { places.of( 'v1.2/../foo.h' ) }
    expect( file_wrapper ).to have_received( :stat ).with( 'v1.2/../foo.h' ).once
  end

  it 'gives a path it has placed the same place again' do
    disk( 'src/link/../foo.h' => 8, 'src/foo.h' => 7 )
    expect( Array.new( 2 ) { places.of( 'src/link/../foo.h' ) } ).to eq( ['src/link/../foo.h'] * 2 )
  end

  # Nothing ahead of these can be a link
  it 'asks the disk for no other path' do
    expect( file_wrapper ).not_to receive( :stat )
    ['foo.h', './src/foo.h', '../src/foo.h', '../../foo.h', 'src/a..b/foo.h', 'src/../'.chop].each { |path| expect( places.of( path ) ).to eq( ListedPath.place( path ) ) }
  end

  it 'gives nothing for text no path can hold' do
    expect( places.of( "src/\xE9/../foo.h" ) ).to be_nil
  end
end
