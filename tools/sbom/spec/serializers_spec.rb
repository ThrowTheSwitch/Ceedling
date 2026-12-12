# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for rendering the component model as CycloneDX and SPDX.
#
# Both serializers read one model and neither collects anything, so the formats cannot
# assert different facts. The final examples check exactly that, comparing the two
# documents against each other rather than against expectations written twice.
#
# Rendering goes to an IO so a spec can hand over a StringIO and read back what a file
# would have received.

require 'json'
require 'stringio'

require_relative '../cyclonedx'
require_relative '../spdx'
require_relative '../inventory'
require_relative '../submodules'

describe 'SBOM serializers' do

  let(:document) do
    Sbom::Inventory.new(
      version: '1.2.0',
      declared: { 'rake' => '>= 12, < 14' },
      gems: { 'runtime' => { 'rake' => '13.2.1' } },
      submodules: [
        Sbom::Submodules::Entry.new( path: 'vendor/unity', commit: '2b80d1a3', status: ' ' ),
        Sbom::Submodules::Entry.new( path: 'vendor/cmock/vendor/unity', commit: '2b67b99a', status: ' ' )
      ],
      header_versions: { unity: '2.7.2', cmock: '2.7.2', cexception: '1.3.5' },
      diy_version: '1.1.2',
      licenses: { '.' => 'MIT', 'vendor/unity' => 'MIT' },
      excluded_gems: ['rspec']
    ).document
  end

  # A fixed moment and identifier, so a rendered document is a function of its model
  # alone. Left live, a timestamp and a generated UUID would differ on every run.
  let(:stamp) { { timestamp: '2026-10-06T00:00:00Z', serial_number: 'urn:uuid:0000-test' } }

  def render(serializer)
    io = StringIO.new
    serializer.new( document, **stamp ).render( io )
    JSON.parse( io.string )
  end

  describe Sbom::CycloneDX do
    subject(:bom) { render( described_class ) }

    it 'declares the format and its spec version' do
      expect( bom['bomFormat'] ).to eq('CycloneDX')
      expect( bom['specVersion'] ).to be_a(String)
    end

    it 'names Ceedling as the subject of the document' do
      expect( bom.dig( 'metadata', 'component', 'purl' ) ).to eq('pkg:gem/ceedling@1.2.0')
    end

    it 'carries the scope boundaries as document properties' do
      names = bom.dig( 'metadata', 'properties' ).map { |p| p['name'] }
      expect( names ).to include('ceedling:scope', 'ceedling:plugin-tools')
    end

    it 'puts a PURL on each identified component' do
      purls = bom['components'].map { |c| c['purl'] }.compact
      expect( purls ).to include('pkg:gem/rake@13.2.1', 'pkg:github/throwtheswitch/unity@2b80d1a3')
    end

    it 'keeps a declared constraint as a component property' do
      rake = bom['components'].find { |c| c['name'] == 'rake' }
      constraint = rake['properties'].find { |p| p['name'] == 'ceedling:declared-constraint' }
      expect( constraint['value'] ).to eq('>= 12, < 14')
    end

    it 'gives every component a distinct bom-ref even where PURLs repeat' do
      refs = bom['components'].map { |c| c['bom-ref'] }
      expect( refs.uniq.size ).to eq(refs.size)
    end

    it 'expresses fff lineage as pedigree rather than as an identifier' do
      fff = bom['components'].find { |c| c['name'] == 'fake_function_framework' }

      expect( fff['purl'] ).to be_nil
      expect( fff.dig( 'pedigree', 'ancestors' ).first['purl'] )
        .to eq('pkg:github/electronvector/fake_function_framework@d3914ef0')
    end

    it 'renders a license as an SPDX identifier' do
      unity = bom['components'].find { |c| c['name'] == 'unity' && c['purl'].include?( '2b80d1a3' ) }
      expect( unity.dig( 'licenses', 0, 'license', 'id' ) ).to eq('MIT')
    end
  end

  describe Sbom::SPDX do
    subject(:doc) { render( described_class ) }

    it 'declares the SPDX version and the document data license' do
      expect( doc['spdxVersion'] ).to match(/\ASPDX-/)
      expect( doc['dataLicense'] ).to eq('CC0-1.0')
    end

    it 'gives the document a unique namespace' do
      expect( doc['documentNamespace'] ).to be_a(String)
      expect( doc['documentNamespace'] ).not_to be_empty
    end

    it 'carries a PURL for each identified package in externalRefs' do
      purls = doc['packages'].flat_map { |p| (p['externalRefs'] || []).map { |r| r['referenceLocator'] } }
      expect( purls ).to include('pkg:gem/rake@13.2.1')
    end

    it 'marks every package reference as a package-manager purl' do
      refs = doc['packages'].flat_map { |p| p['externalRefs'] || [] }
      expect( refs.map { |r| r['referenceType'] }.uniq ).to eq(['purl'])
      expect( refs.map { |r| r['referenceCategory'] }.uniq ).to eq(['PACKAGE-MANAGER'])
    end

    it 'relates each package to the document root' do
      described = doc['relationships'].select { |r| r['relationshipType'] == 'DESCRIBES' }
      expect( described.first['spdxElementId'] ).to eq('SPDXRef-DOCUMENT')
    end

    it 'expresses fff lineage as a VARIANT_OF relationship' do
      variant = doc['relationships'].find { |r| r['relationshipType'] == 'VARIANT_OF' }
      expect( variant ).not_to be_nil
    end

    it 'gives every package a distinct SPDXID' do
      ids = doc['packages'].map { |p| p['SPDXID'] }
      expect( ids.uniq.size ).to eq(ids.size)
    end

    it 'uses NOASSERTION where no license was found, rather than claiming one' do
      fff = doc['packages'].find { |p| p['name'] == 'fff' }
      expect( fff['licenseDeclared'] ).to eq('NOASSERTION')
    end
  end

  # A document with a self-test gem, a gem and a path with underscores in their names,
  # and a root that is not Ceedling, as a profile produces.
  describe 'categories, names and identifiers' do
    let(:document) do
      Sbom::Inventory.new(
        name: 'example-repack',
        version: '2.0.0',
        declared: { 'deep_merge' => '~> 1.2', 'rspec' => '~> 3.8' },
        gems: { 'runtime' => { 'deep_merge' => '1.2.2' }, 'selftest' => { 'rspec' => '3.13.2' } },
        submodules: [
          Sbom::Submodules::Entry.new( path: 'vendor/c_exception', commit: '92383523', status: ' ' )
        ],
        header_versions: { unity: '2.7.2', cmock: '2.7.2', cexception: '1.3.5' },
        diy_version: '1.1.2',
        licenses: { '.' => 'MIT' },
        excluded_gems: []
      ).document
    end

    let(:cyclonedx) { render( Sbom::CycloneDX ) }
    let(:spdx) { render( Sbom::SPDX ) }

    def category(component)
      (component['properties'] || []).find { |p| p['name'] == 'ceedling:dependency-category' }&.fetch( 'value' )
    end

    it 'marks a self-test gem in CycloneDX, and leaves a runtime gem unmarked' do
      gems = cyclonedx['components'].to_h { |c| [c['name'], category( c )] }

      expect( gems.slice( 'rspec', 'deep_merge' ) ).to eq({ 'rspec' => 'selftest', 'deep_merge' => nil })
    end

    it 'relates a self-test gem to the root in SPDX, and a runtime gem not at all' do
      tests = spdx['relationships'].select { |r| r['relationshipType'] == 'TEST_DEPENDENCY_OF' }

      expect( tests.map { |r| [r['spdxElementId'], r['relatedSpdxElement']] } )
        .to eq([['SPDXRef-Package-gem-rspec', 'SPDXRef-Package-example-repack']])
    end

    # SPDX's own validator rejects an underscore here, though its JSON schema does not
    it 'keeps every SPDX identifier to letters, digits, dots and hyphens' do
      ids = spdx['packages'].map { |p| p['SPDXID'] } +
        spdx['relationships'].flat_map { |r| [r['spdxElementId'], r['relatedSpdxElement']] }

      expect( ids ).to all(match(/\ASPDXRef-[A-Za-z0-9.-]+\z/))
      expect( ids ).to include('SPDXRef-Package-gem-deep-merge', 'SPDXRef-Package-bundled-vendor-c-exception')
    end

    it 'keeps an ancestor identifier valid when the component it descends to has an underscore' do
      ancestor = Sbom::Component.new( name: 'upstream', kind: 'ancestor', purl: 'pkg:github/a/upstream@1' )
      modified = Sbom::Component.new( name: 'local', kind: 'bundled', path: 'vendor/local_copy',
                                      pedigree: Sbom::Pedigree.new( ancestors: [ancestor] ) )
      root = Sbom::Component.new( name: 'ceedling', kind: 'root', version: '1.0.0' )
      rendered = JSON.parse( Sbom::SPDX.new( Sbom::Document.new( root: root, components: [modified] ), **stamp ).render.string )

      variant = rendered['relationships'].find { |r| r['relationshipType'] == 'VARIANT_OF' }
      expect( variant['relatedSpdxElement'] ).to eq('SPDXRef-Package-bundled-vendor-local-copy-ancestor-1')
    end

    it 'names the SPDX document and its namespace after the root' do
      expect( spdx['name'] ).to eq('example-repack-2.0.0')
      expect( spdx['documentNamespace'] ).to include('/example-repack-2.0.0-')
    end

    it 'refuses identifiers that replacing characters would make collide' do
      clash = Sbom::Inventory.new(
        version: '1.0.0', declared: {}, submodules: [], header_versions: {}, diy_version: '1',
        licenses: {}, excluded_gems: [],
        gems: { 'runtime' => { 'foo_bar' => '1.0.0', 'foo-bar' => '1.0.0' } }
      ).document

      expect { Sbom::SPDX.new( clash, **stamp ).render }.to raise_error(Sbom::SPDX::Error, /foo-bar/)
    end
  end

  # Everything a profile can add, generated as a repackaging build would
  describe 'what a profile adds' do
    let(:document) do
      require_relative '../generator'
      require_relative 'golden/fixture'

      Sbom::Generator.new(
        '/nowhere',
        profile: Sbom::Profile.new(
          'name' => 'outer-product', 'build_record' => 'build_info.yml', 'components' => [SbomGoldenFixture::PLUGIN],
          'organization' => 'Outer', 'namespace' => 'https://example.com/spdx'
        ),
        sources: SbomGoldenFixture::Sources.new,
        license_list: SbomGoldenFixture::LICENSES
      ).document
    end

    let(:cyclonedx) { render( Sbom::CycloneDX ) }
    let(:spdx) { render( Sbom::SPDX ) }

    def nested(entries) = entries.flat_map { |c| [c] + nested( c['components'] || [] ) }
    def cdx(name) = nested( cyclonedx['components'] ).find { |c| c['name'] == name }
    def package(name) = spdx['packages'].find { |p| p['name'] == name }

    it 'types the helper as a program and each build of it as a file' do
      expect( [cdx( 'example_plugin' )['type'], cdx( 'example_plugin helper' )['type'], cdx( 'example_plugin_linux_x64' )['type']] )
        .to eq(%w[library application file])
    end

    it 'gives each build its hash and platform in CycloneDX' do
      binary = cdx( 'example_plugin_linux_x64' )

      expect( binary['hashes'] ).to eq([{ 'alg' => 'SHA-256', 'content' => 'a' * 64 }])
      expect( binary['properties'] ).to include({ 'name' => 'ceedling:platform', 'value' => 'linux-x64' })
    end

    it 'gives each build its checksum, purpose and platform in SPDX' do
      binary = package( 'example_plugin_linux_x64' )

      expect( binary['checksums'] ).to eq([{ 'algorithm' => 'SHA256', 'checksumValue' => 'a' * 64 }])
      expect( binary['primaryPackagePurpose'] ).to eq('FILE')
      expect( binary['comment'] ).to eq('Built for linux-x64.')
    end

    it 'states a purpose only for what the profile added' do
      expect( package( 'example_plugin helper' )['primaryPackagePurpose'] ).to eq('APPLICATION')
      expect( package( 'rake' ) ).not_to have_key('primaryPackagePurpose')
    end

    it 'says where an added component is packaged, and that Ceedling’s own source is vendored' do
      expect( package( 'example_plugin' )['sourceInfo'] ).to eq('Packaged at plugins/example_plugin')
      expect( package( 'unity' )['sourceInfo'] ).to start_with('Vendored at')
    end

    it 'gives a LicenseRef- as an expression in CycloneDX, which has no list to check it against' do
      expect( cyclonedx.dig( 'metadata', 'component', 'licenses' ) ).to eq([{ 'expression' => 'LicenseRef-Outer-Commercial' }])
    end

    it 'gives a LicenseRef- its words in SPDX' do
      expect( spdx['hasExtractedLicensingInfos'] ).to eq([
        { 'licenseId' => 'LicenseRef-Outer-Commercial', 'name' => 'Commercial license from Outer',
          'extractedText' => 'Commercial license from Outer' }
      ])
    end

    it 'refuses a LicenseRef- nothing gives the words of' do
      bare = Sbom::Document.new( root: document.root, components: [] )

      expect { Sbom::SPDX.new( bare, **stamp ).render }.to raise_error(Sbom::SPDX::Error, /LicenseRef-Outer-Commercial is used/)
    end

    it 'carries no extracted licenses where none is used' do
      expect( render( Sbom::SPDX ).merge( {} ) ).to have_key('hasExtractedLicensingInfos')
      expect( JSON.parse( Sbom::SPDX.new( Sbom::Document.new( root: Sbom::Component.new( name: 'c', kind: 'root', license: 'MIT' ), components: [] ), **stamp ).render.string ) )
        .not_to have_key('hasExtractedLicensingInfos')
    end

    it 'gives the root its pedigree in both formats' do
      purl = 'pkg:github/throwtheswitch/ceedling@fedcba9876543210fedcba9876543210fedcba98'
      variant = spdx['relationships'].find { |r| r['spdxElementId'] == 'SPDXRef-Package-outer-product' && r['relationshipType'] == 'VARIANT_OF' }

      expect( cyclonedx.dig( 'metadata', 'component', 'pedigree', 'ancestors', 0, 'purl' ) ).to eq(purl)
      expect( spdx['packages'].find { |p| p['SPDXID'] == variant['relatedSpdxElement'] }.dig( 'externalRefs', 0, 'referenceLocator' ) ).to eq(purl)
    end

    it 'names the organization and namespace the profile gives' do
      expect( spdx.dig( 'creationInfo', 'creators' ) ).to include('Organization: Outer')
      expect( spdx['documentNamespace'] ).to start_with('https://example.com/spdx/outer-product-1.2.0-')
    end
  end

  # The reason for one model and two serializers. A divergence here means one format
  # learned something the other did not.
  #
  # The comparison accounts for where each format puts lineage. CycloneDX nests an
  # ancestor inside a component's pedigree, while SPDX has no pedigree and needs a
  # package of its own to point a VARIANT_OF relationship at. Same facts, different
  # shapes, so a naive count comparison would report a difference that is not one.
  describe 'the two formats agreeing' do
    let(:cyclonedx) { render( Sbom::CycloneDX ) }
    let(:spdx) { render( Sbom::SPDX ) }

    # CycloneDX nests a contained component inside its parent, so reading only the
    # top-level array would miss whatever sits inside something else.
    def flatten_components(entries)
      entries.flat_map { |c| [c] + flatten_components( c['components'] || [] ) }
    end

    def ancestor_purls(bom)
      flatten_components( bom['components'] )
        .flat_map { |c| c.dig( 'pedigree', 'ancestors' )&.map { |a| a['purl'] } || [] }
    end

    it 'describes the same components, SPDX adding one package per ancestor' do
      components = flatten_components( cyclonedx['components'] ).size
      ancestors = ancestor_purls( cyclonedx ).size
      packages = spdx['packages'].count { |p| p['SPDXID'] != 'SPDXRef-Package-ceedling' }

      expect( packages ).to eq(components + ancestors)
    end

    it 'carries an identical set of PURLs, lineage included' do
      from_cyclonedx = ([cyclonedx.dig( 'metadata', 'component', 'purl' )] +
        flatten_components( cyclonedx['components'] ).map { |c| c['purl'] } +
        ancestor_purls( cyclonedx )).compact.sort

      from_spdx = spdx['packages']
        .flat_map { |p| (p['externalRefs'] || []).map { |r| r['referenceLocator'] } }
        .sort

      expect( from_spdx ).to eq(from_cyclonedx)
    end

    # Containment is the fact each format states its own way. Losing it in one would
    # leave that document saying less than the other about the same gem.
    it 'states containment in both, nested in one and related in the other' do
      parent = cyclonedx['components'].find { |c| c['name'] == 'fake_function_framework' }
      expect( parent['components'].map { |c| c['name'] } ).to eq(['fff'])

      contains = spdx['relationships'].select { |r| r['relationshipType'] == 'CONTAINS' }
      expect( contains.size ).to eq(1)
      expect( contains.first['spdxElementId'] ).to include('plugins-fff')
    end

    it 'does not lose the ancestor in either format' do
      ancestor = 'pkg:github/electronvector/fake_function_framework@d3914ef0'

      expect( ancestor_purls( cyclonedx ) ).to include(ancestor)
      expect( spdx['packages'].flat_map { |p| (p['externalRefs'] || []).map { |r| r['referenceLocator'] } } )
        .to include(ancestor)
    end
  end

  describe 'reproducibility' do
    it 'renders identically for the same model and stamp' do
      expect( render( Sbom::CycloneDX ) ).to eq(render( Sbom::CycloneDX ))
      expect( render( Sbom::SPDX ) ).to eq(render( Sbom::SPDX ))
    end

    # Comparing two renders inside one process is not enough. An identifier derived
    # from String#hash is stable within a process and different in the next one, so
    # the expected SPDXID is spelled out here. Two builds of one commit must agree.
    it 'names an SPDX ancestor package deterministically across processes' do
      variant = render( Sbom::SPDX )['relationships'].find { |r| r['relationshipType'] == 'VARIANT_OF' }

      expect( variant['relatedSpdxElement'] )
        .to eq('SPDXRef-Package-bundled-plugins-fff-ancestor-1')
    end

    it 'keeps the SPDX document namespace free of a URN inside its path' do
      expect( render( Sbom::SPDX )['documentNamespace'] ).not_to include('urn:uuid:')
    end
  end

end
