# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/plugins/plugin'
require 'ceedling/filename_extension'

$LOAD_PATH.unshift( File.expand_path( '../../../plugins/dependencies/lib', __dir__ ) )

require 'dependencies'

# The plugin's orchestration of fetching, building, cleaning, and deploying. Every tool,
# file, and directory operation is doubled: `files` holds the directories that exist and
# their entries, and commands are recorded rather than run.
describe Dependencies do

  let(:files)    { {} }
  let(:executed) { [] }
  let(:logged)   { [] }

  let(:tool_executor) do
    double( 'tool_executor' ).tap do |executor|
      allow(executor).to receive(:build_command_line) { |tool, extra, *args| { line: [tool[:name], *extra, *args].join( ' ' ) } }
      allow(executor).to receive(:exec) { |command| executed << command[:line] }
    end
  end

  let(:file_wrapper) do
    double( 'file_wrapper' ).tap do |wrapper|
      allow(wrapper).to receive(:directory?) { |path| files.key?( path ) }
      allow(wrapper).to receive(:exist?) { |path| files.key?( path ) or files.values.flatten.include?( path ) }
      allow(wrapper).to receive(:directory_entries) { |path| files.fetch( path, [] ) }
      allow(wrapper).to receive(:mkdir) { |path| files[path] ||= [] }
      allow(wrapper).to receive(:directory_listing) { [] }
      allow(wrapper).to receive(:rm_rf)
      allow(wrapper).to receive(:cp)
    end
  end

  let(:generator) { double( 'generator', generate_object_file_c: nil, generate_executable_file: nil ) }

  let(:collections) { Hash.new { |hash, key| hash[key] = (key == :files ? {} : []) } }

  # Files a listing or a glob finds, which an example adds to as a dependency's fetch would
  let(:tree) { [] }

  # A `/**` glob names its base and every directory below it that holds a file
  let(:collection_utils) do
    double( 'file_path_collection_utils' ).tap do |utils|
      allow(utils).to receive(:collect_paths) do |(glob)|
        base = glob.delete_suffix( '/**' )
        [base] | tree.map { |file| File.dirname( file ) }.select { |directory| directory.start_with?( "#{base}/" ) }.sort
      end
      allow(utils).to receive(:revise_filelist) { |list, removed| list - removed.map { |entry| entry.delete_prefix( '-:' ) } }
    end
  end

  let(:objects) do
    { tool_executor: tool_executor, file_wrapper: file_wrapper, generator: generator,
      tool_validator: double( 'tool_validator' ).tap { |validator| allow(validator).to receive(:validate).and_return( true ) },
      loginator: double( 'loginator', lazy: nil ).tap { |log| allow(log).to receive(:log) { |message, *| logged << message } },
      configurator: double( 'configurator', project_config_hash: collections ),
      file_path_collection_utils: collection_utils,
      file_path_utils: double( 'file_path_utils', form_test_build_map_filepath: 'map' ).tap { |utils| allow(utils).to receive(:form_release_build_list_filepath) { |path| path.ext( '.lst' ) } } }
  end

  def dependency(name = 'dep', **overrides)
    return {
      name: name, paths: { fetch: "deps/#{name}", build: "deps/#{name}/build" },
      fetch: { method: :git, source: 'url' }, build: ['make'],
      artifacts: { static_libraries: ["lib#{name}.a"] }
    }.merge( overrides )
  end

  def plugin_for(*deps)
    stub_const( 'DEPENDENCIES_DEPS', deps )
    %w[ZIP TARGZIP GIT_CLONE GIT_CHECKOUT SUBVERSION COMPILER LINKER].each { |tool| stub_const( "TOOLS_DEPS_#{tool}", { name: tool.downcase } ) }
    stub_const( 'PROJECT_RELEASE_BUILD', true )
    stub_const( 'PROJECT_RELEASE_BUILD_TARGET', 'build/release/app.out' )
    stub_const( 'EXTENSION_SOURCE', FilenameExtension.new( '.c' ) )
    stub_const( 'EXTENSION_HEADER', FilenameExtension.new( '.h' ) )
    stub_const( 'EXTENSION_OBJECT', FilenameExtension.new( '.o' ) )
    stub_const( 'EXTENSION_ASSEMBLY', FilenameExtension.new( [] ) )

    # Only the doubled directory seam below may change directory; anything else is a leak
    allow(Dir).to receive(:chdir).and_raise( 'Unit specs must not change directory' )

    plugin = described_class.new( objects, 'dependencies', '/plugins/dependencies' )
    allow(plugin).to receive(:in_directory) { |path, &block| executed << "cd #{path}"; block.call }
    return plugin
  end

  # A tool a dependency needs is checked when it is about to run, so enabling the plugin
  # never makes a fetch or build tool a requirement of every Ceedling command
  describe 'tool checks' do
    let(:validator) { objects[:tool_validator] }

    it 'checks no tools as the plugin loads' do
      plugin_for( dependency, dependency( 'zipped', fetch: { method: :zip, source: 'a.zip' } ) )

      expect(validator).not_to have_received(:validate)
    end

    it 'checks the tools a fetch method uses before fetching' do
      plugin_for( dependency ).fetch_if_required( 'dep' )

      expect(validator).to have_received(:validate).with( tool: { name: 'git_clone' }, boom: true )
      expect(validator).to have_received(:validate).with( tool: { name: 'git_checkout' }, boom: true )
    end

    it 'runs nothing when a fetch tool is missing' do
      allow(validator).to receive(:validate).and_raise( CeedlingException.new( 'git does not exist' ) )

      expect { plugin_for( dependency ).fetch_if_required( 'dep' ) }.to raise_error( CeedlingException, /git does not exist/ )
      expect(executed).to be_empty
    end

    it 'checks nothing for a dependency fetched by :none' do
      plugin_for( dependency( fetch: { method: :none }, build: [] ) ).make_if_required( 'dep' )

      expect(validator).not_to have_received(:validate)
    end
  end

  describe 'fetching' do
    it 'runs the fetch commands in the fetch path, creating it' do
      plugin_for( dependency ).fetch_if_required( 'dep' )

      expect(executed).to eq( ['cd deps/dep', 'git_clone  --depth 1 url'] )
      expect(files).to include( 'deps/dep' )
    end

    it 'skips a dependency whose fetch path already holds files' do
      files['deps/dep'] = ['README']
      plugin_for( dependency ).fetch_if_required( 'dep' )

      expect(executed).to be_empty
      expect(logged.join).to include( 'already fetched' )
    end

    it 'fetches into an empty fetch path' do
      files['deps/dep'] = []
      plugin_for( dependency ).fetch_if_required( 'dep' )

      expect(executed).to include( 'git_clone  --depth 1 url' )
    end

    it 'fetches nothing for a dependency without a fetch method' do
      plugin_for( dependency( fetch: nil ) ).fetch_if_required( 'dep' )

      expect(executed).to be_empty
    end

    it 'fetches nothing, and creates nothing, for a dependency fetched by :none' do
      plugin_for( dependency( fetch: { method: :none } ) ).fetch_if_required( 'dep' )

      expect(executed).to be_empty
      expect(file_wrapper).not_to have_received(:mkdir)
    end
  end

  describe 'making' do
    it 'fetches, then runs build commands in the source path' do
      plugin_for( dependency ).make_if_required( 'dep' )

      expect(executed).to eq( ['cd deps/dep', 'git_clone  --depth 1 url', 'cd deps/dep', 'make'] )
    end

    it 'builds a dependency fetched beforehand without fetching it again' do
      files['deps/dep'] = ['makefile']
      plugin_for( dependency ).make_if_required( 'dep' )

      expect(executed).to eq( ['cd deps/dep', 'make'] )
    end

    it 'creates the source, build, and artifact paths a build writes into' do
      plugin_for( dependency( fetch: { method: :none }, paths: { source: 's', build: 's/b', artifact: 's/a' } ) ).make_if_required( 'dep' )

      expect(files.keys).to include( 's', 's/b', 's/a' )
    end

    it 'refuses a build step it does not know' do
      expect { plugin_for( dependency( build: [:build_everything] ) ).make_if_required( 'dep' ) }
        .to raise_error( CeedlingException, /build_everything.*dep/ )
    end
  end

  describe 'cleaning' do
    it 'removes every working path of a fetched dependency' do
      files['deps/dep'] = files['deps/dep/build'] = []
      plugin_for( dependency ).clean_if_required( 'dep' )

      expect(file_wrapper).to have_received(:rm_rf).with( 'deps/dep' )
      expect(file_wrapper).to have_received(:rm_rf).with( 'deps/dep/build' )
    end

    it 'removes only the artifacts of a dependency that is not fetched' do
      files['mine'] = files['mine/out'] = []
      plugin_for( dependency( fetch: { method: :none }, paths: { source: 'mine', artifact: 'mine/out' } ) ).clean_if_required( 'dep' )

      expect(file_wrapper).to have_received(:rm_rf).with( 'mine/out' ).once
      expect(file_wrapper).not_to have_received(:rm_rf).with( 'mine' )
    end

    it 'removes nothing for a dependency without a fetch method' do
      plugin_for( dependency( fetch: nil ) ).clean_if_required( 'dep' )

      expect(file_wrapper).not_to have_received(:rm_rf)
    end
  end

  describe 'deploying' do
    let(:shared) { dependency( artifacts: { dynamic_libraries: ['libone.so', 'libtwo.so'] } ) }

    it 'copies every dynamic library from the artifact path beside the release build' do
      files['deps/dep/build'] = ['deps/dep/build/libone.so', 'deps/dep/build/libtwo.so']
      plugin_for( shared ).deploy_if_required( 'dep' )

      expect(file_wrapper).to have_received(:mkdir).with( 'build/release' )
      expect(file_wrapper).to have_received(:cp).with( 'deps/dep/build/libone.so', 'build/release' )
      expect(file_wrapper).to have_received(:cp).with( 'deps/dep/build/libtwo.so', 'build/release' )
    end

    it 'refuses to deploy a dynamic library its build did not produce' do
      expect { plugin_for( shared ).deploy_if_required( 'dep' ) }.to raise_error( CeedlingException, %r{deps/dep/build/libone.so.*did not produce} )
    end

    it 'copies every executable along with the dynamic libraries' do
      files['deps/dep/build'] = ['deps/dep/build/libone.so', 'deps/dep/build/libtwo.so', 'deps/dep/build/bin/tool']
      shared[:artifacts][:executables] = ['bin/tool']
      plugin_for( shared ).deploy_if_required( 'dep' )

      expect(file_wrapper).to have_received(:cp).with( 'deps/dep/build/bin/tool', 'build/release' )
    end

    it 'deploys a dependency that builds only executables to its configured deploy path' do
      files['deps/dep/build'] = ['deps/dep/build/tool']
      tools = dependency( paths: { fetch: 'deps/dep', build: 'deps/dep/build', deploy: '/opt/tools/bin' },
                          artifacts: { executables: ['tool'] } )
      plugin_for( tools ).deploy_if_required( 'dep' )

      expect(file_wrapper).to have_received(:mkdir).with( '/opt/tools/bin' )
      expect(file_wrapper).to have_received(:cp).with( 'deps/dep/build/tool', '/opt/tools/bin' )
    end

    # A project of tests alone has no release executable to copy beside
    it 'explains that a deploy path is needed where there is no release build' do
      files['deps/dep/build'] = ['deps/dep/build/libone.so', 'deps/dep/build/libtwo.so']
      plugin = plugin_for( shared )
      stub_const( 'PROJECT_RELEASE_BUILD', false )
      hide_const( 'PROJECT_RELEASE_BUILD_TARGET' )

      expect { plugin.deploy_if_required( 'dep' ) }.to raise_error( CeedlingException, /`dep` was not deployed.*:deploy.*:release_build/ )
      expect(file_wrapper).not_to have_received(:cp)
    end

    it 'deploys to a configured path where there is no release build' do
      files['deps/dep/build'] = ['deps/dep/build/libone.so', 'deps/dep/build/libtwo.so']
      shared[:paths][:deploy] = 'out/bin'
      plugin = plugin_for( shared )
      stub_const( 'PROJECT_RELEASE_BUILD', false )
      hide_const( 'PROJECT_RELEASE_BUILD_TARGET' )
      plugin.deploy_if_required( 'dep' )

      expect(file_wrapper).to have_received(:cp).with( 'deps/dep/build/libone.so', 'out/bin' )
    end

    it 'refuses to deploy an executable that was not built' do
      tools = dependency( artifacts: { executables: ['tool'] } )

      expect { plugin_for( tools ).deploy_if_required( 'dep' ) }.to raise_error( CeedlingException, %r{deps/dep/build/tool} )
    end

    it 'deploys nothing for a dependency without dynamic libraries or executables' do
      plugin_for( dependency ).deploy_if_required( 'dep' )

      expect(file_wrapper).not_to have_received(:cp)
    end
  end

  describe 'headers and sources' do
    let(:source_collections) { %i[collection_all_source collection_release_build_input collection_existing_test_build_input] }

    before(:each) do
      allow(file_wrapper).to receive(:directory_listing) { |glob| tree.select { |file| File.fnmatch( glob, file, File::FNM_PATHNAME ) } }
    end

    def provider(name = 'dep', **artifacts)
      return dependency( name, paths: { fetch: name, artifact: name }, fetch: { method: :custom, executable: ['get'] }, build: [], artifacts: artifacts )
    end

    it 'gives a dependency\'s C files to test and release builds, after the project\'s own' do
      tree.push( 'dep/src/a.c', 'dep/src/a.h', 'dep/other/b.c' )
      source_collections.each { |collection| collections[collection] << 'src/app.c' }
      plugin_for( provider( source: ['src'] ) ).add_headers_and_sources

      expect(collections.values_at( *source_collections )).to all( eq( ['src/app.c', 'dep/src/a.c'] ) )
    end

    # The same file twice in a build links its functions twice
    it 'adds no file the project already lists, however it is spelled' do
      tree << 'dep/src/a.c'
      collections[:collection_release_build_input] << './dep/src/a.c'
      plugin_for( provider( source: ['src'] ) ).add_headers_and_sources

      expect(collections[:collection_release_build_input]).to eq( ['./dep/src/a.c'] )
    end

    it 'leaves out the files a project removes and its test files' do
      tree.push( 'dep/src/a.c', 'dep/src/gone.c', 'dep/src/test_a.c' )
      collections[:files_source].push( '-:dep/src/gone.c', 'src/more.c' )
      collections[:collection_all_tests] << 'dep/src/test_a.c'
      plugin_for( provider( source: ['src'] ) ).add_headers_and_sources

      expect(collections.values_at( *source_collections )).to all( eq( ['dep/src/a.c'] ) )
      expect(collection_utils).to have_received(:revise_filelist).with( anything, ['-:dep/src/gone.c'] )
    end

    it 'searches include directories in every build, and source directories only in lookups' do
      plugin_for( provider( includes: ['inc'], source: ['src'] ) ).add_headers_and_sources

      expect(collections[:collection_paths_include]).to eq( ['dep/inc'] )
      expect(collections[:collection_paths_source_and_include]).to eq( ['dep/inc', 'dep/src'] )
    end

    it 'lists each named header once, and never a glob' do
      plugin = plugin_for( provider( includes: ['inc/a.h', 'more/**'] ) )
      2.times { plugin.add_headers_and_sources }

      expect(collections[:collection_all_headers]).to eq( ['dep/inc/a.h'] )
      expect(collections[:files][:include]).to eq( ['dep/inc/a.h'] )
    end

    # On a clean checkout a glob and a source directory find nothing until the fetch
    { 'a fetch' => :fetch_if_required, 'a build' => :make_if_required }.each do |event, action|
      it "finds what #{event} brings" do
        plugin = plugin_for( provider( includes: ['inc/**'], source: ['src'] ) )
        plugin.add_headers_and_sources
        expect(collections[:collection_paths_include]).to eq( ['dep/inc'] )

        allow(tool_executor).to receive(:exec) { tree.push( 'dep/inc/sub/a.h', 'dep/src/a.c' ) }
        plugin.public_send( action, 'dep' )

        expect(collections[:collection_paths_include]).to eq( ['dep/inc', 'dep/inc/sub'] )
        expect(collections.values_at( *source_collections )).to all( eq( ['dep/src/a.c'] ) )
      end
    end

    # A build that fetches leaves the same collections as the next one, which finds
    # everything on disk, so the next one has no reason to compile anything again
    describe 'fuzz' do
      let(:fuzz) { Fuzz.new( seed_var: 'DEPENDENCIES_FUZZ_SEED', seed: 1227, runs_var: 'DEPENDENCIES_FUZZ_RUNS', runs: 60 ) }

      def gathered(plugin, project)
        collections.clear
        project.each { |collection, paths| collections[collection] = paths.dup }
        plugin.add_headers_and_sources
        yield if block_given?
        return collections.transform_values( &:dup )
      end

      it 'gathers the same from dependencies fetched one by one as from all of them in place' do
        random = fuzz.random
        paths  = %w[inc inc/x src src/x]

        fuzz.each_run do
          deps    = %w[one two three].first( random.rand( 1..3 ) ).map do |name|
            provider( name, includes: ['inc', 'inc/**', 'inc/a.h'].sample( random.rand( 0..3 ), random: random ),
                            source:   ['src', 'src/**', 'src/x'].sample( random.rand( 0..3 ), random: random ) )
          end
          upstream = deps.to_h { |dep| [dep[:name], paths.product( %w[a.c a.h b.c] ).sample( random.rand( 0..6 ), random: random ).map { |parts| File.join( dep[:name], *parts ) }] }
          project  = { collection_paths_include: ['src', './one/inc'].sample( random.rand( 0..2 ), random: random ),
                       collection_release_build_input: ['src/app.c', './two/src/a.c'].sample( random.rand( 0..2 ), random: random ) }

          tree.clear
          plugin  = plugin_for( *deps )
          fetched = gathered( plugin, project ) do
            deps.shuffle( random: random ).each do |dep|
              tree.concat( upstream[dep[:name]] )
              plugin.add_headers_and_sources
            end
          end
          placed  = gathered( plugin_for( *deps ), project )

          directories, found = fetched.keys.partition { |collection| collection.start_with?( 'collection_paths' ) }
          expect(fetched.slice( *directories )).to eq( placed.slice( *directories ) )
          expect(found.to_h { |key| [key, fetched[key].is_a?( Hash ) ? fetched[key] : fetched[key].sort] })
            .to eq( found.to_h { |key| [key, placed[key].is_a?( Hash ) ? placed[key] : placed[key].sort] } )

          project.each { |collection, own| expect(fetched[collection].first( own.size )).to eq( own ) }
          fetched.except( :files ).each_value { |list| expect(PathList.new( list ).size).to eq( list.size ) }
        end
      end
    end
  end

  describe 'libraries' do
    # GH #1368: a link depends on each library's exact file, which a name can't always reach
    it 'names every library, its directory, and its file for linking, leaving executables out' do
      plugin = plugin_for( dependency( artifacts: { static_libraries: ['libw.a'], dynamic_libraries: ['sub/libv.so.1'], executables: ['bin/tool'] } ) )

      expect(plugin.link_libraries).to eq(
        names: ['w', 'v.so'],
        paths: ['deps/dep/build', 'deps/dep/build/sub'],
        files: ['deps/dep/build/libw.a', 'deps/dep/build/sub/libv.so.1']
      )
    end
  end

  describe ':build_lib' do
    let(:lib) { dependency( fetch: { method: :none }, paths: { source: 'cc', build: 'cc/build', artifact: 'cc/out' },
                            build: [:build_lib], defines: ['FAST'], artifacts: { static_libraries: ['libcc.a'] } ) }

    before(:each) do
      allow(file_wrapper).to receive(:directory_listing) do |glob|
        { 'cc/**/*.c' => ['cc/a.c', 'cc/src/b.c'], 'cc/**/*.h' => ['cc/inc/a.h'] }.fetch( glob, [] )
      end
    end

    it 'compiles each source with the header directories and defines, outside any build directory' do
      plugin_for( lib ).make_if_required( 'dep' )

      expect(generator).to have_received(:generate_object_file_c)
        .with( hash_including( source: 'cc/src/b.c', object: 'cc/build/src/b.o', search_paths: ['cc/inc'], defines: ['FAST'] ) )
      expect(executed).not_to include( a_string_starting_with( 'cd ' ) )
    end

    it 'archives the objects into the first static library, then copies it to the artifact path' do
      plugin_for( lib ).make_if_required( 'dep' )

      expect(generator).to have_received(:generate_executable_file)
        .with( anything, anything, an_instance_of( Array ).and( eq( ['cc/build/a.o', 'cc/build/src/b.o'] ) ), [], 'cc/build/libcc.a', 'map', [], [] )
      expect(file_wrapper).to have_received(:cp).with( 'cc/build/libcc.a', 'cc/out/libcc.a' )
    end

    it 'places two same-named sources\' objects apart, by their paths below the source path' do
      allow(file_wrapper).to receive(:directory_listing) do |glob|
        { 'cc/**/*.c' => ['cc/a/x.c', 'cc/b/x.c'] }.fetch( glob, [] )
      end

      plugin_for( lib ).make_if_required( 'dep' )

      expect(generator).to have_received(:generate_executable_file)
        .with( anything, anything, ['cc/build/a/x.o', 'cc/build/b/x.o'], [], 'cc/build/libcc.a', 'map', [], [] )
      expect(file_wrapper).to have_received(:mkdir).with( 'cc/build/a' )
      expect(file_wrapper).to have_received(:mkdir).with( 'cc/build/b' )
    end

    # The path handling audit around GH #1370: a list file named by its source alone lands in
    # the working directory
    it 'writes each object\'s list file beside it' do
      plugin_for( lib ).make_if_required( 'dep' )

      expect(generator).to have_received(:generate_object_file_c).with( hash_including( object: 'cc/build/src/b.o', list: 'cc/build/src/b.lst' ) )
    end

    it 'checks its compiler and archiver before building' do
      plugin_for( lib ).make_if_required( 'dep' )

      expect(objects[:tool_validator]).to have_received(:validate).with( tool: { name: 'compiler' }, boom: true )
      expect(objects[:tool_validator]).to have_received(:validate).with( tool: { name: 'linker' }, boom: true )
    end

    it 'refuses to build without a static library to build' do
      lib[:artifacts] = { dynamic_libraries: ['libcc.so'] }

      expect { plugin_for( lib ).make_if_required( 'dep' ) }.to raise_error( CeedlingException, /:static_libraries/ )
    end
  end

end
