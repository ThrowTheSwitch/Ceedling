# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'ceedling/interview/interview'

describe Interview::Renderer do
  let( :output ) { StringIO.new }
  subject( :renderer ) { Interview::Renderer.new( output: output, width: 30 ) }

  describe '#wrap' do
    it 'leaves a line that fits alone, spacing included' do
      expect( renderer.wrap( 'Line 58  :defines' ) ).to eq( ['Line 58  :defines'] )
    end

    it 'wraps between words at the width' do
      expect( renderer.wrap( 'one two three four five six seven eight' ) ).to eq(
        ['one two three four five six', 'seven eight']
      )
    end

    it 'measures display columns, so wide characters wrap sooner' do
      # Each CJK character and the emoji take two columns
      expect( renderer.wrap( '漢字漢字漢字 漢字漢字漢字 🚀🚀🚀' ) ).to eq( ['漢字漢字漢字 漢字漢字漢字', '🚀🚀🚀'] )
      expect( renderer.wrap( ':defines ↳ :test_widget ↳ :more' ) ).to eq( [':defines ↳ :test_widget ↳', ':more'] )
    end

    it 'indents every line and hangs continuation lines further' do
      lines = renderer.wrap( '! one two three four five six seven', indent: 2, hang: 2 )

      expect( lines ).to eq( ['  ! one two three four five', '    six seven'] )
      lines.each { |line| expect( Unicode::DisplayWidth.of( line ) ).to be <= 30 }
    end

    it 'keeps a line its own leading spaces on every piece' do
      expect( renderer.wrap( '    alpha beta gamma delta epsilon zeta' ) ).to eq(
        ['    alpha beta gamma delta', '    epsilon zeta']
      )
    end

    it 'wraps each line of multi-line text on its own, keeping blank lines' do
      expect( renderer.wrap( "first\n\nsecond" ) ).to eq( ['first', '', 'second'] )
    end

    it 'leaves a word wider than the room whole' do
      long = 'x' * 40

      expect( renderer.wrap( "a #{long} b" ) ).to eq( ['a', long, 'b'] )
    end

    it 'never wraps narrower than its minimum room' do
      narrow = Interview::Renderer.new( output: output, width: 5 )

      expect( narrow.wrap( 'abc def ghi jkl mnop' ) ).to eq( ['abc def ghi jkl mnop'] )
    end

    it 'treats nil as empty' do
      expect( renderer.wrap( nil ) ).to eq( [] )
    end
  end

  describe '#width' do
    it 'uses an explicit width' do
      expect( renderer.width ).to eq( 30 )
    end

    it 'falls back to 80 columns when output is not a terminal' do
      expect( Interview::Renderer.new( output: StringIO.new ).width ).to eq( 80 )
      expect( Interview::Renderer.new( output: Object.new ).width ).to eq( 80 )
    end

    it 'measures a terminal on each use' do
      terminal = double( 'Terminal', tty?: true )
      allow( terminal ).to receive( :winsize ).and_return( [24, 120], [24, 100] )
      renderer = Interview::Renderer.new( output: terminal )

      expect( renderer.width ).to eq( 120 )
      expect( renderer.width ).to eq( 100 )
    end

    it 'falls back to 80 columns when the terminal reports no width or cannot be asked' do
      zero = double( 'Terminal', tty?: true, winsize: [0, 0] )
      expect( Interview::Renderer.new( output: zero ).width ).to eq( 80 )

      broken = double( 'Terminal', tty?: true )
      allow( broken ).to receive( :winsize ).and_raise( Errno::ENOTTY )
      expect( Interview::Renderer.new( output: broken ).width ).to eq( 80 )

      closed = double( 'Terminal', tty?: true )
      allow( closed ).to receive( :winsize ).and_raise( IOError )
      expect( Interview::Renderer.new( output: closed ).width ).to eq( 80 )

      no_winsize = double( 'Terminal', tty?: true )
      expect( Interview::Renderer.new( output: no_winsize ).width ).to eq( 80 )
    end
  end

  describe '#question' do
    let( :renderer ) { Interview::Renderer.new( output: output, width: 80 ) }

    it 'renders a choice with context, numbered options, and the recommendation marked' do
      question = Interview::Choice.new(
        id: 'where', title: 'Where should it go?',
        context: ['Line 58  :defines ↳ :test_widget', 'It looks like a test define.'],
        options: [[:keep, 'Keep where it is'], [:move, 'Move it'], [:drop, 'Drop']],
        default: :move, safe_default: :keep
      )
      renderer.question( question )

      expect( output.string ).to eq( [' • Where should it go?',
                                      '   Line 58  :defines ↳ :test_widget',
                                      '   It looks like a test define.',
                                      '',
                                      '   1) Keep where it is',
                                      '   2) Move it           (recommended)',
                                      '   3) Drop',
                                      '', ''].join( "\n" ) )
    end

    it 'aligns the recommendation after wide labels by display width' do
      question = Interview::Choice.new(
        id: 'w', title: 'W?', options: [[:a, '漢字'], [:b, 'abcdef']], default: :a, safe_default: :b
      )
      renderer.question( question )

      expect( output.string ).to include( "   1) 漢字    (recommended)\n" )
    end

    it 'right-aligns option numbers past nine' do
      options = (1..10).map { |n| [n.to_s, "Option #{n}"] }
      renderer.question( Interview::Choice.new( id: 'n', title: 'N?', options: options, default: '10', safe_default: '1' ) )

      expect( output.string ).to include( "    1) Option 1\n" )
      expect( output.string ).to include( "   10) Option 10  (recommended)\n" )
    end

    it 'renders a confirmation or text question without options' do
      renderer.question( Interview::Confirm.new( id: 'go', title: 'Go?', context: ['Because.'] ) )

      expect( output.string ).to eq( " • Go?\n   Because.\n" )
    end

    it 'wraps a long title under itself' do
      narrow = Interview::Renderer.new( output: output, width: 20 )
      narrow.question( Interview::Confirm.new( id: 'go', title: 'Should this long title wrap?' ) )

      expect( output.string ).to eq( " • Should this long\n   title wrap?\n" )
    end
  end

  describe '#legend' do
    it 'names every kind of reply as a list, then a blank line' do
      Interview::Renderer.new( output: output, width: 80 ).legend

      expect( output.string ).to eq( <<~TEXT )
        Answer each question with:
         • y or n: yes or no; the capital letter is the default (Enter)
         • a number: one of the listed choices
         • ?: more about this question
         • d: take the defaults for every remaining question
         • q: quit

      TEXT
    end

    it 'wraps a long reply under its own text' do
      Interview::Renderer.new( output: output, width: 30 ).legend

      expect( output.string ).to include( " • y or n: yes or no; the\n   capital letter is the\n" )
    end
  end

  describe '#answered' do
    it 'ends a question with a blank line' do
      renderer.answered

      expect( output.string ).to eq( "\n" )
    end
  end

  describe '#prompt' do
    it 'prints without a newline and flushes' do
      expect( output ).to receive( :flush )
      renderer.prompt( Interview::Confirm.new( id: 'go', title: 'Go?' ) )

      expect( output.string ).to eq( '   [Y/n/?/d/q]: ' )
    end

    it 'marks a confirmation default of no' do
      renderer.prompt( Interview::Confirm.new( id: 'go', title: 'Go?', default: false ) )

      expect( output.string ).to eq( '   [y/N/?/d/q]: ' )
    end

    it 'names the range, controls, and recommended number for a choice' do
      renderer.prompt( Interview::Choice.new( id: 'c', title: 'C?', options: [[:a, 'A'], [:b, 'B']], default: :b, safe_default: :a ) )

      expect( output.string ).to eq( '   Choice [1-2, ?=help, d=defaults for rest, q=quit] (2): ' )
    end

    it 'names a single option range as one number' do
      renderer.prompt( Interview::Choice.new( id: 'c', title: 'C?', options: [[:a, 'A']], default: :a, safe_default: :a ) )

      expect( output.string ).to eq( '   Choice [1, ?=help, d=defaults for rest, q=quit] (1): ' )
    end

    it 'shows a text default in brackets, and none when there is none' do
      renderer.prompt( Interview::TextInput.new( id: 't', title: 'T?', default: 'build' ) )
      expect( output.string ).to eq( '   Value (?=help, d=defaults for rest, q=quit) [build]: ' )

      output.truncate( 0 )
      output.rewind
      renderer.prompt( Interview::TextInput.new( id: 't', title: 'T?' ) )
      expect( output.string ).to eq( '   Value (?=help, d=defaults for rest, q=quit): ' )
    end
  end

  describe 'messages' do
    it 'prints help wrapped and indented, or says there is none' do
      renderer.help( Interview::Confirm.new( id: 'go', title: 'Go?', help: 'alpha beta gamma delta epsilon zeta' ) )
      renderer.help( Interview::Confirm.new( id: 'go', title: 'Go?' ) )

      expect( output.string ).to eq( "   alpha beta gamma delta\n   epsilon zeta\n   No further help for this\n   question.\n" )
    end

    it 'marks a problem and hangs its continuation' do
      renderer.problem( 'one two three four five six' )

      expect( output.string ).to eq( "   ! one two three four five\n     six\n" )
    end

    it 'prints a notice indented' do
      renderer.notice( 'Noted.' )

      expect( output.string ).to eq( "   Noted.\n" )
    end
  end
end
