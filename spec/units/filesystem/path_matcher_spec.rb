# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/paths/collection_index'
require 'ceedling/paths/path_list'
require 'ceedling/exceptions'

describe PathMatcher do

  COLLECTION = [
    'some/dir/a.c',
    'another/place/b.c',
    'here/src/c.cpp',
    'here/inc/c.hpp',
    'copy/SRC/c.cpp',
    'copy/inc/c.hpp'
  ].freeze

  describe '.match' do
    it 'finds a file by bare basename when it is unique in the collection' do
      expect(described_class.match('a.c', COLLECTION)).to eq('some/dir/a.c')
      expect(described_class.match('b.c', COLLECTION)).to eq('another/place/b.c')
    end

    it 'returns nil when no file in the collection has that basename' do
      expect(described_class.match('nope.c', COLLECTION)).to be_nil
    end

    it 'returns nil when a query with a path prefix matches nothing' do
      expect(described_class.match('missing/dir/a.c', COLLECTION)).to be_nil
    end

    it 'raises a CeedlingException naming every candidate when a bare basename is ambiguous' do
      expect { described_class.match('c.cpp', COLLECTION) }.to raise_error(CeedlingException) do |error|
        expect(error.message).to include('here/src/c.cpp')
        expect(error.message).to include('copy/SRC/c.cpp')
      end
    end

    it 'resolves an ambiguous basename when the query supplies enough trailing path to disambiguate' do
      expect(described_class.match('src/c.cpp', COLLECTION)).to eq('here/src/c.cpp')
      expect(described_class.match('SRC/c.cpp', COLLECTION)).to eq('copy/SRC/c.cpp')
      expect(described_class.match('copy/inc/c.hpp', COLLECTION)).to eq('copy/inc/c.hpp')
      expect(described_class.match('here/inc/c.hpp', COLLECTION)).to eq('here/inc/c.hpp')
    end

    it 'is still ambiguous when the supplied path narrows nothing (both candidates share that parent directory name)' do
      expect { described_class.match('inc/c.hpp', COLLECTION) }.to raise_error(CeedlingException)
    end

    it 'matches path segments exactly, case-sensitively, not as a substring' do
      # 'rc/c.cpp' is a substring of both 'src/c.cpp' entries' tails but is not a real
      # path segment sequence of either -- it must not match anything.
      expect(described_class.match('rc/c.cpp', COLLECTION)).to be_nil
    end

    it 'returns nil when the supplied path prefix matches no candidate at all' do
      expect(described_class.match('other/c.cpp', COLLECTION)).to be_nil
    end

    it 'treats backslash-separated queries the same as forward-slash queries' do
      expect(described_class.match('src\\c.cpp', COLLECTION)).to eq('here/src/c.cpp')
    end

    it 'matches an absolute path query only against its exact expanded file' do
      absolute = File.expand_path('here/src/c.cpp')
      expect(described_class.match(absolute, COLLECTION)).to eq('here/src/c.cpp')
    end

    # TEST_SOURCE_FILE() may name a file so
    it 'resolves a `..` in an absolute path query' do
      absolute = File.expand_path('here') + '/other/../src/c.cpp'
      expect(described_class.match(absolute, COLLECTION)).to eq('here/src/c.cpp')
    end

    it 'returns nil for an absolute path query with no corresponding file' do
      absolute = File.expand_path('nowhere/c.cpp')
      expect(described_class.match(absolute, COLLECTION)).to be_nil
    end

    it 'requires more path than just the basename when a query supplies only one segment among duplicates, even given an empty collection' do
      expect(described_class.match('a.c', [])).to be_nil
    end
  end

  describe '.resolve' do
    it 'returns the single match and an empty passed-over list when a bare basename is unique' do
      winner, others = described_class.resolve('a.c', COLLECTION)
      expect(winner).to eq('some/dir/a.c')
      expect(others).to eq([])
    end

    it 'returns nil and an empty passed-over list when nothing matches' do
      winner, others = described_class.resolve('nope.c', COLLECTION)
      expect(winner).to be_nil
      expect(others).to eq([])
    end

    it 'never raises on an ambiguous bare basename -- picks the first candidate in collection order' do
      winner, others = described_class.resolve('c.cpp', COLLECTION)
      expect(winner).to eq('here/src/c.cpp')
      expect(others).to eq(['copy/SRC/c.cpp'])
    end

    it 'still resolves via disambiguating trailing path exactly as .match does, with nothing passed over' do
      winner, others = described_class.resolve('src/c.cpp', COLLECTION)
      expect(winner).to eq('here/src/c.cpp')
      expect(others).to eq([])
    end

    it 'picks the first of three or more ambiguous candidates, naming the rest as passed over' do
      collection = ['b/x.h', 'a/x.h', 'c/x.h']
      winner, others = described_class.resolve('x.h', collection)
      expect(winner).to eq('b/x.h')
      expect(others).to eq(['a/x.h', 'c/x.h'])
    end

    it 'resolves an empty collection to nil with nothing passed over' do
      winner, others = described_class.resolve('a.c', [])
      expect(winner).to be_nil
      expect(others).to eq([])
    end
  end

  describe '.candidates' do
    # Neither text names a segment, and any path ends with none
    it 'gives every file, in collection order, for a query that names no segment' do
      ['', './'].each { |query| expect(described_class.candidates(query, COLLECTION)).to eq(COLLECTION), query.inspect }
    end

    it 'tells filenames apart by letter case' do
      expect(described_class.candidates('Foo.c', ['a/foo.c', 'b/Foo.c'])).to eq(['b/Foo.c'])
    end

    it 'gives the same Array of files from an index as from a plain list' do
      index = CollectionIndex.new(PathList.new(COLLECTION))

      ['c.cpp', 'src/c.cpp', 'SRC\\c.cpp', 'C.cpp', 'nope.c', '', './', File.expand_path('here/inc/c.hpp'), File.expand_path('c.hpp')].each do |query|
        found = described_class.candidates(query, index)

        expect(found).to be_an_instance_of(Array), query.inspect
        expect(found).to eq(described_class.candidates(query, COLLECTION)), query.inspect
      end
    end
  end

  describe '.resolve_relative' do
    it 'returns a query with no .. segment completely unchanged, anchor or not' do
      expect(described_class.resolve_relative('foo/bar.h')).to eq('foo/bar.h')
      expect(described_class.resolve_relative('foo/bar.h', anchor: 'test/unit')).to eq('foo/bar.h')
    end

    it 'resolves a single leading .. against the anchor directory' do
      expect(described_class.resolve_relative('../common/helper.h', anchor: 'test/unit')).to eq('test/common/helper.h')
    end

    it 'resolves multiple leading .. segments, one anchor segment popped per ..' do
      expect(described_class.resolve_relative('../../common/helper.h', anchor: 'test/unit/adc')).to eq('test/common/helper.h')
    end

    it 'collapses an internal .. against an empty-string anchor, for an already self-contained path' do
      # This is the shape GCC itself produces for a directory-relative quoted include --
      # a complete, project-root-relative path that merely needs its own .. collapsed,
      # not prefixed onto some other anchor.
      expect(described_class.resolve_relative('test/unit/../common/helper.h', anchor: '')).to eq('test/common/helper.h')
    end

    it 'raises a CeedlingException naming the query when .. is present and no anchor is available' do
      expect { described_class.resolve_relative('../common/helper.h') }.to raise_error(CeedlingException) do |error|
        expect(error.message).to include('../common/helper.h')
      end
    end

    # A project's paths may lie above its own root, such as `:paths` ↳ `:include: [../shared]`
    # or a dependency beside the project, and GCC names such a header `../shared/shared.h`
    it 'keeps the .. segments that climb above a relative anchor' do
      expect(described_class.resolve_relative('../../common/helper.h', anchor: 'test')).to eq('../common/helper.h')
      expect(described_class.resolve_relative('../shared/shared.h', anchor: '')).to eq('../shared/shared.h')
      expect(described_class.resolve_relative('../../a/b.h', anchor: '')).to eq('../../a/b.h')
    end

    it 'collapses an internal .. within a path that lies above the anchor' do
      expect(described_class.resolve_relative('../supervisor/build/../src/supervisor.h', anchor: '')).to eq('../supervisor/src/supervisor.h')
    end

    it 'raises a CeedlingException naming the query when .. climbs above an absolute anchor root' do
      expect { described_class.resolve_relative('../../common/helper.h', anchor: '/test') }.to raise_error(CeedlingException) do |error|
        expect(error.message).to include('../../common/helper.h')
      end
    end

    it 'passes an absolute query through unchanged, even one containing .., deferring to expand_path-based matching elsewhere' do
      expect(described_class.resolve_relative('/abs/unit/../common/helper.h')).to eq('/abs/unit/../common/helper.h')
    end

    it 'passes a Windows drive-letter query through unchanged, even one containing ..' do
      expect(described_class.resolve_relative('C:\\unit\\..\\common\\helper.h')).to eq('C:\\unit\\..\\common\\helper.h')
    end

    it 'treats a backslash-separated .. query the same as a forward-slash one' do
      expect(described_class.resolve_relative('..\\common\\helper.h', anchor: 'test/unit')).to eq('test/common/helper.h')
    end

    it 'preserves a leading / when the anchor itself is an absolute Unix path' do
      # segments() rejects the empty string a leading "/" splits off -- naively
      # rejoining with "/" then loses that leading slash entirely, silently turning
      # an absolute anchor into a relative-looking result with the same text minus
      # its leading "/". A caller anchoring against a real absolute file path (e.g.
      # PreprocessinatorIncludesHandler#tag_literal_include, anchoring on
      # File.dirname(filepath)) needs the result to still BE absolute.
      expect(
        described_class.resolve_relative('../common/helper.h', anchor: '/var/project/test')
      ).to eq('/var/project/common/helper.h')
    end
  end


  # A `.` segment names nothing (the path handling audit around GH #1370)
  # The directory a search path must be for `tail` joined with it to name `path`
  describe '.strip_tail' do
    it 'gives what lies above the tail' do
      expect(described_class.strip_tail( 'src/path/to/sensor.h', 'sensor.h' )).to eq( 'src/path/to' )
      expect(described_class.strip_tail( 'src/path/to/sensor.h', 'path/to/sensor.h' )).to eq( 'src' )
    end

    it 'gives `.` when the tail is the whole path' do
      expect(described_class.strip_tail( 'src/sensor.h', 'src/sensor.h' )).to eq( '.' )
    end

    it 'keeps an absolute path absolute' do
      expect(described_class.strip_tail( '/usr/include/x86_64-linux-gnu/sys/socket.h', 'sys/socket.h' )).to eq( '/usr/include/x86_64-linux-gnu' )
      expect(described_class.strip_tail( '/sys/socket.h', 'sys/socket.h' )).to eq( '/' )
    end

    it 'keeps a drive letter, with forward slashes' do
      expect(described_class.strip_tail( 'C:\\sdk\\inc\\sys\\socket.h', 'sys/socket.h' )).to eq( 'C:/sdk/inc' )
      expect(described_class.strip_tail( 'C:/sys/socket.h', 'sys/socket.h' )).to eq( 'C:/' )
    end

    it 'keeps a share' do
      expect(described_class.strip_tail( '//server/sdk/sys/socket.h', 'sys/socket.h' )).to eq( '//server/sdk' )
    end

    it 'ignores `./` and doubled separators' do
      expect(described_class.strip_tail( './src//path/sensor.h', './path/sensor.h' )).to eq( 'src' )
    end

    it 'gives nil when the path ends otherwise' do
      expect(described_class.strip_tail( 'src/path/to/sensor.h', 'other/sensor.h' )).to be_nil
      expect(described_class.strip_tail( 'src/path/to/sensor.h', 'Sensor.h' )).to be_nil
      expect(described_class.strip_tail( 'sensor.h', 'to/sensor.h' )).to be_nil
    end
  end
end
