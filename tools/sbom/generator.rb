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
require_relative 'record'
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
      lockfile = Lockfile.new( @sources.lockfile_content )
      submodules = Submodules.parse( @sources.submodule_status )

      # Refuses to build a document whose gem licenses are stale. Raising here rather
      # than warning is what keeps an out-of-date list from reaching a release, and the
      # message names every disagreement at once. The list is Ceedling's, so it is checked
      # against Ceedling's own gemspec, whatever the profile describes, and in every
      # category, so a stale entry fails the build that let it go stale.
      GemLicenses.verify!( closures( lockfile, dependencies( @sources.gemspec ) ), @license_list )

      spec = @sources.gemspec( @profile.gemspec )
      dependencies = dependencies( spec )
      included = closures( lockfile, dependencies ).slice( *@profile.categories )

      list = document_list( included )
      GemLicenses.verify!( included, list )

      declared = dependencies.slice( *@profile.categories ).values.flatten

      document = Inventory.new(
        name: @profile.name,
        version: spec.version.to_s,
        declared: declared.to_h { |d| [d.name, d.requirement.as_list.join( ', ' )] },
        gems: included,
        submodules: submodules,
        header_versions: @sources.header_versions,
        diy_version: @sources.diy_version,
        licenses: licenses( submodules ),
        excluded_gems: lockfile.excluded( declared.map( &:name ) ),
        gem_licenses: GemLicenses.licenses_for( included, list ),
        statements: @profile.properties
      ).document

      extended( document, spec.version.to_s )
    end

    private

    def dependencies(spec)
      { 'runtime' => spec.runtime_dependencies, 'selftest' => spec.development_dependencies }
    end

    # The entries for the gems the document includes, filed under the categories the
    # profile's gemspec puts them in. A gem keeps the license Ceedling records for it in
    # whichever category, since another gem may install what Ceedling only develops with,
    # such as the self-test gems. The profile adds entries for gems Ceedling does not have,
    # and cannot restate one Ceedling records, which would leave two licenses for one gem.
    def document_list(included)
      ceedling = @license_list.values.reduce( {}, :merge )

      repeated = @profile.gem_licenses.values.flat_map( &:keys ) & ceedling.keys
      unless repeated.empty?
        raise Error, "The SBOM profile records licenses for #{repeated.sort.join( ', ' )}, " \
                     "which Ceedling's own list already records"
      end

      (included.keys | @profile.gem_licenses.keys).to_h do |category|
        found = ceedling.slice( *included.fetch( category, {} ).keys )
        [category, found.merge( @profile.gem_licenses.fetch( category, {} ) )]
      end
    end

    # The profile's components beside Ceedling's, and what its build record says of the
    # root. A stock Ceedling record lists only Ceedling, whose plugins are its own source
    # and whose root needs no pedigree, so only a record of more than one product is
    # checked against the components.
    def extended(document, version)
      root = document.root
      texts = {}

      unless @profile.build_record.nil?
        products = @sources.build_record( @profile.build_record )
        Record.check_version!( products, version )
        Record.check_plugins!( products, @profile.components ) if products.size > 1
        root = root.with( license: Record.root_license( products ), pedigree: Record.pedigree( products ) )
        texts = Record.license_texts( products )
      end

      unique!( Document.new(
        root: root,
        components: document.components + @profile.components,
        properties: document.properties,
        license_texts: texts,
        organization: @profile.organization,
        namespace: @profile.namespace
      ) )
    end

    # Each component's reference has to be unique in both formats. A profile component at
    # a path Ceedling already uses, such as plugins/fff, would make two of one.
    def unique!(document)
      everything = ([document.root] + document.all_components).flat_map do |component|
        [component] + (component.pedigree&.ancestors || [])
      end

      repeated = everything.map( &:ref ).tally.select { |_ref, count| count > 1 }.keys
      raise Error, "Components would share a reference: #{repeated.join( ', ' )}" unless repeated.empty?

      document
    end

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
