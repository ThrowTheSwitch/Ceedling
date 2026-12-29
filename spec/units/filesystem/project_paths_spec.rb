# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/project_paths'
require 'ceedling/filesystem/working_dir'

# GH #1370 and the path handling audit around it: one place spelled many ways compared
# as text, so `..` "contained" paths above it and build files escaped the build directory.
# The working directory is stubbed, so nothing here reads the disk. `.canonical`, which
# does, is in spec/integration/filesystem/project_paths_spec.rb.
describe ProjectPaths do
  WINDOWS_ONLY = { if: Gem.win_platform? }.freeze
  POSIX_ONLY   = { unless: Gem.win_platform? }.freeze

  # WorkingDir remembers what it reads, so it forgets the stubbed directory on either side
  before(:each) do
    @ws = File.expand_path( '/ws' ).sub( /\A[a-z](?=:)/ ) { |drive| drive.upcase }
    app = File.join( @ws, 'app' )
    allow(Dir).to receive(:pwd).and_return( app )
    allow(File).to receive(:realpath).with( app ).and_return( app )
    WorkingDir.forget
  end

  after(:each) do
    WorkingDir.forget
  end

  describe '.standardize' do
    it 'writes a path with forward slashes and no trailing separator' do
      expect(ProjectPaths.standardize( " src\\drv\\ " )).to eq( 'src/drv' )
    end

    it 'reads `~` as the home directory, after any decorator' do
      expect(ProjectPaths.standardize( '~/inc' )).to eq( File.join( Dir.home, 'inc' ) )
      expect(ProjectPaths.standardize( '-:~/inc' )).to eq( "-:#{File.join( Dir.home, 'inc' )}" )
    end

    it 'leaves `~user` as written' do
      expect(ProjectPaths.standardize( '~someone/inc' )).to eq( '~someone/inc' )
    end

    it 'keeps a filesystem root' do
      expect(ProjectPaths.standardize( '/' )).to eq( '/' )
    end

    it 'reads `~` after a decorator and a space, and drops every trailing separator' do
      expect(ProjectPaths.standardize( '+: ~/inc' )).to eq( "+:#{File.join( Dir.home, 'inc' )}" )
      expect(ProjectPaths.standardize( 'src//' )).to eq( 'src' )
    end
  end

  describe '.absolute' do
    # Spelled as the full computation spells it, whatever the shortcut for a clean path
    it 'spells a rooted path with a trailing separator or surrounding space without either' do
      expect(ProjectPaths.absolute( '/a/' )).to eq( '/a' ) unless Gem.win_platform?
      expect(ProjectPaths.absolute( " #{@ws}/x " )).to eq( "#{@ws}/x" )
    end

    it 'reads `~user` as a directory of that name, never the user\'s home' do
      expect(ProjectPaths.absolute( '~nosuchuser/inc' )).to eq( File.join( @ws, 'app', '~nosuchuser/inc' ) )
    end

    it 'reads a doubled leading separator as the filesystem root', **POSIX_ONLY do
      expect(ProjectPaths.absolute( '//usr/include' )).to eq( '/usr/include' )
    end

    it 'keeps a UNC path\'s `..` below its share', **WINDOWS_ONLY do
      expect(ProjectPaths.absolute( '//srv/sh/a/../../../x' )).to eq( '//srv/sh/x' )
    end
  end

  # A build asks for the working directory tens of thousands of times, and asking the
  # operating system costs tens of microseconds on macOS
  describe '.working_dir' do
    it 'reads the working directory once, however often it is asked' do
      ProjectPaths.working_dir
      expect(Dir).not_to receive(:pwd)

      3.times { expect(ProjectPaths.working_dir).to eq( File.join( @ws, 'app' ) ) }
    end

    it 'answers a remembered path without reading the working directory' do
      ProjectPaths.absolute( 'src/drv' )
      expect(Dir).not_to receive(:pwd)

      expect(ProjectPaths.absolute( 'src/drv' )).to eq( File.join( @ws, 'app/src/drv' ) )
    end
  end
end
