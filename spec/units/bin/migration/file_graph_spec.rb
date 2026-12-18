# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'in_memory_file_wrapper'
require 'migration/file_graph'

describe Migration::FileGraph do
  before( :each ) do
    @dir = File.expand_path( '/w' )
    @files = InMemoryFileWrapper.new( %w[mixins/a.yml mixins/b.yaml c.yml].to_h { |name| [File.join( @dir, name ), "---\n"] } )
  end

  def references(mixins, **extra)
    return described_class.references( { mixins: mixins }.merge( extra ), @dir, @files )
  end

  it 'finds names in the load paths and takes paths from the configuration directory' do
    found = references( { enabled: ['a', 'c.yml', './mixins/a.yml'], load_paths: ['mixins'] } )
    expect( found.map( &:filepath ) ).to eq( [File.join( @dir, 'mixins/a.yml' ), File.join( @dir, 'c.yml' ), File.join( @dir, 'mixins/a.yml' )] )
    expect( found.map( &:name? ) ).to eq( [true, false, false] )
    expect( found.map( &:index ) ).to eq( [0, 1, 2] )
  end

  it 'looks for names with the extension :extension ↳ :yaml sets' do
    expect( references( { enabled: ['b'], load_paths: ['mixins'] } ).first.problem ).to match( /could be found/ )
    expect( references( { enabled: ['b'], load_paths: ['mixins'] }, extension: { yaml: '.yaml' } ).first.filepath ).to eq( File.join( @dir, 'mixins/b.yaml' ) )
  end

  it 'explains entries it cannot follow' do
    found = references( { enabled: ['#{ENV["MIXIN"]}', 'nowhere'], load_paths: ['mixins'] } )
    expect( found.map( &:filepath ) ).to eq( [nil, nil] )
    expect( found.first.problem ).to match( /inline Ruby/ )
    expect( found.last.problem ).to match( /could be found/ )
  end

  it 'does not take a directory for the file a name or path names' do
    @files.mkdir( File.join( @dir, 'mixins', 'd.yml' ) )
    expect( references( { enabled: ['d', 'mixins/d.yml'], load_paths: ['mixins'] } ).map( &:filepath ) ).to eq( [nil, nil] )
  end

  it 'finds nothing without :mixins ↳ :enabled' do
    expect( described_class.references( { project: {} }, @dir, @files ) ).to eq( [] )
    expect( described_class.references( 'text', @dir, @files ) ).to eq( [] )
    expect( references( { enabled: 'a' } ) ).to eq( [] )
  end

  # Takes no file access, so counting references needs none
  it 'lists the enabled entries as written' do
    expect( described_class.enabled( { mixins: { enabled: ['a', 'nowhere'] } } ) ).to eq( ['a', 'nowhere'] )
    expect( described_class.enabled( { mixins: { enabled: 'a' } } ) ).to eq( [] )
    expect( described_class.enabled( 'text' ) ).to eq( [] )
  end

  it 'renames a path in its own style and a name as a path from the configuration directory' do
    output = File.join( @dir, 'mixins/a.1.2.3.yml' )
    rename = ->( text ) { described_class.renamed( Migration::Reference.new( index: 0, text: text ), output, @dir ) }
    expect( rename.call( 'a' ) ).to eq( 'mixins/a.1.2.3.yml' )
    expect( rename.call( 'mixins/a.yml' ) ).to eq( 'mixins/a.1.2.3.yml' )
    expect( rename.call( './mixins/a.yml' ) ).to eq( './mixins/a.1.2.3.yml' )
    expect( described_class.renamed( Migration::Reference.new( index: 0, text: 'c.yml' ), File.join( @dir, 'c.mig.yml' ), @dir ) ).to eq( 'c.mig.yml' )
  end

  # Windows has no relative path between two drives
  it 'shows a path as given when no relative path to it exists' do
    allow_any_instance_of( Pathname ).to receive( :relative_path_from ).and_raise( ArgumentError )
    expect( described_class.display( 'D:/a/b.yml' ) ).to eq( 'D:/a/b.yml' )
  end
end
