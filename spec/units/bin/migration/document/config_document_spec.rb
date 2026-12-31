# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'

describe Migration::ConfigDocument do
  include MigrationHelper

  let(:doc) { migration_document( ":project:\n  :list:\n    - a\n  :none:\n:base: &b\n  :k: 1\n:use:\n  <<: *b\n" ) }

  it 'holds the text, the index, and the loaded data' do
    expect( doc.lines.first ).to eq( ':project:' )
    expect( doc.filename ).to eq( 'project.yml' )
    expect( doc.data[:project][:list] ).to eq( ['a'] )
    expect( doc.comments ).to be_a( Migration::CommentMap )
    expect( doc.style ).to be_a( Migration::StyleProfile )
  end

  it 'loads an empty file as an empty Hash' do
    expect( migration_document( '' ).data ).to eq( {} )
    expect( migration_document( "# nothing\n" ).data ).to eq( {} )
  end

  it 'answers whether a path has text of its own' do
    expect( doc.present?( [:project, :list, 0] ) ).to be( true )
    expect( doc.present?( [:project, :list, 1] ) ).to be( false )
    expect( doc.value( [:project, :list, 1], :none ) ).to eq( :none )
    expect( doc.value( [:project, :list, -1], :none ) ).to eq( :none )
    expect( doc.indirect?( [:project, :list, 1] ) ).to be( false )
    expect( doc.present?( [:project, :missing] ) ).to be( false )
    expect( doc.children( [:project] ).map( &:key ) ).to eq( [:list, :none] )
  end

  it 'reads values with a default only for absent paths' do
    expect( doc.value( [:project, :list, 0] ) ).to eq( 'a' )
    expect( doc.value( [:project, :none], :default ) ).to be_nil
    expect( doc.value( [:project, :missing], :default ) ).to eq( :default )
    expect( doc.value( [:project, :list, 7], :default ) ).to eq( :default )
    expect( doc.value( [:project, :list, -1], :default ) ).to eq( :default )
    expect( doc.value( [:project, :list, 0, :deeper], :default ) ).to eq( :default )
    expect( doc.value( [] ) ).to eq( doc.data )
  end

  it 'calls a merged key indirect: in the data, with no text of its own' do
    expect( doc.indirect?( [:use, :k] ) ).to be( true )
    expect( doc.indirect?( [:base, :k] ) ).to be( false )
    expect( doc.indirect?( [:use, :missing] ) ).to be( false )
  end

  it 'builds a new snapshot from edited lines, leaving itself unchanged' do
    edited = doc.with_lines( [':project:', '  :list: []'], loader: migration_loader )
    expect( edited.data ).to eq( { project: { list: [] } } )
    expect( edited.filename ).to eq( 'project.yml' )
    expect( doc.data[:project][:list] ).to eq( ['a'] )
  end

  it 'reports a syntax error as a ParseError' do
    expect { migration_document( ":a: [\n" ) }.to raise_error( Migration::ParseError )
  end

  it 'reports a type safe loading refuses as a ParseError' do
    expect { migration_document( ":a: !ruby/object:Object {}\n" ) }.to raise_error( Migration::ParseError )
  end

  it 'is frozen' do
    expect( doc ).to be_frozen
  end
end
