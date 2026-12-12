# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for what a document takes from a build record, and the facts the two must agree on.

require_relative '../record'
require_relative 'golden/fixture'

describe Sbom::Record do

  let(:products) { Marshal.load( Marshal.dump( SbomGoldenFixture::BUILD_RECORD ) ) }
  let(:outer) { products.first }
  let(:ceedling) { products.last }

  def plugin(name, version)
    Sbom::Component.new( name: name, kind: 'plugin', path: "plugins/#{name}", version: version )
  end

  describe '.root_license' do
    it 'is the installed product’s own' do
      expect( described_class.root_license( products ) ).to eq('LicenseRef-Outer-Commercial')
    end

    it 'is none while the record names none' do
      outer['license']['id'] = ''

      expect( described_class.root_license( products ) ).to be_nil
    end

    it 'refuses one that is not an SPDX expression' do
      outer['license']['id'] = 'Commercial license'

      expect { described_class.root_license( products ) }
        .to raise_error(described_class::Error, /Outer Product's license in the build record is not an SPDX expression/)
    end
  end

  describe '.pedigree' do
    subject(:ancestor) { described_class.pedigree( products ).ancestors.first }

    it 'names the packaged product’s source at the commit it was built from' do
      expect( ancestor.purl ).to eq('pkg:github/throwtheswitch/ceedling@fedcba9876543210fedcba9876543210fedcba98')
    end

    it 'carries its version and its license' do
      expect( [ancestor.name, ancestor.version, ancestor.license] ).to eq(['ceedling', '1.2.0', 'MIT'])
    end

    it 'takes a repository URL ending in .git or a slash' do
      ['https://github.com/ThrowTheSwitch/Ceedling.git', 'https://github.com/ThrowTheSwitch/Ceedling/'].each do |url|
        ceedling['repository'] = url

        expect( described_class.pedigree( products ).ancestors.first.purl ).to start_with('pkg:github/throwtheswitch/ceedling@')
      end
    end

    it 'lists every product after the first, in order' do
      products << ceedling.merge( 'repository' => 'https://github.com/ThrowTheSwitch/Unity', 'commit' => '1' * 40 )

      expect( described_class.pedigree( products ).ancestors.map( &:name ) ).to eq(%w[ceedling unity])
    end

    it 'is none for a record of one product' do
      expect( described_class.pedigree( [ceedling] ) ).to be_nil
    end

    it 'refuses a packaged product whose source it cannot identify' do
      ['', 'https://gitlab.com/a/b', 'https://github.com/a', 'git@github.com:a/b.git'].each do |url|
        ceedling['repository'] = url

        expect { described_class.pedigree( products ) }.to raise_error(described_class::Error, /Ceedling has no GitHub repository/)
      end
    end
  end

  describe '.check_version!' do
    it 'passes when the record and the gemspec agree' do
      expect { described_class.check_version!( products, '1.2.0' ) }.not_to raise_error
    end

    it 'refuses when they differ, naming both' do
      expect { described_class.check_version!( products, '1.2.1' ) }
        .to raise_error(described_class::Error, /Outer Product version 1\.2\.0, but the gemspec builds 1\.2\.1/)
    end
  end

  describe '.check_plugins!' do
    it 'passes when every recorded plugin is described at its version' do
      expect { described_class.check_plugins!( products, [plugin( 'example_plugin', '2.0.0' )] ) }.not_to raise_error
    end

    it 'counts only plugin components' do
      helper = Sbom::Component.new( name: 'other', kind: 'helper', path: 'x' )

      expect { described_class.check_plugins!( products, [plugin( 'example_plugin', '2.0.0' ), helper] ) }.not_to raise_error
    end

    {
      'a recorded plugin with no component' => [[], /example_plugin 2\.0\.0 is in the build record, but no component/],
      'a component the record does not list' => [[%w[example_plugin 2.0.0], %w[stray 1.0.0]], /stray is described, but the build record does not list it/],
      'a version that differs' => [[%w[example_plugin 2.0.1]], /example_plugin is 2\.0\.0 in the build record, but described as 2\.0\.1/]
    }.each do |description, (described, message)|
      it "refuses #{description}" do
        components = described.map { |name, version| plugin( name, version ) }

        expect { described_class.check_plugins!( products, components ) }.to raise_error(described_class::Error, message)
      end
    end
  end

  describe '.license_texts' do
    it 'gives the summary behind each LicenseRef-' do
      expect( described_class.license_texts( products ) )
        .to eq({ 'LicenseRef-Outer-Commercial' => 'Commercial license from Outer' })
    end

    it 'finds one inside an expression' do
      outer['license']['id'] = 'MIT AND LicenseRef-Outer-Commercial'

      expect( described_class.license_texts( products ).keys ).to eq(['LicenseRef-Outer-Commercial'])
    end

    it 'gives none for licenses on SPDX’s list' do
      outer['license']['id'] = 'Apache-2.0'

      expect( described_class.license_texts( products ) ).to eq({})
    end
  end

end
