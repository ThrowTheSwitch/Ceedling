# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'docs_reference'

describe DocsReference do
  site = 'https://docs.throwtheswitch.org/Ceedling'
  let(:export) { 'Offline manual: `ceedling docs [DEST]`' }

  def docs(version, bundle: true, source_path: nil)
    return described_class.new( version: version, bundle: bundle, source_path: source_path )
  end

  # The site publishes one version per minor, at <major>.<minor>.0
  {
    '1.2.0'        => ['v1.2.x',             "#{site}/1.2.0/"],
    '1.2.3'        => ['v1.2.x',             "#{site}/1.2.0/"],
    '1.10.12'      => ['v1.10.x',            "#{site}/1.10.0/"],
    '1.3.0.pre.1'  => ['v1.3.x pre-release', "#{site}/1.3.0/"],
    '1.3.0.pre.12' => ['v1.3.x pre-release', "#{site}/1.3.0/"],
    '1.3.0.beta.2' => ['v1.3.x pre-release', "#{site}/1.3.0/"],
    '1.3.0.alpha.1'=> ['v1.3.x pre-release', "#{site}/1.3.0/"],
    '1.3.0.rc.1'   => ['latest release',     "#{site}/latest/"],
    '1.2.4.pre.1'  => ['v1.2.x',             "#{site}/1.2.0/"],
    '1.3.0.dev'    => ['latest release',     "#{site}/latest/"],
    '1.2.4.rc1'    => ['latest release',     "#{site}/latest/"],
    '1.2.4-pre.1'  => ['latest release',     "#{site}/latest/"],
    '2.0'          => ['latest release',     "#{site}/latest/"],
    ''             => ['latest release',     "#{site}/latest/"],
    ' 1.2.3'       => ['latest release',     "#{site}/latest/"]
  }.each do |version, (label, url)|
    it "links #{version.inspect} to #{url}, labeled #{label}" do
      reference = docs( version )

      expect( reference.label ).to eq( label )
      expect( reference.url ).to eq( url )
    end
  end

  describe '#offline' do
    it 'names the export command, and no version, for a release' do
      expect( docs( '1.2.3' ).offline ).to eq( export )
    end

    it 'leads with the version for a pre-release of an unreleased minor' do
      expect( docs( '1.3.0.pre.1' ).offline ).to eq( "[1.3.0.pre.1] #{export}" )
    end

    it 'notes that a pre-release of a released minor is newer than its online manual' do
      expect( docs( '1.2.4.pre.1' ).offline ).to eq( "[1.2.4.pre.1] #{export} (newer than the online manual)" )
    end

    it 'notes that a development build may differ from its online manual' do
      expect( docs( '1.2.3.dev' ).offline ).to eq( "[1.2.3.dev] #{export} (may differ from the online manual)" )
    end

    it 'treats a version it cannot place as a development build' do
      expect( docs( '1.2.4.rc1' ).offline ).to eq( "[1.2.4.rc1] #{export} (may differ from the online manual)" )
    end

    it 'is nothing without a bundle to export' do
      expect( docs( '1.2.3', bundle: false ).offline ).to be_nil
    end

    # A bundle built in a checkout can lag its source, which is always current
    it 'gives a checkout\'s Markdown source in preference to a bundle' do
      reference = docs( '1.3.0.dev', bundle: true, source_path: '/work/Ceedling/docs/mkdocs/' )

      expect( reference.offline ).to eq( "[1.3.0.dev] Offline manual: '/work/Ceedling/docs/mkdocs/' (Markdown source)" )
    end
  end
end
