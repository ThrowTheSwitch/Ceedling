# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'tmpdir'
require 'fileutils'

# versionator.rb's bare `require 'exceptions'`/`require 'constants'` statements only
# resolve when lib/ceedling/ is directly on the load path -- true in the real
# bin/ceedling bootstrap but not in this spec harness's load path setup.
here = File.dirname(__FILE__)
$: << File.join(here, '../../../lib/ceedling')
$: << File.join(here, '../../../lib')

require 'versionator'

describe Versionator do
  # Builds a throwaway vendor/ tree with just enough of each dependency's version
  # header for Versionator to parse -- the real files live in vendor/<project>/,
  # but Versionator only cares about the three VERSION_* macro lines.
  def write_version_header(vendor_path, project, relative_path, major:, minor:, build:)
    header_dir, name = File.split( relative_path )
    dir = File.join( vendor_path, project, header_dir )
    FileUtils.mkdir_p( dir )
    macro_prefix = project.upcase.sub('C_EXCEPTION', 'CEXCEPTION')
    File.write( File.join( dir, name ), <<~HEADER )
      #define #{macro_prefix}_VERSION_MAJOR #{major}
      #define #{macro_prefix}_VERSION_MINOR #{minor}
      #define #{macro_prefix}_VERSION_BUILD #{build}
    HEADER
  end

  # Each fixture root is its own installation with its own lib/version.rb
  def write_version(root, base)
    FileUtils.mkdir_p( File.join( root, 'lib' ) )
    File.write( File.join( root, 'lib', 'version.rb' ), <<~RUBY )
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

  describe 'Ceedling tag and build string' do
    # GH #1365: the tag once came from whichever installation's constant loaded first
    it 'sets the Ceedling tag from the installation\'s own lib/version.rb' do
      Dir.mktmpdir do |root|
        write_version( root, '1.2.0' )
        stub_const( 'Ceedling::Version::TAG', '9.9.9' )

        versionator = described_class.new( root )

        expect(versionator.ceedling_tag).to eq( '1.2.0' )
      end
    end

    it 'raises a CeedlingException naming the file when the installation has no version' do
      Dir.mktmpdir do |root|
        expect {
          described_class.new( root )
        }.to raise_error( CeedlingException, /#{Regexp.escape( File.join( File.expand_path( root ), 'lib', 'version.rb' ) )}/ )
      end
    end

    it 'builds without a commit SHA suffix when no SHA file is present' do
      Dir.mktmpdir do |root|
        write_version( root, '1.2.0' )

        versionator = described_class.new( root )

        expect(versionator.ceedling_build).to eq( '1.2.0' )
      end
    end

    it 'appends the commit SHA to the build string when the SHA file is present' do
      Dir.mktmpdir do |root|
        write_version( root, '1.2.0' )
        File.write( File.join( root, GIT_COMMIT_SHA_FILENAME ), "abc1234\n" )

        versionator = described_class.new( root )

        expect(versionator.ceedling_build).to eq( '1.2.0-abc1234' )
      end
    end
  end

  describe 'products' do
    def write_record(root, revision: '1')
      File.write( File.join( root, BuildInfo::FILENAME ), <<~YAML )
        format_revision: "#{revision}"
        products:
          - { name: "Outer", version: "2.0.0", commit: "0123456789abcdef", license: { id: "", summary: "Commercial license" } }
          - { name: "Ceedling", version: "1.2.0", commit: "fedcba9876543210", license: { id: "MIT", summary: "MIT License" } }
      YAML
    end

    around(:each) do |example|
      Dir.mktmpdir do |root|
        @root = root
        write_version( root, '2.0.0' )
        File.write( File.join( root, GIT_COMMIT_SHA_FILENAME ), "abc1234\n" )
        example.run
      end
    end

    it 'is Ceedling alone, at its build string, with no build record' do
      versionator = described_class.new( @root )

      expect(versionator.products).to eq( [['Ceedling', '2.0.0-abc1234']] )
      expect(versionator.product_name).to eq( 'Ceedling' )
      expect(versionator.ceedling_version).to eq( '2.0.0' )
      expect(versionator.build_info_problem).to be_nil
      expect(versionator.build_record?).to be( false )
    end

    it 'comes from the build record, installed product first' do
      write_record( @root )

      versionator = described_class.new( @root )

      expect(versionator.products).to eq( [['Outer', '2.0.0-01234567'], ['Ceedling', '1.2.0-fedcba98']] )
      expect(versionator.licenses).to eq( [['Outer', 'Commercial license'], ['Ceedling', 'MIT License']] )
      expect(versionator.product_name).to eq( 'Outer' )
      expect(versionator.ceedling_build).to eq( '2.0.0-abc1234' )
      expect(versionator.build_record?).to be( true )
    end

    # A product that packages Ceedling stamps its own version into lib/version.rb
    it 'takes Ceedling\'s own version from the record\'s last product' do
      write_record( @root )

      versionator = described_class.new( @root )

      expect(versionator.ceedling_tag).to eq( '2.0.0' )
      expect(versionator.ceedling_version).to eq( '1.2.0' )
    end

    it 'falls back to the tag for a Ceedling version that is not one line of text' do
      File.write( File.join( @root, BuildInfo::FILENAME ), <<~YAML )
        format_revision: "1"
        products:
          - { name: "Outer", version: "2.0.0" }
          - { name: "Ceedling", version: "1.2.0\\e[2J" }
      YAML

      expect(described_class.new( @root ).ceedling_version).to eq( '2.0.0' )
    end

    it 'falls back to Ceedling alone, with a reason, for a record it cannot read' do
      write_record( @root, revision: '2' )

      versionator = described_class.new( @root )

      expect(versionator.products).to eq( [['Ceedling', '2.0.0-abc1234']] )
      expect(versionator.licenses).to be_empty
      expect(versionator.ceedling_version).to eq( '2.0.0' )
      expect(versionator.build_info_problem).to include( File.join( @root, BuildInfo::FILENAME ), "revision '2'" )
      expect(versionator.build_record?).to be( false )
    end
  end

  describe 'framework version gathering' do
    it 'skips framework tags entirely when no vendor path is given' do
      Dir.mktmpdir do |root|
        write_version( root, '1.2.0' )
        versionator = described_class.new( root )

        expect(versionator.unity_tag).to be_nil
        expect(versionator.cmock_tag).to be_nil
        expect(versionator.cexception_tag).to be_nil
      end
    end

    it 'parses version tags out of each vendored framework header' do
      Dir.mktmpdir do |root|
        write_version( root, '1.2.0' )
        Dir.mktmpdir do |vendor|
          write_version_header( vendor, 'unity', File.join('src', 'unity.h'), major: 2, minor: 7, build: 1 )
          write_version_header( vendor, 'cmock', File.join('src', 'cmock.h'), major: 2, minor: 7, build: 0 )
          write_version_header( vendor, 'c_exception', File.join('lib', 'CException.h'), major: 1, minor: 3, build: 4 )

          versionator = described_class.new( root, vendor )

          expect(versionator.unity_tag).to eq('2.7.1')
          expect(versionator.cmock_tag).to eq('2.7.0')
          expect(versionator.cexception_tag).to eq('1.3.4')
        end
      end
    end

    it 'raises a CeedlingException when a framework header cannot be read' do
      Dir.mktmpdir do |root|
        write_version( root, '1.2.0' )
        Dir.mktmpdir do |vendor|
          # No headers written -- vendor is empty, so every read fails.
          expect {
            described_class.new( root, vendor )
          }.to raise_error( CeedlingException, /Could not collect version information/ )
        end
      end
    end
  end
end
