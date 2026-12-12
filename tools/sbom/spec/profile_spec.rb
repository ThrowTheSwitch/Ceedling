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
      'a property that is blank' => { 'properties' => { 'ceedling:scope' => '  ' } }
    }.each do |description, data|
      it "refuses #{description}" do
        expect { described_class.new( data ) }.to raise_error(described_class::Error, /SBOM profile/)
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
