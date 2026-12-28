# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/installation'

# Installation reads its own files through File, since it depends on nothing else in lib/.
# These examples stand in for the disk with stubs of those calls. A symlinked installation
# on a real disk is in spec/integration/installation_spec.rb.

describe Installation do
  # Each 1.x release shape of lib/version.rb, as published (stamped DEV) or built locally
  VERSION_1_1 = <<~RUBY
    module Ceedling
      module Version
        GEM = '1.1.10'
        TAG = GEM
        puts( TAG ) if (__FILE__ == $0)
      end
    end
  RUBY

  VERSION_1_2 = <<~RUBY
    module Ceedling
      module Version
        BASE = '1.2.0'
        DEV = '.dev'
        GEM = BASE.end_with?( DEV ) ? BASE : "\#{BASE}\#{DEV}"
        TAG = GEM
        puts( TAG ) if (__FILE__ == $0)
      end
    end
  RUBY

  let(:root) { File.expand_path( '/no/such/ceedling' ) }

  # The files and directories an installation holds, in place of the disk. Nothing else
  # exists, so no path resolves through a symlink.
  def on_disk(files = {}, directories: [])
    allow(File).to receive(:exist?) { |path| files.key?( path ) || directories.include?( path ) }
    allow(File).to receive(:directory?) { |path| directories.include?( path ) }
    allow(File).to receive(:read) { |path| files.fetch( path ) { raise Errno::ENOENT, path } }
    allow(File).to receive(:realpath) { |path| raise Errno::ENOENT, path }
  end

  before(:each) do
    on_disk()
  end

  def write_version(root, text)
    on_disk( {File.join( root, 'lib', 'version.rb' ) => text} )
  end

  describe '#version' do
    it 'reads the GEM/TAG format of 1.0 and 1.1' do
      write_version( root, VERSION_1_1 )

      expect(described_class.new( root ).version).to eq( '1.1.10' )
    end

    it 'reads the BASE/DEV format of 1.2 for a local build' do
      write_version( root, VERSION_1_2 )

      expect(described_class.new( root ).version).to eq( '1.2.0.dev' )
    end

    it 'reads a release whose pipeline emptied DEV' do
      write_version( root, VERSION_1_2.sub( "DEV = '.dev'", "DEV = ''" ) )

      expect(described_class.new( root ).version).to eq( '1.2.0' )
    end

    # GH #1365: the loaded constant belongs to whichever installation loaded first
    it 'ignores the Ceedling::Version already loaded and leaves it untouched' do
      write_version( root, VERSION_1_1 )
      stub_const( 'Ceedling::Version::TAG', '9.9.9' )

      expect(described_class.new( root ).version).to eq( '1.1.10' )
      expect(Ceedling::Version::TAG).to eq( '9.9.9' )
    end

    it 'is nil when the installation has no lib/version.rb' do
      expect(described_class.new( root ).version).to be_nil
    end

    it 'is nil when lib/version.rb defines no Ceedling::Version::TAG' do
      write_version( root, "module Other; end\n" )

      expect(described_class.new( root ).version).to be_nil
    end

    it 'is nil when lib/version.rb cannot be evaluated' do
      write_version( root, "module Ceedling\n" )

      expect(described_class.new( root ).version).to be_nil
    end
  end

  describe 'paths' do
    it 'expands its root and derives the launcher and rakefile beneath it' do
      installation = described_class.new( File.join( root, 'x', '..' ) )

      expect(installation.root).to eq( File.expand_path( root ) )
      expect(installation.bin_path).to eq( File.join( File.expand_path( root ), 'bin', 'ceedling' ) )
      expect(installation.rakefile_path).to eq( File.join( File.expand_path( root ), 'lib', 'ceedling', 'rakefile.rb' ) )
    end
  end

  describe '#==' do
    it 'compares as its symlinks resolve' do
      real = File.join( root, 'real' )
      allow(File).to receive(:realpath).with( File.join( root, 'link' ) ).and_return( real )
      allow(File).to receive(:realpath).with( real ).and_return( real )

      expect(described_class.new( File.join( root, 'link' ) )).to eq( described_class.new( real + '/' ) )
    end

    it 'distinguishes different directories' do
      expect(described_class.new( File.join( root, 'a' ) )).not_to eq( described_class.new( File.join( root, 'b' ) ) )
    end

    it 'compares a path that does not exist by its expanded form' do
      expect(described_class.new( '/no/such/ceedling' )).to eq( described_class.new( '/no/such/ceedling/' ) )
      expect(described_class.new( '/no/such/ceedling' )).not_to eq( described_class.new( '/no/such/other' ) )
    end

    it 'ignores case on Windows only' do
      a = described_class.new( '/no/such/Ceedling' )
      b = described_class.new( '/no/such/ceedling' )

      allow(described_class).to receive(:windows?).and_return( true )
      expect(a).to eq( b )

      allow(described_class).to receive(:windows?).and_return( false )
      expect(a).not_to eq( b )
    end

    it 'is never equal to something other than an Installation' do
      expect(described_class.new( '/no/such/ceedling' )).not_to eq( '/no/such/ceedling' )
    end
  end

  # GH #1365: copies vendored by 1.1.0 through 1.2.1 lack the built-in mixins their own launcher validates
  describe '#missing_builtin_mixins?' do
    def write_mixins_rb(root, text, directories: [])
      on_disk( {File.join( root, 'bin', 'mixins.rb' ) => text}, directories: directories )
    end

    BUILTIN = "BUILTIN_MIXIN_LOAD_PATHS = [ File.join( _vendor, UNITY_ROOT_PATH, 'test', 'targets' ) ].freeze\n"

    it 'is true when the launcher validates built-in mixins the installation does not hold' do
      write_mixins_rb( root, BUILTIN )

      expect(described_class.new( root ).missing_builtin_mixins?).to be( true )
    end

    it 'is false when the installation holds its built-in mixins' do
      write_mixins_rb( root, BUILTIN, directories: [File.join( root, 'vendor', 'unity', 'test', 'targets' )] )

      expect(described_class.new( root ).missing_builtin_mixins?).to be( false )
    end

    it 'is false for a launcher with no built-in mixins, as before 1.1.0' do
      write_mixins_rb( root, "BUILTIN_MIXINS = {}\n" )

      expect(described_class.new( root ).missing_builtin_mixins?).to be( false )
    end

    it 'is false for an installation with no bin/mixins.rb' do
      expect(described_class.new( root ).missing_builtin_mixins?).to be( false )
    end
  end

  describe '#name' do
    it 'is the noun and version, or the noun alone when the version cannot be read' do
      expect(described_class.new( root ).name).to eq( 'Ceedling' )

      write_version( root, VERSION_1_1 )
      expect(described_class.new( root ).name).to eq( 'Ceedling 1.1.10' )
      expect(described_class.new( root ).name( 'Ceedling launcher' )).to eq( 'Ceedling launcher 1.1.10' )
    end
  end

  describe '#describe' do
    it 'names the version and root' do
      write_version( root, VERSION_1_1 )

      expect(described_class.new( root ).describe).to eq( "Ceedling 1.1.10 at '#{File.expand_path( root )}/'" )
    end

    it 'leaves out a version it cannot read' do
      expect(described_class.new( root ).describe).to eq( "Ceedling at '#{File.expand_path( root )}/'" )
    end

    it 'takes a different leading noun' do
      expect(described_class.new( root ).describe( 'Ceedling launcher' )).to eq( "Ceedling launcher at '#{File.expand_path( root )}/'" )
    end
  end
end
