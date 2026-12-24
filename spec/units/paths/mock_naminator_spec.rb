# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/paths/mock_naminator'

describe MockNaminator do

  def mock_name(text, prefix: 'mock_', suffix: '')
    return described_class.mock_name( text, prefix: prefix, suffix: suffix )
  end

  def mocked(text, prefix: 'mock_', suffix: '')
    return described_class.mocked_header_text( text, prefix: prefix, suffix: suffix )
  end

  describe '.mock_name' do
    it 'puts the prefix before the stem and the suffix after it, ahead of the extension' do
      expect(mock_name( 'foo.h' )).to eq( 'mock_foo.h' )
      expect(mock_name( 'foo.hpp', suffix: '_sfx' )).to eq( 'mock_foo_sfx.hpp' )
      expect(mock_name( 'foo.h', prefix: '', suffix: '_mock' )).to eq( 'foo_mock.h' )
    end

    it 'names a mock after the header itself when both are empty' do
      expect(mock_name( 'foo.h', prefix: '' )).to eq( 'foo.h' )
    end

    it 'takes only the last extension off the stem' do
      expect(mock_name( 'foo.x.h', suffix: '_sfx' )).to eq( 'mock_foo.x_sfx.h' )
    end

    it 'adds the suffix whatever the stem already ends in' do
      expect(mock_name( 'motor_hw.h', suffix: '_hw' )).to eq( 'mock_motor_hw_hw.h' )
    end

    it 'keeps the directory as it is written' do
      ['drivers/', './', '../', './drivers/../hal/', '/abs/', 'a//b/'].each do |dir|
        expect(mock_name( "#{dir}foo.h", suffix: '_sfx' )).to eq( "#{dir}mock_foo_sfx.h" )
      end
    end

    it 'names a glob for every mock of an extension' do
      expect(mock_name( '*.c', suffix: '_sfx' )).to eq( 'mock_*_sfx.c' )
    end
  end

  describe '.mocked_header_text' do
    it 'takes the prefix and the suffix off the stem' do
      expect(mocked( 'mock_foo.h' )).to eq( 'foo.h' )
      expect(mocked( 'mock_foo_sfx.h', suffix: '_sfx' )).to eq( 'foo.h' )
      expect(mocked( 'foo_mock.hpp', prefix: '', suffix: '_mock' )).to eq( 'foo.hpp' )
    end

    it 'takes each off once' do
      expect(mocked( 'mock_mock_foo_sfx_sfx.h', suffix: '_sfx' )).to eq( 'mock_foo_sfx.h' )
    end

    it 'keeps the directory as it is written' do
      ['drivers/', './', '../', './drivers/../hal/', '/abs/', 'a//b/'].each do |dir|
        expect(mocked( "#{dir}mock_foo_sfx.h", suffix: '_sfx' )).to eq( "#{dir}foo.h" )
      end
    end

    it 'is nil for a filename that lacks either one' do
      ['foo.h', 'mock_foo.h', 'foo_sfx.h', 'drivers/foo.h'].each do |text|
        expect(mocked( text, suffix: '_sfx' )).to be_nil, text
      end
    end

    it 'finds no prefix in a directory, nor in the middle of a filename' do
      ['mock_board/gpio.c', 'hal_mock_bus.c'].each { |text| expect(mocked( text )).to be_nil, text }
    end

    it 'finds no suffix past the last extension or in the extension itself' do
      expect(mocked( 'mock_foo.h_sfx', suffix: '_sfx' )).to be_nil
      expect(mocked( 'mock_foo_sfx.x.h', suffix: '_sfx' )).to be_nil
      expect(mocked( 'mock_foo.h', suffix: '.h' )).to be_nil
    end

    # `moc` and `cock` would both have to claim the middle `c`
    it 'is nil when the prefix and the suffix would share characters' do
      expect(mocked( 'mocock.h', prefix: 'moc', suffix: 'cock' )).to be_nil
      expect(mocked( 'moccock.h', prefix: 'moc', suffix: 'cock' )).to eq( '.h' )
    end

    it 'finds a header with no stem in a name made of the prefix alone' do
      expect(mocked( 'mock_.h' )).to eq( '.h' )
    end

    it 'takes every name for a mock when both are empty' do
      expect(mocked( 'drivers/foo.h', prefix: '' )).to eq( 'drivers/foo.h' )
    end

    it 'reads a dot in the prefix or the suffix as a dot alone' do
      expect(mocked( 'Mock.foo.h', prefix: 'Mock.' )).to eq( 'foo.h' )
      expect(mocked( 'Mockxfoo.h', prefix: 'Mock.' )).to be_nil
      expect(mocked( 'foo.mock.h', prefix: '', suffix: '.mock' )).to eq( 'foo.h' )
      expect(mocked( 'fooxmock.h', prefix: '', suffix: '.mock' )).to be_nil
    end

    # The dot begins the extension there, which leaves a stem of `Mock`
    it 'is nil for a filename whose only dot ends the prefix' do
      expect(mocked( 'Mock.h', prefix: 'Mock.' )).to be_nil
    end
  end

  describe '.mock_name?' do
    it 'is true only for a filename with both the prefix and the suffix' do
      expect(described_class.mock_name?( 'drivers/mock_foo_sfx.h', prefix: 'mock_', suffix: '_sfx' )).to be true
      expect(described_class.mock_name?( 'drivers/mock_foo.h', prefix: 'mock_', suffix: '_sfx' )).to be false
      expect(described_class.mock_name?( 'drivers/foo_sfx.h', prefix: 'mock_', suffix: '_sfx' )).to be false
    end
  end

  # A caller that forgets one would misread every name in a project that sets it
  it 'requires both the prefix and the suffix' do
    [:mock_name, :mocked_header_text, :mock_name?].each do |function|
      expect { described_class.public_send( function, 'foo.h', prefix: 'mock_' ) }.to raise_error( ::ArgumentError, /suffix/ )
      expect { described_class.public_send( function, 'foo.h', suffix: '_sfx' ) }.to raise_error( ::ArgumentError, /prefix/ )
    end
  end

  # Any prefix, suffix and header an #include can spell. A header has a stem and an extension.
  describe 'with random names' do
    let(:fuzz)   { Fuzz.new( seed_var: 'MOCK_NAMINATOR_FUZZ_SEED', seed: 1446, runs_var: 'MOCK_NAMINATOR_FUZZ_RUNS', runs: 2000 ) }
    let(:random) { fuzz.random }

    # Few characters, so a random stem often holds the prefix or the suffix
    def word(length)
      return Array.new( random.rand( length ) ) { %w[a b M m o c k _ - . 2].sample( random: random ) }.join
    end

    def affixes
      return { prefix: '', suffix: '' } if random.rand( 10 ).zero?

      return { prefix: word( 0..4 ), suffix: word( 0..4 ) }
    end

    # Half the stems are pieces of the prefix and the suffix, which reach the names the two
    # nearly fill or would have to share. A leading dot would leave a stem of dots alone
    # without its extension.
    def stem(prefix:, suffix:)
      pieces = [prefix, suffix, prefix[0, 2], prefix[1..], suffix[0, 2], suffix[1..], word( 1..1 )].map( &:to_s )
      text   = random.rand( 2 ).zero? ? word( 1..6 ) : Array.new( random.rand( 1..3 ) ) { pieces.sample( random: random ) }.join
      return text.empty? ? 'x' : text.sub( /\A\.+/, 'x' )
    end

    def directory
      return Array.new( random.rand( 0..2 ) ) { "#{%w[a .. . drivers mock_x].sample( random: random )}/" }.join
    end

    it 'forms each mock name from its parts, finds the header in it, and knows a mock by both parts' do
      fuzz.each_run do
        names  = affixes
        dir    = directory
        stem   = stem( **names )
        ext    = %w[.h .hpp .c].sample( random: random )
        header = "#{dir}#{stem}#{ext}"
        mock   = described_class.mock_name( header, **names )
        inputs = "#{header.inspect} with #{names}"

        expect(mock).to eq( "#{dir}#{names[:prefix]}#{stem}#{names[:suffix]}#{ext}" ), inputs
        expect(described_class.mocked_header_text( mock, **names )).to eq( header ), inputs

        # The same rule as a pattern, in which the two can't share a character either
        pattern = /\A#{Regexp.escape( names[:prefix] )}.*#{Regexp.escape( names[:suffix] )}\z/
        expect(described_class.mock_name?( header, **names )).to be( stem.match?( pattern ) ), inputs
      end
    end
  end

end
