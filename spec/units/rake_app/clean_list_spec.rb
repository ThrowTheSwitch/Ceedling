# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The list's own logic, over a stubbed listing of the disk. What a real disk gives it is
# covered in spec/integration/clean_list_spec.rb.

require 'spec_helper'
require 'fuzz'
require 'pathname'
require 'set'
require 'ceedling/rake_app/clean_list'
require 'ceedling/filesystem/file_wrapper'

describe CleanList do
  # What the disk answers for each pattern. An example edits this to change the disk. A
  # pattern it doesn't hold raises, so a path read as a pattern by mistake fails its example.
  let(:disk) { { 'gen/*.tmp' => %w[gen/a.tmp gen/b.tmp], 'gen/*.c' => %w[gen/a.c] } }
  let(:file_wrapper) { instance_double( 'FileWrapper' ) }
  let(:list) { described_class.new( file_wrapper ) }

  before(:each) do
    allow(file_wrapper).to receive(:directory_listing) { |pattern| disk.fetch( pattern ).dup }
  end

  # An open file, as far as the list looks at one
  def file(path)
    return instance_double( File, to_path: path )
  end

  # Values that are neither a path nor a pattern
  def not_paths
    return [nil, 5, :'gen/a.tmp', { a: 1 }, Set['gen/a.tmp'], Object.new, Struct.new( :to_path ).new( 5 ), "gen/a\0.tmp", 'gen/a.tmp'.encode( 'UTF-16LE' )]
  end

  it 'shows its class alone in an error, and reads no disk for it' do
    list.include( 'gen/*.c' )
    expect(list.inspect).to eq( '#<CleanList>' )
    expect(file_wrapper).not_to have_received( :directory_listing )
  end

  it 'is empty until something is added' do
    expect([list.to_a, list.to_s, list.size, list.empty?]).to eq( [[], '', 0, true] )
  end

  %i[include add].each do |name|
    describe "##{name}" do
      it 'adds what each pattern names, in the order given, and returns the list' do
        expect(list.public_send( name, 'gen/*.tmp', 'gen/*.c' )).to equal( list )
        expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp gen/a.c] )
      end

      it 'takes Arrays at any depth' do
        list.public_send( name, ['gen/*.c', ['gen/*.tmp']], 'x.log' )
        expect(list.to_a).to eq( %w[gen/a.c gen/a.tmp gen/b.tmp x.log] )
      end

      it 'takes a File and a Pathname by its path' do
        list.public_send( name, file( 'x.log' ), Pathname.new( 'gen/*.c' ) )
        expect(list.to_a).to eq( %w[x.log gen/a.c] )
      end
    end
  end

  describe '#include' do
    it 'reads text with any one wildcard from the disk' do
      ['gen/*', 'gen/?', 'gen/[ab]', 'gen/{a,b}'].each do |pattern|
        disk[pattern] = ['gen/a']
        expect(described_class.new( file_wrapper ).include( pattern ).to_a).to eq( ['gen/a'] ), pattern
      end
    end

    it 'takes text with no wildcard as one path, which need not exist' do
      names = ['x.log', 'gen/a\\.tmp', 'gen/a].tmp', 'gen/a}.tmp', "gen/\xFF.tmp"]
      expect(list.include( names ).to_a).to eq( names )
      expect(file_wrapper).not_to have_received( :directory_listing )
    end

    it 'reads a pattern whose bytes are not UTF-8' do
      disk["gen/\xFF*"] = ["gen/\xFF.tmp"]
      expect(list.include( "gen/\xFF*" ).to_a).to eq( ["gen/\xFF.tmp"] )
    end

    it 'refuses a Regexp, which names no place to read' do
      expect { list.include( /tmp/ ) }.to raise_error( ::ArgumentError, %r{/tmp/ is not a path or a pattern} )
    end
  end

  %i[<< push concat].each do |name|
    describe "##{name}" do
      it 'adds paths, reading no character as a wildcard, and returns the list' do
        names = ['gen/*.tmp', 'gen/[x].tmp', 'gen/?', 'gen/{a,b}', 'x.log']
        expect(list.public_send( name, *names )).to equal( list )
        expect(list.to_a).to eq( names )
        expect(file_wrapper).not_to have_received( :directory_listing )
      end

      it 'takes Arrays at any depth, a File and a Pathname' do
        list.public_send( name, ['a', ['b']], file( 'gen/[c]' ), Pathname.new( 'gen/*' ) )
        expect(list.to_a).to eq( ['a', 'b', 'gen/[c]', 'gen/*'] )
      end

      it 'takes any object that answers `to_str`, by the text it gives' do
        list.public_send( name, Class.new { def to_str = 'gen/a.tmp' }.new )
        expect(list.to_a).to eq( ['gen/a.tmp'] )
      end
    end
  end

  %i[include << exclude].each do |name|
    it "##{name} refuses what is no path, and then changes nothing" do
      list.include( 'x.log', 'y.log' )

      not_paths.each do |value|
        expect { list.public_send( name, 'x.log', 'z.log', value ) }.to raise_error( ::ArgumentError, /is not a path or a pattern/ ), value.inspect
      end
      expect(list.to_a).to eq( %w[x.log y.log] )
    end

    it "##{name} keeps the text it was given, whatever the caller does to its String" do
      text = +'x.log'
      list.include( 'y.log' )
      list.public_send( name, text )
      before = list.to_a

      text.replace( 'y.log' )
      expect(list.to_a).to eq( before )
    end
  end

  describe '#exclude' do
    before(:each) do
      list.include( 'gen/*.tmp', 'gen/*.c' )
    end

    it 'matches with a subclass of Regexp as with a Regexp' do
      expect(list.exclude( Class.new( Regexp ).new( 'a' ) ).to_a).to eq( %w[gen/b.tmp] )
    end

    it 'leaves out what a path, a pattern, a Regexp, a File, a Pathname or the block matches, and returns the list' do
      { ['gen/a.tmp']                 => %w[gen/b.tmp gen/a.c],
        ['gen/*.tmp']                 => %w[gen/a.c],
        ['gen/{a,c}.*']               => %w[gen/b.tmp],
        [/a/]                         => %w[gen/b.tmp],
        [file( 'gen/a.tmp' )]         => %w[gen/b.tmp gen/a.c],
        [Pathname.new( 'gen/a.tmp' )] => %w[gen/b.tmp gen/a.c],
        [['gen/a.tmp', [/c\z/]]]      => %w[gen/b.tmp],
        ['gen/a.c', 'gen/b.tmp']      => %w[gen/a.tmp] }.each do |given, left|
        copy = list.dup
        expect(copy.exclude( *given )).to equal( copy )
        expect(copy.to_a).to eq( left ), given.inspect
      end

      expect(list.exclude { |path| path.end_with?( 'b.tmp' ) }).to equal( list )
      expect(list.to_a).to eq( %w[gen/a.tmp gen/a.c] )
    end

    it 'takes patterns and a block in one call' do
      list.exclude( 'gen/*.c' ) { |path| path == 'gen/a.tmp' }
      expect(list.to_a).to eq( %w[gen/b.tmp] )
    end

    it 'leaves out a path added after it, by either way of adding' do
      list.exclude( '*.log', 'y' ).include( 'x.log' ) << 'y' << 'z.log' << 'z'
      expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp gen/a.c z] )
    end

    it 'matches whole paths, and stops `*` at a directory' do
      list.exclude( 'gen/a', 'a.tmp', '*.tmp', '*' )
      expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp gen/a.c] )
    end

    it 'matches no dotfile by a leading wildcard, as a shell does' do
      list << '.keep'
      expect(list.exclude( '*' ).to_a).to include( '.keep' )
    end

    it 'matches a name whose bytes are not UTF-8 in every way' do
      name = "gen/\xFF.tmp"
      list.clear_exclude
      disk['gen/*.tmp'] = [name, 'gen/b.tmp']

      [name, 'gen/*.tmp', /\.tmp\z/].each { |pattern| expect(list.dup.exclude( pattern ).to_a).not_to include( name ), pattern.inspect }
      expect(list.exclude( /b/ ).to_a).to eq( [name, 'gen/a.c'] )
    end

    it 'gives the block each path as it is, bytes that are not UTF-8 included' do
      seen = []
      list << "gen/\xFF.tmp"
      list.exclude { |path| seen << path && false }.to_a
      expect(seen).to eq( ['gen/a.tmp', 'gen/b.tmp', 'gen/a.c', "gen/\xFF.tmp"] )
    end
  end

  describe '#clear_exclude' do
    it 'drops every exclusion, even once the list was read, and returns the list' do
      list.include( 'gen/*.tmp' ).exclude( 'gen/a.tmp', /b/ ) { true }
      expect(list.to_a).to eq( [] )

      expect(list.clear_exclude).to equal( list )
      expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp] )
    end
  end

  describe '#each' do
    it 'gives each path once, in order, and returns the list' do
      list.include( 'gen/*.tmp', 'gen/a.tmp', 'gen/*.tmp' ) << 'gen/b.tmp' << 'x.log'
      paths = []
      expect(list.each { |path| paths << path }).to equal( list )
      expect(paths).to eq( %w[gen/a.tmp gen/b.tmp x.log] )
    end

    it 'reads the disk at each walk, and not before the first' do
      list.include( 'gen/*.tmp' )
      expect(file_wrapper).not_to have_received( :directory_listing )

      expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp] )
      disk['gen/*.tmp'] = %w[gen/b.tmp gen/c.tmp]
      expect(list.each.to_a).to eq( %w[gen/b.tmp gen/c.tmp] )
    end

    it 'reads the whole list before it gives the first path' do
      list.include( 'gen/*.tmp', 'gen/*.c' )
      paths = []
      list.each { |path| paths << path && disk.each_value( &:clear ) }
      expect(paths).to eq( %w[gen/a.tmp gen/b.tmp gen/a.c] )
    end

    it 'gives an Enumerator that knows its size when there is no block' do
      list.include( 'gen/*.tmp' )
      expect(list.each).to be_an( Enumerator )
      expect([list.each.size, list.each.next]).to eq( [2, 'gen/a.tmp'] )
    end

    it 'serves Enumerable' do
      list.include( 'gen/*.tmp' )
      expect([list.first, list.include?( 'gen/b.tmp' ), list.map( &:length ), list.sort_by( &:reverse ), list.count]).to eq( ['gen/a.tmp', true, [9, 9], %w[gen/a.tmp gen/b.tmp], 2] )
    end
  end

  %i[to_a to_ary].each do |name|
    it "##{name} gives an Array that refuses an edit, as do the paths in it" do
      list.include( 'gen/*.tmp' ) << 'x.log'
      paths = list.public_send( name )

      expect(paths).to be_an_instance_of( Array )
      expect { paths.delete_if { |path| path == 'gen/a.tmp' } }.to raise_error( ::FrozenError, /can't modify frozen Array/ )
      expect(paths).to all( be_frozen )
      expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp x.log] )
    end
  end

  it 'joins, flattens and splats as an Array does' do
    list.include( 'gen/*.tmp' )
    expect([['x'] + list, [list].flatten, [*list]]).to eq( [%w[x gen/a.tmp gen/b.tmp], %w[gen/a.tmp gen/b.tmp], %w[gen/a.tmp gen/b.tmp]] )
  end

  it 'answers its text and its counts from the disk as it is' do
    list.include( 'gen/*.tmp' )
    expect(["rm -rf #{list}", list.size, list.length, list.empty?]).to eq( ['rm -rf gen/a.tmp gen/b.tmp', 2, 2, false] )

    disk['gen/*.tmp'] = []
    expect(["rm -rf #{list}", list.size, list.length, list.empty?]).to eq( ['rm -rf ', 0, 0, true] )
  end

  %i[dup clone].each do |name|
    it "##{name} gives a list that shares no later change, either way" do
      list.include( 'gen/*.tmp' ).exclude( 'gen/a.tmp' )
      copy = list.public_send( name )
      expect(copy.to_a).to eq( %w[gen/b.tmp] )

      copy.include( 'gen/*.c' ).exclude( 'gen/b.tmp' ) << 'x.log'
      expect(list.to_a).to eq( %w[gen/b.tmp] )
      list.clear_exclude << 'y.log'
      expect([list.to_a, copy.to_a]).to eq( [%w[gen/a.tmp gen/b.tmp y.log], %w[gen/a.c x.log]] )
    end
  end

  it 'refuses every change once frozen, and still reads' do
    list.include( 'gen/*.tmp' ).freeze

    [-> { list.include( 'a' ) }, -> { list << 'a' }, -> { list.exclude( 'a' ) }, -> { list.clear_exclude }].each do |change|
      expect( &change ).to raise_error( ::FrozenError )
    end
    expect(list.to_a).to eq( %w[gen/a.tmp gen/b.tmp] )
  end

  # Any other method of an Array could only act on a copy, so calling one must raise
  it 'answers no method but its own, Enumerable\'s and Object\'s' do
    own = %i[include add << push concat exclude clear_exclude each to_a to_ary to_s size length empty? inspect]

    expect(described_class.public_instance_methods( false )).to match_array( own )
    expect(described_class.ancestors.take_while { |ancestor| ancestor != Object }).to eq( [described_class, Enumerable] )
    %i[existing join + delete_if resolve].each do |name|
      expect { list.public_send( name ) }.to raise_error( ::NoMethodError, /#{Regexp.escape( name.to_s )}/ ), name.to_s
    end
  end

  # Random calls, checked at every step. Which names a pattern matches is written out in
  # tables, where the class asks Ruby, so the two share no logic.
  #
  # The inputs repeat. Set CLEAN_LIST_FUZZ_SEED to try others, and CLEAN_LIST_FUZZ_RUNS for
  # more of them.
  describe 'fuzzed runs of its methods' do
    let(:fuzz)   { Fuzz.new( seed_var: 'CLEAN_LIST_FUZZ_SEED', seed: 1300, runs_var: 'CLEAN_LIST_FUZZ_RUNS', runs: 200 ) }
    let(:random) { fuzz.random }

    # Every file there can be. Two are named like a pattern, and one isn't UTF-8.
    let(:names) { ['a.tmp', 'gen/*.tmp', 'gen/[x].tmp', 'gen/a.c', 'gen/a.tmp', 'gen/sub/a.tmp', 'gen/x.tmp', "gen/\xFF.tmp", 'x~'] }

    let(:patterns) do
      { 'gen/*.tmp'     => ['gen/*.tmp', 'gen/[x].tmp', 'gen/a.tmp', 'gen/x.tmp', "gen/\xFF.tmp"],
        'gen/[x].tmp'   => ['gen/x.tmp'],
        'gen/?.tmp'     => ['gen/*.tmp', 'gen/a.tmp', 'gen/x.tmp', "gen/\xFF.tmp"],
        'gen/a.{c,tmp}' => ['gen/a.c', 'gen/a.tmp'],
        '**/a.*'        => ['a.tmp', 'gen/a.c', 'gen/a.tmp', 'gen/sub/a.tmp'],
        '*'             => ['a.tmp', 'x~'],
        'none/*'        => [] }
    end

    # What `exclude` alone takes, a block among them
    let(:matchers) do
      { /~\z/                                     => ['x~'],
        %r{\Agen/.\.tmp\z}                        => ['gen/*.tmp', 'gen/a.tmp', 'gen/x.tmp', "gen/\xFF.tmp"],
        ->(path) { path.bytes.include?( 0xFF ) }  => ["gen/\xFF.tmp"],
        ->(path) { path.start_with?( 'gen/a' ) }  => ['gen/a.c', 'gen/a.tmp'] }
    end

    # Text with no wildcard names itself alone
    let(:plain) { names.reject { |name| patterns.key?( name ) || name.include?( '[' ) }.to_h { |name| [name, [name]] } }

    before(:each) do
      allow(file_wrapper).to receive(:directory_listing) { |pattern| patterns.fetch( pattern ) & @present }
    end

    def draw(table)
      return Array.new( random.rand( 0..3 ) ) { table.to_a.sample( random: random ) }
    end

    # Runs `name` on the list, with its arguments in a row or in an Array
    def call(name, arguments, &block)
      random.rand( 2 ).zero? ? @list.public_send( name, *arguments, &block ) : @list.public_send( name, arguments, &block )
    end

    # `@added` holds, in order, each name added and whether only a file on the disk counts.
    # `@excluded` holds every name that an exclusion covers.
    def step
      case random.rand( 9 )
      when 0, 1 then add_patterns( draw( patterns.merge( plain ) ) )
      when 2, 3 then add_paths( names.sample( random.rand( 0..3 ), random: random ) )
      when 4, 5 then leave_out( draw( patterns.merge( plain ).merge( matchers ) ) )
      when 6    then @list.clear_exclude && @excluded = []
      when 7    then @present = names.sample( random.rand( 0..names.size ), random: random )
      else           leave_behind
      end
    end

    def add_patterns(drawn)
      call( :include, drawn.map( &:first ) )
      drawn.each { |text, matches| matches.each { |name| @added += [[name, patterns.key?( text )]] } }
    end

    def add_paths(drawn)
      call( %i[<< push concat].sample( random: random ), drawn )
      @added += drawn.map { |name| [name, false] }
    end

    def leave_out(drawn)
      blocks, rest = drawn.partition { |matcher, _| matcher.is_a?( Proc ) }
      call( :exclude, rest.map( &:first ) )
      blocks.each { |block, _| @list.exclude( &block ) }
      @excluded += drawn.flat_map( &:last )
    end

    # Goes on with a copy. The list it was made from must never change again.
    def leave_behind
      @behind << [@list, @added, @excluded]
      @list = @list.dup
    end

    def expected(added, excluded)
      found = added.select { |name, on_disk| !on_disk || @present.include?( name ) }.map( &:first )
      return found.each_with_index.select { |name, index| found.index( name ) == index && !excluded.include?( name ) }.map( &:first )
    end

    it 'match a plain account of every name added and left out' do
      fuzz.each_run do
        @list    = described_class.new( file_wrapper )
        @present = names
        @added, @excluded, @behind = [], [], []

        12.times do
          step
          expect(@list.to_a).to eq( expected( @added, @excluded ) )
        end
        @behind.each { |list, added, excluded| expect(list.to_a).to eq( expected( added, excluded ) ) }
      end
    end
  end
end
