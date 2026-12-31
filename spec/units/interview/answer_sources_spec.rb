# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'ceedling/interview/interview'

describe 'Interview answer sources' do
  let( :renderer ) { Interview::Renderer.new( output: StringIO.new, width: 80 ) }
  let( :confirm )  { Interview::Confirm.new( id: 'go', title: 'Go?' ) }
  let( :choice ) do
    Interview::Choice.new( id: 'where', title: 'Where?', options: [[:keep, 'Keep'], ['move', 'Move']], default: 'move', safe_default: :keep )
  end
  let( :text ) do
    Interview::TextInput.new( id: :name, title: 'Name?', default: 'w', safe_default: 'safe',
                              validator: ->( t ) { t.empty? ? 'empty' : nil } )
  end

  describe Interview::DefaultsSource do
    subject( :source ) { Interview::DefaultsSource.new }

    it 'is not interactive' do
      expect( source.interactive? ).to be( false )
    end

    it 'answers every question with its safe default, marked defaulted' do
      [[confirm, false], [choice, :keep], [text, 'safe']].each do |question, value|
        answer = source.answer( question, renderer )

        expect( answer.question_id ).to eq( question.id )
        expect( answer.value ).to eq( value )
        expect( answer ).to be_defaulted
        expect( answer.source ).to eq( :default )
      end
    end

    it 'answers nil for a text question with no safe default' do
      expect( source.answer( Interview::TextInput.new( id: 'n', title: 'N?' ), renderer ).value ).to be_nil
    end

    it 'prints nothing' do
      output = StringIO.new
      source.answer( confirm, Interview::Renderer.new( output: output ) )

      expect( output.string ).to be_empty
    end
  end

  describe Interview::ScriptedSource do
    it 'is not interactive' do
      expect( Interview::ScriptedSource.new( answers: {} ).interactive? ).to be( false )
    end

    it 'answers from the script, coerced like typed replies' do
      source = Interview::ScriptedSource.new( answers: { 'go' => 'n', 'where' => 'keep', 'name' => 'widget' } )

      [[confirm, false], [choice, :keep], [text, 'widget']].each do |question, value|
        answer = source.answer( question, renderer )

        expect( answer.question_id ).to eq( question.id )
        expect( answer.value ).to eq( value )
        expect( answer ).not_to be_defaulted
        expect( answer.source ).to eq( :scripted )
      end
    end

    it 'matches question ids and option values across Strings and Symbols' do
      source = Interview::ScriptedSource.new( answers: { go: true, where: :move, 'name' => :widget } )

      expect( source.answer( confirm, renderer ).value ).to be( true )
      expect( source.answer( choice, renderer ).value ).to eq( 'move' )
      expect( source.answer( text, renderer ).value ).to eq( 'widget' )
    end

    it 'falls back to the safe default for a missing answer, reported as a default' do
      answer = Interview::ScriptedSource.new( answers: {} ).answer( choice, renderer )

      expect( answer.value ).to eq( :keep )
      expect( answer ).to be_defaulted
      expect( answer.source ).to eq( :default )
    end

    it 'raises naming the question when told to for a missing answer' do
      source = Interview::ScriptedSource.new( answers: {}, fallback: :raise )

      expect { source.answer( choice, renderer ) }.to raise_error( KeyError, /'where'/ )
    end

    it 'refuses an invalid scripted value, naming the question' do
      expect {
        Interview::ScriptedSource.new( answers: { 'where' => 'sideways' } ).answer( choice, renderer )
      }.to raise_error( ArgumentError, /Scripted answer for 'where' is invalid: 'sideways' is not one of keep, move/ )
      expect {
        Interview::ScriptedSource.new( answers: { 'go' => 'perhaps' } ).answer( confirm, renderer )
      }.to raise_error( ArgumentError, /'go'/ )
      expect {
        Interview::ScriptedSource.new( answers: { 'name' => 'a' }.merge( 'name' => '' ) ).answer(
          Interview::TextInput.new( id: 'name', title: 'N?', validator: ->( t ) { t == 'a' ? nil : 'only a' } ), renderer
        )
      }.to raise_error( ArgumentError, /'name' is invalid: An answer is required/ )
    end

    it 'refuses an unknown fallback' do
      expect { Interview::ScriptedSource.new( answers: {}, fallback: :guess ) }.to raise_error( ArgumentError, /guess/ )
    end
  end
end
