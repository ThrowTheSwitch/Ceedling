# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require_relative 'model'
require_relative 'purl'
require_relative 'license'

# What a document takes from a build record, for a gem that packages Ceedling.
#
# The record lists the products in the gem, first the one installed and then each one it
# packages (docs/mkdocs/development/build-record.md). Its first entry describes the root
# of the document, and every later entry is source the root was built from. That makes
# them the root's pedigree, identified by the commit each was built at.
#
# The record and the document are written by one build, so where both state a fact they
# must agree. A disagreement means one of them describes some other build, and generation
# stops rather than publish either.
#
# Takes the record's products as plain hashes, as BuildInfo#products returns them.
module Sbom
  module Record

    class Error < RuntimeError; end

    GITHUB = %r{\Ahttps://github\.com/(?<owner>[A-Za-z0-9_.-]+)/(?<repository>[A-Za-z0-9_.-]+?)(?:\.git)?/?\z}

    module_function

    # The installed product's own license, or nil where the record names none yet. The
    # license file in the source tree is Ceedling's, so it says nothing about the product.
    def root_license(products)
      license_id( products.first )
    end

    # Every product after the first, as an ancestor of the root
    def pedigree(products)
      ancestors = products.drop( 1 ).map { |product| ancestor( product ) }
      return nil if ancestors.empty?

      Pedigree.new(
        ancestors: ancestors,
        notes: 'Built from the source of each ancestor, at the commit its build record names.'
      )
    end

    def ancestor(product)
      match = GITHUB.match( product['repository'] )
      if match.nil?
        raise Error, "#{product['name']} has no GitHub repository in the build record, " \
                     'so the source it was built from cannot be identified'
      end

      Component.new(
        name: match[:repository].downcase,
        kind: 'ancestor',
        version: product['version'],
        purl: Purl.github( match[:owner], match[:repository], product['commit'] ),
        license: license_id( product )
      )
    end

    # The gemspec's version is the gem's. The record was stamped by the same build.
    def check_version!(products, version)
      recorded = products.first['version']
      return if recorded == version

      raise Error, "The build record gives #{products.first['name']} version #{recorded}, " \
                   "but the gemspec builds #{version}"
    end

    # The plugins the record says the installed product contributes, against the plugin
    # components the profile adds. Each must be in both, at one version.
    def check_plugins!(products, components)
      recorded = products.first['plugins'].to_h { |plugin| [plugin['name'], plugin['version']] }
      described = components.select { |c| c.kind == 'plugin' }.to_h { |c| [c.name, c.version] }
      return if recorded == described

      problems = (recorded.keys | described.keys).sort.filter_map do |name|
        if !described.key?( name )
          "#{name} #{recorded[name]} is in the build record, but no component describes it"
        elsif !recorded.key?( name )
          "#{name} is described, but the build record does not list it"
        elsif recorded[name] != described[name]
          "#{name} is #{recorded[name]} in the build record, but described as #{described[name]}"
        end
      end

      raise Error, "The plugins disagree with the build record:\n  - #{problems.join( "\n  - " )}"
    end

    # LicenseRef- identifier to the summary that explains it, for every product that uses one
    def license_texts(products)
      products.each_with_object( {} ) do |product, texts|
        id = license_id( product )
        next if id.nil?

        id.scan( /LicenseRef-[A-Za-z0-9.-]+/ ) { |ref| texts[ref] ||= product['license']['summary'] }
      end
    end

    # The build record's reader asks only for text here, so the grammar is checked as well
    def license_id(product)
      id = product['license']['id']
      return nil if id.empty?
      raise Error, "#{product['name']}'s license in the build record is not an SPDX expression: #{id}" unless License.expression?( id )

      id
    end

  end
end
