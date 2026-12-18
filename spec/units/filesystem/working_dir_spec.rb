# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/working_dir'

# What WorkingDir reads from the disk is in spec/integration/filesystem/working_dir_spec.rb
describe WorkingDir do
  after( :each ) { WorkingDir.forget }

  describe '.remember' do
    it 'holds the path as given, without reading the disk' do
      expect( File ).not_to receive( :realpath )
      WorkingDir.remember( '/ws/app' )
      expect( WorkingDir.path ).to eq( '/ws/app' )
      expect( WorkingDir.path ).to be_frozen
    end

    it 'holds its own copy, so changing the given string later changes nothing' do
      given = +'/ws/app'
      WorkingDir.remember( given )
      given << '/src'
      expect( WorkingDir.path ).to eq( '/ws/app' )
    end

    it 'gives way to a fresh read after .forget' do
      WorkingDir.remember( '/ws/app' )
      WorkingDir.forget
      allow( Dir ).to receive( :pwd ).and_return( '/ws/other' )
      allow( File ).to receive( :realpath ).with( '/ws/other' ).and_return( '/ws/resolved' )
      expect( WorkingDir.path ).to eq( '/ws/resolved' )
    end
  end
end
