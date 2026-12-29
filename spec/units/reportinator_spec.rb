# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'rake'
require 'ceedling/constants'
require 'ceedling/reportinator'
require 'fuzz'

describe Reportinator do
  before(:each) do
    @rp = described_class.new
  end

  # ---------------------------------------------------------------------------
  # .generate_duration_string / #generate_duration_string
  # ---------------------------------------------------------------------------

  describe '.generate_duration_string' do
    context 'sub-second durations' do
      it 'returns empty string for zero seconds' do
        expect(described_class.generate_duration_string(0)).to eq('')
      end

      it 'returns singular millisecond for 1 ms' do
        expect(described_class.generate_duration_string(0.001)).to eq('1 millisecond')
      end

      it 'returns plural milliseconds for 500 ms' do
        expect(described_class.generate_duration_string(0.5)).to eq('500 milliseconds')
      end

      it 'returns plural milliseconds for 999 ms' do
        expect(described_class.generate_duration_string(0.999)).to eq('999 milliseconds')
      end
    end

    context 'second-range durations' do
      it 'returns seconds for exactly 1 second' do
        expect(described_class.generate_duration_string(1.0)).to eq('1.0 seconds')
      end

      it 'returns seconds for 1.5 seconds' do
        expect(described_class.generate_duration_string(1.5)).to eq('1.5 seconds')
      end

      it 'returns seconds rounded to precision' do
        expect(described_class.generate_duration_string(1.567, precision: 2)).to eq('1.57 seconds')
        expect(described_class.generate_duration_string(1.567, precision: 1)).to eq('1.6 seconds')
      end
    end

    context 'minute-range durations' do
      it 'returns singular minute for exactly 60 seconds' do
        expect(described_class.generate_duration_string(60.0)).to eq('1 minute')
      end

      it 'returns minute and seconds for 90 seconds' do
        expect(described_class.generate_duration_string(90.0)).to eq('1 minute 30.0 seconds')
      end

      it 'returns plural minutes for exactly 2 minutes' do
        expect(described_class.generate_duration_string(120.0)).to eq('2 minutes')
      end
    end

    context 'hour-range durations' do
      it 'returns singular hour for exactly 1 hour' do
        expect(described_class.generate_duration_string(3600.0)).to eq('1 hour')
      end

      it 'returns hour, minute, and seconds for 1 hour 1 minute 1 second' do
        expect(described_class.generate_duration_string(3661.0)).to eq('1 hour 1 minute 1.0 seconds')
      end

      it 'returns plural hours for exactly 2 hours' do
        expect(described_class.generate_duration_string(7200.0)).to eq('2 hours')
      end
    end

    context 'seconds that round up to a whole minute' do
      it 'carries into the minutes' do
        expect(described_class.generate_duration_string(59.996)).to eq('1 minute')
        expect(described_class.generate_duration_string(119.999)).to eq('2 minutes')
      end

      it 'carries into the hours' do
        expect(described_class.generate_duration_string(3599.999)).to eq('1 hour')
      end

      it 'carries at the requested precision' do
        expect(described_class.generate_duration_string(119.6, precision: 0, abbreviate: true)).to eq('2 mins')
      end
    end

    context 'at the edges of the rounding' do
      it 'keeps a value just under one second in milliseconds' do
        expect( described_class.generate_duration_string( 0.9999 ) ).to eq( '999 milliseconds' )
      end

      it 'carries the minutes and the hours together' do
        expect( described_class.generate_duration_string( 7199.999 ) ).to eq( '2 hours' )
      end

      it 'carries into a day' do
        expect( described_class.generate_duration_string( 86399.999 ) ).to eq( '1 day' )
      end

      it 'rounds at a precision of three' do
        expect( described_class.generate_duration_string( 59.9994, precision: 3 ) ).to eq( '59.999 seconds' )
        expect( described_class.generate_duration_string( 59.9996, precision: 3 ) ).to eq( '1 minute' )
        expect( described_class.generate_duration_string( 1.9996, precision: 3 ) ).to eq( '2.0 seconds' )
      end

      it 'rounds to two places when no precision is given' do
        expect( described_class.generate_duration_string( 1.567 ) ).to eq( '1.57 seconds' )
      end

      it 'drops the most that can be left under one second after a larger unit' do
        expect( described_class.generate_duration_string( 60.999, precision: 3 ) ).to eq( '1 minute' )
        expect( described_class.generate_duration_string( 3600.999, precision: 3 ) ).to eq( '1 hour' )
        expect( described_class.generate_duration_string( 86400.999, precision: 3 ) ).to eq( '1 day' )
      end
    end

    context 'day-range durations' do
      it 'returns singular day for exactly 1 day' do
        expect(described_class.generate_duration_string(86400.0)).to eq('1 day')
      end

      it 'returns plural days for exactly 2 days' do
        expect(described_class.generate_duration_string(172800.0)).to eq('2 days')
      end

      it 'drops sub-second remainder after days' do
        expect(described_class.generate_duration_string(172800.5)).to eq('2 days')
      end
    end

    context 'abbreviation' do
      it 'abbreviates hours to hr/hrs' do
        expect(described_class.generate_duration_string(3600.0, abbreviate: true)).to eq('1 hr')
        expect(described_class.generate_duration_string(7200.0, abbreviate: true)).to eq('2 hrs')
      end

      it 'abbreviates minutes to min/mins' do
        expect(described_class.generate_duration_string(60.0, abbreviate: true)).to eq('1 min')
        expect(described_class.generate_duration_string(120.0, abbreviate: true)).to eq('2 mins')
      end

      it 'abbreviates seconds to secs' do
        expect(described_class.generate_duration_string(1.5, abbreviate: true)).to eq('1.5 secs')
      end

      it 'abbreviates compound duration' do
        expect(described_class.generate_duration_string(3661.0, abbreviate: true)).to eq('1 hr 1 min 1.0 secs')
      end

      it 'does not abbreviate days or milliseconds' do
        expect(described_class.generate_duration_string(86400.0, abbreviate: true)).to eq('1 day')
        expect(described_class.generate_duration_string(0.001, abbreviate: true)).to eq('1 millisecond')
        expect(described_class.generate_duration_string(0.5, abbreviate: true)).to eq('500 milliseconds')
      end
    end
  end

  # A seeded group of random durations, most of them near a unit's boundary. Each is a
  # whole number of ten-thousandths of a second, so its decimal value is exact as a Rational.
  describe '.generate_duration_string over random durations' do
    let(:fuzz) { Fuzz.new( seed_var: 'DURATION_FUZZ_SEED', seed: 959, runs_var: 'DURATION_FUZZ_RUNS', runs: 2000 ) }
    let(:random) { fuzz.random }

    def draw_seconds
      return Rational( random.rand( 3 * 86_400 * 10_000 ), 10_000 ) if random.rand < 0.25

      boundary = [1, 60, 3600, 86_400].sample( random: random ) * random.rand( 1..61 )
      boundary += [0, 60, 3600].sample( random: random ) - [0, 1].sample( random: random )
      return [boundary + Rational( random.rand( -20_000..20_000 ), 10_000 ), 0].max
    end

    # A plain reading of the rules in exact arithmetic. A second or more rounds to the
    # precision first. Whole milliseconds then split into days, hours, minutes and seconds.
    # Under a second is left over only as milliseconds of a duration with nothing larger.
    def exact_duration(seconds, precision, abbreviate)
      seconds = seconds.round( precision ) if seconds >= 1
      rest    = (seconds * 1000).floor
      count   = ->( number, word ) { "#{number} #{word}#{'s' if number > 1}" }

      return (rest.zero? ? '' : count.call( rest, 'millisecond' )) if rest < 1000

      parts = []
      [[86_400_000, 'day', 'day'], [3_600_000, 'hour', 'hr'], [60_000, 'minute', 'min']].each do |size, word, short|
        number, rest = rest.divmod( size )
        parts << count.call( number, abbreviate ? short : word ) if number > 0
      end

      if rest >= 1000
        value = Rational( rest, 1000 ).round( precision )
        parts << "#{precision.zero? ? value.to_i : value.to_f} #{abbreviate ? 'secs' : 'seconds'}"
      end

      return parts.join( ' ' )
    end

    it 'never says 60 seconds, 60 minutes or 24 hours' do
      full_unit = /\b(60(\.0+)? (seconds|secs)|60 (minutes|mins)|24 (hours|hrs))\b/

      fuzz.each_run do
        seconds   = draw_seconds
        precision = random.rand( 0..3 )
        text      = described_class.generate_duration_string( seconds.to_f, precision: precision, abbreviate: random.rand < 0.5 )

        expect( text ).to_not match( full_unit ), "#{seconds.to_f} at precision #{precision}"
      end
    end

    # Precisions of 2 or less only. At 3, the method's Float product can lose a millisecond.
    it 'says what exact arithmetic says' do
      fuzz.each_run do
        seconds    = draw_seconds
        precision  = random.rand( 0..2 )
        abbreviate = random.rand < 0.5
        text       = described_class.generate_duration_string( seconds.to_f, precision: precision, abbreviate: abbreviate )

        expect( text ).to eq( exact_duration( seconds, precision, abbreviate ) ), "#{seconds.to_f} at precision #{precision}"
      end
    end
  end

  describe '#generate_duration_string' do
    it 'delegates to the class method with defaults' do
      expect(@rp.generate_duration_string(90.0)).to eq('1 minute 30.0 seconds')
    end

    it 'passes precision and abbreviate through to the class method' do
      expect(@rp.generate_duration_string(3661.0, precision: 1, abbreviate: true)).to eq('1 hr 1 min 1.0 secs')
    end
  end

  # ---------------------------------------------------------------------------
  # .generate_duration_from_interval / #generate_duration_from_interval
  # ---------------------------------------------------------------------------

  describe '.generate_duration_from_interval' do
    it 'returns empty string when start_time_s is nil' do
      expect(described_class.generate_duration_from_interval(start_time_s: nil, end_time_s: 10.0)).to eq('')
    end

    it 'returns empty string when end_time_s is nil' do
      expect(described_class.generate_duration_from_interval(start_time_s: 5.0, end_time_s: nil)).to eq('')
    end

    it 'returns empty string when both times are nil' do
      expect(described_class.generate_duration_from_interval(start_time_s: nil, end_time_s: nil)).to eq('')
    end

    it 'returns the formatted duration for a valid interval' do
      expect(described_class.generate_duration_from_interval(start_time_s: 0.0, end_time_s: 90.0)).to eq('1 minute 30.0 seconds')
    end

    it 'passes precision through to generate_duration_string' do
      expect(described_class.generate_duration_from_interval(start_time_s: 0.0, end_time_s: 1.567, precision: 1)).to eq('1.6 seconds')
    end

    it 'passes abbreviate through to generate_duration_string' do
      expect(described_class.generate_duration_from_interval(start_time_s: 0.0, end_time_s: 90.0, abbreviate: true)).to eq('1 min 30.0 secs')
    end
  end

  describe '#generate_duration_from_interval' do
    it 'delegates to the class method' do
      expect(@rp.generate_duration_from_interval(start_time_s: 0.0, end_time_s: 60.0)).to eq('1 minute')
    end

    it 'passes precision and abbreviate through' do
      expect(@rp.generate_duration_from_interval(start_time_s: 0.0, end_time_s: 7200.0, abbreviate: true)).to eq('2 hrs')
    end
  end

  # ---------------------------------------------------------------------------
  # .generate_guidance
  # ---------------------------------------------------------------------------

  describe '.generate_guidance' do
    it 'builds every section in order, one blank line apart, ending in one newline' do
      text = described_class.generate_guidance(
        lead:    'The linker output appears to report missing symbols.',
        causes:  ['A test lacks an #include.', 'Paths omit a source file.'],
        notes:   ['Headers name sources.', 'Includes direct the build.'],
        options: ['Doublecheck the #includes.', 'Add the path.'],
        closing: 'See the docs on conventions.'
      )

      expect( text ).to eq( <<~TEXT )
        The linker output appears to report missing symbols.

        HOW THIS HAPPENS:
        • A test lacks an #include.
        • Paths omit a source file.

        NOTES:
        • Headers name sources.
        • Includes direct the build.

        OPTIONS:
        1. Doublecheck the #includes.
        2. Add the path.

        See the docs on conventions.
      TEXT
    end

    context 'with one item in a section' do
      it 'keeps a lone cause on its heading line' do
        expect( described_class.generate_guidance( lead: 'Lead.', causes: ['A cause.'] ) ).to eq( "Lead.\n\nHOW THIS HAPPENS: A cause.\n" )
      end

      it 'gives a lone note the singular heading' do
        expect( described_class.generate_guidance( lead: 'Lead.', notes: ['A note.'] ) ).to eq( "Lead.\n\nNOTE: A note.\n" )
      end

      it 'drops the heading of a lone option' do
        expect( described_class.generate_guidance( lead: 'Lead.', options: ['Do this.'] ) ).to eq( "Lead.\n\nDo this.\n" )
      end
    end

    context 'with nil items and empty sections' do
      it 'drops nil items and numbers only the options present' do
        text = described_class.generate_guidance( options: ['First.', nil, 'Third.', nil] )

        expect( text ).to eq( "OPTIONS:\n1. First.\n2. Third.\n" )
      end

      it 'collapses a section that nil items leave with one item' do
        expect( described_class.generate_guidance( causes: [nil, 'Only cause.'] ) ).to eq( "HOW THIS HAPPENS: Only cause.\n" )
      end

      it 'leaves out empty and all-nil sections' do
        text = described_class.generate_guidance( lead: 'Lead.', causes: [], notes: [nil], options: nil, closing: 'Closing.' )

        expect( text ).to eq( "Lead.\n\nClosing.\n" )
      end

      it 'returns an empty string with nothing to build' do
        expect( described_class.generate_guidance() ).to eq( '' )
      end
    end

    context 'with heading overrides' do
      it 'uses an override plural for two or more items' do
        text = described_class.generate_guidance( causes: ['One.', 'Two.'], headings: { causes: ['POSSIBLE CAUSES', 'POSSIBLE CAUSE'] } )

        expect( text ).to eq( "POSSIBLE CAUSES:\n• One.\n• Two.\n" )
      end

      it 'uses an override singular for one item' do
        text = described_class.generate_guidance( causes: ['One.'], headings: { causes: ['POSSIBLE CAUSES', 'POSSIBLE CAUSE'] } )

        expect( text ).to eq( "POSSIBLE CAUSE: One.\n" )
      end

      it 'uses one String override as both plural and singular' do
        many = described_class.generate_guidance( notes: ['a', 'b'], headings: { notes: 'CANDIDATES' } )
        one  = described_class.generate_guidance( notes: ['a'], headings: { notes: 'CANDIDATES' } )

        expect( many ).to eq( "CANDIDATES:\n• a\n• b\n" )
        expect( one ).to eq( "CANDIDATES: a\n" )
      end

      it 'renames the options heading' do
        text = described_class.generate_guidance( options: ['a', 'b'], headings: { options: 'FIXES' } )

        expect( text ).to eq( "FIXES:\n1. a\n2. b\n" )
      end

      it 'rejects an override for an unknown section' do
        expect { described_class.generate_guidance( notes: ['a'], headings: { advice: 'ADVICE' } ) }.to raise_error( ArgumentError, /advice/ )
      end
    end

    context 'with the lead' do
      it 'joins a multi-line lead given as an Array' do
        text = described_class.generate_guidance( lead: ['First line.', 'Second line.'], options: ['Fix.'] )

        expect( text ).to eq( "First line.\nSecond line.\n\nFix.\n" )
      end

      it 'drops nil lines from an Array lead' do
        text = described_class.generate_guidance( lead: ['First line.', nil], options: ['Fix.'] )

        expect( text ).to eq( "First line.\n\nFix.\n" )
      end

      it 'keeps a lead String holding its own line breaks' do
        text = described_class.generate_guidance( lead: "First line.\nSecond line.", options: ['Fix.'] )

        expect( text ).to eq( "First line.\nSecond line.\n\nFix.\n" )
      end

      it 'starts with the first section when there is no lead' do
        text = described_class.generate_guidance( causes: ['One.', 'Two.'], closing: 'See the docs.' )

        expect( text ).to eq( "HOW THIS HAPPENS:\n• One.\n• Two.\n\nSee the docs.\n" )
      end
    end

    it 'ends in one newline when a lead or closing already ends in one' do
      text = described_class.generate_guidance( lead: "Lead.\n", closing: "Closing.\n" )

      expect( text ).to eq( "Lead.\n\nClosing.\n" )
    end

    it 'keeps one blank line between blocks when a lead or closing ends in several newlines' do
      text = described_class.generate_guidance( lead: "Lead.\n\n", options: ['x'], closing: "Closing.\n\n" )

      expect( text ).to eq( "Lead.\n\nx\n\nClosing.\n" )
    end

    it 'never wraps or indents a long item' do
      item = 'word ' * 40
      text = described_class.generate_guidance( options: [item.strip, 'Short.'] )

      expect( text.lines.first(3) ).to eq( ["OPTIONS:\n", "1. #{item.strip}\n", "2. Short.\n"] )
    end
  end

  # ---------------------------------------------------------------------------
  # #generate_banner
  # ---------------------------------------------------------------------------

  describe '#generate_banner' do
    it 'generates a banner with a width based on a string' do
      expect(@rp.generate_banner("Hello world!")).to eq("------------\nHello world!\n------------\n")
    end

    it 'generates a banner with a fixed width' do
      expect(@rp.generate_banner("Hello world!", 3)).to eq("---\nHello world!\n---\n")
    end
  end

  # ---------------------------------------------------------------------------
  # #generate_heading
  # ---------------------------------------------------------------------------

  describe '#generate_heading' do
    it 'generates a heading with a dash underline matching the message length' do
      expect(@rp.generate_heading("Hello")).to eq("\nHello\n-----")
    end

    it 'strips leading/trailing whitespace when measuring dash count' do
      expect(@rp.generate_heading("  Hi  ")).to eq("\n  Hi  \n--")
    end
  end

  # ---------------------------------------------------------------------------
  # #generate_progress
  # ---------------------------------------------------------------------------

  describe '#generate_progress' do
    it 'appends ellipsis to the message' do
      expect(@rp.generate_progress("Building")).to eq("Building...")
    end
  end

  # ---------------------------------------------------------------------------
  # #generate_module_progress
  # ---------------------------------------------------------------------------

  describe '#generate_module_progress' do
    it 'omits module label when filename matches module name' do
      result = @rp.generate_module_progress(module_name: 'foo', filename: 'foo.c', operation: 'Compiling')
      expect(result).to eq("Compiling foo.c...")
    end

    it 'prepends module label when filename differs from module name' do
      result = @rp.generate_module_progress(module_name: 'bar', filename: 'baz.c', operation: 'Compiling')
      expect(result).to eq("Compiling bar::baz.c...")
    end

    it 'omits module label when filename matches only the last segment of a multi-segment module name' do
      result = @rp.generate_module_progress(module_name: 'test/adc/TestFoo', filename: 'TestFoo.c', operation: 'Compiling')
      expect(result).to eq("Compiling TestFoo.c...")
    end

    it 'prepends the full module name when filename differs from its last segment' do
      result = @rp.generate_module_progress(module_name: 'test/adc/TestFoo', filename: 'MockBar.c', operation: 'Generating mock for')
      expect(result).to eq("Generating mock for test/adc/TestFoo::MockBar.c...")
    end
  end

  # ---------------------------------------------------------------------------
  # #generate_skip_summary
  # ---------------------------------------------------------------------------

  describe '#generate_skip_summary' do
    it 'states the count and default reason, pluralizing the noun' do
      result = @rp.generate_skip_summary(task: 'compilation', count: 4, noun: 'objects')
      expect(result).to eq("Skipping compilation for 4 objects (nothing changed)...")
    end

    it 'singularizes the noun when the count is 1' do
      result = @rp.generate_skip_summary(task: 'compilation', count: 1, noun: 'objects')
      expect(result).to eq("Skipping compilation for 1 object (nothing changed)...")
    end

    it 'uses a custom reason when given' do
      result = @rp.generate_skip_summary(task: 'test execution', count: 3, noun: 'tests', reason: 'reusing cached results')
      expect(result).to eq("Skipping test execution for 3 tests (reusing cached results)...")
    end

    it 'returns nil when nothing was skipped' do
      expect(@rp.generate_skip_summary(task: 'compilation', count: 0, noun: 'objects')).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # #generate_config_walk
  # ---------------------------------------------------------------------------

  describe '#generate_config_walk' do
    it 'formats a list of keys with arrow separators' do
      expect(@rp.generate_config_walk([:foo, :bar, :baz])).to eq(':foo ↳ :bar ↳ :baz')
    end

    it 'returns a single key with no separator' do
      expect(@rp.generate_config_walk([:only])).to eq(':only')
    end

    it 'limits output to depth when depth is positive' do
      expect(@rp.generate_config_walk([:a, :b, :c], 2)).to eq(':a ↳ :b')
    end

    it 'filters out nil keys' do
      expect(@rp.generate_config_walk([:a, nil, :c])).to eq(':a ↳ :c')
    end
  end

end
