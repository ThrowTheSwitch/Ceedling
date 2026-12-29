# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/filename_extension'
require 'ceedling/filesystem/file_finder'
require 'ceedling/includes/header_search'
require 'ceedling/includes/includes'
require 'ceedling/test_invoker/test_include_pairinator'
require 'ceedling/test_invoker/test_invoker_types'

describe TestIncludePairinator do
  # What `text` pairs with when its line entered `header`, in a project of `headers` below the
  # search `paths` and of `sources`, in lookup order. `read` are the headers the test read, and
  # `roots` the :include entries, so `inc` for `inc/**`. A real FileFinder answers from these
  # lists, and no file is read.
  def paired(text, header, paths:, headers:, sources: [], extension: '.h', read: headers, roots: paths)
    search       = HeaderSearch.new( paths, ->(dir) { headers.select { |path| File.dirname( path ) == dir } } )
    configurator = project( roots, sources, extension )
    finder       = FileFinder.new(
      configurator: configurator, file_finder_helper: nil, file_path_utils: nil, file_wrapper: nil, yaml_wrapper: nil,
      test_build_layout: double( 'TestBuildLayout', root: nil, locate: nil )
    )

    pairinator = described_class.new(
      configurator:     configurator,
      preprocessinator: double( 'Preprocessinator', entered_includes: { text => header } ),
      mock_locator:     double( 'MockLocator', header_search: search ),
      file_finder:      finder
    )
    testable = TestInvokerTypes::Testable.new( name: 'test_a', filepath: 'test/test_a.c', preprocess: { includes: [] } )
    return pairinator.entered( testable, user: read.map { |path| UserInclude.new( path ) }, markers: [], preprocessed: 'raw/test_a.txt' )
  end

  def project(roots, sources, extension)
    return double(
      'Configurator',
      extension_header: FilenameExtension.new( extension ), extension_source: FilenameExtension.new( '.c' ),
      extension_assembly: FilenameExtension.new( '.s' ), test_build_use_assembly: true, project_build_root: 'build',
      collection_mirror_roots_include: roots, collection_existing_test_build_input: sources
    )
  end

  it 'pairs an #include with the header its line entered' do
    pairs = paired( 'config.h', 'src/config.h', paths: ['src'], headers: ['src/config.h', 'src/net/config.h'], sources: ['src/config.c', 'src/net/config.c'] )
    expect(pairs).to eq( { 'config.h' => 'src/config.h' } )
  end

  # A -I among :flags can lead to such a header, and a later check stops the build over it
  it 'leaves out a header that no search path of the test reaches' do
    pairs = paired( 'config.h', 'alt/config.h', paths: ['src'], headers: ['src/config.h', 'alt/config.h'], sources: ['alt/config.c'] )
    expect(pairs).to eq( {} )
  end

  context 'where every header the text matches leads to one source, or to none' do
    it 'pairs a header with no source of its own' do
      project = { paths: ['src', 'port'], headers: ['port/config.h', 'src/net/config.h'] }

      expect(paired( 'config.h', 'port/config.h', **project )).to eq( { 'config.h' => 'port/config.h' } )
      expect(paired( 'config.h', 'port/config.h', **project, sources: ['src/net/config.c'], roots: ['src', 'port', 'src/net'] )).to eq( { 'config.h' => 'port/config.h' } )
    end

    it 'counts only the headers the test read' do
      project = { paths: ['port', 'src'], headers: ['port/config.h', 'src/config.h'], sources: ['src/config.c'], roots: ['src'] }

      expect(paired( 'config.h', 'port/config.h', **project, read: ['port/config.h', 'src/app.h'] )).to eq( { 'config.h' => 'port/config.h' } )
      expect(paired( 'config.h', 'port/config.h', **project )).to eq( { 'config.h' => nil } )
    end

    it 'reads a text that climbs from the directory of the test' do
      project = { paths: ['port', 'src'], headers: ['port/config.h', 'src/net/config.h'], sources: ['src/net/config.c'], roots: ['src'] }
      expect(paired( '../net/config.h', 'port/config.h', **project )).to eq( { '../net/config.h' => nil } )
    end
  end

  context 'a stand-in header, with no source of its own' do
    let( :modules ) { { paths: ['port', 'src'], headers: ['port/config.h', 'src/config.h', 'src/net/config.h'], sources: ['src/config.c', 'src/net/config.c'] } }

    it 'pairs by its text, on purpose where one other header is left to choose' do
      pairs = paired( 'config.h', 'port/config.h', **modules, read: ['src/net/config.h', 'port/config.h', 'src/app.h'] )
      expect(pairs).to eq( { 'config.h' => nil } )
    end

    # Left out, the #include gets the notice for one that matches several headers
    it 'is left out where a source of its name has no header beside it' do
      pairs = paired( 'config.h', 'port/config.h', **modules, headers: ['port/config.h', 'src/net/config.h'] )
      expect(pairs).to eq( {} )
    end

    # With src/uart itself listed, the lookup asks for config.c and finds another module's first
    it 'is left out where a source of its name lies beside it' do
      project = { paths: ['src/uart', 'src'], headers: ['src/uart/config.h', 'src/net/config.h', 'src/audio/config.h'], sources: ['src/audio/config.c', 'src/net/config.c', 'src/uart/config.c'] }
      expect(paired( 'config.h', 'src/uart/config.h', **project, read: ['src/net/config.h', 'src/uart/config.h'] )).to eq( {} )
    end

    it "is known by headers of the project's own extension" do
      project = { paths: ['port', 'src', 'src/net'], roots: ['src'], extension: '.hh', headers: ['port/config.hh', 'src/net/config.hh'], sources: ['src/net/config.c'] }
      expect(paired( 'config.hh', 'port/config.hh', **project )).to eq( { 'config.hh' => nil } )
    end

    # The lookup asks for uart/inc/config.c, and so finds no source for this header
    it 'is left out where its module keeps headers and sources in folders of their own' do
      project = { paths: ['lib/uart/inc', 'src/net'], roots: ['lib', 'src'], headers: ['lib/uart/inc/config.h', 'src/net/config.h'], sources: ['src/net/config.c', 'lib/uart/src/config.c'] }
      expect(paired( 'config.h', 'lib/uart/inc/config.h', **project )).to eq( {} )
    end

    it 'is left out where several others are' do
      pairs = paired( 'config.h', 'port/config.h', **modules, read: ['src/net/config.h', 'src/config.h', 'port/config.h'] )
      expect(pairs).to eq( {} )
    end
  end

  context "a header's own source" do
    # The test read one other header, which leads to another source
    def own?(header, sources:, **project)
      return !paired( 'config.h', header, **project, sources: sources + ['x/config.c'], read: ['x/config.h', header] )['config.h'].nil?
    end

    it 'is the one beside it' do
      project = { paths: ['src', 'src/net', 'port'], headers: ['src/config.h', 'src/net/config.h', 'port/config.h'], sources: ['src/config.c', 'src/net/config.c'], roots: ['src', 'port'] }

      expect(own?( 'src/config.h', **project )).to be true
      expect(own?( 'src/net/config.h', **project )).to be true
      expect(own?( 'port/config.h', **project )).to be false
    end

    it 'is one beside it at the project root' do
      project = { paths: ['.', 'net'], headers: ['config.h', 'net/config.h'], sources: ['config.c', 'net/config.c'], roots: [] }
      expect(own?( 'config.h', **project )).to be true
    end

    # An orphan source, or another module's, shares no more than its filename with this header
    it 'is not one that shares its filename alone' do
      project = { paths: ['port', 'src'], headers: ['port/config.h', 'src/net/config.h'], sources: ['src/config.c', 'src/net/config.c'] }

      expect(own?( 'port/config.h', **project )).to be false
      expect(own?( 'port/config.h', **project, sources: ['src/config.c'] )).to be false
    end

    # A module's header can lie below its source, as lib/net/inc/config.h does
    it 'is not one in a folder of the same name in another tree' do
      project = { paths: ['port/net', 'lib/net/inc'], headers: ['port/net/config.h', 'lib/net/inc/config.h'], roots: ['port'], sources: ['lib/net/config.c'] }
      expect(own?( 'port/net/config.h', **project )).to be false
    end

    it 'is not one beside the source of a neighboring header' do
      project = { paths: ['port'], headers: ['port/config.h', 'port/board.h'], sources: ['src/config.c', 'src/board.c'] }
      expect(own?( 'port/config.h', **project )).to be false
    end

    it 'is an assembly file beside it' do
      project = { paths: ['src'], headers: ['src/config.h'], sources: ['src/config.s', 'src/config.c'] }
      expect(own?( 'src/config.h', **project )).to be true
    end
  end

  context 'fuzz' do
    let( :fuzz ) { Fuzz.new( seed_var: 'INCLUDE_PAIRINATOR_FUZZ_SEED', seed: 1225, runs_var: 'INCLUDE_PAIRINATOR_FUZZ_RUNS', runs: 400 ) }
    let( :random ) { fuzz.random }

    def some(list, least = 0)
      return list.shuffle( random: random ).take( random.rand( least..list.length ) )
    end

    # A project whose first search path that joins to the text gives the header entered
    def random_project
      paths   = some( %w[port port/net inc inc/net src src/net], 1 )
      headers = some( %w[port port/net inc inc/net inc/net/drv src src/net src/net/drv old/net], 1 ).map { |dir| "#{dir}/config.h" }
      # In about half, every source has a header beside it
      folders = random.rand( 2 ).zero? ? headers.map { |path| File.dirname( path ) } : %w[src src/net src/net/drv lib lib/net]
      sources = some( folders ).map { |dir| "#{dir}/config.c" }
      text    = %w[config.h net/config.h drv/config.h].sample( random: random )
      header  = paths.map { |path| "#{path}/#{text}" }.find { |path| headers.include?( path ) }

      return [text, header, { paths: paths, headers: headers, sources: sources, read: some( headers ), roots: some( paths ) }]
    end

    def ends?(path, text)
      return "/#{path}".end_with?( "/#{text}" )
    end

    # The sources a header or a text could link, the one it does first
    def linked(path, project)
      root = project[:roots].select { |dir| path.start_with?( "#{dir}/" ) }.max_by( &:length )
      stem = path.delete_prefix( root ? "#{root}/" : '' ).sub( /\.h\z/, '.c' )
      return project[:sources].select { |source| ends?( source, stem ) }
    end

    def beside?(header, source)
      return !source.nil? && File.dirname( header ) == File.dirname( source )
    end

    # Whether every source lies beside a header other than the one given
    def all_have_headers?(project, header)
      return project[:sources].all? { |source| (project[:headers] - [header]).include?( source.sub( /\.c\z/, '.h' ) ) }
    end

    # The pairing the rules give, from the lists alone
    def expected(text, header, project)
      others = (project[:read] - [header]).select { |other| ends?( other, text ) }
      return { text => header } if [header, *others].map { |file| linked( file, project ).first }.uniq.length == 1 || beside?( header, linked( header, project ).first )

      return others.one? && all_have_headers?( project, header ) ? { text => nil } : {}
    end

    it 'pairs each #include as the rules say' do
      seen = Hash.new( 0 )

      fuzz.each_run do
        text, header, project = random_project
        next if header.nil?

        pairs = expected( text, header, project )
        expect( paired( text, header, **project ) ).to eq( pairs ), "#{text} entered #{header} in #{project}"
        seen[pairs.empty? ? :open : pairs.values.first.class] += 1
      end

      expect( seen.keys ).to include( :open, NilClass, String )
    end
  end
end
