# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The list itself. FileWrapper#path_list, which fills one from the disk, is covered in
# spec/integration/filesystem/file_wrapper_spec.rb.

require 'spec_helper'
require 'fuzz'
require 'pathname'
require 'rake'
require 'set'
require 'ceedling/paths/path_list'
require 'ceedling/includes/includes'
require 'ceedling/filesystem/working_dir'

# The working directory is stubbed, so nothing here depends on the disk. Windows examples run
# anywhere, with the platform stubbed. `==` compares places, so an example about spelling or
# order of text compares `to_a`.
describe PathList do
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

  # Windows itself drops a space at the end of a name, and allows no `:` in one
  def real_windows?
    return RbConfig::CONFIG['host_os'].match?( /mswin|mingw|msys|ucrt/i )
  end

  def list(*paths)
    return described_class.new( paths )
  end

  # One file, `src/a.c`, spelled each way a path can be
  def spellings
    return ['src/a.c', './src/a.c', 'src/../src/a.c', 'src//a.c', 'src\\a.c', File.join( @ws, 'app/src/a.c' )]
  end

  # Values that are no path, an answer to `to_path` that isn't text among them
  def not_paths
    odd = Struct.new( :to_path ).new( 5 )
    return [nil, 5, :'src/a.c', ['src/a.c'], Object.new, odd, "a\0.c", "a\xFF.c", 'a.c'.encode( 'UTF-16LE' )]
  end

  describe '.new' do
    it 'is empty with no paths' do
      expect(described_class.new.to_a).to eq( [] )
      expect(described_class.new( [] ).to_a).to eq( [] )
    end

    it 'holds paths in the order given, spelled as given' do
      expect(list( 'src/b.c', './src/a.c', 'lib\\c.c' ).to_a).to eq( ['src/b.c', './src/a.c', 'lib\\c.c'] )
    end

    it 'takes an Array, a PathList, or anything that gives its entries by `each`' do
      each_only = Object.new
      def each_only.each
        yield 'b.c'
        yield 'a.c'
      end

      [['b.c', 'a.c'], list( 'b.c', 'a.c' ), Set.new( ['b.c', 'a.c'] ), ['b.c', 'a.c'].each, each_only].each do |paths|
        expect(described_class.new( paths ).to_a).to eq( ['b.c', 'a.c'] )
      end
    end

    it 'refuses a lone path and anything without entries' do
      ['src/a.c', Pathname.new( 'src/a.c' ), Include.new( 'a.c' ), nil, 5].each do |paths|
        expect { described_class.new( paths ) }.to raise_error( ::ArgumentError, /not a list of paths/ ), paths.inspect
      end
    end

    # A File is a path whose `each` gives its lines
    it 'refuses a path that answers `each` too' do
      file = Struct.new( :to_path ).new( 'src/a.c' )

      expect(file).to respond_to( :each )
      expect { described_class.new( file ) }.to raise_error( ::ArgumentError, /not a list of paths/ )
    end

    it 'keeps a Pathname and an Include by the text each gives' do
      paths = list( Pathname.new( 'src/a.c' ), Include.new( 'uart.h' ) )

      expect(paths.to_a).to eq( ['src/a.c', 'uart.h'] )
      expect(paths.to_a).to all( be_an_instance_of( String ) )
    end

    it 'prefers `to_path` when an entry answers `to_str` too' do
      both = Struct.new( :to_path, :to_str ).new( 'src/a.c', 'a.c' )

      expect(list( both ).to_a).to eq( ['src/a.c'] )
    end

    it 'keeps its own frozen text, whatever becomes of the text it was given' do
      given = +'src/a.c'
      paths = list( given )
      given << 'pp'

      expect(paths.to_a).to eq( ['src/a.c'] )
      expect(paths.to_a).to all( be_frozen )
      expect(given).to_not be_frozen
    end

    it 'refuses an entry that is not a path' do
      not_paths.each { |entry| expect { list( 'b.c', entry ) }.to raise_error( ::ArgumentError, /not a path/ ), entry.inspect }
    end
  end

  # A path is text to the list. Neither the characters of a pattern nor a name that tools
  # leave behind means anything to it.
  describe 'the paths it holds' do
    it 'are never read as patterns, and never looked up on the disk' do
      expect(Dir).to_not receive( :glob )
      expect(Dir).to_not receive( :[] )
      expect(File).to_not receive( :exist? )
      expect(File).to_not receive( :realpath )
      names = ['src/a[1].c', 'src/*.c', 'src/**/?.c', '{a,b}.c']

      expect(described_class.new( names ).to_a).to eq( names )
      expect(list.concat( names ).to_a).to eq( names )
      expect(names.reduce( list ) { |paths, name| paths << name }.to_a).to eq( names )
    end

    it 'are all kept, whatever their directory or name' do
      names = ['CVS/a.c', 'src/.svn/a.c', 'src/a.bak', 'src/a.c~', 'core', "src/a\tb.c", "src/a\nb.c"]

      expect(described_class.new( names ).to_a).to eq( names )
      expect((list( *names ) << 'b.c').concat( ['c.c'] ).to_a).to eq( names + ['b.c', 'c.c'] )
    end
  end

  # Every method that adds or compares takes any spelling of a file for that file
  describe 'one file spelled many ways' do
    it 'is held once, by its first spelling' do
      expect(described_class.new( spellings ).to_a).to eq( ['src/a.c'] )
      expect(described_class.new( spellings.reverse ).to_a).to eq( [File.join( @ws, 'app/src/a.c' )] )
    end

    it 'keeps its first spelling and its place in the order however it is added again' do
      spellings.each do |again|
        paths = list( './src/a.c', 'b.c' )

        expect((paths << again).to_a).to eq( ['./src/a.c', 'b.c'] ), again
        expect(paths.concat( [again] ).to_a).to eq( ['./src/a.c', 'b.c'] ), again
        expect(paths.concat( list( again ) ).to_a).to eq( ['./src/a.c', 'b.c'] ), again
        expect((paths + [again]).to_a).to eq( ['./src/a.c', 'b.c'] ), again
        expect((paths + list( again )).to_a).to eq( ['./src/a.c', 'b.c'] ), again
      end
    end

    it 'is found by any of them' do
      spellings.product( spellings ).each do |held, asked|
        expect(list( 'b.c', held ).include?( asked )).to be( true ), "#{asked} in #{held}"
        expect(list( 'b.c', held ).member?( asked )).to be( true ), "#{asked} in #{held}"
      end
    end

    it 'is taken away by any of them' do
      spellings.product( spellings ).each do |held, taken|
        expect((list( 'b.c', held ) - [taken]).to_a).to eq( ['b.c'] ), "#{held} less #{taken}"
        expect((list( 'b.c', held ) - list( taken )).to_a).to eq( ['b.c'] ), "#{held} less #{taken}"
      end
    end

    it 'makes equal lists, with one hash' do
      spellings.product( spellings ).each do |one, other|
        expect(list( 'b.c', one ) == list( 'b.c', other )).to be( true ), "#{one} and #{other}"
        expect(list( 'b.c', one ) == ['./b.c', other]).to be( true ), "#{one} and #{other}"
        expect(list( 'b.c', one ).eql?( list( 'b.c', other ) )).to be( true ), "#{one} and #{other}"
        expect(list( 'b.c', one ).hash).to eq( list( 'b.c', other ).hash ), "#{one} and #{other}"
      end
    end

    # Only a project file's own text is trimmed. On the disk, ` a.c` and `a.c` are two files.
    it 'is not a file whose name differs by a space at an end' do
      others  = [' a.c', "\ta.c", ' src/a.c', './ a.c ', ' ~/a.c']
      others += ['a.c ', "a.c\n", 'src/ ', '+:a.c', '-: a.c', '-:a.c'] unless real_windows?
      names   = ['a.c', 'src/a.c', 'src', *others] - ['./ a.c ']

      expect(described_class.new( names ).to_a).to eq( names )
      names.each { |name| expect(list( name ).include?( "./#{name}" )).to be( true ), name.inspect }
      others.each { |other| expect(list( 'a.c', 'src/a.c', 'src' ).include?( other )).to be( false ), other.inspect }
      expect((list( ' a.c', 'a.c' ) - [' a.c']).to_a).to eq( ['a.c'] )
    end

    # `É` can be one character or two, and a disk may hold a file of each name
    it 'is not a file whose name is written in other characters that look the same' do
      expect(list( "\u00C9.c", "E\u0301.c" ).to_a).to eq( ["\u00C9.c", "E\u0301.c"] )
    end

    it 'is the working directory when its path is empty' do
      expect(list( '' ).to_a).to eq( [''] )
      expect(list( '' ).include?( '.' )).to be true
      expect(list( '' ).include?( @ws )).to be false
    end

    it 'is not a file whose path only resembles it' do
      others = ['src/a.cc', 'a.c', 'src/a.c/a.c', '../src/a.c', '/src/a.c']

      expect(list( 'src/a.c', *others ).size).to eq( 6 )
      others.each { |other| expect(list( 'src/a.c' ).include?( other )).to be( false ), other }
    end
  end

  describe 'letter case' do
    it 'tells files apart off Windows' do
      off_windows

      expect(list( 'src/a.c', 'SRC/A.c' ).to_a).to eq( ['src/a.c', 'SRC/A.c'] )
      expect(list( "\u00C9.c", "\u00E9.c" ).size).to eq( 2 )
      expect(list( 'src/a.c' ).include?( 'src/A.c' )).to be false
      expect(list( 'src/a.c' ) == list( 'src/A.c' )).to be false
      expect((list( 'src/a.c' ) - ['src/A.c']).to_a).to eq( ['src/a.c'] )
    end

    it 'does not count on Windows, and the first spelling keeps its own' do
      on_windows

      expect(list( 'src/A.c', 'SRC/a.c' ).to_a).to eq( ['src/A.c'] )
      expect(list( "\u00C9.c", "\u00E9.c" ).to_a).to eq( ["\u00C9.c"] )
      expect(list( 'src/a.c' ).include?( 'src/A.c' )).to be true
      expect(list( 'src/a.c' ) == list( 'src/A.c' )).to be true
      expect(list( 'src/a.c' ).hash).to eq( list( 'src/A.c' ).hash )
      expect((list( 'src/a.c' ) - ['src/A.c']).to_a).to eq( [] )
    end
  end

  describe '#<<' do
    it 'adds one path at the end and gives the list back, so calls chain' do
      paths = list( 'b.c' )

      expect(paths << 'c.c' << Pathname.new( 'a.c' )).to equal( paths )
      expect(paths.to_a).to eq( ['b.c', 'c.c', 'a.c'] )
    end

    it 'refuses what is not a path, and is left as it was' do
      paths = list( 'b.c' )

      not_paths.each { |entry| expect { paths << entry }.to raise_error( ::ArgumentError, /not a path/ ), entry.inspect }
      expect(paths.to_a).to eq( ['b.c'] )
    end
  end

  describe '#concat' do
    it 'adds the entries of each list in order and gives the list back' do
      paths = list( 'd.c' )

      expect(paths.concat( ['c.c', 'd.c'], list( 'b.c' ), Set.new( ['a.c'] ) )).to equal( paths )
      expect(paths.to_a).to eq( ['d.c', 'c.c', 'b.c', 'a.c'] )
    end

    it 'changes nothing given the list itself, or no list' do
      paths = list( 'b.c', 'a.c' )

      expect(paths.concat( paths ).to_a).to eq( ['b.c', 'a.c'] )
      expect(paths.concat.to_a).to eq( ['b.c', 'a.c'] )
    end

    it 'refuses a lone path' do
      expect { list.concat( 'src/a.c' ) }.to raise_error( ::ArgumentError, /not a list of paths/ )
    end

    it 'adds nothing at all when any entry is not a path' do
      paths = list( 'b.c' )

      not_paths.each { |entry| expect { paths.concat( ['a.c'], ['c.c', entry] ) }.to raise_error( ::ArgumentError, /not a path/ ), entry.inspect }
      expect(paths.to_a).to eq( ['b.c'] )
    end
  end

  describe 'reading' do
    let(:paths) { list( 'src/c.c', 'src/a.c', 'src/b.c' ) }

    it 'gives each path in order, then the list itself' do
      seen = []

      expect(paths.each { |path| seen << path }).to equal( paths )
      expect(seen).to eq( ['src/c.c', 'src/a.c', 'src/b.c'] )
    end

    it 'gives an Enumerator of known size without a block' do
      expect(paths.each).to be_an( Enumerator )
      expect(paths.each.size).to eq( 3 )
      expect(paths.each.with_index.to_a).to eq( [['src/c.c', 0], ['src/a.c', 1], ['src/b.c', 2]] )
    end

    it 'has the methods of Enumerable, whose results are Arrays' do
      expect(paths.map { |path| File.basename( path ) }).to eq( ['c.c', 'a.c', 'b.c'] )
      expect(paths.map( &:length )).to be_an_instance_of( Array )
      expect(paths.first).to eq( 'src/c.c' )
      expect(paths.partition { |path| path.end_with?( 'a.c' ) }).to eq( [['src/a.c'], ['src/c.c', 'src/b.c']] )
      expect(paths.min).to eq( 'src/a.c' )
      expect(paths.entries).to eq( paths.to_a )
      expect(Enumerable.public_instance_methods.reject { |method| paths.respond_to?( method ) }).to eq( [] )
    end

    it 'counts its paths' do
      expect([paths.size, paths.length, paths.count]).to eq( [3, 3, 3] )
      expect([paths.empty?, list.empty?]).to eq( [false, true] )
    end

    it 'takes the arguments of `Array#[]` and gives what that gives' do
      array = paths.to_a

      [[0], [-1], [3], [1, 2], [3, 1], [4, 1], [0..1], [1..], [..-2], [5..]].each do |arguments|
        expect(paths[*arguments]).to eq( array[*arguments] ), arguments.inspect
      end
      expect(paths[0..1]).to be_an_instance_of( Array )
    end

    it 'gives its last path, or its last few in an Array' do
      expect(paths.last).to eq( 'src/b.c' )
      expect(paths.last( 2 )).to eq( ['src/a.c', 'src/b.c'] )
      expect(list.last).to be_nil
    end

    it 'includes nothing that is not a path' do
      not_paths.each do |value|
        expect(paths.include?( value )).to be( false ), value.inspect
        expect(paths.member?( value )).to be( false ), value.inspect
      end
    end

    it 'takes nothing that is not a path for the working directory' do
      expect(list( '.' ).include?( nil )).to be false
      expect(list( '.' ) == [nil]).to be false
    end

    it 'includes a file given as a Pathname or an Include' do
      expect(paths.include?( Pathname.new( './src/a.c' ) )).to be true
      expect(list( 'uart.h' ).include?( Include.new( 'uart.h' ) )).to be true
    end
  end

  describe '#to_a and #to_ary' do
    it 'give a plain Array a caller can change without changing the list' do
      [:to_a, :to_ary].each do |method|
        paths = list( 'b.c', 'a.c' )
        copy  = paths.public_send( method )
        copy << 'c.c'
        copy.shift

        expect(copy).to be_an_instance_of( Array )
        expect(paths.to_a).to eq( ['b.c', 'a.c'] ), method.to_s
        expect(paths.size).to eq( 2 ), method.to_s
      end
    end

    it 'give a changeable Array from a frozen list' do
      expect(list( 'a.c' ).freeze.to_a << 'b.c').to eq( ['a.c', 'b.c'] )
    end

    it 'let a list join, flatten, splat and spread as an Array does' do
      paths = list( 'b.c', 'a.c' )
      first, second = paths

      expect(['c.c'] + paths).to eq( ['c.c', 'b.c', 'a.c'] )
      expect(['c.c', [paths]].flatten).to eq( ['c.c', 'b.c', 'a.c'] )
      expect(['c.c', *paths]).to eq( ['c.c', 'b.c', 'a.c'] )
      expect([['c.c'], paths].join( ' ' )).to eq( 'c.c b.c a.c' )
      expect([first, second]).to eq( ['b.c', 'a.c'] )
    end
  end

  describe 'a list made from another' do
    let(:paths) { list( './c.c', 'a.c', 'b.h' ) }

    it 'is a PathList of its own, whose changes leave the first alone' do
      made = [
        paths.select { true }, paths.filter { true }, paths.reject { false }, paths.sort, paths.sort { |a, b| b <=> a },
        paths.sort_by( &:length ), paths.uniq, paths.uniq( &:itself ), paths + [], paths - [], paths.dup
      ]

      made.each_with_index do |derived, index|
        expect(derived).to be_an_instance_of( described_class ), "list #{index}"
        derived << 'd.c'
        expect(derived.include?( 'd.c' )).to be( true ), "list #{index}"
        expect(derived.size).to eq( 4 ), "list #{index}"
      end
      expect(paths.to_a).to eq( ['./c.c', 'a.c', 'b.h'] )
      expect(paths.include?( 'd.c' )).to be false
    end

    it 'keeps the paths a block chooses, in order, and only those' do
      expect(paths.select { |path| path.end_with?( '.c' ) }.to_a).to eq( ['./c.c', 'a.c'] )
      expect(paths.filter { |path| path.end_with?( '.c' ) }.to_a).to eq( ['./c.c', 'a.c'] )
      expect(paths.reject { |path| path.end_with?( '.c' ) }.to_a).to eq( ['b.h'] )
      expect(paths.reject { |path| path.end_with?( '.c' ) }.include?( 'a.c' )).to be false
    end

    it 'is sorted by text, by a comparison, or by what a block gives' do
      expect(paths.sort.to_a).to eq( ['./c.c', 'a.c', 'b.h'] )
      expect(list( 'b.c', 'a.c', 'Z.c' ).sort.to_a).to eq( ['Z.c', 'a.c', 'b.c'] )
      expect(paths.sort { |a, b| b <=> a }.to_a).to eq( ['b.h', 'a.c', './c.c'] )
      expect(paths.sort_by { |path| File.basename( path ) }.to_a).to eq( ['a.c', 'b.h', './c.c'] )
    end

    it 'is not sorted unasked' do
      expect((paths + ['0.c']).to_a).to eq( ['./c.c', 'a.c', 'b.h', '0.c'] )
      expect(paths.uniq.to_a).to eq( ['./c.c', 'a.c', 'b.h'] )
    end

    it 'keeps the first path for each value the block of `uniq` gives' do
      expect(paths.uniq { |path| File.extname( path ) }.to_a).to eq( ['./c.c', 'b.h'] )
    end

    it 'comes from an Enumerator too, when a method that needs a block has none' do
      [:select, :filter, :reject, :sort_by].each { |method| expect(paths.public_send( method ).size).to eq( 3 ), method.to_s }

      expect(paths.select.with_index { |_path, index| index != 1 }.to_a).to eq( ['./c.c', 'b.h'] )
      expect(paths.reject.with_index { |_path, index| index != 1 }.to_a).to eq( ['a.c'] )
      expect(paths.sort_by.with_index { |_path, index| -index }.to_a).to eq( ['b.h', 'a.c', './c.c'] )
    end

    it 'joins and takes away any list, and refuses what is not one' do
      expect((paths + Set.new( ['d.c'] )).to_a).to eq( ['./c.c', 'a.c', 'b.h', 'd.c'] )
      expect((paths - Set.new( ['c.c', 'x.c'] )).to_a).to eq( ['a.c', 'b.h'] )

      [:+, :-].each do |operator|
        expect { paths.public_send( operator, 'a.c' ) }.to raise_error( ::ArgumentError, /not a list of paths/ )
        not_paths.each { |entry| expect { paths.public_send( operator, [entry] ) }.to raise_error( ::ArgumentError, /not a path/ ), entry.inspect }
      end
    end

    it 'uses the places already worked out' do
      other = list( 'd.c' )
      paths
      expect(ProjectPaths).to_not receive( :absolute )

      made = [paths.select { true }, paths.reject { false }, paths.sort, paths.sort_by( &:length ), paths.uniq, paths.dup, paths + other, paths - other, described_class.new( paths )]

      expect(made.map( &:size )).to eq( [3, 3, 3, 3, 3, 3, 4, 3, 3] )
    end
  end

  # What a list writes into a command line, a log or an error
  describe 'as text' do
    let(:paths) { list( 'src/a.c', './my src/b.c' ) }

    it 'joins as an Array does, with the separator or none' do
      expect(paths.join( ':' )).to eq( 'src/a.c:./my src/b.c' )
      expect(paths.join).to eq( 'src/a.c./my src/b.c' )
      expect(list.join( ':' )).to eq( '' )
    end

    # A space within a path is written as it is, so a reader can't tell it from a separator
    it 'is its paths with a space between them, interpolated or not' do
      expect(paths.to_s).to eq( 'src/a.c ./my src/b.c' )
      expect("-DALL='#{paths}'").to eq( "-DALL='src/a.c ./my src/b.c'" )
      expect(list.to_s).to eq( '' )
    end

    it 'names its class and holds each path in quotes when inspected' do
      expect(paths.inspect).to eq( '#<PathList ["src/a.c", "./my src/b.c"]>' )
      expect(list.inspect).to eq( '#<PathList []>' )
    end
  end

  describe '#ext' do
    it 'gives a PathList of the paths with another extension, named with or without its dot' do
      paths = list( './src/a.c', 'src.d/b', 'c.tar.gz' )

      ['.o', 'o'].each do |extension|
        expect(paths.ext( extension )).to be_an_instance_of( described_class )
        expect(paths.ext( extension ).to_a).to eq( ['./src/a.o', 'src.d/b.o', 'c.tar.o'] )
      end
      expect(paths.to_a).to eq( ['./src/a.c', 'src.d/b', 'c.tar.gz'] )
    end

    it 'takes the extension away when given none' do
      expect(list( 'src/a.c', 'b' ).ext.to_a).to eq( ['src/a', 'b'] )
    end

    it 'holds one entry for two files that come to one name' do
      expect(list( 'a.c', 'b.c', './a.s' ).ext( '.o' ).to_a).to eq( ['a.o', 'b.o'] )
    end
  end

  # A relative path names another file once the working directory changes
  it 'holds a path at the place it named when it was added' do
    paths = list( 'a.c' )
    WorkingDir.remember( File.join( @ws, 'lib' ) )

    expect(paths.include?( 'a.c' )).to be false
    expect(paths.include?( '../app/a.c' )).to be true
    expect((paths.dup << 'a.c').to_a).to eq( ['a.c', 'a.c'] )
  end

  describe '#==' do
    it 'compares entry by entry, in order' do
      paths = list( 'a.c', 'b.c' )

      [%w[a.c b.c], list( 'a.c', 'b.c' )].each { |same| expect(paths == same).to be( true ), same.to_a.inspect }
      [%w[b.c a.c], %w[a.c], %w[a.c b.c c.c], %w[a.c a.c b.c], []].each do |other|
        expect(paths == other).to be( false ), other.inspect
        expect(paths == described_class.new( other )).to be( false ), other.inspect unless other == %w[a.c a.c b.c]
      end
    end

    it 'takes an Array on either side' do
      expect(['./a.c', 'b.c'] == list( 'a.c', 'b.c' )).to be true
      expect(['b.c', 'a.c'] == list( 'a.c', 'b.c' )).to be false
    end

    it 'takes a Rake list on either side' do
      rake = Rake::FileList.new( ['./a.c', 'b.c'] )

      expect(list( 'a.c', 'b.c' ) == rake).to be true
      expect(rake == list( 'a.c', 'b.c' )).to be true
      expect(list( 'b.c', 'a.c' ) == rake).to be false
    end

    it 'is false for an Array holding what is not a path, and for anything else' do
      not_paths.each { |value| expect(list( 'a.c' ) == [value]).to be( false ), value.inspect }
      [nil, 'a.c', Set.new( ['a.c'] ), Object.new].each { |other| expect(list( 'a.c' ) == other).to be( false ), other.inspect }
    end
  end

  # An Array's hash and `eql?` know nothing of places, so only another PathList is `eql?`
  describe '#eql? and #hash' do
    it 'agree with `==`, so `uniq` and Hash keys take equal lists for one' do
      one, same, other = list( 'a.c', 'b.c' ), list( './a.c', 'b.c' ), list( 'b.c', 'a.c' )

      expect([one.eql?( same ), one.eql?( other )]).to eq( [true, false] )
      expect(one.hash).to eq( same.hash )
      expect(one.hash).to_not eq( other.hash )
      expect([one, same, other].uniq.map( &:to_a )).to eq( [['a.c', 'b.c'], ['b.c', 'a.c']] )
      expect({ one => 1 }[same]).to eq( 1 )
    end

    it 'keep a list apart from an Array' do
      expect(list( 'a.c' ).eql?( ['a.c'] )).to be false
      expect(list( 'a.c' ).is_a?( Array )).to be false
      expect(Array === list( 'a.c' )).to be false
    end
  end

  it 'answers to none of the methods of an Array or a Rake list it does not define' do
    paths = list( 'b.c', 'a.c' )

    [:push, :clear, :delete, :map!, :sort!, :sample, :shift, :[]=, :include, :pack, :exclude, :resolve, :pathmap].each { |method| expect(paths.respond_to?( method )).to be( false ), method.to_s }
    expect(['b.c', 'a.c']).to include( paths.to_a.sample( random: Random.new( 1 ) ) )
  end

  describe '#freeze' do
    let(:frozen) { list( 'b.c', 'a.c' ).freeze }

    it 'gives the list back and holds for its paths' do
      paths = list( 'b.c' )

      expect(paths.freeze).to equal( paths )
      expect(paths).to be_frozen
      expect(paths.first).to be_frozen
      expect { paths.first << 'pp' }.to raise_error( ::FrozenError )
    end

    it 'stops every change, one that would add nothing too' do
      [-> { frozen << 'c.c' }, -> { frozen << 'b.c' }, -> { frozen.concat( ['c.c'] ) }, -> { frozen.concat( [] ) }].each do |change|
        expect( &change ).to raise_error( ::FrozenError, /PathList/ )
      end
      expect(frozen.to_a).to eq( ['b.c', 'a.c'] )
    end

    it 'leaves every read working' do
      expect(frozen.include?( './a.c' )).to be true
      expect(frozen == ['b.c', 'a.c']).to be true
      expect(frozen.sort.to_a).to eq( ['a.c', 'b.c'] )
      expect(frozen.map( &:length )).to eq( [3, 3] )
      expect((frozen + ['c.c'] - ['b.c']).to_a).to eq( ['a.c', 'c.c'] )
    end

    it 'does not carry over to a dup, whose changes leave the frozen list alone' do
      copy = frozen.dup

      expect((copy << 'c.c').to_a).to eq( ['b.c', 'a.c', 'c.c'] )
      expect(frozen.to_a).to eq( ['b.c', 'a.c'] )
      expect(frozen.include?( 'c.c' )).to be false
    end

    it 'carries over to a clone, unless asked not to' do
      expect { frozen.clone << 'c.c' }.to raise_error( ::FrozenError )
      expect((frozen.clone( freeze: false ) << 'c.c').to_a).to eq( ['b.c', 'a.c', 'c.c'] )
      expect(frozen.to_a).to eq( ['b.c', 'a.c'] )
    end
  end

  it 'gives eight threads reading one frozen list the whole of it' do
    names  = Array.new( 500 ) { |index| "src/f#{index}.c" }
    frozen = described_class.new( names ).freeze
    ready  = Queue.new

    threads = Array.new( 8 ) do
      Thread.new do
        ready.pop
        [frozen.to_a, frozen.map( &:itself ), frozen.select { |path| frozen.include?( "./#{path}" ) }.to_a, frozen.sort.size, frozen.hash]
      end
    end
    8.times { ready << true }

    expect(threads.map( &:value )).to all( eq( [names, names, names, 500, described_class.new( names ).hash] ) )
  end

  # Random runs of the list's methods, each checked at every step against a plain Array put
  # through the same one and `uniq`. The Array holds pairs of a file's absolute path and the
  # spelling it was added by. The absolute path is written out by the generator rather than
  # worked out from the spelling, so the check shares no logic with the class.
  #
  # The inputs repeat. Set PATH_LIST_FUZZ_SEED to try others, and PATH_LIST_FUZZ_RUNS for
  # more of them.
  describe 'fuzzed runs of its methods' do
    let(:fuzz)   { Fuzz.new( seed_var: 'PATH_LIST_FUZZ_SEED', seed: 1224, runs_var: 'PATH_LIST_FUZZ_RUNS', runs: 100 ) }
    let(:random) { fuzz.random }
    # The segments of a few files, from the parent of the working directory `app`. On Windows,
    # Ruby gives a path's last segment the letter case it has on the disk, so these are names
    # no drive is likely to hold. Two differ in letter case alone, two in a leading space, two
    # in how they write the same letter, and two in their extension.
    let(:files) do
      [%w[app qa.c], ['app', ' qa.c'], %w[app qsrc qa.c], ['app', ' qsrc', 'qa.c'], %w[app qsrc qA.c], %w[app qsrc q[1].c], %w[app QSRC qb.c],
       %w[qlib qa.c], %w[qlib qa.s], %w[app CVS qa.c], ['app', "q\u00E9.c"], ['app', "qe\u0301.c"]]
    end

    # A file's place, and one of the many texts that name it
    def draw
      segments = files.sample( random: random )
      place    = [@ws, *segments].join( '/' )
      return [@windows ? place.downcase : place, spell( segments )]
    end

    def spell(segments)
      base, rest = [[@ws, segments], ['..', segments]].sample( random: random )
      base, rest = ['.', segments.drop( 1 )] if segments.first == 'app' && random.rand( 3 ).positive?

      text = rest.reduce( base ) { |path, segment| path + ['/', '/', '//', '/./', '/qx/../', '\\'].sample( random: random ) + segment }
      text = text.sub( %r{\A\./(?![/\\.])}, '' ) if random.rand( 2 ).zero?
      return @windows && random.rand( 3 ).zero? ? text.swapcase : text
    end

    def draws(max)
      return Array.new( random.rand( 0..max ) ) { draw }
    end

    # The same files, each spelled as it comes, in an Array or a list
    def given(pairs)
      texts = pairs.map( &:last )
      return random.rand( 2 ).zero? ? texts : described_class.new( texts )
    end

    # One method, run on the list and on the plain Array
    def step(paths, pairs)
      more   = draws( 4 )
      chosen = ->(text) { text.length.even? }

      case random.rand( 12 )
      when 0, 1 then more.reduce( [paths, pairs] ) { |(list, plain), pair| [list << pair.last, plain + [pair]] }
      when 2    then [paths.concat( given( more ) ), pairs + more]
      when 3    then [paths + given( more ), pairs + more]
      when 4    then [paths - given( more ), pairs.reject { |place, _| more.map( &:first ).include?( place ) }]
      when 5    then [paths.select( &chosen ), pairs.select { |_, text| chosen.call( text ) }]
      when 6    then [paths.reject( &chosen ), pairs.reject { |_, text| chosen.call( text ) }]
      when 7    then [paths.sort, pairs.sort_by( &:last )]
      when 8    then [paths.sort_by( &:reverse ), pairs.sort_by { |_, text| text.reverse }]
      when 9    then [paths.uniq, pairs]
      when 10   then [paths.freeze.dup, pairs]
      else           [described_class.new( given( more ) ), more]
      end
    end

    def check(paths, pairs)
      texts  = pairs.map( &:last )
      places = pairs.map( &:first )
      pair   = draw
      other  = draws( 3 ).uniq( &:first )

      expect(paths.to_a).to eq( texts )
      expect([paths.size, paths.last, paths[1..], paths.first( 2 )]).to eq( [texts.size, texts.last, texts[1..], texts.first( 2 )] )
      expect(paths.include?( pair.last )).to eq( places.include?( pair.first ) ), "#{pair.last} in #{texts}"
      expect(paths == given( other )).to eq( places == other.map( &:first ) ), "#{texts} == #{other}"
      expect(paths.eql?( described_class.new( other.map( &:last ) ) )).to eq( places == other.map( &:first ) ), "#{texts} eql #{other}"
      expect(paths.hash).to eq( described_class.new( places ).hash )
      expect(paths == places).to be true
      check_text( paths, pairs )
    end

    # Every file here has an extension. Its place changes as its text does.
    def check_text(paths, pairs)
      texts   = pairs.map( &:last )
      objects = pairs.map { |pair| pair.map { |path| path.sub( /\.[^.]*\z/, '.o' ) } }.uniq( &:first )

      expect([paths.join( ':' ), paths.join, paths.to_s]).to eq( [texts.join( ':' ), texts.join, texts.join( ' ' )] )
      expect(paths.ext( '.o' ).to_a).to eq( objects.map( &:last ) )
    end

    [false, true].each do |windows|
      it "match a plain Array of places at every step#{windows ? ', without regard to letter case on Windows' : ''}" do
        @windows = windows
        windows ? on_windows : off_windows

        fuzz.each_run do
          paths = described_class.new
          pairs = []
          left  = []
          10.times do
            before = [paths, paths.to_a]
            paths, pairs = step( paths, pairs )
            pairs = pairs.uniq( &:first )
            check( paths, pairs )
            left << before unless paths.equal?( before.first )
          end

          # A list left behind for a new one never changes with it
          left.each { |list, texts| expect([list.to_a, list.map { |path| list.include?( path ) }]).to eq( [texts, texts.map { true }] ) }
          expect(left.map { |list, _| list.hash }).to eq( left.map { |_, texts| described_class.new( texts ).hash } )
        end
      end
    end
  end
end
