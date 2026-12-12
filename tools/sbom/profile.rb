# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'yaml'

require_relative 'model'
require_relative 'extension'

# What a generated document describes and what it calls itself.
#
# A build that repackages Ceedling under another name describes a different gem from the
# same source tree. A profile lets it say so with data alone: which gemspec to read, the
# name the root component and the files take, which gem categories to include, what else
# the gem ships, and the statements the document makes about its own scope. The generator
# has no other extension point, so a repackaging build needs no code of its own here.
#
# Every key is optional. An empty profile reproduces Ceedling's own document exactly.
#
#   gemspec: ceedling.gemspec        # relative to the repository root
#   name: ceedling                   # root component, its gem PURL, and the SPDX name
#   output: ceedling                 # files are <output>-<version>.cdx.json and .spdx.json
#   categories: [runtime, selftest]  # runtime is required; see Sbom::CATEGORIES
#   properties:                      # statements, replacing defaults of the same name
#     ceedling:scope: "Describes ..."
#     ceedling:plugin-tools: null    # null drops a default statement
#   build_record: build_info.yml     # relative to the root; see record.rb
#   components: [ ... ]              # added beside Ceedling's own; see extension.rb
#   gem_licenses:                    # entries for gems Ceedling's own list does not have
#     runtime:
#       example: { license: MIT, verified_for: 1.0.0, source: "its gemspec" }
#   organization: ThrowTheSwitch.org        # who the SPDX document says created it
#   namespace: https://throwtheswitch.org/spdx  # where SPDX document namespaces begin
module Sbom
  class Profile

    class Error < RuntimeError; end

    KEYS = %w[gemspec name output categories properties build_record components gem_licenses
              organization namespace].freeze

    LICENSE_KEYS = %w[license verified_for source].freeze

    # Unique per document by appending the gem's name, version and serial number
    NAMESPACE = %r{\Ahttps?://[A-Za-z0-9.-]+(?::\d+)?(?:/[A-Za-z0-9._~-]+)*\z}

    # What RubyGems accepts as a gem name, which also keeps the name safe in a filename
    # and in a PURL without encoding. The letter requirement is RubyGems' own.
    NAME = /\A[A-Za-z0-9._-]+\z/

    attr_reader :gemspec, :name, :output, :categories, :properties, :build_record, :components,
                :gem_licenses, :organization, :namespace

    # A file holding nothing at all is the empty profile, the same as no file.
    def self.load(path)
      text = File.read( path, encoding: 'UTF-8' )
      new( YAML.safe_load( text ) || {} )
    rescue SystemCallError => e
      raise Error, "SBOM profile #{path} could not be read: #{e.message}"
    rescue Psych::Exception => e
      raise Error, "SBOM profile #{path} is not plain YAML: #{e.message}"
    end

    def initialize(data = {})
      raise Error, "SBOM profile must be a mapping, not #{data.class}" unless data.is_a?( Hash )

      data = data.transform_keys( &:to_s )
      unknown = data.keys - KEYS
      raise Error, "SBOM profile has unknown keys: #{unknown.sort.join( ', ' )}" unless unknown.empty?

      @gemspec = gemspec_path( data.fetch( 'gemspec', 'ceedling.gemspec' ) )
      @name = gem_name( 'name', data.fetch( 'name', 'ceedling' ) )
      @output = gem_name( 'output', data.fetch( 'output', @name ) )
      @categories = category_list( data.fetch( 'categories', ['runtime'] ) )
      @properties = statements( data.fetch( 'properties', {} ) )
      @build_record = data['build_record'].nil? ? nil : relative_path( 'build_record', data['build_record'] )
      @components = extensions( data.fetch( 'components', [] ) )
      @gem_licenses = license_entries( data.fetch( 'gem_licenses', {} ) )
      @organization = organization_text( data.fetch( 'organization', 'ThrowTheSwitch.org' ) )
      @namespace = namespace_url( data.fetch( 'namespace', 'https://throwtheswitch.org/spdx' ) )
    end

    def include?(category)
      @categories.include?( category )
    end

    private

    # Relative, so one profile serves any checkout of the repository
    def gemspec_path(value)
      unless value.is_a?( String ) && value.end_with?( '.gemspec' )
        raise Error, "SBOM profile gemspec must be a relative path to a .gemspec file, not #{value.inspect}"
      end

      relative_path( 'gemspec', value )
    end

    def relative_path(key, value)
      unless value.is_a?( String ) && !value.empty? && !value.start_with?( '/' ) && !value.include?( "\0" )
        raise Error, "SBOM profile #{key} must be a relative path, not #{value.inspect}"
      end

      value
    end

    def extensions(value)
      Extension.components( value )
    rescue Extension::Error => e
      raise Error, "SBOM profile #{e.message}"
    end

    # The same shape as Sbom::GemLicenses::GEMS, keys and all
    def license_entries(value)
      raise Error, 'SBOM profile gem_licenses must be a mapping of category to gems' unless value.is_a?( Hash )

      value.to_h do |category, gems|
        unless CATEGORIES.include?( category ) && gems.is_a?( Hash )
          raise Error, "SBOM profile gem_licenses must map a category to gems, not #{category.inspect}"
        end

        [category, gems.to_h { |gem, entry| [gem, license_entry( category, gem, entry )] }]
      end
    end

    def license_entry(category, gem, entry)
      at = "SBOM profile gem_licenses.#{category}.#{gem}"
      raise Error, "#{at} must be a gem name" unless gem.is_a?( String ) && gem.match?( NAME )

      entry = entry.transform_keys( &:to_s ) if entry.is_a?( Hash )
      unless entry.is_a?( Hash ) && entry.keys.sort == LICENSE_KEYS.sort &&
             entry.values.all? { |v| v.is_a?( String ) && v.match?( Extension::TEXT ) }
        raise Error, "#{at} must give license, verified_for and source as text"
      end

      entry.transform_keys( &:to_sym )
    end

    def organization_text(value)
      return value if value.is_a?( String ) && value.match?( Extension::TEXT )

      raise Error, "SBOM profile organization must be one line of text, not #{value.inspect}"
    end

    def namespace_url(value)
      return value.chomp( '/' ) if value.is_a?( String ) && value.chomp( '/' ).match?( NAMESPACE )

      raise Error, "SBOM profile namespace must be an http or https URL, not #{value.inspect}"
    end

    def gem_name(key, value)
      unless value.is_a?( String ) && value.match?( NAME ) && value.match?( /[A-Za-z]/ )
        raise Error, "SBOM profile #{key} must be a gem name, not #{value.inspect}"
      end

      value
    end

    # Runtime is required because the root's runtime dependencies are what installing it
    # brings. A document without them would describe something other than the gem.
    # Returned in CATEGORIES order, so a profile's ordering cannot reorder a document.
    def category_list(value)
      unless value.is_a?( Array ) && value.all?( String )
        raise Error, "SBOM profile categories must be a list of names, not #{value.inspect}"
      end

      unknown = value - CATEGORIES
      raise Error, "SBOM profile names unknown categories: #{unknown.join( ', ' )}" unless unknown.empty?
      raise Error, 'SBOM profile categories must include runtime' unless value.include?( 'runtime' )

      CATEGORIES & value
    end

    def statements(value)
      unless value.is_a?( Hash )
        raise Error, "SBOM profile properties must be a mapping, not #{value.class}"
      end

      value.to_h do |name, text|
        unless name.is_a?( String ) && !name.strip.empty?
          raise Error, "SBOM profile property names must be text, not #{name.inspect}"
        end
        unless text.nil? || (text.is_a?( String ) && !text.strip.empty?)
          raise Error, "SBOM profile property #{name} must be text, or null to drop it"
        end

        [name, text]
      end
    end

  end
end
