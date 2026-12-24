# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/paths/listed_path'
require 'ceedling/filesystem/working_dir'

# What counts as a path, and which paths are one file, is covered through PathList in
# path_list_spec.rb. This covers the absolute path that CollectionIndex asks for by itself.
describe ListedPath do
  before(:each) do
    @ws = File.expand_path( '/ws' ).sub( /\A[a-z](?=:)/ ) { |drive| drive.upcase }
    WorkingDir.remember( @ws )
  end

  after(:each) do
    WorkingDir.forget
  end

  describe '.absolute' do
    it 'resolves a path against the working directory' do
      { 'src/a.c' => 'src/a.c', './src//a.c' => 'src/a.c', 'src\\a.c' => 'src/a.c', 'src/../a.c' => 'a.c', File.join( @ws, 'a.c' ) => 'a.c' }.each do |text, below|
        expect(described_class.absolute( text )).to eq( File.join( @ws, below ) ), text
      end
      expect(described_class.absolute( '' )).to eq( @ws )
    end

    it 'keeps every character of a name, a space in front too' do
      expect(described_class.absolute( ' a.c' )).to eq( File.join( @ws, ' a.c' ) )
      expect(described_class.absolute( ' src/../ a.c' )).to eq( File.join( @ws, ' a.c' ) )
    end
  end
end
