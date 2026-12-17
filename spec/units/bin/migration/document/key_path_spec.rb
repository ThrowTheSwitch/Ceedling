# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'psych'
require 'migration/document/key_path'

describe Migration::KeyPath do
  def key_scalar(yaml)
    return Psych.parse( yaml ).root.children.first
  end

  describe '.render' do
    it 'joins Symbol keys with the Ceedling arrow' do
      expect( described_class.render( [:project, :build_root] ) ).to eq( ':project ↳ :build_root' )
    end

    it 'writes sequence indexes in brackets and String keys bare' do
      expect( described_class.render( [:plugins, :enabled, 2] ) ).to eq( ':plugins ↳ :enabled ↳ [2]' )
      expect( described_class.render( [:defines, 'test_*'] ) ).to eq( ':defines ↳ test_*' )
    end

    it 'names the empty path' do
      expect( described_class.render( [] ) ).to eq( '(top level)' )
    end
  end

  describe '.key_for' do
    it 'turns a plain :name into a Symbol' do
      expect( described_class.key_for( key_scalar( ':project: 1' ) ) ).to eq( :project )
    end

    it 'unwraps a plain :name whose name is quoted, as Psych does' do
      expect( described_class.key_for( key_scalar( ":'*': 1" ) ) ).to eq( :* )
      expect( described_class.key_for( key_scalar( %q(:"x y": 1) ) ) ).to eq( :'x y' )
    end

    it 'keeps quoted :name, a bare colon and other text as Strings' do
      expect( described_class.key_for( key_scalar( "':project': 1" ) ) ).to eq( ':project' )
      expect( described_class.key_for( key_scalar( 'name: 1' ) ) ).to eq( 'name' )
      expect( described_class.key_for( key_scalar( '":": 1' ) ) ).to eq( ':' )
    end
  end

  describe '.key_token' do
    it 'writes a Symbol with its colon and a String as is' do
      expect( described_class.key_token( :project ) ).to eq( ':project' )
      expect( described_class.key_token( 'name' ) ).to eq( 'name' )
    end
  end
end
