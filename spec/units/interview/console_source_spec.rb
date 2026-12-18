# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'ceedling/interview/interview'

describe Interview::ConsoleSource do
  let( :output )   { StringIO.new }
  let( :renderer ) { Interview::Renderer.new( output: output, width: 80 ) }
  let( :choice ) do
    Interview::Choice.new(
      id: 'where', title: 'Where?', options: [[:keep, 'Keep'], [:move, 'Move'], [:drop, 'Drop']],
      default: :move, safe_default: :keep, help: 'Moving is usually right.'
    )
  end
  let( :confirm ) { Interview::Confirm.new( id: 'go', title: 'Go?' ) }
  let( :text ) do
    Interview::TextInput.new( id: 'name', title: 'Name?', validator: ->( t ) { t.include?( ' ' ) ? 'No spaces, please.' : nil } )
  end

  def source_for( *lines )
    return Interview::ConsoleSource.new( input: StringIO.new( lines.join ), output: output )
  end

  def answer( question, *lines )
    return source_for( *lines ).answer( question, renderer )
  end

  it 'is interactive' do
    expect( source_for.interactive? ).to be( true )
  end

  it 'renders the question and prompt, then answers as the person chose' do
    result = answer( choice, "3\n" )

    expect( result.value ).to eq( :drop )
    expect( result ).not_to be_defaulted
    expect( result.source ).to eq( :user )
    expect( result.question_id ).to eq( 'where' )
    expect( output.string ).to include( ' • Where?' )
    expect( output.string ).to include( '   Choice [1-3, ?=help, d=defaults for rest, q=quit] (2): ' )
  end

  it 'shows the legend before the first question only, and a blank line after each answer' do
    source = source_for( "y\n", "n\n" )
    source.answer( confirm, renderer )
    source.answer( confirm, renderer )

    expect( output.string.scan( 'Answer each question with:' ).length ).to eq( 1 )
    expect( output.string ).to start_with( 'Answer each question with:' )
    expect( output.string.index( 'Answer each' ) ).to be < output.string.index( ' • ' + confirm.title )
    expect( output.string ).to end_with( "[Y/n/?/d/q]: \n" )
    expect( output.string.scan( "[Y/n/?/d/q]: \n" ).length ).to eq( 2 )
  end

  it 'ends a question with a blank line however it ends' do
    expect { answer( confirm, "q\n" ) }.to raise_error( Interview::Aborted )
    expect( output.string ).to end_with( "[Y/n/?/d/q]: \n" )
  end

  it 'takes the recommendation on Enter as the person choosing it' do
    result = answer( choice, "\n" )

    expect( result.value ).to eq( :move )
    expect( result ).not_to be_defaulted
    expect( result.source ).to eq( :user )
  end

  it 'strips Windows line endings and surrounding spaces' do
    expect( answer( choice, "  1 \r\n" ).value ).to eq( :keep )
    expect( answer( confirm, "n\r\n" ).value ).to be( false )
    expect( answer( text, "widget\r\n" ).value ).to eq( 'widget' )
  end

  it 'accepts yes and no words for a confirmation' do
    expect( answer( confirm, "YES\n" ).value ).to be( true )
    expect( answer( confirm, "No\n" ).value ).to be( false )
    expect( answer( confirm, "\n" ).value ).to be( true )
  end

  describe 'help' do
    it 'prints the help on ? and asks again' do
      expect( answer( choice, "?\n", "1\n" ).value ).to eq( :keep )
      expect( output.string ).to include( '  Moving is usually right.' )
      expect( output.string.scan( 'Choice [' ).size ).to eq( 2 )
    end

    it 'says so when a question has no help' do
      expect( answer( confirm, "?\n", "y\n" ).value ).to be( true )
      expect( output.string ).to include( 'No further help for this question.' )
    end

    it 'does not count help as an invalid reply' do
      lines = ["?\n"] * 10 + ["y\n"]

      expect( answer( confirm, *lines ).value ).to be( true )
    end
  end

  describe 'invalid replies' do
    it 'explains and asks again' do
      expect( answer( choice, "9\n", "move\n" ).value ).to eq( :move )
      expect( output.string ).to include( "  ! '9' is not a choice. Type a number from 1-3." )
    end

    it 're-asks a text question with the validator message' do
      expect( answer( text, "a b\n", "ab\n" ).value ).to eq( 'ab' )
      expect( output.string ).to include( '  ! No spaces, please.' )
    end

    it 're-asks an empty reply when a text question has no default' do
      expect( answer( text, "\n", "x\n" ).value ).to eq( 'x' )
      expect( output.string ).to include( '  ! An answer is required.' )
    end

    it 'stops after five in a row' do
      expect { answer( confirm, *( ["maybe\n"] * 5 ), "y\n" ) }.to raise_error( Interview::Aborted ) { |error|
        expect( error.reason ).to eq( :invalid_input )
        expect( error.question_id ).to eq( 'go' )
      }
      expect( output.string.scan( 'is not an answer' ).size ).to eq( 5 )
    end

    it 'allows four and then a good answer' do
      expect( answer( confirm, *( ["maybe\n"] * 4 ), "n\n" ).value ).to be( false )
    end
  end

  describe 'controls' do
    it 'signals a request for defaults on d, in either case' do
      expect { answer( choice, "d\n" ) }.to raise_error( Interview::DefaultsRequested )
      expect { answer( confirm, "D\n" ) }.to raise_error( Interview::DefaultsRequested )
    end

    it 'aborts on q' do
      expect { answer( choice, "q\n" ) }.to raise_error( Interview::Aborted ) { |error|
        expect( error.reason ).to eq( :quit )
        expect( error.question_id ).to eq( 'where' )
      }
    end

    it 'aborts when input closes, ending the prompt line' do
      expect { answer( text ) }.to raise_error( Interview::Aborted ) { |error| expect( error.reason ).to eq( :eof ) }
      expect( output.string ).to end_with( ': ' + "\n\n" )
    end

    it 'aborts on an interrupt while waiting for input' do
      input = StringIO.new
      allow( input ).to receive( :gets ).and_raise( Interrupt )
      source = Interview::ConsoleSource.new( input: input, output: output )

      expect { source.answer( confirm, renderer ) }.to raise_error( Interview::Aborted ) { |error|
        expect( error.reason ).to eq( :interrupt )
      }
    end
  end
end
