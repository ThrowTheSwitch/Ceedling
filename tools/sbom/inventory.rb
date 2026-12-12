# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require_relative 'model'
require_relative 'purl'

# Turns the facts about a Ceedling gem into the component model.
#
# Receives plain values rather than reading anything, which is what lets it be
# specified without a filesystem. sources.rb collects; this assembles.
#
# Two kinds of component come out. A gem is fetched at install time and identified by
# its resolved version. Vendored source is already present and identified by the commit
# it was pinned at, which matters because two Unity trees ship in one gem at different
# commits while both report header version 2.7.2.
module Sbom
  class Inventory

    class Error < RuntimeError; end

    # Submodule directory basename to everything derived from it: the GitHub coordinates
    # its source came from, and the key its header version arrives under. CException is
    # the one whose repository name differs from its directory, and both of its copies
    # report one header version, which is why the version key is not the path.
    VENDORED = {
      'unity'       => { namespace: 'throwtheswitch', repository: 'unity',      version_key: :unity },
      'cmock'       => { namespace: 'throwtheswitch', repository: 'cmock',      version_key: :cmock },
      'c_exception' => { namespace: 'throwtheswitch', repository: 'cexception', version_key: :cexception }
    }.freeze

    # fff reached Ceedling as a submodule of a plugin packaging of the framework and
    # became a snapshot of it in January 2024. The pinned commit is the one upstream
    # tagged v0.1.2. Constants rather than lookups, nothing in the tree recording any
    # of it.
    FFF_ANCESTOR_COMMIT = 'd3914ef0'
    FFF_PATH = 'plugins/fff'
    FFF_VENDOR_PATH = 'plugins/fff/vendor/fff'

    # `gems` maps each included category to its closure, gem name to resolved version, in
    # the order the document lists them.
    #
    # `licenses` keys on a path, for source shipped inside the gem whose license file was
    # read. `gem_licenses` keys on a gem name, those arriving from the curated list --
    # Gemfile.lock records no license, so they cannot be read from anything here.
    #
    # `statements` replaces default properties of the same name, and a nil drops one. A
    # profile supplies them, for a gem that is not Ceedling itself.
    def initialize(version:, declared:, gems:, submodules:, header_versions:, diy_version:,
                   licenses:, excluded_gems:, name: 'ceedling', gem_licenses: {}, statements: {})
      @name = name
      @version = version
      @declared = declared
      @gems = gems
      @submodules = submodules
      @header_versions = header_versions
      @diy_version = diy_version
      @licenses = licenses
      @excluded_gems = excluded_gems
      @gem_licenses = gem_licenses
      @statements = statements
    end

    def document
      Document.new( root: root, components: gems + vendored, properties: properties )
    end

    private

    def root
      Component.new(
        name: @name,
        kind: 'root',
        version: @version,
        purl: Purl.gem( @name, @version ),
        license: @licenses['.']
      )
    end

    # Grouped by category, then by name, so a regenerated document does not reorder
    def gems
      @gems.flat_map do |category, closure|
        closure.sort.map do |name, version|
          Component.new(
            name: name,
            kind: 'gem',
            version: version,
            purl: Purl.gem( name, version ),
            license: @gem_licenses[name],
            declared: @declared[name],
            category: category
          )
        end
      end
    end

    def vendored
      submodule_components + [diy_component, fff_component]
    end

    def submodule_components
      @submodules.map do |entry|
        # An uninitialized submodule still records its commit, but nothing can be read
        # out of its working tree. Describing it anyway would publish a component with
        # no version while claiming completeness.
        unless entry.initialized?
          raise Error, "submodule #{entry.path} is not initialized -- cannot describe it"
        end

        known = VENDORED.fetch( File.basename( entry.path ) ) do
          raise Error, "no repository known for submodule #{entry.path}"
        end

        Component.new(
          name: known[:repository],
          kind: 'bundled',
          path: entry.path,
          version: @header_versions[known[:version_key]],
          purl: Purl.github( known[:namespace], known[:repository], entry.commit ),
          license: @licenses[entry.path]
        )
      end
    end

    # DIY ships as source inside the gem rather than arriving as a dependency, so it is
    # a bundled component even though its identifier is a gem PURL.
    def diy_component
      Component.new(
        name: 'diy',
        kind: 'bundled',
        path: 'vendor/diy',
        version: @diy_version,
        purl: Purl.gem( 'diy', @diy_version ),
        license: @licenses['vendor/diy'],
        notes: 'Vendored rather than depended upon. Upstream unmaintained since 2009.'
      )
    end

    # The plugin layer and the framework it carries are separate components: the plugin
    # has diverged from its upstream, while the framework underneath is a copy.
    #
    # The plugin layer carries no PURL of its own, deliberately. Having been modified, it
    # is no longer the package it descends from, and pointing a PURL at that package
    # would invite a scanner to match advisories against code that differs. Its lineage
    # is expressed as pedigree instead, which is what pedigree is for.
    def fff_component
      Component.new(
        name: 'fake_function_framework',
        kind: 'bundled',
        path: FFF_PATH,
        license: @licenses[FFF_PATH],
        notes: 'Modified descendant, so no upstream package identifier applies. See pedigree.',
        pedigree: Pedigree.new(
          ancestors: [
            Component.new(
              name: 'fake_function_framework',
              kind: 'ancestor',
              purl: Purl.github( 'electronvector', 'fake_function_framework', FFF_ANCESTOR_COMMIT ),
              license: 'MIT',
              path: 'ancestor/electronvector-fake_function_framework'
            )
          ],
          notes: 'Descends from upstream v0.1.2, modified since it stopped being a submodule in 2024.'
        ),
        children: [
          Component.new(
            name: 'fff',
            kind: 'bundled',
            path: FFF_VENDOR_PATH,
            # Upstream tags releases, but nothing in the vendored tree records which one
            # this came from. No version macro, no version file. Asserting a release the
            # source does not evidence would be a guess, so the identifier carries none.
            purl: Purl.github( 'meekrosoft', 'fff' ),
            license: @licenses[FFF_VENDOR_PATH],
            notes: 'Vendored snapshot. The source records no version, so none is asserted.'
          )
        ]
      )
    end

    # Repeated in the document itself, not only in the documentation. A consumer who
    # finds an SBOM without its page still has to learn what it does and does not cover.
    def properties
      defaults.merge( @statements ).compact
    end

    def defaults
      {
        'ceedling:scope' =>
          'Describes the Ceedling gem as distributed. Does not describe the C code ' \
          'Ceedling builds -- not generated test runners or mocks, not user source, ' \
          'and not user toolchains.',
        'ceedling:plugin-tools' =>
          'Does not describe per-installation plugin tool requirements. An enabled ' \
          'gcov, valgrind, bullseye, or cppcheck plugin needs external tools that ' \
          'vary by installation and are documented with each plugin.',
        **development_statements,
        'ceedling:dependency-versions' =>
          'Gem versions are those the release build resolved, not the only versions ' \
          'the declared constraints permit.',
        'ceedling:gem-licenses' =>
          'Licenses for source shipped inside the gem were read from the license file ' \
          'beside it. Licenses for fetched gems come from a curated list, Gemfile.lock ' \
          'recording none and a gemspec being unreliable, and each was verified against ' \
          'the resolved version.'
      }
    end

    # The self-test gems are development dependencies too, so once they are included the
    # exclusion statement narrows to the rest.
    def development_statements
      excluded = "Excluded: #{@excluded_gems.sort.join( ', ' )}."

      unless @gems.key?( 'selftest' )
        return {
          'ceedling:excluded-development-dependencies' =>
            "Development and test dependencies are outside this scope. #{excluded}"
        }
      end

      {
        'ceedling:selftest-dependencies' =>
          'Includes the gems the shipped self-test suites need. CycloneDX marks each with ' \
          'the property ceedling:dependency-category=selftest, and SPDX with a ' \
          'TEST_DEPENDENCY_OF relationship to the root. Any other gem is a runtime dependency.',
        'ceedling:excluded-development-dependencies' =>
          "Other development dependencies are outside this scope. #{excluded}"
      }
    end

  end
end
