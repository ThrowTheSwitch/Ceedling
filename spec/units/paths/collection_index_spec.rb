# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'rake'
require 'ceedling/paths/collection_index'
require 'ceedling/paths/path_list'
require 'ceedling/filesystem/working_dir'

# Everything here is text. The working directory is stubbed, so nothing depends on the disk.
describe CollectionIndex do
  before(:each) do
    @ws = File.expand_path( '/ws' ).sub( /\A[a-z](?=:)/ ) { |drive| drive.upcase }
    WorkingDir.remember( File.join( @ws, 'app' ) )
  end

  after(:each) do
    WorkingDir.forget
  end

  def index(*paths)
    return described_class.new( PathList.new( paths ) )
  end

  # Runs the block as each platform compares letter case. Yields whether it is Windows.
  def on_each_platform
    [true, false].each do |windows|
      stub_const( 'ProjectPaths::WINDOWS', windows )
      yield windows
    end
  end

  describe '.new' do
    it 'takes nothing but a PathList' do
      [Rake::FileList.new( ['src/a.c'] ), ['src/a.c'], nil].each do |list|
        expect { described_class.new( list ) }.to raise_error( ::ArgumentError, /PathList, not #{list.class}/ )
      end
    end

    it 'never changes, even when its list does' do
      list  = PathList.new( ['src/a.c'] )
      index = described_class.new( list )
      list << 'src/b.c'

      expect(index).to be_frozen
      expect(index.files.to_a).to eq( ['src/a.c'] )
      expect(index.trailing( 'b.c' )).to eq( [] )
    end
  end

  describe '#files' do
    it 'gives the files as a frozen PathList, in the order of the list' do
      files = index( 'src/b.c', 'src/a.c', 'lib/b.c' ).files

      expect(files).to be_a( PathList )
      expect(files).to be_frozen
      expect(files.to_a).to eq( ['src/b.c', 'src/a.c', 'lib/b.c'] )
    end
  end

  describe '#trailing' do
    # The first match wins a lookup, so the order decides which file a build uses
    it 'gives every file sharing a name, in the order of the list' do
      expect(index( 'z/x.c', 'other.c', 'a/x.c', 'm/x.c' ).trailing( 'x.c' )).to eq( ['z/x.c', 'a/x.c', 'm/x.c'] )
    end

    it 'narrows them by as much of the path as the text gives' do
      files = index( 'src/drv/x.c', 'lib/drv/x.c', 'src/x.c' )

      expect(files.trailing( 'drv/x.c' )).to eq( ['src/drv/x.c', 'lib/drv/x.c'] )
      expect(files.trailing( 'src/drv/x.c' )).to eq( ['src/drv/x.c'] )
      expect(files.trailing( 'app/src/x.c' )).to eq( [] )
    end

    it 'compares whole segments' do
      files = index( 'src/xuart.h', 'src/xdrv/uart.h' )

      expect(files.trailing( 'uart.h' )).to eq( ['src/xdrv/uart.h'] )
      expect(files.trailing( 'drv/uart.h' )).to eq( [] )
    end

    it 'takes a name holding several dots whole' do
      files = index( 'src/foo.44.c', 'src/foo.c', 'src/44.c' )

      expect(files.trailing( 'foo.44.c' )).to eq( ['src/foo.44.c'] )
      expect(files.trailing( 'foo' )).to eq( [] )
    end

    it 'reads `\\`, `./` and a doubled `/` in the text and in the files alike' do
      files = index( 'src\\drv\\x.c', './lib//drv/./x.c' )

      ['drv/x.c', 'drv\\x.c', './drv//x.c', 'drv/./x.c'].each do |text|
        expect(files.trailing( text )).to eq( ['src\\drv\\x.c', './lib//drv/./x.c'] ), text
      end
    end

    it 'gives every file for text that names no segment' do
      ['', '.', './', '/'].each { |text| expect(index( 'b.c', 'a/b.c' ).trailing( text )).to eq( ['b.c', 'a/b.c'] ), text.inspect }
    end

    it 'tells names and directories apart by letter case on every platform' do
      on_each_platform do |windows|
        files = index( 'a/Foo.c', 'b/foo.c', 'B/bar.c' )

        expect(files.trailing( 'foo.c' )).to eq( ['b/foo.c'] ), "Windows: #{windows}"
        expect(files.trailing( 'Foo.c' )).to eq( ['a/Foo.c'] ), "Windows: #{windows}"
        expect(files.trailing( 'b/bar.c' )).to eq( [] ), "Windows: #{windows}"
      end
    end

    it 'gives a file listed under two spellings once, as first spelled' do
      expect(index( './src/x.c', 'src/x.c' ).trailing( 'x.c' )).to eq( ['./src/x.c'] )
    end

    it 'tells names apart by a space at an end' do
      files = index( ' x.c', 'x.c', 'lib/x.c', 'lib/ x.c' )

      expect(files.trailing( 'x.c' )).to eq( ['x.c', 'lib/x.c'] )
      expect(files.trailing( ' x.c' )).to eq( [' x.c', 'lib/ x.c'] )
    end

    it 'gives an Array the caller may change' do
      files = index( 'src/x.c' )
      ['x.c', ''].each do |text|
        found = files.trailing( text )

        expect(found).to be_an_instance_of( Array )
        found.clear
        expect(files.trailing( text )).to eq( ['src/x.c'] )
      end
    end
  end

  describe '#exact' do
    it 'finds the file at a place, however the place is spelled, as the list spells it' do
      files = index( 'lib/src/x.c', './src/x.c' )

      ['src/x.c', './src//x.c', 'src/drv/../x.c', 'src\\x.c', File.join( @ws, 'app/src/x.c' )].each do |path|
        expect(files.exact( path )).to eq( './src/x.c' ), path
      end
    end

    it 'finds nothing for a path that a file merely ends with' do
      expect(index( 'lib/src/x.c' ).exact( 'src/x.c' )).to be_nil
    end

    it 'tells names apart by a space at an end' do
      files = index( ' x.c', 'x.c' )

      expect(files.exact( 'x.c' )).to eq( 'x.c' )
      expect(files.exact( ' x.c' )).to eq( ' x.c' )
      expect(index( 'x.c' ).exact( ' x.c' )).to be_nil
    end

    it 'gives the first spelling of a file listed under two' do
      expect(index( 'src/x.c', './src/x.c' ).exact( './src/x.c' )).to eq( 'src/x.c' )
    end

    it 'counts letter case on every platform' do
      on_each_platform do |windows|
        expect(index( 'qsrc/Qx.c' ).exact( 'qsrc/qx.c' )).to be_nil, "Windows: #{windows}"
        expect(index( 'qsrc/Qx.c' ).exact( 'qsrc/Qx.c' )).to eq( 'qsrc/Qx.c' ), "Windows: #{windows}"
      end
    end
  end

  describe '#hint_files' do
    it 'gives every file, whatever was sought' do
      files = index( 'src/b.c', 'src/a.c' )

      expect(files.hint_files( 'nope.c' )).to equal( files.files )
    end
  end

  # Random lists of files, each spelled at random from segments the spec keeps. Few names and
  # directories, some differing only in letter case or a space, so many files share one. The reference
  # works on the segments alone, so it shares none of the index's splitting or hashing.
  #
  # The inputs repeat. Set COLLECTION_INDEX_FUZZ_SEED to try others, and
  # COLLECTION_INDEX_FUZZ_RUNS for more of them, each of 10 lookups.
  describe 'fuzzed lookups' do
    let(:fuzz)   { Fuzz.new( seed_var: 'COLLECTION_INDEX_FUZZ_SEED', seed: 1050, runs_var: 'COLLECTION_INDEX_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }
    # On Windows, Ruby gives a path's last segment the letter case it has on the disk, so
    # these are names no drive is likely to hold
    let(:dirs)   { ['qa', 'qb', 'Qa', ' qa', 'qab', '..'] }
    let(:names)  { ['qx.c', 'Qx.c', ' qx.c', 'qx.44.c', 'qqx.c', 'qa'] }

    def draw
      return Array.new( random.rand( 0..3 ) ) { dirs.sample( random: random ) } + [names.sample( random: random )]
    end

    # One of the many texts that name `segments`
    def spell(segments)
      return ['', './', '.\\'].sample( random: random ) + segments.inject { |text, segment| text + ['/', '/', '/', '\\', '//', '/./'].sample( random: random ) + segment }
    end

    # The place `segments` name from the working directory, as segments below the root.
    # Nothing lies above the root.
    def place(segments)
      return segments.each_with_object( %w[ws app] ) { |segment, reached| segment == '..' ? reached.pop : reached.push( segment ) }
    end

    # What a list keeps: the first spelling of each place, where Windows ignores letter case
    def kept(files)
      return files.uniq { |segments, _| ProjectPaths::WINDOWS ? place( segments ).map( &:downcase ) : place( segments ) }
    end

    it 'gives the same files, in the same order, as reading the whole list' do
      fuzz.each_run do
        files = Array.new( random.rand( 0..14 ) ) { draw.then { |segments| [segments, spell( segments )] } }
        index = index( *files.map( &:last ) )
        files = kept( files )

        10.times do
          sought = random.rand( 3 ).zero? || files.empty? ? draw : files.sample( random: random ).first
          tail   = sought.last( random.rand( 0..sought.length ) )
          text   = tail.empty? ? ['', './', '.'].sample( random: random ) : spell( tail )
          path   = spell( sought )

          expect(index.trailing( text )).to eq( files.select { |segments, _| segments.last( tail.length ) == tail }.map( &:last ) ), "trailing #{text}"
          expect(index.exact( path )).to eq( files.find { |segments, _| place( segments ) == place( sought ) }&.last ), "exact #{path}"
        end
      end
    end
  end
end
