# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'

# versionator.rb's bare `require 'exceptions'`/`require 'constants'` statements only
# resolve when lib/ceedling/ is directly on the load path -- true in the real
# bin/ceedling bootstrap but not in this spec harness's load path setup.
here = File.dirname(__FILE__)
$: << File.join(here, '../../../lib/ceedling')
$: << File.join(here, '../../../lib')

require 'versionator'

describe Versionator do
  # An installation on no disk. Its lib/version.rb is Installation's to read, and its build
  # record BuildInfo's, so both are stood in for; the commit SHA file and the vendored
  # framework headers Versionator reads itself, through File, which is stubbed.
  let(:root) { File.expand_path( '/ceedling' ) }
  let(:vendor) { File.join( root, 'vendor' ) }

  def sha_filepath
    return File.join( root, GIT_COMMIT_SHA_FILENAME )
  end

  before(:each) do
    stub_version( '1.2.0' )
    stub_sha( nil )
    allow(BuildInfo).to receive(:find).with( root ).and_return( nil )
  end

  # The tag the installation's lib/version.rb gives, or nil for none it can read
  def stub_version(tag)
    allow(Installation).to receive(:new).with( root ).and_return( instance_double( Installation, version: tag, root: root ) )
  end

  def stub_sha(content)
    allow(File).to receive(:exist?).with( sha_filepath ).and_return( !content.nil? )
    allow(File).to receive(:read).with( sha_filepath ).and_return( content ) unless content.nil?
  end

  # Just enough of each dependency's version header for Versionator to parse -- the real
  # files live in vendor/<project>/, but Versionator only cares about the three VERSION_*
  # macro lines
  def stub_version_header(project, relative_path, major:, minor:, build:)
    macro_prefix = project.upcase.sub('C_EXCEPTION', 'CEXCEPTION')
    allow(File).to receive(:readlines).with( File.join( vendor, project, relative_path ) ).and_return( [
      "#define #{macro_prefix}_VERSION_MAJOR #{major}\n",
      "#define #{macro_prefix}_VERSION_MINOR #{minor}\n",
      "#define #{macro_prefix}_VERSION_BUILD #{build}\n"
    ] )
  end

  describe 'Ceedling tag and build string' do
    it 'raises a CeedlingException naming the file when the installation has no version' do
      stub_version( nil )

      expect {
        described_class.new( root )
      }.to raise_error( CeedlingException, /#{Regexp.escape( File.join( root, 'lib', 'version.rb' ) )}/ )
    end

    it 'builds without a commit SHA suffix when no SHA file is present' do
      versionator = described_class.new( root )

      expect(versionator.ceedling_build).to eq( '1.2.0' )
    end

    it 'appends the commit SHA to the build string when the SHA file is present' do
      stub_sha( "abc1234\n" )

      versionator = described_class.new( root )

      expect(versionator.ceedling_build).to eq( '1.2.0-abc1234' )
    end
  end

  describe 'products' do
    def record(revision: '1')
      return BuildInfo.new( BuildInfo.parse( <<~YAML ) )
        format_revision: "#{revision}"
        products:
          - { name: "Outer", version: "2.0.0", commit: "0123456789abcdef", license: { id: "", summary: "Commercial license" } }
          - { name: "Ceedling", version: "1.2.0", commit: "fedcba9876543210", license: { id: "MIT", summary: "MIT License" } }
      YAML
    end

    def stub_record(&block)
      allow(BuildInfo).to receive(:find).with( root, &block )
    end

    before(:each) do
      stub_version( '2.0.0' )
      stub_sha( "abc1234\n" )
    end

    it 'is Ceedling alone, at its build string, with no build record' do
      versionator = described_class.new( root )

      expect(versionator.products).to eq( [['Ceedling', '2.0.0-abc1234']] )
      expect(versionator.product_name).to eq( 'Ceedling' )
      expect(versionator.ceedling_version).to eq( '2.0.0' )
      expect(versionator.build_info_problem).to be_nil
      expect(versionator.build_record?).to be( false )
    end

    it 'comes from the build record, installed product first' do
      stub_record { record }

      versionator = described_class.new( root )

      expect(versionator.products).to eq( [['Outer', '2.0.0-01234567'], ['Ceedling', '1.2.0-fedcba98']] )
      expect(versionator.licenses).to eq( [['Outer', 'Commercial license'], ['Ceedling', 'MIT License']] )
      expect(versionator.product_name).to eq( 'Outer' )
      expect(versionator.ceedling_build).to eq( '2.0.0-abc1234' )
      expect(versionator.build_record?).to be( true )
    end

    # A product that packages Ceedling stamps its own version into lib/version.rb
    it 'takes Ceedling\'s own version from the record\'s last product' do
      stub_record { record }

      versionator = described_class.new( root )

      expect(versionator.ceedling_tag).to eq( '2.0.0' )
      expect(versionator.ceedling_version).to eq( '1.2.0' )
    end

    it 'falls back to the tag for a Ceedling version that is not one line of text' do
      stub_record { BuildInfo.new( BuildInfo.parse( <<~YAML ) ) }
        format_revision: "1"
        products:
          - { name: "Outer", version: "2.0.0" }
          - { name: "Ceedling", version: "1.2.0\\e[2J" }
      YAML

      expect(described_class.new( root ).ceedling_version).to eq( '2.0.0' )
    end

    it 'falls back to Ceedling alone, with a reason, for a record it cannot read' do
      stub_record { record( revision: '2' ) }

      versionator = described_class.new( root )

      expect(versionator.products).to eq( [['Ceedling', '2.0.0-abc1234']] )
      expect(versionator.licenses).to be_empty
      expect(versionator.ceedling_version).to eq( '2.0.0' )
      expect(versionator.build_info_problem).to include( File.join( root, BuildInfo::FILENAME ), "revision '2'" )
      expect(versionator.build_record?).to be( false )
    end
  end

  describe 'framework version gathering' do
    it 'skips framework tags entirely when no vendor path is given' do
      versionator = described_class.new( root )

      expect(versionator.unity_tag).to be_nil
      expect(versionator.cmock_tag).to be_nil
      expect(versionator.cexception_tag).to be_nil
    end

    it 'parses version tags out of each vendored framework header' do
      stub_version_header( 'unity', File.join('src', 'unity.h'), major: 2, minor: 7, build: 1 )
      stub_version_header( 'cmock', File.join('src', 'cmock.h'), major: 2, minor: 7, build: 0 )
      stub_version_header( 'c_exception', File.join('lib', 'CException.h'), major: 1, minor: 3, build: 4 )

      versionator = described_class.new( root, vendor )

      expect(versionator.unity_tag).to eq('2.7.1')
      expect(versionator.cmock_tag).to eq('2.7.0')
      expect(versionator.cexception_tag).to eq('1.3.4')
    end

    it 'raises a CeedlingException when a framework header cannot be read' do
      # No headers -- every read fails, as for an empty vendor/
      allow(File).to receive(:readlines) { |path| raise Errno::ENOENT, path }

      expect {
        described_class.new( root, vendor )
      }.to raise_error( CeedlingException, /Could not collect version information/ )
    end
  end
end
