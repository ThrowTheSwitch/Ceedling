# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/directory_names'

describe DirectoryNames do
  let(:listed)       { { 'src' => %w[drivers Board.h], 'inc' => [] } }
  let(:file_wrapper) { double( 'FileWrapper' ) }
  let(:names)        { described_class.new( file_wrapper ) }

  before(:each) do
    allow(file_wrapper).to receive(:directory_entries) { |dir| listed.fetch( dir ) { raise Errno::ENOENT } }
  end

  it "looks for a path's first name among a directory's entries" do
    expect( names.may_hold?( 'src', 'drivers/foo.h' ) ).to be true
    expect( names.may_hold?( 'src', 'foo.h' ) ).to be false
    expect( names.may_hold?( 'inc', 'drivers/foo.h' ) ).to be false
  end

  # macOS and Windows find a file by its name in any letter case, and the disk has the last word
  it 'takes a name in any letter case' do
    expect( names.may_hold?( 'src', 'board.h' ) ).to be true
    expect( names.may_hold?( 'src', 'DRIVERS/foo.h' ) ).to be true
  end

  it 'takes a directory that holds a name in another encoding' do
    listed['src'] << "CAF\xE9.h"
    expect( %w[board.h foo.h].map { |text| names.may_hold?( 'src', text ) } ).to eq( [true, false] )
  end

  it 'lists each directory once, there or not' do
    2.times { %w[src gone].each { |dir| names.may_hold?( dir, 'foo.h' ) } }

    expect( file_wrapper ).to have_received( :directory_entries ).with( 'src' ).once
    expect( file_wrapper ).to have_received( :directory_entries ).with( 'gone' ).once
  end

  it 'rules everything out of a directory that is gone, and nothing out of one it cannot list' do
    expect( names.may_hold?( 'gone', 'foo.h' ) ).to be false

    allow(file_wrapper).to receive(:directory_entries).and_raise( Errno::EACCES )
    expect( names.may_hold?( 'locked', 'foo.h' ) ).to be true
  end

  # Each of these can name an entry that is spelled another way, or that lies elsewhere
  ['../foo.h', './foo.h', "caf\u00E9.h", 'LONGNA~1.H', 'foo.h.', 'foo.h ', 'drivers\\foo.h', "caf\xE9.h", ''].each do |text|
    it "rules nothing out for #{text.inspect}" do
      expect( names.may_hold?( 'inc', text ) ).to be true
    end
  end
end
