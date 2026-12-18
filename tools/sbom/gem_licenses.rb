# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Curated licenses for the gem dependencies, in two groups, and the checks that keep the
# list from going stale.
#
# Hand-maintained because nothing else is accurate. Gemfile.lock records no license at
# all, and a gem's own gemspec is unreliable: constructor declares none while stating
# MIT plainly in its README, and benchmark is dual-licensed, which no single identifier
# expresses. Reading and recording, once per version, is the only honest option.
#
# The groups follow Ceedling's gemspec. `runtime` is the closure of its runtime
# dependencies, which `gem install` brings. `selftest` is the closure of its development
# dependencies, the gems the shipped self-test suites need, less anything already runtime.
# A gem moving between the two fails the checks in both, so its entry is filed again
# deliberately. Ceedling's own documents list only runtime gems. The `selftest` entries
# serve a gem that packages Ceedling and installs the self-test gems as its own runtime
# dependencies, so its document can give their licenses.
#
# Each entry carries the version it was verified against. That is what makes the list
# maintainable rather than merely hand-written. A license cannot be re-read without the
# network, but a version change is a reliable proxy for "worth re-reading" and costs
# nothing to detect. Three checks follow from it, run for both groups on every
# generation: a dependency arriving without an entry, an entry outliving its
# dependency, and a version moving under an entry.
#
# To update an entry: read the gem's license where `source` says it lives, then set
# `license` and `verified_for` together. `rake sbom:licenses:audit` compares the list
# against gems installed locally, which catches the remaining case these checks cannot
# -- a gem relicensing without changing version.
module Sbom
  module GemLicenses

    class Error < RuntimeError; end

    GEMS = {
      'runtime' => {
          'benchmark' => {
            # Offered under either, so an SPDX expression rather than one identifier
            license: 'Ruby OR BSD-2-Clause',
            verified_for: '0.5.0',
            source: "the gem's own gemspec"
          },
          'constructor' => {
            license: 'MIT',
            verified_for: '2.0.0',
            source: 'README.rdoc, Copyright (c) 2007-2010 Atomic Object -- the gemspec declares none'
          },
          'deep_merge' => {
            license: 'MIT',
            verified_for: '1.2.2',
            source: "the gem's own gemspec"
          },
          'parallel' => {
            license: 'MIT',
            verified_for: '1.28.0',
            source: "the gem's own gemspec"
          },
          'rake' => {
            license: 'MIT',
            verified_for: '13.2.1',
            source: "the gem's own gemspec"
          },
          'thor' => {
            license: 'MIT',
            verified_for: '1.5.0',
            source: "the gem's own gemspec"
          },
          'unicode-display_width' => {
            license: 'MIT',
            verified_for: '3.2.0',
            source: "the gem's own gemspec"
          },
          'unicode-emoji' => {
            license: 'MIT',
            verified_for: '4.2.0',
            source: "the gem's own gemspec"
          }
      },
      'selftest' => {
        'diff-lcs' => {
          # Offered under any of the three
          license: 'MIT OR Artistic-1.0-Perl OR GPL-2.0-or-later',
          verified_for: '1.6.2',
          source: "LICENCE.md and the gem's own gemspec"
        },
        'minitest' => {
          license: 'MIT',
          verified_for: '5.26.1',
          source: "README.rdoc and the gem's own gemspec"
        },
        'ostruct' => {
          # Offered under either, as benchmark is
          license: 'Ruby OR BSD-2-Clause',
          verified_for: '0.6.3',
          source: "COPYING and the gem's own gemspec"
        },
        'require_all' => {
          license: 'MIT',
          verified_for: '3.0.0',
          source: "LICENSE and the gem's own gemspec"
        },
        'rexml' => {
          license: 'BSD-2-Clause',
          verified_for: '3.4.4',
          source: "LICENSE.txt and the gem's own gemspec"
        },
        'rspec' => {
          license: 'MIT',
          verified_for: '3.13.2',
          source: "LICENSE.md and the gem's own gemspec"
        },
        'rspec-core' => {
          license: 'MIT',
          verified_for: '3.13.6',
          source: "LICENSE.md and the gem's own gemspec"
        },
        'rspec-expectations' => {
          license: 'MIT',
          verified_for: '3.13.5',
          source: "LICENSE.md and the gem's own gemspec"
        },
        'rspec-mocks' => {
          license: 'MIT',
          verified_for: '3.13.7',
          source: "LICENSE.md and the gem's own gemspec"
        },
        'rspec-support' => {
          license: 'MIT',
          verified_for: '3.13.7',
          source: "LICENSE.md and the gem's own gemspec"
        }
      }
    }.freeze

    module_function

    # Included closures to their recorded licenses, by gem name, skipping anything the
    # list does not cover. Omission is deliberate: an uncovered gem gets no license rather
    # than a guess, and #verify! is what refuses to let that reach a document.
    #
    # `closures` maps a category to the closure resolved for it, gem name to version.
    def licenses_for(closures, list = GEMS)
      closures.each_with_object( {} ) do |(category, closure), result|
        entries = list.fetch( category, {} )

        closure.each_key do |name|
          entry = entries[name]
          result[name] = entry[:license] if entry && entry[:license]
        end
      end
    end

    # Every way the list and the closures can disagree, as sentences naming the remedy. A
    # category on one side only is compared against nothing, so every gem in it is named.
    def audit(closures, list = GEMS)
      (list.keys | closures.keys).flat_map do |category|
        closure = closures.fetch( category, {} )
        entries = list.fetch( category, {} )

        arrived( category, closure, entries ) +
          departed( category, closure, entries ) +
          drifted( category, closure, entries )
      end
    end

    def arrived(category, closure, entries)
      (closure.keys - entries.keys).sort.map do |name|
        "#{name} #{closure[name]} is a new #{category} dependency with no license entry. " \
          "Read its license and add one under '#{category}'."
      end
    end

    def departed(category, closure, entries)
      (entries.keys - closure.keys).sort.map do |name|
        "#{name} has a #{category} license entry but is no longer a #{category} " \
          'dependency. Remove it, or move it to the category it now belongs to.'
      end
    end

    # The check the other two cannot make. A recorded license describes one version of a
    # gem, so a version that moved is a license worth reading again.
    def drifted(category, closure, entries)
      closure.sort.filter_map do |name, version|
        entry = entries[name]
        next if entry.nil? || entry[:verified_for] == version

        "#{name} (#{category}) resolved to #{version} but its license was verified against " \
          "#{entry[:verified_for]}. Re-read #{entry[:source]}, then update license and " \
          'verified_for together.'
      end
    end

    # Raises on any disagreement, rather than warning. Gemfile.lock is curated by hand
    # here, so a version change is already a deliberate act -- this failure lands while
    # someone is editing dependencies, and the fix is one line.
    def verify!(closures, list = GEMS)
      problems = audit( closures, list )
      return if problems.empty?

      raise Error, "Gem license list is out of date:\n  - #{problems.join( "\n  - " )}"
    end

  end
end
