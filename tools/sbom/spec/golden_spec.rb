# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Whole documents, compared against ones checked in beside this file.
#
# The other specs check facts one at a time, and a change can keep every one of them true
# while still changing what a consumer reads: a renamed property, a reordered list, an
# identifier spelled differently. Ceedling's own document is the one consumers already
# read, so any change to it should be a decision, made here by updating the file.
#
# Everything the documents depend on is fixed in golden/fixture.rb, so only a change to
# the generator can move them. When a change is intended, regenerate both pairs and review
# the difference like any other:
#
#   SBOM_GOLDEN_UPDATE=1 bundle exec rspec tools/sbom/spec/golden_spec.rb

require 'json'

require_relative '../generator'
require_relative 'golden/fixture'

describe 'Generated SBOM documents' do

  GOLDEN_DIR = File.join( __dir__, 'golden' )

  # The profiles a repackaging build would use, so their output is held as still as the
  # default: one adding self-test gems, and one adding everything a profile can
  GOLDEN_PROFILES = {
    'default' => {},
    'selftest' => {
      'name' => 'example-repack',
      'output' => 'example',
      'categories' => %w[runtime selftest],
      'properties' => {
        'ceedling:scope' => 'Describes the example-repack gem as distributed.',
        'ceedling:plugin-tools' => nil
      }
    },
    'extended' => {
      'name' => 'outer-product',
      'categories' => %w[runtime selftest],
      'build_record' => 'build_info.yml',
      'components' => [SbomGoldenFixture::PLUGIN],
      'organization' => 'Outer',
      'namespace' => 'https://example.com/spdx'
    }
  }.freeze

  GOLDEN_PROFILES.each do |profile_name, profile|
    Sbom::Generator::FORMATS.each do |extension, serializer|
      it "renders the #{profile_name} profile as #{extension} exactly as recorded" do
        document = Sbom::Generator.new(
          '/nowhere',
          profile: Sbom::Profile.new( profile ),
          sources: SbomGoldenFixture::Sources.new,
          license_list: SbomGoldenFixture::LICENSES
        ).document

        rendered = serializer.new(
          document,
          timestamp: SbomGoldenFixture::TIMESTAMP,
          serial_number: SbomGoldenFixture::SERIAL_NUMBER
        ).render.string

        path = File.join( GOLDEN_DIR, "#{profile_name}.#{extension}" )
        File.write( path, rendered ) if ENV['SBOM_GOLDEN_UPDATE'] == '1'

        # Parsed rather than compared as text, so a difference reads as a JSON path
        expect( JSON.parse( rendered ) ).to eq(JSON.parse( File.read( path ) ))
      end
    end
  end

end
