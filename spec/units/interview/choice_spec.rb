# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/interview/interview'

describe Interview::Choice do
  let( :options ) { [[:keep, 'Keep it'], ['move', 'Move it'], [:drop, 'Drop it']] }

  subject( :question ) do
    Interview::Choice.new( id: 'where', title: 'Where?', options: options, default: 'move', safe_default: :keep )
  end

  it 'holds frozen options, defaults, and its kind' do
    expect( question.options ).to eq( options )
    expect( question.options ).to be_frozen
    expect( question.options.first ).to be_frozen
    expect( question.default ).to eq( 'move' )
    expect( question.safe_default ).to eq( :keep )
    expect( question.kind ).to eq( :choice )
  end

  it 'numbers options from 1' do
    expect( question.number_of( :keep ) ).to eq( 1 )
    expect( question.number_of( :drop ) ).to eq( 3 )
  end

  describe '#parse' do
    it 'accepts an option number' do
      expect( question.parse( '1' ) ).to eq( :keep )
      expect( question.parse( '3' ) ).to eq( :drop )
    end

    it 'accepts an option value typed out' do
      expect( question.parse( 'drop' ) ).to eq( :drop )
      expect( question.parse( 'move' ) ).to eq( 'move' )
    end

    it 'takes the recommendation for an empty reply' do
      expect( question.parse( '' ) ).to eq( 'move' )
    end

    it 'refuses numbers out of range and unknown words' do
      %w[0 4 99 sideways].each do |text|
        expect { question.parse( text ) }.to raise_error( Interview::InvalidInput, /Type a number from 1-3/ )
      end
    end

    it 'names a single option range as one number' do
      single = Interview::Choice.new( id: 'one', title: 'One?', options: [[:only, 'Only']], default: :only, safe_default: :only )

      expect { single.parse( '2' ) }.to raise_error( Interview::InvalidInput, /from 1\./ )
    end
  end

  describe '#coerce' do
    it 'matches values leniently through their string form' do
      expect( question.coerce( 'keep' ) ).to eq( :keep )
      expect( question.coerce( :move ) ).to eq( 'move' )
      expect( question.coerce( ' drop ' ) ).to eq( :drop )
    end

    it 'refuses option numbers, which would change meaning if options were reordered' do
      expect { question.coerce( '1' ) }.to raise_error( Interview::InvalidInput, /'1' is not one of keep, move, drop/ )
    end
  end

  describe 'construction' do
    it 'refuses a default or safe default that is not an option value' do
      expect {
        Interview::Choice.new( id: 'where', title: 'Where?', options: options, default: :elsewhere, safe_default: :keep )
      }.to raise_error( ArgumentError, /'where' default :elsewhere/ )
      expect {
        Interview::Choice.new( id: 'where', title: 'Where?', options: options, default: :keep, safe_default: 'keep' )
      }.to raise_error( ArgumentError, /'where' safe_default "keep"/ )
    end

    it 'refuses an empty option list' do
      expect {
        Interview::Choice.new( id: 'where', title: 'Where?', options: [], default: :keep, safe_default: :keep )
      }.to raise_error( ArgumentError, /at least one option/ )
    end

    it 'refuses options that are not pairs' do
      expect {
        Interview::Choice.new( id: 'where', title: 'Where?', options: [[:keep]], default: :keep, safe_default: :keep )
      }.to raise_error( ArgumentError, /not a \[value, label\] pair/ )
      expect {
        Interview::Choice.new( id: 'where', title: 'Where?', options: [:keep], default: :keep, safe_default: :keep )
      }.to raise_error( ArgumentError, /not a \[value, label\] pair/ )
    end
  end
end
