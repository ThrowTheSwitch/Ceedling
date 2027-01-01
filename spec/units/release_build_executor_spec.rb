# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filename_extension'
require 'rake'
require 'ceedling/release_invoker/release_build_executor'
require 'ceedling/release_invoker/release_invoker_types'
require 'ceedling/defaults'
require 'sequential_batchinator'

describe ReleaseBuildExecutor do
  before(:each) do
    @configurator     = double( "Configurator" )
    @loginator        = double( "Loginator" )
    @reportinator     = double( "Reportinator" )
    @batchinator      = double( "Batchinator" )
    @generator        = double( "Generator" )
    @file_finder      = double( "FileFinder" )
    @file_wrapper     = double( "FileWrapper" )
    @file_path_utils  = double( "FilePathUtils" )
    @dependinator     = double( "Dependinator" )
    @library_resolver = double( "LibraryResolver" )

    @tools_release_compiler  = { name: 'fake compiler' }
    @tools_release_assembler = { name: 'fake assembler' }
    @tools_release_linker    = { name: 'fake linker' }

    allow(@configurator).to receive(:extension_assembly).and_return( FilenameExtension.new('.asm') )
    allow(@configurator).to receive(:tools_release_compiler).and_return( @tools_release_compiler )
    allow(@configurator).to receive(:tools_release_assembler).and_return( @tools_release_assembler )
    allow(@configurator).to receive(:tools_release_linker).and_return( @tools_release_linker )
    allow(@configurator).to receive(:project_release_build_target).and_return( 'build/release/out/project.out' )
    allow(@configurator).to receive(:project_release_build_map).and_return( 'build/release/out/project.map' )
    allow(@configurator).to receive(:release_build_artifacts).and_return( [] )
    allow(@configurator).to receive(:project_release_artifacts_path).and_return( 'build/artifacts/release' )

    allow(@file_path_utils).to receive(:form_release_build_list_filepath).and_return( 'build/release/out/list' )
    allow(@file_path_utils).to receive(:form_release_dependencies_filepath).and_return( 'build/release/dependencies/deps' )

    allow(@reportinator).to receive(:generate_progress).and_return( '' )
    allow(@reportinator).to receive(:generate_skip_summary).and_return( nil )
    allow(@loginator).to receive(:log)

    # Default: no prior `.d` file on disk, and the tracker reports every target
    # stale -- i.e. every real build in this spec proceeds as an unconditional
    # fresh compile/link unless a test overrides `stale?` to exercise the skip path.
    # A prior run's .d file is looked for with exist? before a compile. Every file a
    # build step just wrote is looked for with exist_with_retry? after it.
    allow(@file_wrapper).to receive(:exist?).and_return( false )
    allow(@file_wrapper).to receive(:exist_with_retry?).and_return( false )
    allow(@file_wrapper).to receive(:mkdir)
    allow(@file_wrapper).to receive(:rm_f)
    allow(@dependinator).to receive(:register)
    allow(@dependinator).to receive(:register_gcc_deps_file)
    allow(@dependinator).to receive(:stale?).and_return( true )
    allow(@dependinator).to receive(:mark_fresh)
    allow(@library_resolver).to receive(:link_files).and_return( [] )
    allow(@library_resolver).to receive(:search_path_arguments).and_return( [] )

    @executor = described_class.new(
      {
        :configurator     => @configurator,
        :loginator        => @loginator,
        :reportinator     => @reportinator,
        :batchinator      => @batchinator,
        :generator        => @generator,
        :file_finder      => @file_finder,
        :file_wrapper     => @file_wrapper,
        :file_path_utils  => @file_path_utils,
        :dependinator     => @dependinator,
        :library_resolver => @library_resolver
      }
    )

    @state = ReleaseInvokerTypes::ReleaseState.new(
      :compile_flags  => [],
      :assemble_flags => [],
      :link_flags     => [],
      :defines        => [],
      :search_paths   => []
    )
  end

  # `@batchinator.exec` is a real collaborator only in production; here it's
  # stubbed to synchronously yield every `things` entry to the given block,
  # matching its real per-item iteration contract without pulling in Parallel.
  def stub_batchinator_exec
    allow(@batchinator).to receive(:exec) { |**options, &block| SequentialBatchinator.new.exec( **options, &block ) }
  end

  context "#compile_release_component (private, exercised via #compile_objects)" do
    before(:each) { stub_batchinator_exec() }

    it "compiles a C source file with the configured release compiler tool" do
      allow(@file_finder).to receive(:find_build_input_file).with( filepath: 'build/release/out/foo.o', context: RELEASE_SYM ).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )

      expect(@generator).to receive(:generate_object_file_c) do |**args|
        expect( args[:tool] ).to eq( @tools_release_compiler )
        expect( args[:source] ).to eq( 'src/foo.c' )
        expect( args[:object] ).to eq( 'build/release/out/foo.o' )
      end
      expect(@generator).to_not receive(:generate_object_file_asm)

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    it "assembles an assembly source file with the configured release assembler tool" do
      allow(@file_finder).to receive(:find_build_input_file).with( filepath: 'build/release/out/foo.o', context: RELEASE_SYM ).and_return( 'src/foo.asm' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.asm' ).and_return( '.asm' )

      expect(@generator).to receive(:generate_object_file_asm) do |**args|
        expect( args[:tool] ).to eq( @tools_release_assembler )
      end
      expect(@generator).to_not receive(:generate_object_file_c)

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    it "skips compiling and does not mark the object fresh when the dependency tracker reports it unchanged" do
      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@generator).to_not receive(:generate_object_file_c)
      expect(@dependinator).to_not receive(:mark_fresh)

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    it "logs a summary line stating how many objects were recalled from cache" do
      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping compilation for 1 object (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping compilation for 1 object (nothing changed)..." )
      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    it "logs no summary line when every object needed compiling" do
      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@generator).to receive(:generate_object_file_c)

      expect(@loginator).to_not receive(:log).with( /Skipping compilation/ )

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    it "registers the configured compiler tool as meta for a C source, and the configured assembler tool for an assembly source" do
      allow(@file_finder).to receive(:find_build_input_file).with( filepath: 'build/release/out/foo.o', context: RELEASE_SYM ).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@generator).to receive(:generate_object_file_c)

      expect(@dependinator).to receive(:register).with( 'build/release/out/foo.o', files: ['src/foo.c'], meta: hash_including( tools: [@tools_release_compiler] ) )
      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    it "registers the object's source before checking staleness, and its freshly-written gcc deps file after a real compile" do
      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@file_wrapper).to receive(:exist?).with('build/release/dependencies/deps').and_return( true )
      allow(@file_wrapper).to receive(:exist_with_retry?).with('build/release/dependencies/deps').and_return( true )

      expect(@dependinator).to receive(:register).with( 'build/release/out/foo.o', files: ['src/foo.c'], meta: anything ).ordered
      expect(@dependinator).to receive(:register_gcc_deps_file).with('build/release/dependencies/deps').ordered # pre-compile: prior .d file, if any
      expect(@dependinator).to receive(:stale?).with('build/release/out/foo.o').and_return(true).ordered
      expect(@generator).to receive(:generate_object_file_c).ordered
      expect(@dependinator).to receive(:register_gcc_deps_file).with('build/release/dependencies/deps').ordered # post-compile: freshly-written .d file
      expect(@dependinator).to receive(:mark_fresh).with('build/release/out/foo.o').ordered

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    context "over what an object's last compile left" do
      before(:each) do
        allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
        @state.objects = ['build/release/out/foo.o']
        @files = { 'build/release/out/foo.o' => 'last build', 'build/release/dependencies/deps' => 'k.h' }
        allow(@file_wrapper).to receive(:rm_f) { |path| @files.delete( path ) }
      end

      # A failed compile's .d file may lack a header the source reads. An old object beside it
      # would look fresh to the next build, whatever changed in that header.
      it "removes the object and its .d file before a compile, which may fail" do
        allow(@generator).to receive(:generate_object_file_c) do
          expect( @files ).to be_empty
          raise ShellException.new( shell_result: { output: '', exit_code: 1 }, name: 'compiler' )
        end

        expect { @executor.compile_objects( @state ) }.to raise_error( ShellException )
        expect( @files ).to be_empty
        expect( @generator ).to have_received( :generate_object_file_c ).once
      end

      it "leaves an object that is up to date alone" do
        allow(@dependinator).to receive(:stale?).and_return( false )
        @executor.compile_objects( @state )
        expect( @files.keys ).to eq( ['build/release/out/foo.o', 'build/release/dependencies/deps'] )
      end
    end

    # A clean build has no .d file before a compile, and nothing has just written one,
    # so a single look settles it. Waiting out a transient miss there would cost every
    # object in a clean build the whole retry schedule.
    it "looks once for a prior .d file before compiling, without waiting for one" do
      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@file_wrapper).to receive(:exist?).with('build/release/dependencies/deps').and_return( false )
      expect(@file_wrapper).to_not receive(:exist_with_retry?)
      expect(@dependinator).to_not receive(:register_gcc_deps_file)

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end

    # The .d file a compile just wrote can briefly read as absent once the compiler exits.
    # exist_with_retry? waits that out, so its headers are registered this run rather than
    # on the next. Its retry mechanism is proven in file_wrapper_spec.rb.
    it "registers the .d file a compile just wrote through exist_with_retry?, though none was there before" do
      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@file_wrapper).to receive(:exist?).with('build/release/dependencies/deps').and_return( false )
      allow(@file_wrapper).to receive(:exist_with_retry?).with('build/release/dependencies/deps').and_return( true )

      expect(@generator).to receive(:generate_object_file_c)
      expect(@dependinator).to receive(:register_gcc_deps_file).with('build/release/dependencies/deps').once

      @state.objects = ['build/release/out/foo.o']
      @executor.compile_objects( @state )
    end
  end

  context "#link" do
    before(:each) do
      @state.objects = ['build/release/out/foo.o']
    end

    it "links and marks the artifact fresh, and records that it was rebuilt, when the dependency tracker reports it stale" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      expect(@generator).to receive(:generate_executable_file)
      expect(@dependinator).to receive(:mark_fresh).with( 'build/release/out/project.out' )

      @executor.link( @state )

      expect( @state.executable_rebuilt ).to be(true)
    end

    it "skips linking and records that it was not rebuilt when the dependency tracker reports it unchanged" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      expect(@generator).to_not receive(:generate_executable_file)
      expect(@dependinator).to_not receive(:mark_fresh)

      @executor.link( @state )

      expect( @state.executable_rebuilt ).to be(false)
    end

    it "logs a summary line stating how many executables were recalled from cache" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping linking for 1 executable (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping linking for 1 executable (nothing changed)..." )
      @executor.link( @state )
    end

    it "logs no summary line when the executable needed linking" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_executable_file)

      expect(@loginator).to_not receive(:log).with( /Skipping linking/ )

      @executor.link( @state )
    end
  end

  context "#link -- library and library-search-path argument construction" do
    before(:each) do
      @state.objects = ['build/release/out/foo.o']
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@dependinator).to receive(:mark_fresh)
      allow(@generator).to receive(:generate_executable_file)
    end

    it "separates a configured library-extension object from plain objects before linking" do
      stub_const( "EXTENSION_LIBRARIES", FilenameExtension.new('.a') )
      @state.objects = ['build/release/out/foo.o', 'vendor/libbar.a']

      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, objects, *_rest|
        expect(objects).to eq( ['build/release/out/foo.o'] )
      end

      @executor.link( @state )
    end

    it "separates every configured library extension, and a subproject's, from plain objects" do
      stub_const( "EXTENSION_LIBRARIES", FilenameExtension.new( ['.a', '.so'] ) )
      stub_const( "EXTENSION_SUBPROJECTS", '.lib' )
      @state.objects = ['build/release/out/foo.o', 'vendor/libbar.a', 'vendor/libbaz.so', 'sub/x.lib', 'build/release/out/so.o']

      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, objects, *_rest|
        expect(objects).to eq( ['build/release/out/foo.o', 'build/release/out/so.o'] )
      end

      @executor.link( @state )
    end

    # An argument that holds `${1}` is repeated for each item only of an Array
    it "hands the linker an Array of its objects" do
      stub_const( "EXTENSION_LIBRARIES", FilenameExtension.new('.a') )
      @state.objects = PathList.new( ['build/release/out/foo.o', 'build/release/out/b[1].o', 'vendor/libbar.a'] )

      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, objects, *_rest|
        expect(objects).to be_an_instance_of( Array )
        expect(objects).to eq( ['build/release/out/foo.o', 'build/release/out/b[1].o'] )
      end

      @executor.link( @state )
    end

    it "formats a separated library as a linker argument via the configured flag template" do
      stub_const( "EXTENSION_LIBRARIES", FilenameExtension.new('.a') )
      stub_const( "LIBRARIES_FLAG", '-l${1}' )
      @state.objects = ['build/release/out/foo.o', 'vendor/libbar.a']

      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, _objects, _flags, _target, _map, lib_args, _lib_paths|
        expect(lib_args).to eq( ['-lvendor/libbar.a'] )
      end

      @executor.link( @state )
    end

    it "includes configured system and release-only libraries as linker arguments even when nothing was separated out of the object list" do
      stub_const( "LIBRARIES_SYSTEM", ['m'] )
      stub_const( "LIBRARIES_RELEASE", ['pthread'] )
      stub_const( "LIBRARIES_FLAG", '-l${1}' )

      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, _objects, _flags, _target, _map, lib_args, _lib_paths|
        expect(lib_args).to eq( ['-lm', '-lpthread'] )
      end

      @executor.link( @state )
    end

    it "links with the library search path arguments the resolver gives" do
      allow(@library_resolver).to receive(:search_path_arguments).and_return( ['-Lvendor/lib'] )

      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, _objects, _flags, _target, _map, _lib_args, lib_paths|
        expect(lib_paths).to eq( ['-Lvendor/lib'] )
      end

      @executor.link( @state )
    end

    # A target named by an absolute :output may sit in a directory no build made
    it "makes the target's directory before linking" do
      allow(@configurator).to receive(:project_release_build_target).and_return( '/elsewhere/out/app.elf' )

      expect(@file_wrapper).to receive(:mkdir).with( '/elsewhere/out' ).ordered
      expect(@generator).to receive(:generate_executable_file).ordered

      @executor.link( @state )
    end

    it "links plainly, with no library arguments, when none of the library-related project settings are configured" do
      expect(@generator).to receive(:generate_executable_file) do |_tool, _sym, objects, _flags, _target, _map, lib_args, lib_paths|
        expect(objects).to eq( ['build/release/out/foo.o'] )
        expect(lib_args).to eq( [] )
        expect(lib_paths).to eq( [] )
      end

      @executor.link( @state )
    end

    it "registers the resolved link flags and library arguments, not just the object files, as meta" do
      stub_const( "LIBRARIES_SYSTEM", ['m'] )
      stub_const( "LIBRARIES_FLAG", '-l${1}' )
      allow(@library_resolver).to receive(:search_path_arguments).and_return( ['-Lvendor/lib'] )
      @state.link_flags = ['-Wall']

      expect(@dependinator).to receive(:register).with(
        'build/release/out/project.out',
        files: ['build/release/out/foo.o'],
        meta:  { flags: ['-Wall'], lib_args: ['-lm'], lib_paths: ['-Lvendor/lib'], tools: [@tools_release_linker], objects: ['build/release/out/foo.o'], libraries: [] }
      )

      @executor.link( @state )
    end

    # A source dropped from the build leaves every remaining object as it was, so only the
    # object list, as meta, relinks an artifact that would otherwise keep the dropped code
    it "registers the objects it links as meta" do
      expect(@dependinator).to receive(:register).with(
        'build/release/out/project.out', files: ['build/release/out/foo.o'], meta: hash_including( objects: ['build/release/out/foo.o'] )
      )

      @executor.link( @state )
    end

    # GH #1368: a library rebuilt under the same name changed nothing a link registered
    it "registers the library files its libraries resolve to, including those named by path, as files and as meta" do
      @state.objects = ['build/release/out/foo.o', 'vendor/prebuilt/libp.a']
      stub_const( 'EXTENSION_LIBRARIES', FilenameExtension.new( ['.a'] ) )
      stub_const( 'LIBRARIES_SYSTEM', ['m'] )
      stub_const( 'LIBRARIES_RELEASE', ['x'] )

      expect(@library_resolver).to receive(:link_files).with( ['vendor/prebuilt/libp.a', 'm', 'x'] ).and_return( ['vendor/prebuilt/libp.a', 'vendor/lib/libx.a', 'build/deps/libfusion.a'] )
      expect(@dependinator).to receive(:register).with(
        'build/release/out/project.out',
        files: ['build/release/out/foo.o', 'vendor/prebuilt/libp.a', 'vendor/lib/libx.a', 'build/deps/libfusion.a'],
        meta:  hash_including( libraries: ['vendor/prebuilt/libp.a', 'vendor/lib/libx.a', 'build/deps/libfusion.a'] )
      )

      @executor.link( @state )
    end
  end

  context "#artifactinate" do
    it "copies the artifact, map file, and configured extra artifacts when the executable was rebuilt" do
      @state.executable_rebuilt = true
      allow(@configurator).to receive(:release_build_artifacts).and_return( ['README.md'] )
      allow(@file_wrapper).to receive(:exist_with_retry?).and_return( true )

      expect(@file_wrapper).to receive(:cp).with( 'build/release/out/project.out', 'build/artifacts/release' )
      expect(@file_wrapper).to receive(:cp).with( 'build/release/out/project.map', 'build/artifacts/release' )
      expect(@file_wrapper).to receive(:cp).with( 'README.md', 'build/artifacts/release' )

      @executor.artifactinate( @state )
    end

    it "does nothing when the executable was not rebuilt" do
      @state.executable_rebuilt = false
      expect(@file_wrapper).to_not receive(:cp)

      @executor.artifactinate( @state )
    end

    it "logs a summary line counting the target, map, and every configured extra artifact when the executable was not rebuilt" do
      @state.executable_rebuilt = false
      allow(@configurator).to receive(:release_build_artifacts).and_return( ['README.md', 'CHANGELOG.md'] )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping artifact collection for 4 artifacts (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping artifact collection for 4 artifacts (nothing changed)..." )
      @executor.artifactinate( @state )
    end

    it "logs no summary line when the executable was rebuilt" do
      @state.executable_rebuilt = true
      allow(@file_wrapper).to receive(:exist_with_retry?).and_return( true )
      allow(@file_wrapper).to receive(:cp)

      expect(@loginator).to_not receive(:log).with( /Skipping artifact collection/ )

      @executor.artifactinate( @state )
    end

    it "skips a configured artifact that doesn't exist on disk" do
      @state.executable_rebuilt = true
      allow(@file_wrapper).to receive(:exist_with_retry?).and_return( false )

      expect(@file_wrapper).to_not receive(:cp)

      @executor.artifactinate( @state )
    end
  end
end
