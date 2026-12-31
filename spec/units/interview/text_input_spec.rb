# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/interview/interview'

describe Interview::TextInput do
  let( :no_spaces ) { ->( text ) { text.include?( ' ' ) ? 'Names cannot contain spaces.' : nil } }

  it 'has no defaults and no validator unless given' do
    question = Interview::TextInput.new( id: 'name', title: 'Name?' )

    expect( question.default ).to be_nil
    expect( question.safe_default ).to be_nil
    expect( question.validator ).to be_nil
    expect( question.kind ).to eq( :text )
  end

  describe '#parse' do
    it 'returns the text as typed' do
      expect( Interview::TextInput.new( id: 'name', title: 'Name?' ).parse( 'widget' ) ).to eq( 'widget' )
    end

    it 'takes the default for an empty reply' do
      expect( Interview::TextInput.new( id: 'name', title: 'Name?', default: 'w' ).parse( '' ) ).to eq( 'w' )
    end

    it 'requires an answer when there is no default' do
      question = Interview::TextInput.new( id: 'name', title: 'Name?' )

      expect { question.parse( '' ) }.to raise_error( Interview::InvalidInput, 'An answer is required.' )
    end

    it 'passes the validator message through when it refuses' do
      question = Interview::TextInput.new( id: 'name', title: 'Name?', validator: no_spaces )

      expect( question.parse( 'ok' ) ).to eq( 'ok' )
      expect { question.parse( 'not ok' ) }.to raise_error( Interview::InvalidInput, 'Names cannot contain spaces.' )
    end
  end

  describe '#coerce' do
    it 'treats scripted values as typed text' do
      question = Interview::TextInput.new( id: 'name', title: 'Name?', default: 'd', validator: no_spaces )

      expect( question.coerce( :sym ) ).to eq( 'sym' )
      expect( question.coerce( nil ) ).to eq( 'd' )
      expect { question.coerce( 'a b' ) }.to raise_error( Interview::InvalidInput )
    end
  end

  describe 'construction' do
    it 'holds defaults to the validator' do
      expect {
        Interview::TextInput.new( id: 'name', title: 'Name?', default: 'a b', validator: no_spaces )
      }.to raise_error( ArgumentError, /'name' default "a b"/ )
      expect {
        Interview::TextInput.new( id: 'name', title: 'Name?', safe_default: 'a b', validator: no_spaces )
      }.to raise_error( ArgumentError, /'name' safe_default/ )
    end

    it 'refuses defaults that are not strings' do
      expect { Interview::TextInput.new( id: 'name', title: 'Name?', default: 5 ) }.to raise_error( ArgumentError )
    end
  end
end
