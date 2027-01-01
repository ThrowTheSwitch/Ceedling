# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/file_finder_helper'
require 'ceedling/includes/include_pathinator'
require 'ceedling/filename_extension'
require 'rake'

EXTENSION_HEADER = FilenameExtension.new('.h') unless defined?(EXTENSION_HEADER)

describe IncludePathinator do
  before(:each) do
    @configurator = double( "Configurator" )
    @extractor = double( "TestContextExtractor" )
    @loginator = double( "Loginator" )
    @file_wrapper = double( "FileWrapper" )

    allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new('.h') )
    allow(@configurator).to receive(:project_build_root).and_return( 'build' )

    @pathinator = described_class.new(
      {
        :configurator => @configurator,
        :test_context_extractor => @extractor,
        :loginator => @loginator,
        :file_wrapper => @file_wrapper
      }
    )
  end

  # Each search builds anew, so these show the listings it draws on shared across searches
  describe '#header_search' do
    it 'returns an empty list given an empty search path list' do
      expect(@pathinator.header_search([]).flat).to eq([])
    end

    it 'lists headers from a single search path' do
      allow(@file_wrapper).to receive(:directory_listing).with(['inc/*.h']).and_return( ['inc/foo.h', 'inc/bar.h'] )
      expect(@pathinator.header_search(['inc']).flat).to eq( ['inc/foo.h', 'inc/bar.h'] )
    end

    it 'concatenates headers from multiple search paths in the order the paths are given' do
      allow(@file_wrapper).to receive(:directory_listing).with(['first/*.h']).and_return( ['first/foo.h'] )
      allow(@file_wrapper).to receive(:directory_listing).with(['second/*.h']).and_return( ['second/foo.h'] )

      expect(@pathinator.header_search(['first', 'second']).flat).to eq( ['first/foo.h', 'second/foo.h'] )
    end

    it "ranks an earlier search path's same-named header ahead of a later path's, regardless of either path's own alphabetical position" do
      # 'zzz' precedes 'aaa' in the search path list even though it would sort after it --
      # a TEST_INCLUDE_PATH() directory, for instance, ranks ahead of :include even when its
      # own directory name would otherwise sort later.
      allow(@file_wrapper).to receive(:directory_listing).with(['zzz/*.h']).and_return( ['zzz/dup.h'] )
      allow(@file_wrapper).to receive(:directory_listing).with(['aaa/*.h']).and_return( ['aaa/dup.h'] )

      expect(@pathinator.header_search(['zzz', 'aaa']).flat).to eq( ['zzz/dup.h', 'aaa/dup.h'] )
    end

    it 'de-duplicates an identical filepath reachable more than once, keeping its first occurrence' do
      allow(@file_wrapper).to receive(:directory_listing).with(['inc/*.h']).and_return( ['inc/foo.h'] )

      expect(@pathinator.header_search(['inc', 'inc']).flat).to eq( ['inc/foo.h'] )
    end

    # A test's search paths are listed several times a test, and nothing in a build writes
    # into the project's own directories
    it 'lists a directory outside the build root once' do
      expect(@file_wrapper).to receive(:directory_listing).with(['inc/*.h']).once.and_return( ['inc/foo.h'] )

      2.times { expect(@pathinator.header_search(['inc']).flat).to eq( ['inc/foo.h'] ) }
    end

    it 'lists a directory under the build root on every call, so headers the build writes appear' do
      expect(@file_wrapper).to receive(:directory_listing).with(['build/test/mocks/*.h']).twice.and_return(
        ['build/test/mocks/a.h'],
        ['build/test/mocks/a.h', 'build/test/mocks/b.h']
      )
      expect(Matchinator).to receive(:contains?).once.and_call_original

      expect(@pathinator.header_search(['build/test/mocks']).flat).to eq( ['build/test/mocks/a.h'] )
      expect(@pathinator.header_search(['build/test/mocks']).flat).to eq( ['build/test/mocks/a.h', 'build/test/mocks/b.h'] )
    end

    it 'lists every directory again after the listings are forgotten' do
      expect(@file_wrapper).to receive(:directory_listing).with(['inc/*.h']).twice.and_return( ['inc/foo.h'], ['inc/foo.h', 'inc/new.h'] )

      @pathinator.header_search(['inc']).flat
      @pathinator.forget_header_listings

      expect(@pathinator.header_search(['inc']).flat).to eq( ['inc/foo.h', 'inc/new.h'] )
    end

    it 'gives a search the build root, so it knows which headers Ceedling generates' do
      search = @pathinator.header_search( ['src'] )

      expect( [search.generated?( 'build/test/partials/foo.h' ), search.generated?( 'src/foo.h' )] ).to eq( [true, false] )
    end

    it 'lists the directory a search path joins with an #include once, outside the build root' do
      expect(@file_wrapper).to receive(:directory_listing).with(['src/drivers/*.h']).once.and_return( ['src/drivers/foo.h'] )

      2.times { expect(@pathinator.header_search(['src']).header_candidates('drivers/foo.h')).to eq( ['src/drivers/foo.h'] ) }
    end
  end

  describe '#collect_test_include_paths' do
    before(:each) do
      allow(@configurator).to receive(:collection_paths_test).and_return( ['test', 'test/support'] )
      allow(@file_wrapper).to receive(:directory_listing).with(['test/*.h']).and_return( [] )
      allow(@file_wrapper).to receive(:directory_listing).with(['test/support/*.h']).and_return( ['test/support/helper.h'] )
    end

    it 'gives the test directories holding headers' do
      expect(@pathinator.collect_test_include_paths).to eq( ['test/support'] )
    end

    # Every composition of a test's search paths asks
    it 'lists the test directories once until the listings are forgotten' do
      expect(@file_wrapper).to receive(:directory_listing).with(['test/*.h']).twice.and_return( [] )

      2.times { @pathinator.collect_test_include_paths }
      @pathinator.forget_header_listings
      @pathinator.collect_test_include_paths
    end
  end

  describe '#collection_candidates' do
    it "gives the collection's headers a query names, those below earlier search paths first" do
      allow(@configurator).to receive(:collection_all_headers).and_return( ['src/a/sensor.h', 'lib/sensor.h', 'src/other.h'] )

      expect(@pathinator.collection_candidates( 'sensor.h', ['lib', 'src'] )).to eq( ['lib/sensor.h', 'src/a/sensor.h'] )
    end
  end

  describe '#prioritize' do
    it 'orders any header list by the earliest search path each header lies below, keeping ties in list order' do
      headers = ['src/b.h', 'inc/a.h', 'src/a.h', 'other/c.h']

      expect(@pathinator.prioritize( headers, ['inc', 'src'] )).to eq( ['inc/a.h', 'src/b.h', 'src/a.h', 'other/c.h'] )
    end
  end

  # Distinct from header_search: this returns the whole project collection, since a
  # Partial module named by path can sit at any depth below a search path.
  describe '#prioritized_header_files' do
    it 'returns headers at any depth below a search path, not only its immediate contents' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['include/drivers/uart/config.h']))

      expect( @pathinator.prioritized_header_files(['include']).all )
        .to eq(['include/drivers/uart/config.h'])
    end

    it 'orders headers by their search path rank, so an earlier path wins' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['vendor/config.h', 'local/config.h']))

      expect( @pathinator.prioritized_header_files(['local', 'vendor']).all )
        .to eq(['local/config.h', 'vendor/config.h'])
    end

    # Ties keep the collection's own order, which is what leaves a reference that
    # distinguishes nothing resolving exactly as it did before.
    it 'preserves collection order within one rank' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['include/b.h', 'include/a.h']))

      expect( @pathinator.prioritized_header_files(['include']).all )
        .to eq(['include/b.h', 'include/a.h'])
    end

    it 'keeps a header below no search path, ranked last' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['elsewhere/z.h', 'include/a.h']))

      expect( @pathinator.prioritized_header_files(['include']).all )
        .to eq(['include/a.h', 'elsewhere/z.h'])
    end

    it 'strips decorators and globs from search paths before matching' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['elsewhere/z.h', 'include/drivers/a.h']))

      expect( @pathinator.prioritized_header_files(['include/**']).all )
        .to eq(['include/drivers/a.h', 'elsewhere/z.h'])
    end

    it 'returns the collection unchanged when no search paths are given' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['include/a.h', 'include/b.h']))

      expect( @pathinator.prioritized_header_files([]).all ).to eq(['include/a.h', 'include/b.h'])
    end

    it 'does not match a search path against a merely similarly named directory' do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['include_extra/z.h', 'include/a.h']))

      expect( @pathinator.prioritized_header_files(['include']).all )
        .to eq(['include/a.h', 'include_extra/z.h'])
    end
  end

  # A Partial finds its module's header by searching a test's prioritized headers
  describe 'lookups in a large header collection' do
    let(:helper)  { FileFinderHelper.new( { loginator: @loginator } ) }
    let(:headers) { (1..200).map { |n| "src/area#{n % 10}/module_#{n}.h" } }

    # Counting the paths split into segments shows whether a lookup reads the whole
    # collection, with no timing. Reading it all each time splits 40,200.
    def paths_split
      count = 0
      allow(Matchinator).to receive(:segments).and_wrap_original do |segments, path|
        count += 1
        segments.call( path )
      end
      yield
      return count
    end

    it 'finds, of two headers sharing a name, the one below the earlier search path' do
      allow(@configurator).to receive(:collection_all_headers).and_return( ['a/x.h', 'b/x.h'] )
      allow(@loginator).to receive(:log)

      expect(helper.resolve_file_in_collection( 'x.h', @pathinator.prioritized_header_files( ['b'] ), :error )).to eq( 'b/x.h' )
    end

    it 'finds many through #prioritized_header_files without splitting the whole collection for each' do
      allow(@configurator).to receive(:collection_all_headers).and_return( headers )

      count = paths_split do
        found = headers.map { |header| helper.resolve_file_in_collection( header, @pathinator.prioritized_header_files( ['src'] ), :error ) }
        expect(found).to eq( headers )
      end
      expect(count).to be < 1000
    end

    it 'finds many through #collection_candidates without splitting the whole collection for each' do
      allow(@configurator).to receive(:collection_all_headers).and_return( headers )

      count = paths_split do
        expect(headers.flat_map { |header| @pathinator.collection_candidates( header, ['src'] ) }).to eq( headers )
      end
      expect(count).to be < 1000
    end
  end

  describe '#validate_test_build_directive_paths' do
    it 'completes without raising when inspect_include_paths yields nothing' do
      allow(@extractor).to receive(:inspect_include_paths)

      expect { @pathinator.validate_test_build_directive_paths }.not_to raise_error
    end

    it 'does not raise when every yielded path exists' do
      allow(@extractor).to receive(:inspect_include_paths).and_yield('test_foo.c', ['inc'])
      allow(@file_wrapper).to receive(:exist?).with('inc').and_return(true)

      expect { @pathinator.validate_test_build_directive_paths }.not_to raise_error
    end

    it "raises CeedlingException naming the missing path and the test file when a path doesn't exist" do
      allow(@extractor).to receive(:inspect_include_paths).and_yield('test_foo.c', ['missing_dir'])
      allow(@file_wrapper).to receive(:exist?).with('missing_dir').and_return(false)

      expect { @pathinator.validate_test_build_directive_paths }.to raise_error(
        CeedlingException, /'missing_dir'.*TEST_INCLUDE_PATH\(\).*test_foo\.c/
      )
    end

    it 'raises when a later path is missing even though an earlier path for the same test file exists' do
      allow(@extractor).to receive(:inspect_include_paths).and_yield('test_foo.c', ['inc', 'missing_dir'])
      allow(@file_wrapper).to receive(:exist?).with('inc').and_return(true)
      allow(@file_wrapper).to receive(:exist?).with('missing_dir').and_return(false)

      expect { @pathinator.validate_test_build_directive_paths }.to raise_error(CeedlingException, /missing_dir/)
    end
  end

  describe '#validate_header_files_collection' do
    it 'returns collection_all_headers unaugmented when there are no directive paths' do
      allow(@configurator).to receive(:collection_all_headers).and_return(PathList.new(['inc/foo.h']))
      allow(@extractor).to receive(:lookup_all_include_paths).and_return([])
      allow(@file_wrapper).to receive(:path_list).with([]).and_return(PathList.new)
      allow(@loginator).to receive(:log)

      result = @pathinator.validate_header_files_collection

      expect(result.to_a).to eq(['inc/foo.h'])
    end

    # A lookup by order takes the collected header first
    it 'adds the headers of directive paths after the collected ones, and leaves the collection as it was' do
      collection = PathList.new(['inc/foo.h'])
      allow(@configurator).to receive(:collection_all_headers).and_return(collection)
      allow(@extractor).to receive(:lookup_all_include_paths).and_return(['extra'])
      allow(@file_wrapper).to receive(:path_list)
        .with(EXTENSION_HEADER.glob_patterns('extra'))
        .and_return(PathList.new(['extra/bar.h']))
      allow(@loginator).to receive(:log)

      result = @pathinator.validate_header_files_collection

      expect(result.to_a).to eq(['inc/foo.h', 'extra/bar.h'])
      expect(collection.to_a).to eq(['inc/foo.h'])
    end

    it 'looks for each extension a header can have, in a directory whose name holds brackets' do
      stub_const( 'EXTENSION_HEADER', FilenameExtension.new( ['.h', '.hpp'] ) )
      allow(@configurator).to receive(:collection_all_headers).and_return(PathList.new)
      allow(@extractor).to receive(:lookup_all_include_paths).and_return(['inc[1]', 'extra'])
      expect(@file_wrapper).to receive(:path_list)
        .with(['inc\\[1\\]/*.h', 'inc\\[1\\]/*.hpp', 'extra/*.h', 'extra/*.hpp'])
        .and_return(PathList.new(['inc[1]/a.hpp']))

      expect(@pathinator.validate_header_files_collection.to_a).to eq(['inc[1]/a.hpp'])
    end

    it 'de-duplicates a header reachable both via collection_all_headers and a directive path' do
      allow(@configurator).to receive(:collection_all_headers).and_return(PathList.new(['inc/foo.h']))
      allow(@extractor).to receive(:lookup_all_include_paths).and_return(['inc'])
      allow(@file_wrapper).to receive(:path_list)
        .with(EXTENSION_HEADER.glob_patterns('inc'))
        .and_return(PathList.new(['inc/foo.h']))
      allow(@loginator).to receive(:log)

      result = @pathinator.validate_header_files_collection

      expect(result.to_a).to eq(['inc/foo.h'])
    end

    it 'logs a COMPLAIN-level message naming TEST_INCLUDE_PATH() when no headers are found at all' do
      allow(@configurator).to receive(:collection_all_headers).and_return(PathList.new)
      allow(@extractor).to receive(:lookup_all_include_paths).and_return([])
      allow(@file_wrapper).to receive(:path_list).with([]).and_return(PathList.new)

      expect(@loginator).to receive(:log)
        .with(a_string_matching(/No header files found/), Verbosity::COMPLAIN)

      @pathinator.validate_header_files_collection
    end

    it 'words its notice as options' do
      allow(@configurator).to receive(:collection_all_headers).and_return(PathList.new)
      allow(@extractor).to receive(:lookup_all_include_paths).and_return([])
      allow(@file_wrapper).to receive(:path_list).with([]).and_return(PathList.new)

      expect(@loginator).to receive(:log).with( <<~NOTICE, Verbosity::COMPLAIN )
        No header files found in project.

        OPTIONS:
        1. Add search paths to :paths ↳ :include in your project file and/or use TEST_INCLUDE_PATH() in your test files.
        2. Verify header files with `ceedling paths:include` and/or `ceedling files:include`.
      NOTICE

      @pathinator.validate_header_files_collection
    end

    it 'does not log when headers are found' do
      allow(@configurator).to receive(:collection_all_headers).and_return(PathList.new(['inc/foo.h']))
      allow(@extractor).to receive(:lookup_all_include_paths).and_return([])
      allow(@file_wrapper).to receive(:path_list).with([]).and_return(PathList.new)

      expect(@loginator).not_to receive(:log)

      @pathinator.validate_header_files_collection
    end
  end

  describe '#augment_environment_header_files' do
    it 'delegates to configurator.redefine_element with :collection_all_headers and the given headers, unchanged' do
      allow(@configurator).to receive(:collection_all_headers).and_return( ['inc/foo.h'] )
      headers = ['inc/foo.h', 'inc/bar.h']
      expect(@configurator).to receive(:redefine_element).with(:collection_all_headers, headers)

      @pathinator.augment_environment_header_files(headers)
    end

    # A later build in the process would otherwise find another test's TEST_INCLUDE_PATH()
    # headers among the configured ones
    it 'keeps collection_candidates drawing on the collection as configured' do
      collection = ['src/a/sensor.h']
      allow(@configurator).to receive(:collection_all_headers) { collection }
      allow(@configurator).to receive(:redefine_element) { |_name, headers| collection = headers }

      @pathinator.augment_environment_header_files( ['src/a/sensor.h', 'tip/sensor.h'] )
      @pathinator.augment_environment_header_files( ['src/a/sensor.h', 'tip/sensor.h'] )

      expect(@pathinator.collection_candidates( 'sensor.h', [] )).to eq( ['src/a/sensor.h'] )
    end

    # A Partial may be of a module only TEST_INCLUDE_PATH() reaches
    it 'gives prioritized_header_files the added headers' do
      collection = ['src/a/sensor.h']
      allow(@configurator).to receive(:collection_all_headers) { collection }
      allow(@configurator).to receive(:redefine_element) { |_name, headers| collection = headers }

      @pathinator.augment_environment_header_files( ['src/a/sensor.h', 'tip/valve.h'] )

      expect(@pathinator.prioritized_header_files( ['tip'] ).header_candidates( 'valve.h' )).to eq( ['tip/valve.h'] )
    end
  end

  describe '#lookup_test_directive_include_paths' do
    it "delegates to the extractor's lookup_include_paths_list and returns its result unchanged" do
      allow(@extractor).to receive(:lookup_include_paths_list).with('test_foo.c').and_return(['a', 'b'])

      expect(@pathinator.lookup_test_directive_include_paths('test_foo.c')).to eq(['a', 'b'])
    end
  end

  describe '#collect_test_include_paths' do
    it 'returns an empty list when there are no configured test paths' do
      allow(@configurator).to receive(:collection_paths_test).and_return([])

      expect(@pathinator.collect_test_include_paths).to eq([])
    end

    it 'includes a path that contains header files' do
      allow(@configurator).to receive(:collection_paths_test).and_return(['test/support'])
      allow(@file_wrapper).to receive(:directory_listing)
        .with(['test/support/*.h']).and_return(['test/support/mock.h'])

      expect(@pathinator.collect_test_include_paths).to eq(['test/support'])
    end

    it 'excludes a path that contains no header files' do
      allow(@configurator).to receive(:collection_paths_test).and_return(['test/support'])
      allow(@file_wrapper).to receive(:directory_listing).with(['test/support/*.h']).and_return([])

      expect(@pathinator.collect_test_include_paths).to eq([])
    end

    it 'returns only header-bearing paths, in the original order, from a mixed list' do
      allow(@configurator).to receive(:collection_paths_test).and_return(['empty_dir', 'has_headers', 'also_empty'])
      allow(@file_wrapper).to receive(:directory_listing).with(['empty_dir/*.h']).and_return([])
      allow(@file_wrapper).to receive(:directory_listing).with(['has_headers/*.h']).and_return(['has_headers/foo.h'])
      allow(@file_wrapper).to receive(:directory_listing).with(['also_empty/*.h']).and_return([])

      expect(@pathinator.collect_test_include_paths).to eq(['has_headers'])
    end
  end

  # A search path spelled with `./` or absolutely names the same place (the path handling
  # audit around GH #1370)
  describe 'G23: #prioritized_header_files with other spellings of a search path' do
    before(:each) do
      allow(@configurator).to receive(:collection_all_headers)
        .and_return(PathList.new(['vendor/config.h', 'local/config.h']))
    end

    it 'ranks a `./`-spelled search path as the plain one' do
      expect( @pathinator.prioritized_header_files(['./local', 'vendor']).all ).to eq(['local/config.h', 'vendor/config.h'])
    end

    it 'ranks an absolute search path as the relative one' do
      expect( @pathinator.prioritized_header_files([File.join( Dir.pwd, 'local' ), 'vendor']).all ).to eq(['local/config.h', 'vendor/config.h'])
    end
  end
end
