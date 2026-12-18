# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/interview/interview'

describe Interview::Confirm do
  subject( :question ) { Interview::Confirm.new( id: 'go', title: 'Go?' ) }

  it 'recommends yes and falls back to no by default' do
    expect( question.default ).to be( true )
    expect( question.safe_default ).to be( false )
    expect( question.kind ).to eq( :confirm )
    expect( question.context ).to eq( [] )
    expect( question.help ).to be_nil
  end

  it 'is an immutable value' do
    question = Interview::Confirm.new( id: 'go', title: 'Go?', context: ['a'], help: 'h' )

    expect( question ).to be_frozen
    expect( question.context ).to be_frozen
    expect( question.context.first ).to be_frozen
    expect( question.title ).to be_frozen
    expect( question.help ).to be_frozen
  end

  it 'copies its context so the caller cannot change it afterward' do
    context = [+'line']
    question = Interview::Confirm.new( id: 'go', title: 'Go?', context: context )
    context.first << ' changed'

    expect( question.context ).to eq( ['line'] )
  end

  describe '#parse' do
    it 'accepts y, yes, n, and no in any case' do
      %w[y Y yes YES Yes].each { |word| expect( question.parse( word ) ).to be( true ) }
      %w[n N no NO No].each { |word| expect( question.parse( word ) ).to be( false ) }
    end

    it 'takes the recommendation for an empty reply' do
      expect( question.parse( '' ) ).to be( true )
      expect( Interview::Confirm.new( id: 'go', title: 'Go?', default: false ).parse( '' ) ).to be( false )
    end

    it 'refuses anything else' do
      expect { question.parse( 'maybe' ) }.to raise_error( Interview::InvalidInput, /'maybe' is not an answer/ )
    end
  end

  describe '#coerce' do
    it 'accepts booleans, words, and true/false strings' do
      expect( question.coerce( true ) ).to be( true )
      expect( question.coerce( false ) ).to be( false )
      expect( question.coerce( 'n' ) ).to be( false )
      expect( question.coerce( ' Yes ' ) ).to be( true )
      expect( question.coerce( 'true' ) ).to be( true )
      expect( question.coerce( 'false' ) ).to be( false )
    end

    it 'refuses other values' do
      expect { question.coerce( 7 ) }.to raise_error( Interview::InvalidInput )
    end
  end

  it 'refuses defaults that are not booleans' do
    expect { Interview::Confirm.new( id: 'go', title: 'Go?', default: 'y' ) }.to raise_error( ArgumentError, /'go' default/ )
    expect { Interview::Confirm.new( id: 'go', title: 'Go?', safe_default: nil ) }.to raise_error( ArgumentError, /'go' safe_default/ )
  end
end
