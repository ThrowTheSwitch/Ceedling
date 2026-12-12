# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'securerandom'
require 'time'

require_relative 'profile'
require_relative 'sources'
require_relative 'gem_licenses'
require_relative 'lockfile'
require_relative 'submodules'
require_relative 'inventory'
require_relative 'cyclonedx'
require_relative 'spdx'

# Wires collection, assembly, and rendering together, and writes the result.
#
# The only place in tools/sbom that knows all three stages. Everything it calls is
# either the single I/O boundary or pure, so this file stays a short sequence of
# delegations.
module Sbom
  class Generator

    class Error < RuntimeError; end

    FORMATS = {
      'cdx.json' => CycloneDX,
      'spdx.json' => SPDX
    }.freeze

    # `sources` is injectable so the wiring can be specified without a filesystem. It is
    # the only collaborator here that reads anything. `license_list` is injectable for the
    # same reason, so a spec can fix its inputs without following the curated list.
    def initialize(root, profile: Profile.new, output_dir: nil, sources: nil,
                   license_list: GemLicenses::GEMS)
      @root = root
      @profile = profile
      @output_dir = output_dir || root
      @sources = sources || Sources.new( root )
      @license_list = license_list
    end

    # Returns the paths written. A timestamp and serial number are generated here, once,
    # and handed to both serializers, so the two documents agree on when they were made.
    def build
      doc = document
      stamp = {
        timestamp: Time.now.utc.iso8601,
        serial_number: "urn:uuid:#{SecureRandom.uuid}"
      }

      FORMATS.map do |extension, serializer|
        path = File.join( @output_dir, "#{@profile.output}-#{doc.root.version}.#{extension}" )
        File.write( path, serializer.new( doc, **stamp ).render.string )
        path
      end
    end

    def document
      spec = @sources.gemspec( @profile.gemspec )
      lockfile = Lockfile.new( @sources.lockfile_content )
      submodules = Submodules.parse( @sources.submodule_status )
      dependencies = {
        'runtime' => spec.runtime_dependencies,
        'selftest' => spec.development_dependencies
      }

      closures = closures( lockfile, dependencies )

      # Refuses to build a document whose gem licenses are stale. Raising here rather
      # than warning is what keeps an out-of-date list from reaching a release, and the
      # message names every disagreement at once. Every category is checked, included or
      # not, so a stale entry fails the build that let it go stale.
      GemLicenses.verify!( closures, @license_list )

      included = closures.slice( *@profile.categories )
      declared = dependencies.slice( *@profile.categories ).values.flatten

      Inventory.new(
        name: @profile.name,
        version: spec.version.to_s,
        declared: declared.to_h { |d| [d.name, d.requirement.as_list.join( ', ' )] },
        gems: included,
        submodules: submodules,
        header_versions: @sources.header_versions,
        diy_version: @sources.diy_version,
        licenses: licenses( submodules ),
        excluded_gems: lockfile.excluded( declared.map( &:name ) ),
        gem_licenses: GemLicenses.licenses_for( included, @license_list ),
        statements: @profile.properties
      ).document
    end

    private

    # One closure per category, disjoint. A gem both categories reach is runtime, since
    # installing the gem brings it either way.
    def closures(lockfile, dependencies)
      roots = dependencies.transform_values { |list| list.map( &:name ) }

      missing = lockfile.missing( roots.values.flatten )
      unless missing.empty?
        raise Error, "Gemfile.lock resolves no version for #{missing.join( ', ' )}, which the " \
                     'gemspec declares. Run bundle install and commit the lockfile.'
      end

      runtime = lockfile.closure( roots['runtime'] )
      selftest = lockfile.closure( roots['selftest'] ).reject { |name, _| runtime.key?( name ) }

      { 'runtime' => runtime, 'selftest' => selftest }
    end

    # Every directory whose license belongs to a component. Resolved to an SPDX
    # identifier only where the text says so plainly -- guessing an identifier from
    # license prose is a different problem than this tool solves, and a wrong guess
    # would be worse than no claim at all.
    def licenses(submodules)
      directories = ['.', 'vendor/diy', Inventory::FFF_PATH, Inventory::FFF_VENDOR_PATH] +
        submodules.map( &:path )

      directories.to_h do |directory|
        [directory, mit?( @sources.license_text( directory ) ) ? 'MIT' : nil]
      end
    end

    # The MIT License's grant and its one condition, the two sentences that make a text
    # that license. Searching for "MIT" instead would find it inside LIMITED and
    # PERMITTED, which BSD, Apache and GPL texts all contain. Whitespace is collapsed
    # because wrapping differs from copy to copy.
    MIT_GRANT = 'permission is hereby granted, free of charge, to any person obtaining a copy'
    MIT_CONDITION = 'the above copyright notice and this permission notice shall be included in ' \
                    'all copies or substantial portions of the software'

    def mit?(text)
      return false if text.nil?

      prose = text.downcase.gsub( /\s+/, ' ' )
      prose.include?( MIT_GRANT ) && prose.include?( MIT_CONDITION )
    end

  end
end
