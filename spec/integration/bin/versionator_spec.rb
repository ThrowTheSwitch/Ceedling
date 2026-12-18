# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Versionator reads an installation's version through Installation, its build record
# through BuildInfo, and its commit SHA file and framework headers itself. Its unit spec
# stands in for each; these read a real installation tree on disk.

require 'spec_helper'
require 'file_tree_helper'

# versionator.rb's bare requires resolve only with lib/ceedling/ on the load path, as in
# bin/ceedling's own bootstrap
here = File.dirname( __FILE__ )
$LOAD_PATH << File.join( here, '../../../lib/ceedling' )
$LOAD_PATH << File.join( here, '../../../lib' )

require 'versionator'

describe 'Versionator reading an installation (integration)' do
  include FileTreeHelper

  around(:each) do |example|
    with_tree_root do |root|
      @root = root
      example.run
    end
  end

  def write_version(base)
    write( File.join( @root, 'lib', 'version.rb' ), <<~RUBY )
      module Ceedling
        module Version
          BASE = '#{base}'
          DEV = ''
          GEM = BASE
          TAG = GEM
        end
      end
    RUBY
  end

  def write_version_header(relative_path, prefix, major:, minor:, build:)
    write( File.join( @root, 'vendor', relative_path ), <<~HEADER )
      #define #{prefix}_VERSION_MAJOR #{major}
      #define #{prefix}_VERSION_MINOR #{minor}
      #define #{prefix}_VERSION_BUILD #{build}
    HEADER
  end

  # GH #1365: the tag once came from whichever installation's constant loaded first
  it 'sets the Ceedling tag from the installation\'s own lib/version.rb' do
    write_version( '1.2.0' )
    stub_const( 'Ceedling::Version::TAG', '9.9.9' )

    versionator = Versionator.new( @root )

    expect(versionator.ceedling_tag).to eq( '1.2.0' )
  end

  it 'reports a release from its version, commit SHA, build record and framework headers' do
    write_version( '2.0.0' )
    write( File.join( @root, GIT_COMMIT_SHA_FILENAME ), "abc1234\n" )
    write( File.join( @root, BuildInfo::FILENAME ), <<~YAML )
      format_revision: "1"
      products:
        - { name: "Outer", version: "2.0.0", commit: "0123456789abcdef", license: { id: "", summary: "Commercial license" } }
        - { name: "Ceedling", version: "1.2.0", commit: "fedcba9876543210", license: { id: "MIT", summary: "MIT License" } }
    YAML
    write_version_header( File.join( 'unity', 'src', 'unity.h' ), 'UNITY', major: 2, minor: 7, build: 1 )
    write_version_header( File.join( 'cmock', 'src', 'cmock.h' ), 'CMOCK', major: 2, minor: 7, build: 0 )
    write_version_header( File.join( 'c_exception', 'lib', 'CException.h' ), 'CEXCEPTION', major: 1, minor: 3, build: 4 )

    versionator = Versionator.new( @root, File.join( @root, 'vendor' ) )

    expect(versionator.ceedling_build).to eq( '2.0.0-abc1234' )
    expect(versionator.products).to eq( [['Outer', '2.0.0-01234567'], ['Ceedling', '1.2.0-fedcba98']] )
    expect(versionator.licenses).to eq( [['Outer', 'Commercial license'], ['Ceedling', 'MIT License']] )
    expect(versionator.ceedling_version).to eq( '1.2.0' )
    expect([versionator.unity_tag, versionator.cmock_tag, versionator.cexception_tag]).to eq( ['2.7.1', '2.7.0', '1.3.4'] )
  end

  it 'falls back to Ceedling alone, with a reason, for a record on disk it cannot read' do
    write_version( '2.0.0' )
    write( File.join( @root, BuildInfo::FILENAME ), "products: [\n" )

    versionator = Versionator.new( @root )

    expect(versionator.products).to eq( [['Ceedling', '2.0.0']] )
    expect(versionator.build_info_problem).to include( File.join( @root, BuildInfo::FILENAME ), 'could not be read' )
  end

  it 'raises naming the file for an installation with no lib/version.rb, or no framework headers' do
    expect { Versionator.new( @root ) }.to raise_error( CeedlingException, /#{Regexp.escape( File.join( @root, 'lib', 'version.rb' ) )}/ )

    write_version( '1.2.0' )
    expect { Versionator.new( @root, File.join( @root, 'vendor' ) ) }.to raise_error( CeedlingException, /Could not collect version information/ )
  end
end
