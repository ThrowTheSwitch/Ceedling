# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for reading the gemspec, the one Sources input a profile chooses.
#
# The rest of Sources reads Git, headers and license files from a real checkout, which the
# generator's own run in CI exercises. Which gemspec it reads is the part a profile changes,
# so that is the part specified here, against files in a temporary directory.

require 'tmpdir'

require 'yaml'

require_relative '../sources'
require_relative 'golden/fixture'

describe Sbom::Sources do

  def gemspec_file(dir, filename, name)
    File.write( File.join( dir, filename ), <<~RUBY )
      Gem::Specification.new do |s|
        s.name = '#{name}'
        s.version = '1.0.0'
        s.summary = 'fixture'
        s.authors = ['fixture']
        s.files = []
      end
    RUBY
  end

  it 'reads ceedling.gemspec unless told otherwise' do
    Dir.mktmpdir do |dir|
      gemspec_file( dir, 'ceedling.gemspec', 'ceedling' )

      expect( described_class.new( dir ).gemspec.name ).to eq('ceedling')
    end
  end

  it 'reads the gemspec it is given, relative to the root' do
    Dir.mktmpdir do |dir|
      gemspec_file( dir, 'ceedling.gemspec', 'ceedling' )
      gemspec_file( dir, 'example.gemspec', 'example-repack' )

      expect( described_class.new( dir ).gemspec( 'example.gemspec' ).name ).to eq('example-repack')
    end
  end

  describe '#build_record' do
    def record_file(dir, products)
      record = { 'format_revision' => '1', 'products' => products,
                 'build' => { 'inputs' => { 'ceedling_ref' => '', 'plugin_source' => '' }, 'at' => 'T', 'ruby' => '3.3',
                              'lockfile_sha256' => '' } }
      File.write( File.join( dir, 'build_info.yml' ), YAML.dump( record ) )
    end

    it 'gives the products of a record that keeps to its schema' do
      Dir.mktmpdir do |dir|
        record_file( dir, SbomGoldenFixture::BUILD_RECORD.map( &:dup ) )

        expect( described_class.new( dir ).build_record( 'build_info.yml' ).map { |p| p['name'] } )
          .to eq(['Outer Product', 'Ceedling'])
      end
    end

    # The reader alone accepts any record it can show a name from. A document needs every field.
    it 'refuses a record that breaks its schema, naming it' do
      Dir.mktmpdir do |dir|
        record_file( dir, SbomGoldenFixture::BUILD_RECORD.map { |p| p.reject { |key, _| key == 'commit' } } )

        expect { described_class.new( dir ).build_record( 'build_info.yml' ) }
          .to raise_error(described_class::Error, /build record build_info\.yml: .*commit/m)
      end
    end
  end

  it 'refuses a gemspec it cannot load, naming it' do
    Dir.mktmpdir do |dir|
      expect { described_class.new( dir ).gemspec( 'absent.gemspec' ) }
        .to raise_error(described_class::Error, /absent\.gemspec/)
    end
  end

end
