# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'ceedling/interview/interview'

describe Interview::Session do
  let( :output ) { StringIO.new }
  let( :renderer ) { Interview::Renderer.new( output: output, width: 80 ) }
  let( :confirm ) { Interview::Confirm.new( id: 'go', title: 'Go?' ) }
  let( :choice ) do
    Interview::Choice.new( id: 'where', title: 'Where?', options: [[:keep, 'Keep'], [:move, 'Move']], default: :move, safe_default: :keep )
  end
  let( :text ) { Interview::TextInput.new( id: 'name', title: 'Name?', default: 'w', safe_default: 'safe' ) }

  def console_session( *lines )
    source = Interview::ConsoleSource.new( input: StringIO.new( lines.join ), output: output )
    return Interview::Session.new( source: source, renderer: renderer )
  end

  it 'uses a default renderer when none is given' do
    expect( Interview::Session.new( source: Interview::DefaultsSource.new ).renderer ).to be_a( Interview::Renderer )
  end

  it 'reports whether its source is interactive' do
    expect( console_session.interactive? ).to be( true )
    expect( Interview::Session.new( source: Interview::DefaultsSource.new ).interactive? ).to be( false )
  end

  it 'asks each question through its source and records a transcript' do
    session = Interview::Session.new( source: Interview::ScriptedSource.new( answers: { 'go' => 'n' } ), renderer: renderer )

    expect( session.ask( confirm ).value ).to be( false )
    expect( session.ask( choice ).value ).to eq( :keep )
    expect( session.transcript ).to eq( [
      { id: 'go', title: 'Go?', answer: false, defaulted: false, source: :scripted },
      { id: 'where', title: 'Where?', answer: :keep, defaulted: true, source: :default }
    ] )
  end

  it 'hands out a frozen copy of the transcript' do
    session = Interview::Session.new( source: Interview::DefaultsSource.new )
    session.ask( confirm )
    transcript = session.transcript

    expect( transcript ).to be_frozen
    expect( transcript.first ).to be_frozen
    session.ask( choice )
    expect( transcript.size ).to eq( 1 )
    expect( session.transcript.size ).to eq( 2 )
  end

  it 'switches to safe defaults for the current and every later question on d' do
    session = console_session( "2\n", "d\n", "never read\n" )

    first = session.ask( choice )
    second = session.ask( confirm )
    third = session.ask( text )

    expect( first.value ).to eq( :move )
    expect( first.source ).to eq( :user )
    expect( [second.value, second.source, second.defaulted?] ).to eq( [false, :default, true] )
    expect( [third.value, third.source, third.defaulted?] ).to eq( ['safe', :default, true] )
    expect( session.interactive? ).to be( false )
    expect( output.string ).to include( 'Taking safe defaults for this and all remaining questions.' )
    expect( output.string ).not_to include( '? Name?' )
    expect( session.transcript.map { |entry| entry[:defaulted] } ).to eq( [false, true, true] )
  end

  it 'lets Aborted reach the consumer without recording the question' do
    session = console_session( "q\n" )

    expect { session.ask( confirm ) }.to raise_error( Interview::Aborted )
    expect( session.transcript ).to be_empty
  end

  describe '.for_console' do
    let( :input ) { StringIO.new( "y\n" ) }

    def source_of( session )
      return session.instance_variable_get( :@source )
    end

    it 'prompts when both input and output are terminals' do
      allow( input ).to receive( :tty? ).and_return( true )
      allow( output ).to receive( :tty? ).and_return( true )
      session = Interview::Session.for_console( input: input, output: output )

      expect( session ).to be_interactive
      expect( source_of( session ) ).to be_a( Interview::ConsoleSource )
      expect( session.renderer.output ).to be( output )
      expect( session.ask( confirm ).source ).to eq( :user )
    end

    it 'takes safe defaults when told not to prompt, even at a terminal' do
      allow( input ).to receive( :tty? ).and_return( true )
      allow( output ).to receive( :tty? ).and_return( true )

      expect( Interview::Session.for_console( input: input, output: output, non_interactive: true ) ).not_to be_interactive
    end

    it 'takes safe defaults when either end is not a terminal' do
      allow( input ).to receive( :tty? ).and_return( true )
      expect( Interview::Session.for_console( input: input, output: output ) ).not_to be_interactive

      allow( input ).to receive( :tty? ).and_return( false )
      allow( output ).to receive( :tty? ).and_return( true )
      expect( Interview::Session.for_console( input: input, output: output ) ).not_to be_interactive
    end

    it 'takes safe defaults for streams that cannot say whether they are terminals' do
      session = Interview::Session.for_console( input: Object.new, output: output )

      expect( session ).not_to be_interactive
      expect( session.ask( confirm ) ).to be_defaulted
    end

    it 'defaults to the standard streams' do
      session = Interview::Session.for_console

      expect( session.renderer.output ).to be( $stdout )
    end
  end
end
