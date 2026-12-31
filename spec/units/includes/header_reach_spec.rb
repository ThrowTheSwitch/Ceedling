# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/directory_names'
require 'ceedling/filesystem/disk_places'
require 'ceedling/includes/header_reach'

describe HeaderReach do
  # A test mocks `src/drivers/foo.h`, and its mock's copy of that header is `mocks/drivers/foo.h`
  let(:files)        { %w[mocks/drivers/foo.h src/drivers/foo.h src/drivers/helper.h] }
  let(:mock_copies)  { { ListedPath.place( 'src/drivers/foo.h' ) => 'mocks/drivers/foo.h' } }
  let(:search_paths) { %w[mocks mocks/drivers src src/drivers] }
  let(:includes)     { { 'src/drivers/helper.h' => ['foo.h'] } }

  # The disk has the last word on each search path that a listing doesn't rule out
  let(:asked) { [] }
  let(:reach) do
    file_wrapper = double( 'FileWrapper' )
    allow(file_wrapper).to receive(:exist?) { |path| files.include?( path ).tap { asked << path } }
    allow(file_wrapper).to receive(:directory_entries) { |dir| files.filter_map { |path| path.delete_prefix( "#{dir}/" )[%r{\A[^/]+}] if path.start_with?( "#{dir}/" ) } }
    allow(file_wrapper).to receive(:directory?) { |path| files.any? { |file| file.start_with?( "#{path}/" ) } }
    allow(file_wrapper).to receive(:stat).and_return( nil )
    HeaderReach.new(
      search_paths: search_paths, mock_copies: mock_copies, file_wrapper: file_wrapper,
      names: DirectoryNames.new( file_wrapper ), places: DiskPlaces.new( file_wrapper ), includes_of: ->(file) { includes.fetch( file ) }
    )
  end

  describe '#bypasses' do
    it 'gives each #include that reaches a mocked header beside the file, with its place' do
      expect( reach.bypasses( 'src/drivers/helper.h' ) ).to eq( 'foo.h' => ListedPath.place( 'src/drivers/foo.h' ) )
    end

    it 'follows a path that climbs, where a mock answers it too' do
      files << 'mocks/board/../drivers/foo.h'
      search_paths << 'mocks/board'
      includes['src/board/board.h'] = ['../drivers/foo.h']

      expect( reach.bypasses( 'src/board/board.h' ).keys ).to eq( ['../drivers/foo.h'] )
    end

    # A header elsewhere reaches the mock through the search paths already
    it 'gives nothing for a file away from the mocked header, or one that never names it' do
      includes.merge!( 'src/app.h' => ['foo.h'], 'src/drivers/util.h' => ['bar.h', 'myfoo.h'] )

      expect( reach.bypasses( 'src/app.h' ) ).to be_empty
      expect( reach.bypasses( 'src/drivers/util.h' ) ).to be_empty
    end

    # Each mock's own header is one, so a test has many. Reading one here would raise a KeyError.
    it "reads no header beside a mock's copy" do
      expect( reach.bypasses( 'mocks/drivers/mock_foo.h' ) ).to be_empty
    end

    # A copy of the file would read the real header all the same
    it 'gives nothing where the search paths answer with the real header' do
      search_paths.rotate!( 2 )
      expect( reach.bypasses( 'src/drivers/helper.h' ) ).to be_empty
    end

    context 'on Windows, where a name matches in any letter case' do
      let(:files)       { %w[mocks/drivers/Foo.h src/drivers/Foo.h src/drivers/helper.h] }
      let(:mock_copies) { { ListedPath.place( 'src/drivers/Foo.h' ) => 'mocks/drivers/Foo.h' } }
      let(:includes)    { { 'src/drivers/helper.h' => ['Foo.h'] } }

      before(:each) { stub_const( 'ProjectPaths::WINDOWS', true ) }

      it 'finds a mocked header whose name holds a capital' do
        expect( reach.bypasses( 'src/drivers/helper.h' ).keys ).to eq( ['Foo.h'] )
      end
    end
  end

  describe '#beside' do
    # `src/drivers/link` leads elsewhere, so what its `..` names is not `src/drivers/foo.h`
    it 'tells a file reached through a link from the one its text names' do
      allow(reach.instance_variable_get( :@file_wrapper )).to receive(:stat) { |path| double( 'Stat', dev: 1, ino: path.include?( 'link' ) ? 2 : 1 ) }
      includes['src/drivers/helper.h'] = ['link/../foo.h']
      files << 'mocks/drivers/link/../foo.h'

      expect( reach.beside( 'src/drivers/helper.h', 'link/../foo.h' ) ).to eq( 'src/drivers/link/../foo.h' )
      expect( reach.bypasses( 'src/drivers/helper.h' ) ).to be_empty
    end

    it 'takes a full path as it is' do
      full = File.expand_path( 'src/drivers/foo.h' )
      expect( reach.beside( 'src/board/near.h', full ) ).to eq( ListedPath.place( full ) )
    end
  end

  describe '#copy_misled?' do
    # The mocked header names `port.h` beside it, and so does its mock's copy, from elsewhere
    before(:each) do
      files << 'src/drivers/port.h'
      includes.merge!( 'src/drivers/foo.h' => ['port.h'], 'mocks/drivers/foo.h' => ['port.h'] )
    end

    let(:listed) { places( 'src/drivers/foo.h', 'src/drivers/port.h' ) }

    def places(*paths) = paths.to_h { |path| [ListedPath.place( path ), path] }
    def misled?(**given) = reach.copy_misled?( 'src/drivers/foo.h', listed, **given )

    it "is false where the search paths find the header's own neighbor" do
      expect( misled? ).to be false
    end

    it "is true where they find another file of the neighbor's name" do
      files << 'src/port.h'
      expect( misled? ).to be true
    end

    it 'is true where they find none' do
      search_paths.replace( %w[mocks mocks/drivers] )
      expect( misled? ).to be true
    end

    # As for a neighbor that only another platform's build includes
    it 'passes over a neighbor that the compile never read' do
      search_paths.replace( %w[mocks mocks/drivers] )
      listed.delete( ListedPath.place( 'src/drivers/port.h' ) )
      expect( misled? ).to be false
    end

    # A source can read more than the compile that listed these
    it 'counts such a neighbor where the search paths find another file of its name' do
      listed.delete( ListedPath.place( 'src/drivers/port.h' ) )
      files << 'src/port.h'
      expect( misled? ).to be true
    end

    it 'passes over a mocked neighbor, and a path that only one of the two holds' do
      files.push( 'mocks/drivers/port.h', 'src/port.h' )
      mock_copies[ListedPath.place( 'src/drivers/port.h' )] = 'mocks/drivers/port.h'
      includes['mocks/drivers/foo.h'] = ['port.h', 'none.h']

      expect( misled? ).to be false
      expect( misled?( by_macro: true ) ).to be false
    end

    # CMock can leave one out with a function's body, or write one of its own
    it 'passes over a path that only one of the two holds, though each would find another file by it' do
      files << 'src/port.h'
      misled = %w[src/drivers/foo.h mocks/drivers/foo.h].map do |lacking|
        includes.merge!( 'src/drivers/foo.h' => ['port.h'], 'mocks/drivers/foo.h' => ['port.h'], lacking => [] )
        misled?
      end

      expect( misled ).to eq( [false, false] )
    end

    # Neither text names `port.h`, but the macro may
    { 'find' => [true, false], 'miss' => [false, true] }.each do |verb, (found, misled)|
      it "is #{misled} where a macro names an #include and the search paths #{verb} a neighbor that the compile read" do
        includes.merge!( 'src/drivers/foo.h' => [], 'mocks/drivers/foo.h' => [] )
        search_paths.replace( %w[mocks mocks/drivers] ) unless found
        expect( [misled?, misled?( by_macro: true )] ).to eq( [false, misled] )
      end
    end

    { [] => false, ['src/sub/port.h'] => true }.each do |others, misled|
      it "is #{misled} for one in a directory below that the search paths #{misled ? 'answer with another file' : 'find'}" do
        includes.merge!( 'src/drivers/foo.h' => [], 'mocks/drivers/foo.h' => [] )
        files.push( 'src/drivers/sub/port.h', *others )
        listed[ListedPath.place( 'src/drivers/sub/port.h' )] = 'src/drivers/sub/port.h'
        expect( misled?( by_macro: true ) ).to be misled
      end
    end
  end

  describe '#copy_differs?' do
    # Copying a header for no gain costs less than leaving a mock bypassed
    it "takes a mock's copy to differ where nothing says otherwise" do
      expect( reach.copy_differs?( ListedPath.place( 'src/drivers/foo.h' ) ) ).to be true
    end
  end

  describe '#names?' do
    it 'tells whether an #include names a header from beside the file, by any spelling' do
      includes['src/drivers/helper.h'] = ['../board/near.h', 'foo.h']

      expect( reach.names?( 'src/drivers/helper.h', './src/drivers/foo.h' ) ).to be true
      expect( reach.names?( 'src/drivers/helper.h', 'src/board/near.h' ) ).to be true
      # Another of that name
      expect( reach.names?( 'src/drivers/helper.h', 'src/board/foo.h' ) ).to be false
      expect( reach.names?( 'src/drivers/helper.h', 'src/drivers/none.h' ) ).to be false
    end
  end

  describe '#bypassed_copy' do
    it "gives the mock's own copy where the search paths find that of another header of its name" do
      files.push( 'src/board/foo.h', 'mocks/board/foo.h' )
      search_paths << 'mocks/board'
      mock_copies[ListedPath.place( 'src/board/foo.h' )] = 'mocks/board/foo.h'

      expect( reach.found( 'foo.h' ) ).to eq( 'mocks/drivers/foo.h' )
      expect( reach.bypassed_copy( 'src/board/near.h', 'foo.h' ) ).to eq( 'mocks/board/foo.h' )
    end
  end

  describe '#paths_to' do
    it 'gives each path by which a search path finds the header, in search order' do
      expect( reach.paths_to( 'src/drivers/helper.h' ) ).to eq( ['drivers/helper.h', 'helper.h'] )
    end

    it 'knows a header by any spelling' do
      expect( reach.paths_to( './src/drivers/../drivers/helper.h' ) ).to eq( ['drivers/helper.h', 'helper.h'] )
    end

    it 'gives a path once where two search paths are one directory' do
      search_paths << './src/drivers'
      expect( reach.paths_to( 'src/drivers/helper.h' ) ).to eq( ['drivers/helper.h', 'helper.h'] )
    end

    it 'leaves out a path that finds another header first' do
      files << 'src/helper.h'
      expect( reach.paths_to( 'src/drivers/helper.h' ) ).to eq( ['drivers/helper.h'] )
    end

    it 'gives none for a header below no search path' do
      files << 'lib/other.h'
      expect( reach.paths_to( 'lib/other.h' ) ).to eq( [] )
    end
  end

  describe '#found' do
    it 'gives the first file in search order, or nil' do
      expect( reach.found( 'drivers/foo.h' ) ).to eq( 'mocks/drivers/foo.h' )
      expect( reach.found( 'none.h' ) ).to be_nil
      expect( reach.found_place( 'none.h' ) ).to be_nil
    end

    it 'passes over a directory, as a compiler does' do
      files.push( 'src/port/x.h', 'src/drivers/port' )
      expect( reach.found( 'port' ) ).to eq( 'src/drivers/port' )
    end

    # As a disk does, the double finds a directory where asked for a file
    it 'passes over a directory that the disk finds under the name' do
      files.push( 'src/port/x.h', 'src/drivers/port' )
      allow(reach.instance_variable_get( :@file_wrapper )).to receive(:exist?).and_return( true )

      expect( reach.found( 'port' ) ).to eq( 'src/drivers/port' )
    end

    it 'asks the disk once for each path that a listing holds, and for no other' do
      2.times { %w[helper.h none.h].each { |text| reach.found( text ) } }
      expect( asked ).to eq( ['src/drivers/helper.h'] )
    end

    # A listing can be wrong about letter case, and only the disk knows
    it 'goes on where a listing holds a name the disk does not find' do
      files.unshift( 'mocks/Helper.h' )
      expect( reach.found( 'helper.h' ) ).to eq( 'src/drivers/helper.h' )
      expect( asked.first ).to eq( 'mocks/helper.h' )
    end
  end
end
