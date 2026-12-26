# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/paths/matchinator'
require 'ceedling/filesystem/working_dir'

# The working directory is stubbed, so nothing here depends on the disk. Examples of drives run on
# Windows alone, since only there does Ruby resolve one. Other Windows examples run
# anywhere, with the platform stubbed.
describe Matchinator do
  before(:each) do
    @ws = File.expand_path( '/ws' ).sub( /\A[a-z](?=:)/ ) { |drive| drive.upcase }
    WorkingDir.remember( File.join( @ws, 'app' ) )
  end

  after(:each) do
    WorkingDir.forget
  end

  def on_windows
    stub_const( 'ProjectPaths::WINDOWS', true )
  end

  def off_windows
    stub_const( 'ProjectPaths::WINDOWS', false )
  end

  describe '.segments' do
    it 'splits at either separator, dropping empty and `.` segments' do
      expect(described_class.segments( './src//drv\\uart/./x.h/' )).to eq( ['src', 'drv', 'uart', 'x.h'] )
    end

    it 'finds none in a path that names no directory' do
      ['', '.', '/', '//', nil].each { |path| expect(described_class.segments( path )).to eq( [] ), path.inspect }
    end

    it 'keeps `..`, a drive, and names that only begin with a dot' do
      expect(described_class.segments( '..' )).to eq( ['..'] )
      expect(described_class.segments( 'C:/a' )).to eq( ['C:', 'a'] )
      expect(described_class.segments( '.git/..a/b.' )).to eq( ['.git', '..a', 'b.'] )
    end
  end

  describe '.ends_with?' do
    it 'compares the last segments, in order' do
      expect(described_class.ends_with?( %w[src a b.h], %w[a b.h] )).to be true
      expect(described_class.ends_with?( %w[src a b.h], %w[b.h a] )).to be false
      expect(described_class.ends_with?( %w[src a b.h], %w[src a] )).to be false
    end

    it 'finds no tail longer than the segments themselves' do
      expect(described_class.ends_with?( %w[b.h], %w[a b.h] )).to be false
    end

    it 'matches a tail as long as the segments themselves' do
      expect(described_class.ends_with?( %w[a b.h], %w[a b.h] )).to be true
    end

    it 'takes the rule for letter case it is given' do
      expect(described_class.ends_with?( %w[src a b.h], %w[a b.h], key: Matchinator::EXACT )).to be true
      expect(described_class.ends_with?( %w[src A b.h], %w[a B.h], key: Matchinator::FOLD )).to be true
      expect(described_class.ends_with?( %w[src A b.h], %w[a B.h], key: Matchinator::EXACT )).to be false
    end

    it "follows the platform's letter case by default" do
      off_windows
      expect(described_class.ends_with?( %w[src A], %w[a] )).to be false

      on_windows
      expect(described_class.ends_with?( %w[src A], %w[a] )).to be true
    end
  end

  describe '.shared_ending' do
    it 'gives the segments both paths end with, in order' do
      expect(described_class.shared_ending( 'src/drv/uart.c', './lib\\drv/uart.c' )).to eq( %w[drv uart.c] )
      expect(described_class.shared_ending( 'uart.c', 'src/drv/uart.c' )).to eq( %w[uart.c] )
      expect(described_class.shared_ending( 'src/a.c', 'src/a.c' )).to eq( %w[src a.c] )
    end

    it 'gives none for paths whose last segments differ, or no path' do
      expect(described_class.shared_ending( 'src/a.c', 'src/b.c' )).to eq( [] )
      expect(described_class.shared_ending( '', 'src/b.c' )).to eq( [] )
    end
  end

  describe '.trailing?' do
    it 'matches whole trailing segments, however either path is separated' do
      expect(described_class.trailing?( 'src/drivers/uart/x.h', 'uart\\x.h' )).to be true
      expect(described_class.trailing?( 'src/a/./b.h', 'a//b.h' )).to be true
    end

    it 'is not taken in by a directory whose name ends with the same text' do
      expect(described_class.trailing?( 'src/drivers/xuart', 'uart' )).to be false
    end

    it 'compares `..` as a segment, so a caller resolves it first' do
      expect(described_class.trailing?( 'src/a/b.h', '../b.h' )).to be false
    end

    it 'matches any path when the text names no segment' do
      expect(described_class.trailing?( 'src/a.h', '' )).to be true
      expect(described_class.trailing?( 'src/a.h', '.' )).to be true
    end

    it 'takes the rule for letter case it is given' do
      expect(described_class.trailing?( 'src/UART/x.h', 'uart/x.h', key: Matchinator::FOLD )).to be true
      expect(described_class.trailing?( 'src/UART/x.h', 'uart/x.h', key: Matchinator::EXACT )).to be false
    end

    it "follows the platform's letter case by default" do
      off_windows
      expect(described_class.trailing?( 'src/UART', 'uart' )).to be false

      on_windows
      expect(described_class.trailing?( 'src/UART', 'uart' )).to be true
    end
  end

  describe '.contains?' do
    it 'holds a directory itself and everything below it' do
      expect(described_class.contains?( 'build', 'build' )).to be true
      expect(described_class.contains?( 'build', './build/test/x.c' )).to be true
    end

    it "holds nothing that only begins with the directory's text, and nothing above it" do
      expect(described_class.contains?( 'build', 'build2/x' )).to be false
      expect(described_class.contains?( '.', '..' )).to be false
    end

    it 'takes the rule for letter case it is given' do
      expect(described_class.contains?( 'src', 'SRC/a', key: Matchinator::FOLD )).to be true
      expect(described_class.contains?( 'src', 'SRC/a', key: Matchinator::EXACT )).to be false
    end

    it 'reads a doubled leading separator as the filesystem root', unless: Gem.win_platform? do
      expect(described_class.contains?( '/usr', '//usr/include' )).to be true
    end

    it 'ignores letter case on Windows', if: Gem.win_platform? do
      expect(described_class.contains?( 'C:/A', 'c:/a/b' )).to be true
    end

    it 'keeps a Windows share apart from a directory of the same names' do
      on_windows

      expect(described_class.contains?( '//srv/sh', '//srv/sh/x' )).to be true
      expect(described_class.contains?( '//srv/sh', '/srv/sh/x' )).to be false
    end
  end

  describe '.subpath_below' do
    it 'names the directories from a root down to a path below it' do
      expect(described_class.subpath_below( 'src', 'src/drv/uart' )).to eq( 'drv/uart' )
      expect(described_class.subpath_below( 'src', 'src' )).to eq( '' )
    end

    it 'finds nothing below a root that only shares a path\'s leading text' do
      expect(described_class.subpath_below( 'src', 'src2/x' )).to be_nil
    end

    it 'finds nothing below `..` for a path climbing past it' do
      expect(described_class.subpath_below( '..', '../../vendor/inc' )).to be_nil
      expect(described_class.subpath_below( '..', '../vendor/inc' )).to eq( 'vendor/inc' )
    end

    it 'compares every spelling of a root and a path' do
      expect(described_class.subpath_below( './src', File.join( @ws, 'app/src/a' ) )).to eq( 'a' )
      expect(described_class.subpath_below( File.join( @ws, 'app/src' ), 'src/a' )).to eq( 'a' )
    end

    it 'never answers a subdirectory that climbs or is absolute' do
      roots = ['..', '../..', '.', 'src', File.join( @ws, 'vendor' ), '/']
      paths = ['../../far/x', '../vendor/inc', 'src/a', '/opt/x', File.join( @ws, 'vendor/inc' )]

      roots.product( paths ).each do |root, path|
        subpath = described_class.subpath_below( root, path )
        next if subpath.nil?

        expect(subpath.split( '/' )).to_not include( '..' ), "#{root} below #{path}: #{subpath}"
        expect(subpath).to_not start_with( '/' ), "#{root} below #{path}: #{subpath}"
      end
    end

    it 'compares Windows paths without regard to case', if: Gem.win_platform? do
      expect(described_class.subpath_below( 'C:/Proj/Src', 'c:/proj/src/a' )).to eq( 'a' )
    end

    it 'names everything below the filesystem root, and nothing below it for the root itself' do
      expect(described_class.subpath_below( '/', '/a/b' )).to eq( 'a/b' )
      expect(described_class.subpath_below( '/', '/' )).to eq( '' )
    end

    it 'reads empty text and `.` as the working directory' do
      expect(described_class.subpath_below( '', 'x' )).to eq( 'x' )
      expect(described_class.subpath_below( '.', 'x' )).to eq( 'x' )
      expect(described_class.subpath_below( '..', '.' )).to eq( 'app' )
    end

    it "answers in the path's own letter case" do
      on_windows

      expect(described_class.subpath_below( 'SRC', 'src/Drv/Uart.c' )).to eq( 'Drv/Uart.c' )
    end

    # `İ` folds to two characters, so the folded root is longer than the root as written
    it 'cuts the path in the right place when folding changes the length of its text' do
      expect(described_class.subpath_below( 'İx', 'İx/Ab.h', key: Matchinator::FOLD )).to eq( 'Ab.h' )
    end

    it 'takes the rule for letter case it is given' do
      expect(described_class.subpath_below( 'src', 'SRC/a', key: Matchinator::FOLD )).to eq( 'a' )
      expect(described_class.subpath_below( 'src', 'SRC/a', key: Matchinator::EXACT )).to be_nil
    end
  end

  describe '.generated?' do
    it 'finds a path below any of the roots' do
      expect(described_class.generated?( 'mocks/t/mock_a.h', ['build', 'mocks/t'] )).to be true
      expect(described_class.generated?( 'src/a.h', ['build', 'mocks/t'] )).to be false
    end

    it 'finds nothing generated without roots, a nil one being none' do
      expect(described_class.generated?( 'src/a.h', [] )).to be false
      expect(described_class.generated?( 'src/a.h', [nil] )).to be false
      expect(described_class.generated?( 'build/a.h', [nil, 'build'] )).to be true
    end

    it 'takes the rule for letter case it is given' do
      expect(described_class.generated?( 'Build/a.h', ['build'], key: Matchinator::FOLD )).to be true
      expect(described_class.generated?( 'Build/a.h', ['build'], key: Matchinator::EXACT )).to be false
    end
  end

  # Random paths, each spelled at random from a list of segments. A small reference works on
  # the lists alone, so it shares none of the module's splitting, resolving or cutting.
  #
  # The inputs repeat. Set MATCHINATOR_FUZZ_SEED to try others, and MATCHINATOR_FUZZ_RUNS
  # for more of them.
  describe 'fuzzed paths' do
    let(:fuzz)   { Fuzz.new( seed_var: 'MATCHINATOR_FUZZ_SEED', seed: 1218, runs_var: 'MATCHINATOR_FUZZ_RUNS', runs: 400 ) }
    let(:random) { fuzz.random }
    # On Windows, Ruby gives a path's last segment the letter case it has on the disk, so these
    # are names no drive is likely to hold
    let(:names)  { %w[qa qb QA qsrc Qsrc qbuild Qbuild qbuild2 xqbuild qfoo.h Qfoo.h .. ..] }
    let(:keys)   { [Matchinator::EXACT, Matchinator::FOLD] }
    let(:root)   { File.expand_path( '/' ).sub( /\A[a-z](?=:)/ ) { |drive| drive.upcase } }

    def draw(max)
      return Array.new( random.rand( 0..max ) ) { names.sample( random: random ) }
    end

    # One of the many texts that name `segments` from where they are read. A lone `/` would
    # name the filesystem root instead.
    def spell(segments)
      return ['', '.', './', '.\\'].sample( random: random ) if segments.empty?

      text = segments.each_with_index.map { |segment, index| index.zero? ? segment : ['/', '/', '\\', '//', '/./', '\\/'].sample( random: random ) + segment }.join
      return ['', '', './', '.\\'].sample( random: random ) + text + ['', '', '/', '/.'].sample( random: random )
    end

    # The segments of the place a path names, from the filesystem root down. Nothing lies
    # above the root, nor above a drive.
    def place(segments, absolute)
      top = root.split( '/' ).reject( &:empty? )
      return segments.each_with_object( absolute ? top.dup : [*top, 'ws', 'app'] ) do |segment, reached|
        next reached << segment unless segment == '..'

        reached.pop if reached.length > top.length
      end
    end

    # A segment that only looks like `segment`, for a comparison of text to take for it
    def near(segment)
      return segment if segment == '..'

      return [segment.swapcase, segment + '2', 'x' + segment].sample( random: random )
    end

    # A path's text and the place it names. An absolute one is spelled below the root.
    def path(segments, absolute: random.rand( 3 ).zero?)
      return [absolute ? root + segments.join( ['/', '\\'].sample( random: random ) ) : spell( segments ), place( segments, absolute )]
    end

    it 'splits any spelling into the segments it was spelled from' do
      fuzz.each_run do
        segments = draw( 5 )
        segments.unshift( 'C:' ) if random.rand( 5 ).zero?

        expect(described_class.segments( spell( segments ) )).to eq( segments )
      end
    end

    it 'matches a tail exactly when the last segments are the same' do
      fuzz.each_run do
        whole = draw( 5 )
        tail  = random.rand( 2 ).zero? ? whole.last( random.rand( 0..whole.length ) ).map { |segment| random.rand( 3 ).zero? ? near( segment ) : segment } : draw( 3 )

        keys.each do |key|
          expected = tail.length <= whole.length && whole.last( tail.length ).map( &key ) == tail.map( &key )
          expect(described_class.trailing?( spell( whole ), spell( tail ), key: key )).to eq( expected ), "#{whole} ending in #{tail}"
        end
      end
    end

    it 'finds below a directory exactly the places its segments lead to, and says how to reach them' do
      fuzz.each_run do
        above    = draw( 3 )
        absolute = random.rand( 3 ).zero?
        dir, dir_place = path( above, absolute: absolute )

        # Below the directory, below one that only looks like it, or anywhere
        text, text_place = case random.rand( 3 )
                           when 0 then path( above + draw( 3 ) )
                           when 1 then path( above[0...-1].to_a + above.last( 1 ).map { |segment| near( segment ) } + draw( 2 ), absolute: absolute )
                           else        path( draw( 5 ) )
                           end

        keys.each do |key|
          held     = text_place.first( dir_place.length ).map( &key ) == dir_place.map( &key )
          expected = held ? text_place.drop( dir_place.length ).join( '/' ) : nil

          expect(described_class.subpath_below( dir, text, key: key )).to eq( expected ), "#{text} below #{dir}"
          expect(described_class.contains?( dir, text, key: key )).to eq( held ), "#{text} below #{dir}"
          expect(described_class.generated?( text, [nil, dir], key: key )).to eq( held ), "#{text} below #{dir}"
        end
      end
    end
  end
end
