# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Unit coverage for QuoteIncludeIsolator through a doubled file layer.
#
# What a staged directory really holds, and what a compiler makes of a staged copy, are
# filesystem and toolchain facts proven at integration tier in
# spec/integration/quote_include_isolator_spec.rb. This spec owns the decisions the
# isolator makes about which file operations to request.

require 'spec_helper'
require 'fuzz'
require 'ceedling/includes/header_reach'
require 'ceedling/quote_include_isolator'
require 'ceedling/constants'

describe QuoteIncludeIsolator do
  before(:each) do
    @file_wrapper = double('file_wrapper')
    @loginator    = double('loginator')
    allow(@loginator).to receive(:log)
    allow(@file_wrapper).to receive(:mkdir_tmp).and_return('build/tmp1')
    allow(@file_wrapper).to receive(:cp)
    allow(@file_wrapper).to receive(:rm_rf)

    @isolator = described_class.new( { :file_wrapper => @file_wrapper, :loginator => @loginator } )
  end

  describe '#isolate' do
    it 'copies each file into one fresh directory inside parent, named by basename alone' do
      isolation = @isolator.isolate( parent: 'build', files: ['src/a.h', 'lib/b.h'] )

      expect(@file_wrapper).to have_received(:mkdir_tmp).with(nil, 'build')
      expect(@file_wrapper).to have_received(:cp).with('src/a.h', 'build/tmp1/a.h')
      expect(@file_wrapper).to have_received(:cp).with('lib/b.h', 'build/tmp1/b.h')
      expect(isolation.dir).to eq('build/tmp1')
      expect(isolation.copy_of('lib/b.h')).to eq('build/tmp1/b.h')
    end

    it 'logs each staged copy at DEBUG verbosity' do
      @isolator.isolate( parent: 'build', files: ['src/a.h'] )

      expect(@loginator).to have_received(:log).with(a_string_including('src/a.h'), Verbosity::DEBUG)
    end

    # A #line directive makes every report about the copy name the original instead.
    it 'opens a location-preserving copy with a #line directive naming its original' do
      allow(@file_wrapper).to receive(:read_binary).with('src/gpio.c').and_return("int x;\n".b)
      allow(@file_wrapper).to receive(:write)

      @isolator.isolate( parent: 'build', files: ['src/gpio.c'], preserve_location: true )

      expect(@file_wrapper).to have_received(:write).with('build/tmp1/gpio.c', "#line 1 \"src/gpio.c\"\nint x;\n".b, 'wb')
      expect(@file_wrapper).to_not have_received(:cp)
    end

    # The directive is a C string literal, so a Windows path's separators need escaping.
    it 'escapes backslashes and quotes in the #line path' do
      allow(@file_wrapper).to receive(:read_binary).and_return(''.b)
      allow(@file_wrapper).to receive(:write)

      @isolator.isolate( parent: 'build', files: ['C:\\proj\\src\\gpio.c'], preserve_location: true )

      expect(@file_wrapper).to have_received(:write).with(anything, "#line 1 \"C:\\\\proj\\\\src\\\\gpio.c\"\n".b, 'wb')
    end
  end

  # A path is UTF-8, and a source can be in any encoding
  it 'names an original with quotes and accents in its path, over text of another encoding' do
    allow(@file_wrapper).to receive(:read_binary).and_return("// caf\xE9\n".b)
    allow(@file_wrapper).to receive(:write)
    file      = "src/\u00E9 \"x\".c"
    isolation = @isolator.isolate( parent: 'build', files: [file], preserve_location: true )

    expect(isolation.copy_of( file )).to eq("build/tmp1/\u00E9 \"x\".c")
    expect(@file_wrapper).to have_received(:write).with(isolation.copy_of( file ), "#line 1 \"src/\u00E9 \\\"x\\\".c\"\n// caf".b + "\xE9\n".b, 'wb')
  end

  # A compiler reads a byte order mark at the start of a file alone
  it "keeps a byte order mark ahead of a location-preserving copy's #line directive" do
    allow(@file_wrapper).to receive(:read_binary).and_return("\xEF\xBB\xBFint x;\n".b)
    allow(@file_wrapper).to receive(:write)

    @isolator.isolate( parent: 'build', files: ['src/gpio.c'], preserve_location: true )

    expect(@file_wrapper).to have_received(:write).with('build/tmp1/gpio.c', "\xEF\xBB\xBF#line 1 \"src/gpio.c\"\nint x;\n".b, 'wb')
  end

  # Files by absolute path, as much of FileWrapper as the isolator asks for
  class FilesInMemory
    attr_reader :files

    def initialize(files) = @files = files.transform_keys { |path| File.expand_path( path ) }
    def exist?(path) = @files.key?( File.expand_path( path ) )
    def directory?(_) = false
    def stat(_) = nil
    def read_binary(path) = @files.fetch( File.expand_path( path ) ).b
    def mkdir_tmp(_, parent) = "#{parent}/tmp1"
    def mkdir_for(path) = path

    def directory_entries(dir)
      below = "#{File.expand_path( dir )}/"
      names = @files.keys.filter_map { |path| path.delete_prefix( below ).split( '/' ).first if path.start_with?( below ) }
      return names.empty? ? raise( Errno::ENOENT ) : names.uniq
    end

    def write(path, text, *)
      raise "Two files at #{path}" if exist?( path )

      @files[File.expand_path( path )] = text
    end
  end

  # What a compiler reads for `#include "text"` in the file at `from`, or from no file
  def resolve(disk, text, search_paths, from: nil)
    return ( File.expand_path( text ) if disk.exist?( text ) ) if ProjectPaths.absolute?( text )

    dirs = [*( File.dirname( from ) if from ), *search_paths]
    found = dirs.map { |dir| File.expand_path( File.join( dir, text ) ) }.find { |path| disk.exist?( path ) }
    # A stand-in only includes the copy
    content = found ? disk.read_binary( found ).force_encoding( 'UTF-8' ) : ''
    return content[%r{\A#include "((?:[A-Za-z]:)?/.*)"}, 1] || found
  end

  # The mock's copy of each of `alike` says what its header does
  def reach_of(isolator, search_paths, mock_copies, alike = [])
    places = mock_copies.transform_keys { |path| ListedPath.place( path ) }
    same   = alike.map { |path| ListedPath.place( path ) }
    return isolator.header_reach( search_paths: search_paths, mock_copies: places ) { |place| !same.include?( place ) }
  end

  describe '#isolate_headers' do
    # `src/drivers/helper.h` and what it includes. The test mocks `src/drivers/foo.h`.
    let(:disk) do
      FilesInMemory.new(
        'src/drivers/helper.h' => %(#include "foo.h"\n#include "util.h"\n#include "far.h"\n#include "none.h"\n#include <util.h>\n#if __has_include("util.h")\n#endif\n),
        'src/drivers/foo.h' => '', 'src/drivers/util.h' => '', 'src/board/far.h' => '', 'mocks/drivers/foo.h' => ''
      )
    end
    let(:search_paths) { %w[mocks mocks/drivers src src/drivers src/board] }
    let(:mock_copies)  { { 'src/drivers/foo.h' => 'mocks/drivers/foo.h' } }

    def isolate(*headers, alike: [], **kinds)
      isolator = described_class.new( { file_wrapper: disk, loginator: @loginator } )
      isolation = isolator.isolate_headers( parent: 'build', headers: headers, reach: reach_of( isolator, search_paths, mock_copies, alike ), **kinds )
      isolator.write_copies( isolation )
      return isolation
    end

    it 'puts the copy at the first path that finds the header, and a stand-in at each other' do
      isolation = isolate( 'src/drivers/helper.h' )

      expect( isolation.copies ).to eq( 'src/drivers/helper.h' => 'build/tmp1/drivers/helper.h' )
      expect( isolation.stand_ins ).to eq( 'build/tmp1/helper.h' => 'src/drivers/helper.h' )
      expect( disk.read_binary( 'build/tmp1/helper.h' ) ).to eq( "#include \"#{File.expand_path( 'build/tmp1/drivers/helper.h' )}\"\n" )
    end

    it 'names the original and its neighbors in the copy, and leaves the rest to the search paths' do
      isolation = isolate( 'src/drivers/helper.h' )

      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to eq(
        %(#line 1 "src/drivers/helper.h"\n#include "foo.h"\n#include "drivers/util.h"\n#include "far.h"\n#include "none.h"\n#include <util.h>\n#if __has_include("drivers/util.h")\n#endif\n)
      )
      expect( isolation.neighbors ).to be_empty
    end

    # `lib/util.h` answers for it first, and no other path finds it
    it 'names a neighbor in full where the search paths give another file of its name' do
      search_paths.replace( %w[mocks mocks/drivers lib src/drivers src/board] )
      disk.files[File.expand_path( 'lib/util.h' )] = ''
      isolation = isolate( 'src/drivers/helper.h' )
      util      = File.expand_path( 'src/drivers/util.h' )

      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(#include "#{util}"\n), %(__has_include("#{util}")) )
      expect( isolation.neighbors ).to eq( util => 'src/drivers/util.h' )
    end

    # From the copy, `drivers/util.h` leads to the copy of `src/drivers/drivers/util.h`
    it 'names a neighbor by the next path that finds it where the first meets another copy' do
      disk.files[File.expand_path( 'src/drivers/drivers/util.h' )] = ''
      isolation = isolate( 'src/drivers/helper.h', 'src/drivers/drivers/util.h' )

      expect( isolation.copy_of( 'src/drivers/drivers/util.h' ) ).to eq( 'build/tmp1/drivers/drivers/util.h' )
      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(\n#include "util.h"\n) )
    end

    it 'names the copy of a neighbor that has one' do
      isolation = isolate( 'src/drivers/helper.h', 'src/drivers/util.h' )
      copy      = File.expand_path( isolation.copy_of( 'src/drivers/util.h' ) )

      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(#include "#{copy}"\n) )
    end

    # `src/board/far.h` is not beside helper.h, so what each finds must not change
    context 'where a copy stands beside another whose original has no such neighbor' do
      before(:each) do
        search_paths.replace( %w[mocks mocks/drivers src/drivers src/board] )
        disk.files[File.expand_path( 'src/drivers/helper.h' )] = %(#include "far.h"\n#include "gone.h"\n#include "../board/far.h"\n)
      end

      it "names what the search paths give the original, by that header's copy" do
        isolation = isolate( 'src/drivers/helper.h', 'src/board/far.h' )
        copy      = File.expand_path( isolation.copy_of( 'src/board/far.h' ) )

        expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to end_with(
          %(#include "#{copy}"\n#include "gone.h"\n#include "#{copy}"\n)
        )
      end

      # A __has_include there must still say no
      it 'finds nothing where the original finds nothing' do
        search_paths.replace( %w[mocks src src/board] )
        disk.files[File.expand_path( 'src/drivers/helper.h' )] = %(#if __has_include("../far.h")\n#endif\n)
        isolation = isolate( 'src/drivers/helper.h', 'src/board/far.h' )

        expect( disk.exist?( 'build/tmp1/far.h' ) ).to be true
        expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(__has_include("#{File.expand_path( 'src/drivers' )}/../far.h")) )
      end
    end

    # A build with nothing to compile reads no copy. FilesInMemory rejects a second write.
    it 'writes the files when asked, once for every thread that asks' do
      isolator  = described_class.new( { file_wrapper: disk, loginator: @loginator } )
      isolation = isolator.isolate_headers( parent: 'build', headers: ['src/drivers/helper.h'], reach: reach_of( isolator, search_paths, mock_copies ) )
      written   = -> { ['build/tmp1/drivers/helper.h', 'build/tmp1/helper.h'].map { |path| disk.exist?( path ) } }

      expect( written.call ).to eq( [false, false] )
      Array.new( 4 ) { Thread.new { isolator.write_copies( isolation ) } }.each( &:join )
      expect( written.call ).to eq( [true, true] )
    end

    it 'leaves a full path in a header as it is' do
      full = File.expand_path( 'src/drivers/util.h' )
      disk.files[File.expand_path( 'src/drivers/helper.h' )] = %(#include "#{full}"\n)

      expect( disk.read_binary( isolate( 'src/drivers/helper.h' ).copy_of( 'src/drivers/helper.h' ) ) ).to end_with( %(\n#include "#{full}"\n) )
    end

    it "names the mock's copy in full where the search paths give that of another mocked header of its name" do
      search_paths.replace( %w[mocks mocks/drivers mocks/board src/drivers src/board] )
      mock_copies['src/board/foo.h'] = 'mocks/board/foo.h'
      disk.files.merge!( { 'src/board/foo.h' => '', 'mocks/board/foo.h' => '', 'src/board/near.h' => %(#include "foo.h"\n) }.transform_keys { |path| File.expand_path( path ) } )

      expect( disk.read_binary( isolate( 'src/board/near.h' ).copy_of( 'src/board/near.h' ) ) ).to end_with( %(\n#include "#{File.expand_path( 'mocks/board/foo.h' )}"\n) )
    end

    # `lib/drivers/foo.h` is no mocked header. Its copy lands where the copy of helper.h looks first.
    it "names the mock's copy in full where another header's copy would answer first" do
      search_paths.replace( %w[mocks/drivers lib src src/drivers] )
      disk.files[File.expand_path( 'lib/drivers/foo.h' )] = ''
      isolation = isolate( 'src/drivers/helper.h', 'lib/drivers/foo.h' )

      expect( isolation.copy_of( 'lib/drivers/foo.h' ) ).to eq( 'build/tmp1/drivers/foo.h' )
      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(#include "#{File.expand_path( 'mocks/drivers/foo.h' )}"\n) )
    end

    # A mock's copy has only that name to find it by. The headers follow the order of the mocks.
    it 'has the filename find the last near header of that name, ahead of any other' do
      search_paths.replace( %w[mocks mocks/drivers lib] )
      disk.files.merge!( %w[lib/util.h src/board/util.h].to_h { |path| [File.expand_path( path ), ''] } )
      headers   = %w[lib/util.h src/drivers/util.h src/board/util.h]
      isolation = isolate( *headers, near: headers.drop( 1 ) )

      expect( isolation.copies.values ).to eq( ['build/tmp1/_/0/util.h', 'build/tmp1/_/1/util.h', 'build/tmp1/util.h'] )
      expect( isolation.stand_ins ).to be_empty
    end

    # Both `util.h` and `lib/util.h` find the neighbor, and the copy of another header has the first
    it 'names a neighbor by a path that no copy has taken' do
      search_paths.replace( %w[mocks mocks/drivers lib src .] )
      disk.files.merge!( {
        'lib/util.h' => '', 'src/drivers/util.h' => '', 'src/drivers/helper.h' => %(#include "../../lib/util.h"\n)
      }.transform_keys { |path| File.expand_path( path ) } )
      isolation = isolate( 'src/drivers/helper.h', 'src/drivers/util.h', near: %w[src/drivers/util.h] )

      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to end_with( %(\n#include "lib/util.h"\n) )
    end

    it 'adds a stand-in at the filename of a near header that only a longer path finds' do
      search_paths.replace( %w[mocks mocks/drivers lib src] )
      disk.files[File.expand_path( 'lib/helper.h' )] = ''
      isolation = isolate( 'src/drivers/helper.h', near: %w[src/drivers/helper.h] )

      expect( isolation.copies ).to eq( 'src/drivers/helper.h' => 'build/tmp1/drivers/helper.h' )
      expect( isolation.stand_ins ).to eq( 'build/tmp1/helper.h' => 'src/drivers/helper.h' )
    end

    it 'gives the copy of an unsearched header no other place, and none at all if it is not near' do
      headers   = %w[src/drivers/helper.h src/drivers/util.h]
      isolation = isolate( *headers, near: headers.first( 1 ), unsearched: headers )

      expect( isolation.copies.values ).to eq( ['build/tmp1/helper.h', 'build/tmp1/_/1/util.h'] )
      expect( isolation.stand_ins ).to be_empty
    end

    # Each reads a guarded header once. The original can hold a setting from the files around it.
    { [] => 'the mocked header itself', ['src/drivers/helper.h'] => "the mock's copy for a near header" }.each do |near, named|
      it "names #{named} where the two say the same" do
        isolation = isolate( 'src/drivers/helper.h', alike: ['src/drivers/foo.h'], near: near )
        wanted    = near.empty? ? File.expand_path( 'src/drivers/foo.h' ) : 'foo.h'

        expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ).lines[1] ).to eq( %(#include "#{wanted}"\n) )
      end
    end

    { [] => 'the original', ['src/drivers/helper.h'] => 'its copy, for a near header,' }.each do |near, named|
      it "names #{named} for a neighbor whose copy leads astray" do
        headers   = %w[src/drivers/helper.h src/drivers/util.h]
        isolation = isolate( *headers, near: near + headers.drop( 1 ), unsearched: headers.drop( 1 ), astray: headers.drop( 1 ) )
        wanted    = near.empty? ? 'drivers/util.h' : File.expand_path( 'build/tmp1/util.h' )

        expect( isolation.copy_of( 'src/drivers/util.h' ) ).to eq( 'build/tmp1/util.h' )
        expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(\n#include "#{wanted}"\n) )
      end
    end

    # On a disk, the copy at `drivers/helper.h` needs its directory first
    it 'makes the directory of each file it writes' do
      made = []
      allow(disk).to receive(:mkdir_for) { |path| made << path; path }
      allow( disk ).to( receive( :write ).and_wrap_original { |write, path, *rest| write.call( path, *rest ) if made.include?( path ) } )
      isolate( 'src/drivers/helper.h' )

      expect( ['build/tmp1/drivers/helper.h', 'build/tmp1/helper.h'] ).to all( satisfy { |path| disk.exist?( path ) } )
    end

    # `lib/util.h` answers for it, so only the full path in another copy can reach this one
    it 'puts the copy of a header that the search paths do not find where none of them looks' do
      search_paths.replace( %w[mocks mocks/drivers lib src/drivers src/board] )
      disk.files[File.expand_path( 'lib/util.h' )] = ''
      isolation = isolate( 'src/drivers/helper.h', 'src/drivers/util.h' )
      copy      = isolation.copy_of( 'src/drivers/util.h' )

      expect( copy ).to eq( 'build/tmp1/_/1/util.h' )
      expect( isolation.stand_ins ).to be_empty
      expect( disk.read_binary( copy ) ).to start_with( %(#line 1 "src/drivers/util.h"\n) )
      expect( disk.read_binary( isolation.copy_of( 'src/drivers/helper.h' ) ) ).to include( %(#include "#{File.expand_path( copy )}"\n) )
    end
  end

  describe '#quoted_includes' do
    # The tests of a project build side by side and read the same headers
    it 'reads a file once for all threads that ask at the same time' do
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      expect(@file_wrapper).to(receive(:read_binary).once { sleep( 0.02 ) && %(#include "b.h"\n) })

      expect( Array.new( 4 ) { Thread.new { @isolator.quoted_includes( 'src/a.h' ) } }.map( &:value ) ).to eq( [['b.h']] * 4 )
    end

    it 'reads a file again after a failure to' do
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      allow(@file_wrapper).to receive(:read_binary).and_invoke( ->(_) { raise Errno::EIO }, ->(_) { %(#include "b.h"\n) } )

      expect { @isolator.quoted_includes( 'src/a.h' ) }.to raise_error( Errno::EIO )
      expect( @isolator.quoted_includes( 'src/a.h' ) ).to eq( ['b.h'] )
    end

    it 'reads a file once, and gives nothing for one that is gone' do
      allow(@file_wrapper).to receive(:exist?) { |path| path == 'src/a.h' }
      expect(@file_wrapper).to receive(:read_binary).with('src/a.h').once.and_return( %(#include "b.h"\n) )

      2.times { expect( @isolator.quoted_includes( 'src/a.h' ) ).to eq( ['b.h'] ) }
      expect( @isolator.quoted_includes( 'src/gone.h' ) ).to eq( [] )
    end
  end

  describe '#header_reach' do
    # A search remembers what it found, and each test searches in two steps
    it 'gives one instance for the same search paths and mocks' do
      asked = { search_paths: ['src'], mock_copies: { 'foo.h' => 'mocks/foo.h' } }
      reach = @isolator.header_reach( **asked )

      expect( @isolator.header_reach( **asked ) ).to equal( reach )
      expect( @isolator.header_reach( **asked, search_paths: ['lib'] ) ).to_not equal( reach )
    end

    it 'gives another instance for other mocks' do
      reach = @isolator.header_reach( search_paths: ['src'], mock_copies: { 'foo.h' => 'mocks/foo.h' } )
      expect( @isolator.header_reach( search_paths: ['src'], mock_copies: {} ) ).to_not equal( reach )
    end
  end

  describe '#mock_copy_traits' do
    let(:header) { "#ifndef FOO_H\n#define FOO_H\n%s#endif\n" }

    def traits(texts)
      allow(@file_wrapper).to receive(:read_binary) { |path| texts.fetch( path ) }
      return @isolator.mock_copy_traits( header: 'src/foo.h', input: 'pre/foo.h', copy: 'mocks/foo.h' )
    end

    # A macro can hide the inline function in the header itself
    it 'weighs the text CMock read for bodies, and the header for its guard' do
      found = traits( 'src/foo.h' => header % "INLINE_ALL\n", 'pre/foo.h' => "#ifndef X\nstatic inline int f(void) { return 1; }\n#endif\n", 'mocks/foo.h' => header % "int f(void);\n" )
      expect( found.to_h ).to eq( leaves_bodies_out: true, shares_guard: true, preprocessed: true )
    end

    it 'says where nothing is left out, and no guard is shared' do
      found = traits( 'src/foo.h' => "#pragma once\nint f(void);\n", 'pre/foo.h' => "int f(void);\n", 'mocks/foo.h' => "int f(void);\n" )
      expect( found.to_h ).to eq( leaves_bodies_out: false, shares_guard: false, preprocessed: true )
    end

    # Preprocessed text has settled what the header would take from its surroundings
    it "calls a mock's copy worse only where it is no different and CMock read other text than the header's" do
      same = header % ''
      expect( traits( 'src/foo.h' => same, 'pre/foo.h' => same, 'mocks/foo.h' => same ) ).to be_worse

      expect( HeaderLookup::MockCopyTraits.new( false, false, true ) ).to_not be_worse
      allow(@file_wrapper).to receive(:read_binary).and_return( same )
      expect( @isolator.mock_copy_traits( header: 'src/foo.h', input: 'src/foo.h', copy: 'mocks/other.h' ) ).to_not be_worse
    end

    it 'weighs each copy by its own text' do
      allow(@file_wrapper).to receive(:read_binary) { |path| path == 'mocks/b.h' ? 'int f(void);' : 'int f(void) {}' }
      left_out = %w[a.h b.h].map { |name| @isolator.mock_copy_traits( header: "src/#{name}", input: "src/#{name}", copy: "mocks/#{name}" ).leaves_bodies_out }

      expect( left_out ).to eq( [false, true] )
    end

    it 'reads the files of each copy once' do
      2.times { traits( 'src/foo.h' => '', 'pre/foo.h' => '', 'mocks/foo.h' => '' ) }
      expect( @file_wrapper ).to have_received( :read_binary ).exactly( 3 ).times
    end
  end

  describe '#settled_defaults' do
    it "gives the defaults a mock's copy holds outright, and reads each copy's files once" do
      texts = { 'src/foo.h' => "#ifndef SIZE\n#define SIZE 16\n#endif\n", 'mocks/foo.h' => "#define SIZE 16\n" }
      allow(@file_wrapper).to receive(:read_binary) { |path| texts.fetch( path ) }

      2.times { expect( @isolator.settled_defaults( header: 'src/foo.h', copy: 'mocks/foo.h' ) ).to eq( 'SIZE' => '16' ) }
      expect( @file_wrapper ).to have_received( :read_binary ).twice
    end

    it "keeps the answer for one mock's copy apart from another's" do
      allow(@file_wrapper).to receive(:read_binary) do |path|
        macro = File.basename( path, '.h' ).upcase
        path.start_with?( 'src/' ) ? "#ifndef #{macro}\n#define #{macro} 16\n#endif\n" : "#define #{macro} 16\n"
      end

      answers = %w[foo bar].map { |name| @isolator.settled_defaults( header: "src/#{name}.h", copy: "mocks/#{name}.h" ) }
      expect( answers ).to eq( [{ 'FOO' => '16' }, { 'BAR' => '16' }] )
    end
  end

  describe '#copies_named' do
    let(:isolation) { QuoteIncludeIsolator::Isolation.new( 'b/tmp1', { 'src/a.h' => 'b/tmp1/a.h', 'src/b.h' => 'b/tmp1/b.h' } ) }

    it 'gives each original whose copy the file names, once, and leaves the file as it is' do
      allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( true )
      allow(@file_wrapper).to receive(:read_binary).with( 'build/deps' ).and_return( "a.o: b/tmp1/b.h src/a.h b/tmp1/b.h\n".b )
      expect(@file_wrapper).to_not receive(:write)

      expect( @isolator.copies_named( isolation, 'build/deps' ) ).to eq( ['src/b.h'] )
    end

    it 'gives none for a file that is not there' do
      allow(@file_wrapper).to receive(:exist_with_retry?).and_return( false )
      expect( @isolator.copies_named( isolation, 'build/deps' ) ).to eq( [] )
    end
  end

  describe '#unquoted_includes?' do
    it 'says whether a macro names a header' do
      allow(@file_wrapper).to receive(:read_binary).and_return( %(#include "b.h"\n), "#include BOARD\n" )
      expect( Array.new( 2 ) { @isolator.unquoted_includes?( 'src/a.h' ) } ).to eq( [false, true] )
    end
  end

  context 'with random projects' do
    let(:fuzz)   { Fuzz.new( seed_var: 'ISOLATOR_FUZZ_SEED', seed: 1414, runs_var: 'ISOLATOR_FUZZ_RUNS', runs: 150 ) }
    let(:random) { fuzz.random }

    def pick(*from) = from.flatten.sample( random: random )
    def some(from, count) = from.sample( random.rand( count ), random: random )

    # Few names in few directories, so that headers share names, climb and hide one another
    let(:dirs)  { %w[src src/a src/a/b src/b lib] }
    let(:names) { %w[foo.h foo.hpp bar.h baz.h] }

    def text_for
      climb = pick( '', '', '', '../', '../a/', 'a/', 'b/', 'a/b/', '../../' )
      return climb + pick( names )
    end

    def random_project
      headers = some( dirs.product( names ).map { |dir, name| "#{dir}/#{name}" }, 4..14 )
      files   = headers.to_h { |header| [header, Array.new( random.rand( 4 ) ) { %(#include "#{text_for}"\n) }.join] }
      mocked  = some( headers, 1..3 ).to_h { |header| [header, "mocks/#{header}"] }
      paths   = ['mocks', *mocked.values.map { |copy| File.dirname( copy ) }.uniq, *some( ['.', *dirs], 1..6 )]
      return FilesInMemory.new( files.merge( mocked.values.to_h { |copy| [copy, ''] } ) ), headers, mocked, paths
    end

    # Each #include of a copy reaches what the original's does, by its copy if it has one. The one
    # difference is a mock's copy where the original reaches a mocked header that a mock answers for,
    # and that differs from it or that a near header reads.
    # The filename of a near header finds the last such copy, and nothing else finds an unsearched one.
    it 'reads what each original reads, but for the mocked headers' do
      fuzz.each_run do
        disk, headers, mocked, paths = random_project
        isolator  = described_class.new( { file_wrapper: disk, loginator: @loginator } )
        copied    = some( headers - mocked.keys, 1..6 )
        texts     = Array.new( 30 ) { text_for }.uniq
        searched  = texts.to_h { |text| [text, resolve( disk, text, paths )] }
        read      = copied.to_h { |header| [header, isolator.quoted_includes( header ).map { |text| resolve( disk, text, paths, from: header ) }] }
        answered  = ->(text) { mocked.values.any? { |copy| File.expand_path( copy ) == resolve( disk, text, paths ) } }
        alike     = some( mocked.keys, 0..mocked.length )
        near      = some( copied, 0..copied.length )
        wanted    = copied.to_h do |header|
          [header, isolator.quoted_includes( header ).zip( read[header] ).map do |text, file|
            mock = mocked.find { |real, _| File.expand_path( real ) == file && file == File.expand_path( File.join( File.dirname( header ), text ) ) }
            taken = mock && answered.call( text ) && ( near.include?( header ) || !alike.include?( mock.first ) )
            taken ? File.expand_path( mock.last ) : file
          end]
        end

        unsearched = some( copied, 0..2 )
        kinds      = { near: near, unsearched: unsearched, astray: some( near, 0..near.length ) }
        isolation  = isolator.isolate_headers( parent: 'build', headers: copied, reach: reach_of( isolator, paths, mocked, alike ), **kinds )
        isolator.write_copies( isolation )
        near.each { |header| searched[File.basename( header )] = File.expand_path( header ) }
        originals = isolation.copies.to_h { |header, copy| [File.expand_path( copy ), File.expand_path( header )] }
        original  = ->(file) { originals.fetch( file, file ) }
        ahead     = [isolation.dir, *paths]

        texts.each do |text|
          found = resolve( disk, text, ahead )
          expect( original.call( found ) ).to eq( searched[text] ), "#{text} finds another file"
          expect( near.map { |header| File.basename( header ) } ).to include( text ) if unsearched.any? { |header| found == File.expand_path( isolation.copies[header] ) }
        end
        isolation.copies.each do |header, copy|
          found = disk.read_binary( copy ).scan( /^#include "(.*)"/ ).flatten.uniq.map { |text| original.call( resolve( disk, text.force_encoding( 'UTF-8' ), ahead, from: copy ) ) }
          expect( found.uniq ).to eq( wanted[header].uniq ), "#{header} reads #{found}, not #{wanted[header]}"
        end
      end
    end

    # Names that start alike, blanks, and either separator
    it 'restores each whole path of a dependency file, and no other' do
      written = ->(path) { path.gsub( /[ #]/ ) { "\\#{_1}" }.gsub( '$', '$$' ) }

      fuzz.each_run do
        stems     = %w[foo foo.h foo.hpp my\ foo.h f#.h f$.h a/foo.h].map { |name| name.tr( '\\', '' ) }
        copies    = some( stems, 1..5 ).to_h { |name| ["src/#{pick( 'x', 'my y' )}/#{name}", "my b/tmp1/#{name}"] }
        isolation = QuoteIncludeIsolator::Isolation.new( 'my b/tmp1', copies )
        others    = stems.map { |name| "src/#{name}" } + ['my b/tmp10/foo.h', 'my b/tmp1/none.h', 'tmp1/foo.h']

        tokens   = Array.new( random.rand( 1..9 ) ) { random.rand( 2 ).zero? ? copies.to_a.sample( random: random ) : [others.sample( random: random )] * 2 }
        ends     = tokens.map { pick( ' ', " \\\n ", " \\\r\n ", ":\n" ) }
        spelled  = tokens.map { |original, copy| original != copy && random.rand( 3 ).zero? ? copy.gsub( ' ', '\\ ' ).gsub( '#', '\\#' ).gsub( '$', '$$' ).tr( '/', '\\' ) : written.call( copy ) }

        expect( isolation.restore_paths( spelled.zip( ends ).join ) ).to eq( tokens.map { |original, _| written.call( original ) }.zip( ends ).join )
      end
    end
  end

  describe '#within' do
    it 'yields the isolation, then releases its directory' do
      yielded = nil
      @isolator.within( parent: 'build', files: ['src/a.h'] ) { |isolation| yielded = isolation }

      expect(yielded.dir).to eq('build/tmp1')
      expect(@file_wrapper).to have_received(:rm_rf).with('build/tmp1')
    end

    it 'stages as #isolate does' do
      allow(@file_wrapper).to receive(:read_binary).with('src/a.c').and_return(''.b)
      allow(@file_wrapper).to receive(:write)
      @isolator.within( parent: 'build', files: ['src/a.c'], preserve_location: true ) { |isolation| expect(isolation.copies).to eq( 'src/a.c' => 'build/tmp1/a.c' ) }

      expect(@file_wrapper).to have_received(:mkdir_tmp).with(nil, 'build')
      expect(@file_wrapper).to have_received(:write).with('build/tmp1/a.c', "#line 1 \"src/a.c\"\n", 'wb')
    end

    it 'raises the failure of a file that could not be staged' do
      allow(@file_wrapper).to receive(:cp).and_raise('disk full')
      expect { @isolator.within( parent: 'build', files: ['src/a.h'] ) {} }.to raise_error('disk full')
    end

    it 'releases the directory even when the block raises' do
      expect {
        @isolator.within( parent: 'build', files: ['src/a.h'] ) { raise 'boom' }
      }.to raise_error('boom')

      expect(@file_wrapper).to have_received(:rm_rf).with('build/tmp1')
    end
  end

  describe '#release' do
    it 'removes the directory and logs the removal at DEBUG verbosity' do
      @isolator.release('build/tmp1')

      expect(@file_wrapper).to have_received(:rm_rf).with('build/tmp1')
      expect(@loginator).to have_received(:log).with(a_string_including('build/tmp1'), Verbosity::DEBUG)
    end
  end

  describe QuoteIncludeIsolator::Isolation do
    # gcc writes a space in a dependency path as `\ `, and lists each header once more as a target
    it 'restores a path that holds a space, as a prerequisite and as a target' do
      isolation = QuoteIncludeIsolator::Isolation.new('/b/my build/tmp1', { 'src/my gpio.c' => '/b/my build/tmp1/my gpio.c' })
      text = "gpio.o: /b/my\\ build/tmp1/my\\ gpio.c src/gpio.h\n/b/my\\ build/tmp1/my\\ gpio.c:\n"

      expect(isolation.restore_paths(text)).to eq("gpio.o: src/my\\ gpio.c src/gpio.h\nsrc/my\\ gpio.c:\n")
    end

    # `foo.h` starts the name of `foo.hpp`, and `tmp1` that of `tmp10`
    it 'replaces whole paths alone' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'src/a/foo.h' => 'b/tmp1/foo.h', 'src/b/foo.hpp' => 'b/tmp1/foo.hpp' })

      expect(isolation.restore_paths("b/tmp1/foo.hpp b/tmp1/foo.h b/tmp10/foo.h xb/tmp1/foo.h \\\n b/tmp1/foo.h\n"))
        .to eq("src/b/foo.hpp src/a/foo.h b/tmp10/foo.h xb/tmp1/foo.h \\\n src/a/foo.h\n")
    end

    it 'restores a path in any spelling a compiler gives it' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'src/gpio.h' => 'b/tmp1/gpio.h' })
      spellings = ['./b/tmp1/gpio.h', 'b\\tmp1\\gpio.h', 'b/tmp1/x/../gpio.h', File.expand_path( 'b/tmp1/gpio.h' )]

      expect(isolation.restore_paths(spellings.join(' '))).to eq((['src/gpio.h'] * 4).join(' '))
    end

    it 'escapes what Make reads as more than a character of the original' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'src/a #1$.c' => 'b/tmp1/a #1$.c' })
      expect(isolation.restore_paths('b/tmp1/a\\ \\#1$$.c')).to eq('src/a\\ \\#1$$.c')
    end

    it "restores a stand-in to its copy's original, and a neighbor to the path the original gives it" do
      isolation = QuoteIncludeIsolator::Isolation.new(
        'b/tmp1', { 'src/gpio.h' => 'b/tmp1/gpio.h' }, { 'b/tmp1/src/gpio.h' => 'src/gpio.h' }, { '/p/src/util.h' => 'src/util.h' }
      )
      named = []

      expect(isolation.restore_paths('b/tmp1/src/gpio.h /p/src/util.h /p/src/other.h') { |original| named << original })
        .to eq('src/gpio.h src/util.h /p/src/other.h')
      expect(named).to eq(['src/gpio.h'])
    end

    it 'leaves a name in no encoding it knows as it is' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'src/gpio.h' => 'b/tmp1/gpio.h' })
      expect(isolation.restore_paths("caf\xE9.h b/tmp1/gpio.h".b)).to eq("caf\xE9.h src/gpio.h".b)
    end

    # A dependency file's other names may be in no encoding at all
    it 'restores a path with accents, in text of any encoding' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { "src/\u00E9.h" => "b/tmp1/\u00E9.h" })

      expect(isolation.restore_paths("b/tmp1/\u00E9.h \u00E8.h")).to eq("src/\u00E9.h \u00E8.h")
      expect(isolation.restore_paths("caf\xE9.h b/tmp1/\u00E9.h")).to eq("caf\xE9.h src/\u00E9.h")
      expect(isolation.restore_paths("caf\xE9.h b/tmp1/\u00E9.h \u00E8.h".b)).to eq("caf\xE9.h src/\u00E9.h \u00E8.h".b)
    end

    it 'restores a path that holds a tab, and more than one dollar sign' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { "src/a\t$1$.h" => "b/tmp1/a\t$1$.h" })
      expect(isolation.restore_paths("b/tmp1/a\\\t$$1$$.h")).to eq("src/a\\\t$$1$$.h")
    end

    # Clang writes `\` between directories on Windows
    it 'restores a neighbor whose path is written with backslashes' do
      isolation = QuoteIncludeIsolator::Isolation.new('C:/b/tmp1', {}, {}, { 'C:/p/src/util.h' => 'src/util.h' })
      expect(isolation.restore_paths('C:\\p\\src\\util.h')).to eq('src/util.h')
    end

    it 'keeps backslashes of a Windows original intact' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'C:\\src\\gpio.c' => 'b/tmp1/gpio.c' })

      expect(isolation.restore_paths('gpio.o: b/tmp1/gpio.c')).to eq('gpio.o: C:\\src\\gpio.c')
    end

    it 'restores paths within binary content' do
      isolation = QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'src/gpio.c' => 'b/tmp1/gpio.c' })

      expect(isolation.restore_paths("gpio.o: b/tmp1/gpio.c\r\n".b)).to eq("gpio.o: src/gpio.c\r\n".b)
    end
  end

  describe '#restore_dependencies' do
    let(:isolation) { QuoteIncludeIsolator::Isolation.new('b/tmp1', { 'src/gpio.c' => 'b/tmp1/gpio.c' }) }

    it 'rewrites a dependency file so it names the original' do
      allow(@file_wrapper).to receive(:exist_with_retry?).with('gpio.d').and_return(true)
      allow(@file_wrapper).to receive(:read_binary).with('gpio.d').and_return("gpio.o: b/tmp1/gpio.c\n".b)
      allow(@file_wrapper).to receive(:write)

      @isolator.restore_dependencies(isolation, 'gpio.d')

      expect(@file_wrapper).to have_received(:write).with('gpio.d', "gpio.o: src/gpio.c\n".b, 'wb')
    end

    it 'leaves a dependency file untouched when it never names the copy' do
      allow(@file_wrapper).to receive(:exist_with_retry?).and_return(true)
      allow(@file_wrapper).to receive(:read_binary).and_return("gpio.o: src/gpio.c\n".b)

      expect(@file_wrapper).to_not receive(:write)
      @isolator.restore_dependencies(isolation, 'gpio.d')
    end

    # A compiler run without -MMD writes no dependency file at all.
    it 'does nothing when the dependency file does not exist' do
      allow(@file_wrapper).to receive(:exist_with_retry?).and_return(false)

      expect(@file_wrapper).to_not receive(:read_binary)
      @isolator.restore_dependencies(isolation, 'gpio.d')
    end
  end

  describe '#includes_by_name?' do
    def with_content(content)
      allow(@file_wrapper).to receive(:exist?).with('src/gpio.c').and_return(true)
      allow(@file_wrapper).to receive(:read).with('src/gpio.c').and_return(content)
    end

    it 'matches a quoted include of the header by name' do
      with_content("#include \"board.h\"\n")
      expect(@isolator.includes_by_name?('src/gpio.c', 'board.h')).to be true
    end

    it 'matches a quoted include carrying a path ahead of the name' do
      with_content("#include \"drivers/board.h\"\n")
      expect(@isolator.includes_by_name?('src/gpio.c', 'board.h')).to be true
    end

    it 'reads past a comment in another encoding' do
      with_content( "// \xFC\n#include \"board.h\"\n" )
      expect(@isolator.includes_by_name?('src/gpio.c', 'board.h')).to be true
    end

    # Only a quoted include takes the same-directory shortcut.
    it 'ignores an angle-bracket include and a different header sharing a suffix' do
      with_content("#include <board.h>\n#include \"myboard.h\"\n")
      expect(@isolator.includes_by_name?('src/gpio.c', 'board.h')).to be false
    end

    it 'is false for a file that does not exist' do
      allow(@file_wrapper).to receive(:exist?).with('src/gone.c').and_return(false)
      expect(@isolator.includes_by_name?('src/gone.c', 'board.h')).to be false
    end
  end
end
