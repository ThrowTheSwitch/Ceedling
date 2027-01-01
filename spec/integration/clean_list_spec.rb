# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# What the list finds on a real disk, and what goes when its files are deleted. Its own
# logic is covered in spec/units/rake_app/clean_list_spec.rb.

require 'spec_helper'
require 'file_tree_helper'
require 'pathname'
require 'ceedling/rake_app/clean_list'
require 'ceedling/filesystem/file_wrapper'

describe 'CleanList on disk (integration)' do
  include FileTreeHelper

  # Metadata for an example that makes a filename Windows has no way to hold
  NOT_ON_WINDOWS = { skip: Gem.win_platform? && 'Windows allows no `*`, and no byte that is not UTF-8, in a filename' }.freeze

  around(:each) do |example|
    with_tree_root { |dir| Dir.chdir( dir ) { example.run } }
  end

  before(:each) do
    file_wrapper = FileWrapper.new( { loginator: double( 'loginator' ).as_null_object, verbosinator: double( 'verbosinator' ).as_null_object } )
    @list = CleanList.new( file_wrapper )
  end

  def write_all(*paths)
    paths.each { |path| write( path ) }
  end

  it 'finds a file made after its pattern was added, and after the list was read' do
    @list.include( 'gen/*.tmp' )
    expect(@list.to_a).to eq( [] )

    write_all( 'gen/b.tmp', 'gen/a.tmp' )
    expect(@list.to_a).to eq( %w[gen/a.tmp gen/b.tmp] )
  end

  it 'gives no file that was removed between two walks' do
    write_all( 'gen/a.tmp', 'gen/b.tmp' )
    @list.include( 'gen/*.tmp' )
    expect(@list.to_a).to eq( %w[gen/a.tmp gen/b.tmp] )

    FileUtils.rm( 'gen/a.tmp' )
    expect(@list.to_a).to eq( %w[gen/b.tmp] )
  end

  it 'leaves out no backup, version control record or core for its name' do
    names = %w[gen/CVS gen/CVS/Entries gen/a.c.bak gen/a.c~ gen/core gen/sub gen/sub/core gen/sub/core/a.o]
    write_all( 'gen/CVS/Entries', 'gen/a.c.bak', 'gen/a.c~', 'gen/core', 'gen/sub/core/a.o' )

    expect(@list.include( 'gen/**/*' ).to_a).to eq( names )
  end

  it 'finds a dotfile only through a pattern that writes the dot' do
    write_all( 'gen/.a.cache', 'gen/b.cache' )

    expect(@list.dup.include( 'gen/*' ).to_a).to eq( %w[gen/b.cache] )
    expect(@list.include( 'gen/.*.cache' ).to_a).to eq( %w[gen/.a.cache] )
  end

  it 'removes the file that `<<` names with a bracket, and not the one its name would match' do
    write_all( 'gen/[x].tmp', 'gen/x.tmp' )
    @list << 'gen/[x].tmp'

    @list.each { |path| FileUtils.rm( path ) }
    expect(tree_of( 'gen' )).to eq( %w[x.tmp] )
  end

  it 'removes the file that `<<` names with a `*`, and not those its name would match', **NOT_ON_WINDOWS do
    write_all( 'gen/*.tmp', 'gen/x.tmp' )
    @list << 'gen/*.tmp'

    @list.each { |path| FileUtils.rm( path ) }
    expect(tree_of( 'gen' )).to eq( %w[x.tmp] )
  end

  it 'removes a file whose name is not UTF-8, and matches it against a Regexp', **NOT_ON_WINDOWS do
    begin
      write_all( "gen/\xFF.tmp", "gen/\xFF.log" )
    rescue SystemCallError => e
      skip "this filesystem holds no name that is not UTF-8 (#{e.class})"
    end

    @list.include( 'gen/*' ).exclude( /\.log\z/ ).each { |path| FileUtils.rm( path ) }
    expect(Dir.children( 'gen' ).map( &:b )).to eq( ["\xFF.log".b] )
  end

  # Deleting `gen/sub` takes `gen/sub/b.tmp` with it, and that path is still given
  it 'gives every path it found while the files are deleted under it' do
    write_all( 'gen/a.tmp', 'gen/sub/b.tmp', 'gen/z.tmp' )
    walked = []
    @list.include( 'gen/**/*', 'gen/*.tmp' ).each do |path|
      walked << path
      FileUtils.rm_rf( path )
    end

    expect(walked).to eq( %w[gen/a.tmp gen/sub gen/sub/b.tmp gen/z.tmp] )
    expect(tree_of( 'gen' )).to eq( [] )
  end

  it 'takes an open File and a Pathname to add and to exclude' do
    write_all( 'gen/a.tmp', 'gen/b.tmp', 'gen/c.log' )

    File.open( 'gen/a.tmp' ) do |file|
      expect(@list.dup.include( file, Pathname.new( 'gen/*.log' ) ).to_a).to eq( %w[gen/a.tmp gen/c.log] )
      expect((@list.dup << file << Pathname.new( 'gen/c.log' )).to_a).to eq( %w[gen/a.tmp gen/c.log] )
      expect(@list.include( 'gen/*' ).exclude( file, Pathname.new( 'gen/c.log' ) ).to_a).to eq( %w[gen/b.tmp] )
    end
  end

  it 'is taken whole by FileUtils, as an Array is' do
    write_all( 'gen/a.tmp', 'gen/keep.tmp', 'gen/sub/b.tmp' )
    FileUtils.rm_rf( @list.include( 'gen/*' ).exclude( 'gen/keep*' ) )

    expect(tree_of( 'gen' )).to eq( %w[keep.tmp] )
  end
end
