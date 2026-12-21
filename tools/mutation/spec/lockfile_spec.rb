# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for seeding mutant's lockfile from Ceedling's own before `rake mutation:setup`
# installs. They live under tools/ for the reason run_command_spec.rb gives, and write
# lockfiles in a temporary directory.

require 'tmpdir'
require 'fileutils'
require_relative '../lockfile'

describe MutationLockfile do

  around(:each) do |example|
    Dir.mktmpdir do |dir|
      @main     = File.join( dir, 'Gemfile.lock' )
      @mutation = File.join( dir, 'tools', 'mutation', 'Gemfile.lock' )
      FileUtils.mkdir_p( File.dirname( @mutation ) )
      example.run
    end
  end

  def write(path, text, mtime)
    File.write( path, text )
    File.utime( mtime, mtime, path )
  end

  it "copies Ceedling's lockfile when mutant's has none" do
    write( @main, "BUNDLED WITH\n   2.5.23\n", Time.now )

    expect( MutationLockfile.seed( main: @main, mutation: @mutation ) ).to be( true )
    expect( File.read( @mutation ) ).to eq( "BUNDLED WITH\n   2.5.23\n" )
  end

  it "replaces mutant's lockfile when Ceedling's is newer" do
    write( @mutation, "old\n", Time.now - 60 )
    write( @main, "new\n", Time.now )

    expect( MutationLockfile.seed( main: @main, mutation: @mutation ) ).to be( true )
    expect( File.read( @mutation ) ).to eq( "new\n" )
  end

  # Bundler has since added mutant's own gems to it
  it "keeps mutant's lockfile when it is as new as Ceedling's or newer" do
    write( @main, "main\n", Time.now - 60 )
    write( @mutation, "main plus mutant\n", Time.now )

    expect( MutationLockfile.seed( main: @main, mutation: @mutation ) ).to be( false )
    expect( File.read( @mutation ) ).to eq( "main plus mutant\n" )
  end

  it "keeps mutant's lockfile when both were written at the same moment" do
    moment = Time.now - 30
    write( @main, "main\n", moment )
    write( @mutation, "main plus mutant\n", moment )

    expect( MutationLockfile.seed( main: @main, mutation: @mutation ) ).to be( false )
    expect( File.read( @mutation ) ).to eq( "main plus mutant\n" )
  end

  it "does nothing when Ceedling has no lockfile" do
    expect( MutationLockfile.seed( main: @main, mutation: @mutation ) ).to be( false )
    expect( File.exist?( @mutation ) ).to be( false )
  end
end
