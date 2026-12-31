# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'in_memory_file_wrapper'
require 'ceedling/filesystem/file_wrapper'

# The fake the migration's unit specs use in place of FileWrapper. Its behavior against
# the disk is held in spec/integration/in_memory_file_wrapper_spec.rb.
describe InMemoryFileWrapper do
  it 'has each FileWrapper method it stands in for, with the same parameters' do
    described_class::METHODS.each do |name|
      expect( FileWrapper.public_method_defined?( name ) ).to be( true ), name.to_s
      expect( described_class.instance_method( name ).parameters.map( &:first ) ).to eq( FileWrapper.instance_method( name ).parameters.map( &:first ) ), name.to_s
    end
  end

  it 'has no other public method a spec could call by mistake, apart from its own setup' do
    own = described_class.public_instance_methods( false ) - described_class::METHODS
    expect( own.sort ).to eq( %i[[] add mkdir paths] )
  end

  it 'holds files and their directories' do
    files = described_class.new( { '/w/a/b.yml' => 'x' } )
    expect( files.exist?( '/w/a/b.yml' ) ).to be( true )
    expect( files.directory?( '/w/a' ) ).to be( true )
    expect( files.directory?( '/w/a/b.yml' ) ).to be( false )
    expect( files.stat( '/w/a/b.yml' ).size ).to eq( 1 )
    expect( files.stat( '/w/none.yml' ) ).to be_nil
    expect( files.paths ).to eq( [File.expand_path( '/w/a/b.yml' )] )
  end
end
