# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# FileWrapper's copies and directories on the real disk. Its delegation to File, Dir, and
# FileUtils is in spec/units/filesystem/file_wrapper_spec.rb.

require 'spec_helper'
require 'file_tree_helper'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/constants'
require 'ceedling/system_wrapper'
require 'ceedling/exceptions'

describe 'FileWrapper (integration)' do
  include FileTreeHelper

  before(:each) do
    @loginator    = double('loginator')
    @verbosinator = double('verbosinator')

    @file_wrapper = FileWrapper.new({
      :loginator    => @loginator,
      :verbosinator => @verbosinator
    })

    allow(@verbosinator).to receive(:should_output?).with(Verbosity::DEBUG).and_return(false)
    allow(@loginator).to receive(:log)

    # Pinned as in the unit spec, so the path length checks behave alike on every machine
    allow(SystemWrapper).to receive(:windows?).and_return(false)
    allow(SystemWrapper).to receive(:macos?).and_return(false)
  end

  # A transient error mid-copy, such as a file another process holds open on Windows, is
  # retried; one that never clears names the file. An error retrying cannot clear fails at
  # once (GH #1376). FileTree's own specs cover the walk and the healing.
  describe '#sync_tree retries' do
    before(:each) do
      allow(@file_wrapper).to receive(:sleep)
    end

    def with_tree
      with_tree_root do |dir|
        source = File.join( dir, 'src' )
        FileUtils.mkdir_p( source )
        File.write( File.join( source, 'unity.c' ), "int x;\n" )
        yield source, File.join( dir, 'dest' )
      end
    end

    it 'copies without retrying when nothing fails' do
      with_tree do |source, dest|
        @file_wrapper.sync_tree( source, dest )

        expect( File.read( File.join( dest, 'unity.c' ) ) ).to eq( "int x;\n" )
        expect(@file_wrapper).not_to have_received(:sleep)
      end
    end

    it 'retries past a transient error and succeeds once the copy stops raising' do
      with_tree do |source, dest|
        calls = 0
        allow(@file_wrapper).to receive(:replace_file).and_wrap_original do |original, *args|
          calls += 1
          raise Errno::EACCES, 'transient' if calls < 3
          original.call( *args )
        end

        @file_wrapper.sync_tree( source, dest )

        expect( calls ).to eq( 3 )
        expect(@file_wrapper).to have_received(:sleep).twice
        expect( File.exist?( File.join( dest, 'unity.c' ) ) ).to be(true)
      end
    end

    it 'raises a CeedlingException naming the destination once every retry is exhausted, and logs it' do
      with_tree do |source, dest|
        allow(@file_wrapper).to receive(:replace_file).and_raise( Errno::EACCES, 'still held open' )

        expect { @file_wrapper.sync_tree( source, dest ) }.to raise_error( CeedlingException, /#{Regexp.escape( dest )}/ )
        expect(@loginator).to have_received(:log).with( a_string_including( dest ), Verbosity::ERRORS, LogLabels::AUTO )
        # Initial attempt plus one retry for each configured delay
        expect(@file_wrapper).to have_received(:replace_file).exactly( FileWrapper::TRANSIENT_IO_RETRY_DELAYS.size + 1 ).times
      end
    end

    it 'fails at once on an error retrying cannot clear' do
      with_tree do |source, dest|
        allow(@file_wrapper).to receive(:replace_file).and_raise( Errno::ENOTDIR, 'wrong type' )

        expect { @file_wrapper.sync_tree( source, dest ) }.to raise_error( Errno::ENOTDIR )
        expect(@file_wrapper).not_to have_received(:sleep)
      end
    end

    it 'propagates an error that is not a SystemCallError without retrying' do
      with_tree do |source, dest|
        allow(@file_wrapper).to receive(:replace_file).and_raise( ArgumentError, 'not transient' )

        expect { @file_wrapper.sync_tree( source, dest ) }.to raise_error( ArgumentError, 'not transient' )
        expect(@file_wrapper).not_to have_received(:sleep)
      end
    end
  end

  describe '#tree_files' do
    it 'lists every regular file below a directory as full paths in sorted path order' do
      with_tree_root do |dir|
        ['a/b.c', 'a.c', '.hidden', 'dir[1]/x.c'].each do |name|
          FileUtils.mkdir_p( File.dirname( File.join( dir, name ) ) )
          File.write( File.join( dir, name ), name )
        end

        expect( @file_wrapper.tree_files( dir ) ).to eq( ['.hidden', 'a.c', 'a/b.c', 'dir[1]/x.c'].map { |name| File.join( dir, name ) } )
      end
    end
  end

  # Patterns are spelled from the root of the temporary tree, whose own path may hold anything
  describe '#path_list' do
    def with_files(*names)
      with_tree_root do |dir|
        names.each { |name| write( File.join( dir, name ) ) }
        Dir.chdir( dir ) { yield }
      end
    end

    it 'lists the files matching each pattern, pattern by pattern in the order given' do
      with_files( 'a/x.c', 'b/y.c', 'c/z.c' ) do
        list = @file_wrapper.path_list( 'c/*.c', 'a/*.c', 'b/*.c' )

        expect( list ).to be_an_instance_of( PathList )
        expect( list.to_a ).to eq( ['c/z.c', 'a/x.c', 'b/y.c'] )
      end
    end

    it "sorts a pattern's matches by whole path, across directories" do
      with_files( 'a/b.c', 'a-z.c', 'a.c' ) do
        expect( @file_wrapper.path_list( '**/*.c' ).to_a ).to eq( ['a-z.c', 'a.c', 'a/b.c'] )
      end
    end

    it 'holds a file two patterns match once, where the first put it' do
      with_files( 'src/a.c', 'src/b.c' ) do
        expect( @file_wrapper.path_list( 'src/b.c', './src/*.c' ).to_a ).to eq( ['src/b.c', './src/a.c'] )
      end
    end

    it 'reads the disk before it returns, so a file created afterwards is left out' do
      with_files( 'src/a.c' ) do
        list = @file_wrapper.path_list( 'src/*.c' )
        write( 'src/b.c' )
        FileUtils.rm( 'src/a.c' )

        expect( list.to_a ).to eq( ['src/a.c'] )
      end
    end

    it 'finds a file with brackets in its name, by a wildcard or by its escaped name' do
      with_files( 'src/a[1].c', 'src/a1.c' ) do
        expect( @file_wrapper.path_list( 'src/*.c' ).to_a ).to eq( ['src/a1.c', 'src/a[1].c'] )
        expect( @file_wrapper.path_list( FilePathUtils.glob( 'src/a[1].c' ) ).to_a ).to eq( ['src/a[1].c'] )
        expect( @file_wrapper.path_list( 'src/a[1].c' ).to_a ).to eq( ['src/a1.c'] )
      end
    end

    it 'lists only what exists, for a pattern without a wildcard too' do
      with_files( 'src/a.c' ) do
        expect( @file_wrapper.path_list( 'none/*.c', 'src/none.c', 'src/a.c', 'src' ).to_a ).to eq( ['src/a.c', 'src'] )
        expect( @file_wrapper.path_list( 'none/*.c' ) ).to be_empty
        expect( @file_wrapper.path_list ).to be_empty
      end
    end

    it 'leaves out no file for its directory or its name' do
      with_files( 'CVS/a.c', 'core', 'src/a.bak', 'src/a.c~' ) do
        expect( @file_wrapper.path_list( '**/*' ).to_a ).to eq( ['CVS', 'CVS/a.c', 'core', 'src', 'src/a.bak', 'src/a.c~'] )
      end
    end

    it 'takes patterns in nested Arrays' do
      with_files( 'a.c', 'b.c', 'c.c' ) do
        expect( @file_wrapper.path_list( ['c.*', ['b.*']], 'a.*' ).to_a ).to eq( ['c.c', 'b.c', 'a.c'] )
      end
    end
  end

  # The temporary copy beside the destination is the longest path replace_file writes
  describe '#replace_file' do
    it 'checks the length of its temporary path, then leaves only the destination' do
      with_tree_root do |dir|
        source = File.join( dir, 'unity.h' )
        destination = File.join( dir, 'out', 'unity.h' )
        File.write( source, "int x;\n" )
        FileUtils.mkdir_p( File.dirname( destination ) )
        checked = []
        allow(@file_wrapper).to receive(:check_path_length) { |path, **| checked << path }

        @file_wrapper.replace_file( source, destination )

        expect( checked.size ).to eq( 1 )
        expect( File.dirname( checked.first ) ).to eq( File.dirname( destination ) )
        expect( checked.first.length ).to be > destination.length
        expect( Dir.children( File.dirname( destination ) ) ).to eq( ['unity.h'] )
      end
    end

    # Windows refuses to rename over a read-only file
    it 'leaves the destination owner-writable, from a read-only source over a read-only destination' do
      with_tree_root do |dir|
        source = File.join( dir, 'unity.h' )
        destination = File.join( dir, 'out', 'unity.h' )
        File.write( source, "new\n" )
        FileUtils.mkdir_p( File.dirname( destination ) )
        File.write( destination, "old\n" )
        File.chmod( 0o444, source )
        File.chmod( 0o444, destination )
        allow(@file_wrapper).to receive(:check_path_length)

        @file_wrapper.replace_file( source, destination )

        expect( File.read( destination ) ).to eq( "new\n" )
        expect( File.stat( destination ).mode & 0o200 ).to eq( 0o200 )
      end
    end

    it 'replaces a destination link without changing the mode of the file it names' do
      with_tree_root do |dir|
        source = File.join( dir, 'unity.h' )
        outside = File.join( dir, 'outside.h' )
        destination = File.join( dir, 'out', 'unity.h' )
        File.write( source, "new\n" )
        File.write( outside, "outside\n" )
        File.chmod( 0o444, outside )
        FileUtils.mkdir_p( File.dirname( destination ) )
        begin
          File.symlink( outside, destination )
        rescue NotImplementedError, SystemCallError => e
          skip "symlinks are unavailable here (#{e.class})"
        end
        allow(@file_wrapper).to receive(:check_path_length)

        @file_wrapper.replace_file( source, destination )

        expect( File.read( destination ) ).to eq( "new\n" )
        expect( File.stat( outside ).mode & 0o777 ).to eq( 0o444 )
      end
    end
  end

  describe '#mkdir_for' do
    it 'makes every directory above a file and returns the filepath' do
      with_tree_root do |dir|
        filepath = File.join( dir, 'artifacts', 'test', 'unit', 'test_foo.log' )

        expect( @file_wrapper.mkdir_for( filepath ) ).to eq( filepath )
        expect( File.directory?( File.dirname( filepath ) ) ).to be true
        expect( File.exist?( filepath ) ).to be false
      end
    end

    it 'tolerates threads making the same directory at once' do
      with_tree_root do |dir|
        filepath = File.join( dir, 'a', 'b', 'c', 'test_foo.log' )

        threads = Array.new( 8 ) { Thread.new { @file_wrapper.mkdir_for( filepath ) } }

        expect { threads.each( &:join ) }.to_not raise_error
        expect( File.directory?( File.dirname( filepath ) ) ).to be true
      end
    end
  end
end
