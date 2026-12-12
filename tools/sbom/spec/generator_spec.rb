# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for the layer that wires collection, assembly, and rendering together.
#
# Sources is the only collaborator touching a filesystem, and it is replaced here by the
# fixed stand-in the golden documents use, so these specs read nothing. The license list
# is the fixture's too, so the curated list can change without touching them. What they
# cover is the wiring itself: the profile reaching each stage, the categories splitting
# the lockfile, and the license guard being reached before a document is assembled.
#
# The guard matters most. It lives in a single call that nothing else would notice the
# absence of -- the documents would still generate, still validate, and still be wrong
# about a license.

require 'json'
require 'tmpdir'

require_relative '../generator'
require_relative 'golden/fixture'

describe Sbom::Generator do

  # The fixture with any one input replaced, and a record of the gemspec path asked for
  class GeneratorSpecSources < SbomGoldenFixture::Sources
    attr_reader :gemspec_asked, :record_asked

    # gemspec: stands in for every gemspec, and profile_gemspec: for any but Ceedling's
    def initialize(gemspec: nil, profile_gemspec: nil, lockfile: nil, license_text: nil, record: nil)
      super()
      @gemspec = gemspec
      @profile_gemspec = profile_gemspec
      @lockfile = lockfile
      @license_text = license_text
      @record = record
    end

    def build_record(relative)
      @record_asked = relative
      @record || super
    end

    def gemspec(relative = 'ceedling.gemspec')
      @gemspec_asked = relative
      (relative == 'ceedling.gemspec' ? nil : @profile_gemspec) || @gemspec || super
    end

    def lockfile_content = @lockfile || super

    def license_text(directory)
      @license_text ? @license_text.call( directory ) : super
    end
  end

  FIXTURE_LICENSES = SbomGoldenFixture::LICENSES

  def generator(profile: {}, sources: GeneratorSpecSources.new, license_list: FIXTURE_LICENSES)
    described_class.new( '/nowhere', profile: Sbom::Profile.new( profile ), sources: sources,
                                     license_list: license_list )
  end

  def gems(document)
    document.all_components.select { |c| c.kind == 'gem' }
  end

  describe '#document with no profile' do
    subject(:document) { generator.document }

    it 'describes Ceedling at the version the gemspec reports' do
      expect( document.root.purl ).to eq('pkg:gem/ceedling@1.2.0')
    end

    it 'reads ceedling.gemspec' do
      sources = GeneratorSpecSources.new
      generator( sources: sources ).document

      expect( sources.gemspec_asked ).to eq('ceedling.gemspec')
    end

    it 'resolves the runtime closure from the gemspec roots, transitives included' do
      expect( gems( document ).map( &:name ) ).to match_array(FIXTURE_LICENSES['runtime'].keys)
    end

    it 'includes no self-test gem' do
      expect( gems( document ).map( &:category ).uniq ).to eq(['runtime'])
    end

    it 'attaches curated licenses to gems, which carry none in the lockfile' do
      benchmark = gems( document ).find { |c| c.name == 'benchmark' }

      expect( benchmark.license ).to eq('Ruby OR BSD-2-Clause')
    end

    it 'names the development gems it leaves out, self-test gems among them' do
      expect( document.properties['ceedling:excluded-development-dependencies'] )
        .to include('rspec', 'simplecov')
    end
  end

  describe '#document with a profile' do
    let(:profile) { { 'name' => 'example-repack', 'gemspec' => 'example.gemspec', 'categories' => %w[runtime selftest] } }

    it 'reads the gemspec the profile names' do
      sources = GeneratorSpecSources.new
      generator( profile: profile, sources: sources ).document

      expect( sources.gemspec_asked ).to eq('example.gemspec')
    end

    it 'describes the gem under the name the profile gives' do
      expect( generator( profile: profile ).document.root.purl ).to eq('pkg:gem/example-repack@1.2.0')
    end

    it 'adds the self-test closure, transitives included, each marked' do
      selftest = gems( generator( profile: profile ).document ).select { |c| c.category == 'selftest' }

      expect( selftest.map( &:name ) ).to match_array(FIXTURE_LICENSES['selftest'].keys)
    end

    it 'keeps the constraint each self-test root declares' do
      rspec = gems( generator( profile: profile ).document ).find { |c| c.name == 'rspec' }

      expect( rspec.declared ).to eq('~> 3.8')
    end

    it 'leaves only what neither category reaches excluded' do
      excluded = generator( profile: profile ).document.properties['ceedling:excluded-development-dependencies']

      expect( excluded ).to end_with('Excluded: simplecov.')
    end

    it 'applies the statements the profile gives' do
      document = generator( profile: profile.merge( 'properties' => { 'ceedling:scope' => 'Repacked.' } ) ).document

      expect( document.properties['ceedling:scope'] ).to eq('Repacked.')
    end
  end

  describe 'splitting the lockfile into categories' do
    # rspec reaches rake, which is also a runtime root
    let(:sources) do
      GeneratorSpecSources.new(
        gemspec: Gem::Specification.new do |s|
          s.name = 'ceedling'
          s.version = '1.0.0'
          s.add_dependency 'rake'
          s.add_development_dependency 'rspec'
        end,
        lockfile: <<~LOCK
          GEM
            remote: http://rubygems.org/
            specs:
              rake (13.2.1)
              rspec (3.13.2)
                rake (>= 0)

          PLATFORMS
            ruby

          DEPENDENCIES
            rake
            rspec
        LOCK
      )
    end

    let(:list) do
      {
        'runtime' => { 'rake' => { license: 'MIT', verified_for: '13.2.1', source: 'x' } },
        'selftest' => { 'rspec' => { license: 'MIT', verified_for: '3.13.2', source: 'x' } }
      }
    end

    it 'counts a gem both categories reach as runtime, once' do
      document = generator( profile: { 'categories' => %w[runtime selftest] }, sources: sources,
                            license_list: list ).document

      expect( gems( document ).to_h { |c| [c.name, c.category] } ).to eq({ 'rake' => 'runtime', 'rspec' => 'selftest' })
    end
  end

  describe 'refusing to describe a gem it cannot describe accurately' do
    # The guard's whole purpose. Without this call the documents would still generate and
    # still validate, and a license would silently be wrong.
    it 'refuses when a runtime dependency has no recorded license' do
      list = FIXTURE_LICENSES.merge( 'runtime' => FIXTURE_LICENSES['runtime'].except( 'rake' ) )

      expect { generator( license_list: list ).document }.to raise_error(Sbom::GemLicenses::Error, /rake/)
    end

    # Checked even when the document leaves the category out, so the build that let an
    # entry go stale is the one that fails
    it 'refuses when a self-test entry is stale, though the document includes no self-test gem' do
      list = FIXTURE_LICENSES.merge( 'selftest' => FIXTURE_LICENSES['selftest'].merge(
        'rspec' => { license: 'MIT', verified_for: '3.0.0', source: 'x' }
      ) )

      expect { generator( license_list: list ).document }
        .to raise_error(Sbom::GemLicenses::Error, /rspec \(selftest\) resolved to 3\.13\.2/)
    end

    it 'refuses when the lockfile resolves no version for a declared dependency' do
      lockfile = SbomGoldenFixture::LOCKFILE.sub( /^    minitest \(.*\)\n/, '' )

      expect { generator( sources: GeneratorSpecSources.new( lockfile: lockfile ) ).document }
        .to raise_error(described_class::Error, /no version for minitest/)
    end
  end

  describe 'reading license files' do
    def license_of(text)
      sources = GeneratorSpecSources.new( license_text: ->(directory) { directory == 'vendor/diy' ? text : nil } )

      generator( sources: sources ).document.all_components.find { |c| c.path == 'vendor/diy' }.license
    end

    it 'recognizes the MIT License by its grant and its condition' do
      expect( license_of( SbomGoldenFixture::MIT_TEXT ) ).to eq('MIT')
    end

    it 'recognizes it however the lines are wrapped' do
      expect( license_of( SbomGoldenFixture::MIT_TEXT.split.join( "\n" ) ) ).to eq('MIT')
    end

    # BSD's disclaimer reads INCLUDING, BUT NOT LIMITED TO, and LIMITED contains MIT
    it 'does not mistake another license for MIT because of the letters in LIMITED' do
      bsd = <<~TEXT
        Redistribution and use in source and binary forms, with or without modification,
        are permitted provided that the following conditions are met: ...
        THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS "AS IS" AND ANY EXPRESS OR
        IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES ...
      TEXT

      expect( license_of( bsd ) ).to be_nil
    end

    it 'does not take the name alone as the license' do
      expect( license_of( 'Released under the MIT License, see the website.' ) ).to be_nil
    end

    it 'claims nothing where there is no license file' do
      expect( license_of( nil ) ).to be_nil
    end
  end

  describe '#document with a build record and components' do
    let(:profile) do
      { 'name' => 'outer-product', 'build_record' => 'build_info.yml', 'components' => [SbomGoldenFixture::PLUGIN] }
    end

    def record_with
      Marshal.load( Marshal.dump( SbomGoldenFixture::BUILD_RECORD ) ).tap { |products| yield products }
    end

    it 'reads the build record the profile names' do
      sources = GeneratorSpecSources.new
      generator( profile: profile, sources: sources ).document

      expect( sources.record_asked ).to eq('build_info.yml')
    end

    it 'gives the root the installed product’s license, not the license file’s' do
      expect( generator( profile: profile ).document.root.license ).to eq('LicenseRef-Outer-Commercial')
    end

    it 'gives the root no license while the record names none' do
      record = record_with { |products| products.first['license']['id'] = '' }

      expect( generator( profile: profile, sources: GeneratorSpecSources.new( record: record ) ).document.root.license ).to be_nil
    end

    it 'gives the root the packaged product’s source as its pedigree' do
      ancestor = generator( profile: profile ).document.root.pedigree.ancestors.first

      expect( ancestor.purl ).to eq('pkg:github/throwtheswitch/ceedling@fedcba9876543210fedcba9876543210fedcba98')
    end

    it 'carries the words behind the root’s LicenseRef-' do
      expect( generator( profile: profile ).document.license_texts.keys ).to eq(['LicenseRef-Outer-Commercial'])
    end

    it 'adds the components after Ceedling’s own' do
      components = generator( profile: profile ).document.components

      expect( components.last.name ).to eq('example_plugin')
      expect( components.map( &:path ) ).to include('vendor/unity', 'plugins/fff')
    end

    it 'refuses a record whose installed version is not the gem’s' do
      record = record_with { |products| products.first['version'] = '9.9.9' }

      expect { generator( profile: profile, sources: GeneratorSpecSources.new( record: record ) ).document }
        .to raise_error(Sbom::Record::Error, /version 9\.9\.9, but the gemspec builds 1\.2\.0/)
    end

    it 'refuses components that disagree with the record about plugins' do
      expect { generator( profile: profile.merge( 'components' => [] ) ).document }
        .to raise_error(Sbom::Record::Error, /example_plugin 2\.0\.0 is in the build record/)
    end

    # The record of stock Ceedling lists its own plugins, which are part of its source
    it 'checks nothing about plugins, and adds no pedigree, for a record of one product' do
      record = record_with { |products| products.shift }
      record.first['plugins'] = [{ 'name' => 'gcov', 'version' => '1.2.0', 'source' => '', 'commit' => '' }]

      document = generator( profile: { 'build_record' => 'build_info.yml' },
                            sources: GeneratorSpecSources.new( record: record ) ).document

      expect( [document.root.pedigree, document.root.license] ).to eq([nil, 'MIT'])
    end

    it 'refuses a component that would share a reference with one of Ceedling’s' do
      clash = { 'name' => 'other', 'kind' => 'module', 'path' => 'plugins/fff' }
      clash_profile = { 'components' => [clash.merge( 'kind' => 'plugin' )] }

      expect { generator( profile: clash_profile ).document.all_components }.not_to raise_error
      expect { generator( profile: { 'components' => [clash, clash] } ).document }
        .to raise_error(described_class::Error, /share a reference: module-plugins-fff/)
    end

    it 'refuses a record that lists one repository twice, which would make two ancestors one' do
      record = record_with { |products| products << products.last }

      expect { generator( profile: profile, sources: GeneratorSpecSources.new( record: record ) ).document }
        .to raise_error(described_class::Error, /share a reference: ancestor-ceedling/)
    end

    it 'passes the organization and namespace to the document' do
      document = generator( profile: { 'organization' => 'Outer', 'namespace' => 'https://example.com/spdx' } ).document

      expect( [document.organization, document.namespace] ).to eq(['Outer', 'https://example.com/spdx'])
    end
  end

  describe 'license entries a profile adds' do
    let(:sources) do
      gemspec = SbomGoldenFixture::Sources.new.gemspec.tap { |s| s.add_dependency 'extra' }
      lockfile = SbomGoldenFixture::LOCKFILE.sub( "  specs:\n", "  specs:\n    extra (1.0.0)\n" )

      GeneratorSpecSources.new( profile_gemspec: gemspec, lockfile: lockfile )
    end

    def entry(version = '1.0.0') = { 'license' => 'ISC', 'verified_for' => version, 'source' => 'its gemspec' }

    def profile(licenses) = { 'gemspec' => 'outer.gemspec', 'gem_licenses' => licenses }

    it 'covers a gem Ceedling’s list does not' do
      document = generator( profile: profile( 'runtime' => { 'extra' => entry } ), sources: sources ).document

      expect( document.all_components.find { |c| c.name == 'extra' }.license ).to eq('ISC')
    end

    it 'is checked like Ceedling’s own' do
      expect { generator( profile: profile( 'runtime' => { 'extra' => entry( '0.9.0' ) } ), sources: sources ).document }
        .to raise_error(Sbom::GemLicenses::Error, /extra \(runtime\) resolved to 1\.0\.0/)
    end

    # In a category the document leaves out, too, where nothing else would look at it
    it 'refuses an entry for a gem the document does not include' do
      licenses = { 'runtime' => { 'extra' => entry }, 'selftest' => { 'gone' => entry } }

      expect { generator( profile: profile( licenses ), sources: sources ).document }
        .to raise_error(Sbom::GemLicenses::Error, /\A[^\n]*\n  - gone [^\n]*\z/)
    end

    it 'cannot restate a gem Ceedling’s list records' do
      expect { generator( profile: profile( 'selftest' => { 'rake' => entry } ), sources: sources ).document }
        .to raise_error(described_class::Error, /records licenses for rake, which Ceedling.s own list already records/)
    end
  end

  # A gem that packages Ceedling may install the self-test gems as its own runtime
  # dependencies. They are then runtime gems like any other, keeping Ceedling's licenses.
  describe 'a profile gemspec that makes self-test gems runtime dependencies' do
    let(:outer) do
      Gem::Specification.new do |s|
        ceedling = SbomGoldenFixture::Sources.new.gemspec
        s.name = 'outer'
        s.version = ceedling.version
        ceedling.dependencies.each { |d| s.add_dependency d.name, *d.requirement.as_list }
      end
    end

    let(:profile) { { 'gemspec' => 'outer.gemspec', 'name' => 'outer' } }

    def document(list: FIXTURE_LICENSES)
      generator( profile: profile, sources: GeneratorSpecSources.new( profile_gemspec: outer ), license_list: list ).document
    end

    it 'lists them as runtime gems, unmarked, with the licenses Ceedling records' do
      rspec = gems( document ).find { |c| c.name == 'rspec' }

      expect( [rspec.category, rspec.license] ).to eq(['runtime', FIXTURE_LICENSES['selftest']['rspec'][:license]])
    end

    it 'includes every gem of both of Ceedling’s categories' do
      expected = FIXTURE_LICENSES.values.flat_map( &:keys ).sort

      expect( gems( document ).map( &:name ).sort ).to eq(expected)
    end

    # The profile's gemspec has no self-test category, so only Ceedling's can show the
    # list has gone stale
    it 'still checks Ceedling’s list against Ceedling’s gemspec' do
      list = FIXTURE_LICENSES.merge( 'selftest' => FIXTURE_LICENSES['selftest'].merge(
        'rspec' => { license: 'MIT', verified_for: '3.0.0', source: 'x' }
      ) )

      expect { document( list: list ) }.to raise_error(Sbom::GemLicenses::Error, /rspec \(selftest\) resolved to 3\.13\.2/)
    end
  end

  describe '#build' do
    it 'writes one file per format, named for the profile output and the version' do
      Dir.mktmpdir do |dir|
        written = described_class.new( '/nowhere', profile: Sbom::Profile.new( 'output' => 'example' ),
                                                   output_dir: dir, sources: GeneratorSpecSources.new,
                                                   license_list: FIXTURE_LICENSES ).build

        expect( written.map { |path| File.basename( path ) } )
          .to contain_exactly('example-1.2.0.cdx.json', 'example-1.2.0.spdx.json')
      end
    end

    it 'stamps both documents from one moment, so they agree on when they were made' do
      Dir.mktmpdir do |dir|
        cdx, spdx = described_class.new( '/nowhere', output_dir: dir, sources: GeneratorSpecSources.new,
                                                     license_list: FIXTURE_LICENSES ).build
                                   .map { |path| JSON.parse( File.read( path ) ) }

        expect( cdx.dig( 'metadata', 'timestamp' ) ).to eq(spdx.dig( 'creationInfo', 'created' ))
        expect( spdx['documentNamespace'] ).to end_with(cdx['serialNumber'].delete_prefix( 'urn:uuid:' ))
      end
    end
  end

end
