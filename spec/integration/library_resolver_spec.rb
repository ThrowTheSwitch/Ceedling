# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'tmpdir'
require 'fileutils'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/filesystem/file_path_collection_utils'
require 'ceedling/filename_extension'
require 'ceedling/library_resolver'

# LibraryResolver with the real FilePathCollectionUtils, on a real tree: decorated and
# globbed search paths name the directories the tree holds. Its unit spec holds the rest
# with plain search paths and library files in memory.
describe 'LibraryResolver (integration)' do
  around(:each) do |example|
    Dir.mktmpdir do |dir|
      Dir.chdir( dir ) { example.run }
    end
  end

  before(:each) do
    stub_const( 'EXTENSION_LIBRARIES', FilenameExtension.new( ['.a', '.so'] ) )

    file_wrapper = FileWrapper.new( {:loginator => double('loginator').as_null_object, :verbosinator => double('verbosinator').as_null_object} )
    @resolver = LibraryResolver.new( {
      :file_wrapper               => file_wrapper,
      :file_path_collection_utils => FilePathCollectionUtils.new( {:file_wrapper => file_wrapper} )
    } )
  end

  def make(*files)
    files.each { |file| FileUtils.mkdir_p( File.dirname( file ) ); File.write( file, '' ) }
  end

  it 'expands decorated and globbed search paths' do
    make( 'deps/a/liba.a', 'deps/b/libb.a', 'deps/skip/libs.a' )

    expect( @resolver.resolve( entries: ['a', 'b', 's'], search_paths: ['+:deps/**', '-:deps/skip'] ) ).to eq( ['deps/a/liba.a', 'deps/b/libb.a'] )
  end

  # The path handling audit around GH #1370: a library search path is configured like any
  # other, with decorators and globs, and the linker reads neither
  describe '#search_path_arguments' do
    it 'gives the linker the directories a decorated, globbed library path names' do
      FileUtils.mkdir_p( ['vendor/a', 'vendor/skip'] )
      stub_const( 'PATHS_LIBRARIES', ['+:vendor/**', '-:vendor/skip'] )
      stub_const( 'LIBRARIES_PATH_FLAG', '-L${1}' )

      expect( @resolver.search_path_arguments ).to eq( ['-Lvendor', '-Lvendor/a'] )
    end
  end
end
