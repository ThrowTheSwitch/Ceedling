# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for the curated gem license map and the checks that keep it honest.
#
# The map is hand-maintained because nothing else works. Gemfile.lock records no
# license, and a gem's own gemspec is unreliable -- constructor declares none while
# stating MIT in its README, and benchmark is dual-licensed, which no single identifier
# expresses. A human has to read and record, once per version.
#
# Hand-maintained means it can go stale, so three structural checks run against the
# closure resolved for each category. They catch a dependency arriving, a dependency
# leaving, and a version moving under an entry that was verified against a different one.

require_relative '../gem_licenses'
require_relative '../model'

describe Sbom::GemLicenses do

  # Every category's closure exactly as the list records it, which is what a current list
  # and a current lockfile resolve to
  def current
    described_class::GEMS.transform_values { |entries| entries.transform_values { |e| e[:verified_for] } }
  end

  describe 'the curated map' do
    it 'files every entry under one of the two groups the generator reads' do
      expect( described_class::GEMS.keys ).to eq(%w[runtime selftest])
    end

    it 'records a license, the version it was verified against, and where it was read' do
      described_class::GEMS.each_value do |entries|
        entries.each_value do |entry|
          expect( entry.keys ).to contain_exactly(:license, :verified_for, :source)
          expect( entry.values ).to all(be_a(String).and(satisfy { |v| !v.strip.empty? }))
        end
      end
    end

    it 'files no gem under two categories, which are disjoint by construction' do
      names = described_class::GEMS.values.flat_map( &:keys )

      expect( names.uniq.size ).to eq(names.size)
    end

    it 'expresses a dual license as an SPDX expression, not a single identifier' do
      # benchmark is offered under either Ruby or BSD-2-Clause
      expect( described_class::GEMS['runtime']['benchmark'][:license] ).to eq('Ruby OR BSD-2-Clause')
    end

    it 'records where a license came from when the gemspec does not declare one' do
      # constructor's gemspec declares nothing; its README states MIT. This is the case
      # that makes automated extraction insufficient.
      entry = described_class::GEMS['runtime']['constructor']

      expect( entry[:license] ).to eq('MIT')
      expect( entry[:source] ).to match(/README/i)
    end

    it 'covers the self-test gems the gemspec declares as development dependencies' do
      expect( described_class::GEMS['selftest'].keys )
        .to include('rspec', 'require_all', 'rexml', 'diff-lcs', 'minitest', 'ostruct')
    end
  end

  describe '.licenses_for' do
    it 'maps closure names to their recorded licenses, across categories' do
      result = described_class.licenses_for(
        { 'runtime' => { 'rake' => '13.2.1' }, 'selftest' => { 'rexml' => '3.4.4' } }
      )

      expect( result ).to eq({ 'rake' => 'MIT', 'rexml' => 'BSD-2-Clause' })
    end

    it 'looks a gem up only in its own category' do
      expect( described_class.licenses_for( { 'selftest' => { 'rake' => '13.2.1' } } ) ).to eq({})
    end

    it 'omits a gem the map does not cover rather than inventing a license' do
      expect( described_class.licenses_for( { 'runtime' => { 'mystery' => '1.0.0' } } ) ).to eq({})
    end

    it 'reads from the list it is given' do
      list = { 'runtime' => { 'x' => { license: 'ISC', verified_for: '1', source: 's' } } }

      expect( described_class.licenses_for( { 'runtime' => { 'x' => '1' } }, list ) ).to eq({ 'x' => 'ISC' })
    end
  end

  describe '.audit' do
    it 'is quiet when every category matches the map exactly' do
      expect( described_class.audit( current ) ).to be_empty
    end

    it 'reports a dependency that arrived without a map entry, naming its category' do
      closures = current
      closures['selftest']['newcomer'] = '1.0.0'

      expect( described_class.audit( closures ).join( ' ' ) ).to match(/newcomer 1\.0\.0 is a new selftest/)
    end

    it 'reports a dependency that left while its entry stayed' do
      closures = current
      closures['runtime'].delete( 'thor' )

      expect( described_class.audit( closures ).join( ' ' ) ).to match(/thor has a runtime license entry/)
    end

    it 'reports a gem that moved category as having left one and arrived in the other' do
      closures = current
      closures['runtime']['rexml'] = closures['selftest'].delete( 'rexml' )

      problems = described_class.audit( closures ).join( ' ' )

      expect( problems ).to match(/rexml 3\.4\.4 is a new runtime dependency/)
      expect( problems ).to match(/rexml has a selftest license entry/)
    end

    it 'reports every entry of a category with no closure at all' do
      closures = current
      closures.delete( 'selftest' )

      expect( described_class.audit( closures ).size ).to eq(described_class::GEMS['selftest'].size)
    end

    # The check that makes the map maintainable rather than merely hand-written. A
    # license cannot be re-read without the network, but a version change is a reliable
    # proxy for "worth re-reading", and it is detectable with no network at all.
    it 'reports a version that moved away from the one its entry was verified against' do
      closures = current
      closures['runtime']['rake'] = '99.0.0'

      problems = described_class.audit( closures ).join( ' ' )

      expect( problems ).to match(/rake \(runtime\) resolved to 99\.0\.0/)
    end

    it 'names the recorded version too, so the reviewer can see what moved' do
      closures = current
      closures['selftest']['rspec'] = '99.0.0'

      expect( described_class.audit( closures ).join( ' ' ) )
        .to include("verified against #{described_class::GEMS['selftest']['rspec'][:verified_for]}")
    end
  end

  describe '.verify!' do
    it 'passes silently when the map is current' do
      expect { described_class.verify!( current ) }.not_to raise_error
    end

    # Raising rather than warning, because Gemfile.lock is curated by hand in this
    # repository. Every version change is already a deliberate act, so the failure lands
    # while someone is editing dependencies, and the fix is one line in the map.
    it 'raises on any drift, so a stale map cannot reach a published document' do
      closures = current
      closures['runtime']['rake'] = '99.0.0'

      expect { described_class.verify!( closures ) }
        .to raise_error(described_class::Error, /rake/)
    end

    it 'names every problem at once rather than one per run' do
      closures = current
      closures['runtime']['rake'] = '99.0.0'
      closures['selftest']['brand-new'] = '1.0.0'

      expect { described_class.verify!( closures ) }
        .to raise_error(described_class::Error, /rake.*brand-new|brand-new.*rake/m)
    end

    it 'checks against the list it is given' do
      list = { 'runtime' => { 'x' => { license: 'ISC', verified_for: '1', source: 's' } } }

      expect { described_class.verify!( { 'runtime' => { 'x' => '1' } }, list ) }.not_to raise_error
    end
  end

end
