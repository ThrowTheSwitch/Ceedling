# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for the profile, the generator's only extension point.
#
# A profile arrives as a file from another build, so everything wrong with one has to stop
# generation with a message naming the key. A document generated from a profile that was
# half understood would describe the wrong gem without saying so.

require 'tmpdir'

require_relative '../profile'

describe Sbom::Profile do

  describe 'with nothing given' do
    subject(:profile) { described_class.new }

    it "describes Ceedling's own gem" do
      expect( profile.gemspec ).to eq('ceedling.gemspec')
      expect( profile.name ).to eq('ceedling')
      expect( profile.output ).to eq('ceedling')
    end

    it 'includes runtime gems only' do
      expect( profile.categories ).to eq(['runtime'])
      expect( profile.include?( 'selftest' ) ).to be(false)
    end

    it 'changes no statement' do
      expect( profile.properties ).to eq({})
    end

    it 'adds nothing to the document' do
      expect( [profile.build_record, profile.components, profile.gem_licenses] ).to eq([nil, [], {}])
    end

    it 'says ThrowTheSwitch.org made the document, under its own namespace' do
      expect( [profile.organization, profile.namespace] ).to eq(['ThrowTheSwitch.org', 'https://throwtheswitch.org/spdx'])
    end
  end

  describe 'with values given' do
    it 'takes symbol keys as readily as the string keys YAML produces' do
      expect( described_class.new( name: 'example-repack' ).name ).to eq('example-repack')
    end

    it 'names the output after the gem unless told otherwise' do
      expect( described_class.new( 'name' => 'example-repack' ).output ).to eq('example-repack')
      expect( described_class.new( 'name' => 'example-repack', 'output' => 'ex' ).output ).to eq('ex')
    end

    it 'orders categories as the generator does, whatever order they are given in' do
      expect( described_class.new( 'categories' => %w[selftest runtime] ).categories ).to eq(%w[runtime selftest])
    end

    it 'reads the components it adds' do
      profile = described_class.new( 'components' => [{ 'name' => 'x', 'kind' => 'plugin', 'path' => 'plugins/x' }] )

      expect( profile.components.map( &:ref ) ).to eq(['plugin-plugins-x'])
    end

    it 'keeps license entries in the shape of the curated list' do
      profile = described_class.new(
        'gem_licenses' => { 'runtime' => { 'extra' => { 'license' => 'MIT', 'verified_for' => '1.0', 'source' => 'its gemspec' } } }
      )

      expect( profile.gem_licenses ).to eq({ 'runtime' => { 'extra' => { license: 'MIT', verified_for: '1.0', source: 'its gemspec' } } })
    end

    it 'drops a trailing slash from the namespace' do
      expect( described_class.new( 'namespace' => 'https://example.com/spdx/' ).namespace ).to eq('https://example.com/spdx')
    end

    it 'keeps a null statement, which drops the default it names' do
      expect( described_class.new( 'properties' => { 'ceedling:plugin-tools' => nil } ).properties )
        .to eq({ 'ceedling:plugin-tools' => nil })
    end
  end

  describe 'refusing what it cannot use' do
    {
      'a list instead of a mapping' => [['name']],
      'an unknown key' => { 'nmae' => 'x' },
      'an absolute gemspec path' => { 'gemspec' => '/etc/ceedling.gemspec' },
      'a gemspec path that is not a gemspec' => { 'gemspec' => 'Gemfile' },
      'a gemspec path that is not text' => { 'gemspec' => 7 },
      'a name with a slash' => { 'name' => 'a/b' },
      'a name with a space' => { 'name' => 'a b' },
      'a name with no letter' => { 'name' => '1.2' },
      'an empty name' => { 'name' => '' },
      'an output with a slash' => { 'output' => '../elsewhere' },
      'categories that are not a list' => { 'categories' => 'runtime' },
      'an unknown category' => { 'categories' => %w[runtime docs] },
      'categories without runtime' => { 'categories' => ['selftest'] },
      'properties that are not a mapping' => { 'properties' => ['ceedling:scope'] },
      'a property with a blank name' => { 'properties' => { ' ' => 'x' } },
      'a property that is not text' => { 'properties' => { 'ceedling:scope' => 3 } },
      'a property that is blank' => { 'properties' => { 'ceedling:scope' => '  ' } },
      'an absolute build record path' => { 'build_record' => '/build_info.yml' },
      'a build record path that is not text' => { 'build_record' => ['build_info.yml'] },
      'a malformed component' => { 'components' => [{ 'name' => 'x' }] },
      'license entries that are not a mapping' => { 'gem_licenses' => ['x'] },
      'license entries under an unknown category' => { 'gem_licenses' => { 'docs' => {} } },
      'a license entry for a name no gem has' => { 'gem_licenses' => { 'runtime' => { 'a b' => { 'license' => 'MIT', 'verified_for' => '1', 'source' => 's' } } } },
      'a license entry missing its source' => { 'gem_licenses' => { 'runtime' => { 'x' => { 'license' => 'MIT', 'verified_for' => '1' } } } },
      'a license entry that is not text' => { 'gem_licenses' => { 'runtime' => { 'x' => { 'license' => 'MIT', 'verified_for' => 1.0, 'source' => 's' } } } },
      'an organization of two lines' => { 'organization' => "a\nb" },
      'a namespace that is not a URL' => { 'namespace' => 'example.com/spdx' },
      'a namespace with a query' => { 'namespace' => 'https://example.com/spdx?x=1' },
      'a namespace with words before it' => { 'namespace' => 'see https://example.com/spdx' }
    }.each do |description, data|
      it "refuses #{description}" do
        expect { described_class.new( data ) }.to raise_error(described_class::Error, /\ASBOM profile/)
      end
    end
  end

  describe '.load' do
    def load(text)
      Dir.mktmpdir do |dir|
        path = File.join( dir, 'profile.yml' )
        File.write( path, text )
        described_class.load( path )
      end
    end

    it 'reads a YAML file' do
      profile = load( "name: example-repack\ncategories: [runtime, selftest]\n" )

      expect( profile.name ).to eq('example-repack')
      expect( profile.categories ).to eq(%w[runtime selftest])
    end

    it 'treats an empty file as the empty profile' do
      expect( load( '' ).name ).to eq('ceedling')
    end

    it 'refuses a file that is not YAML' do
      expect { load( "name: [unclosed\n" ) }.to raise_error(described_class::Error, /not plain YAML/)
    end

    # safe_load refuses aliases and Ruby objects, so a profile is data and nothing more
    it 'refuses YAML that is more than data' do
      expect { load( "a: &x 1\nname: *x\n" ) }.to raise_error(described_class::Error, /not plain YAML/)
      expect { load( "name: !ruby/object:Object {}\n" ) }.to raise_error(described_class::Error, /not plain YAML/)
    end

    it 'refuses a file that is not there, naming it' do
      expect { described_class.load( '/nowhere/profile.yml' ) }
        .to raise_error(described_class::Error, %r{/nowhere/profile\.yml})
    end
  end

end
