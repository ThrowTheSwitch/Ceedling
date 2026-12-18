# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require_relative 'model'
require_relative 'license'

# Components a profile adds to a document, read from plain data.
#
# A gem that packages Ceedling may ship more than Ceedling: a plugin, say, with a compiled
# helper program inside it and the libraries compiled into that. Whoever builds those
# knows them, and Ceedling does not, so they arrive as data and are only checked here.
# Each becomes a top-level component beside Ceedling's own, with its contents nested.
#
#   - name: example_plugin
#     kind: plugin                  # plugin, helper or module
#     path: plugins/example_plugin  # where it sits in the gem; tells two occurrences apart
#     version: 1.0.0
#     purl: pkg:generic/example/example_plugin@1.0.0
#     license: MIT                  # an SPDX expression, or null where none applies
#     children:
#       - name: example helper
#         kind: helper
#         path: plugins/example_plugin/bin
#         binaries:                 # one compiled file per platform
#           linux-x64: { file: example_linux_x64, sha256: <64 hex digits> }
#         children: [ ... ]         # modules compiled into the helper
#
# Each binary becomes a component of its own, kind `binary`, inside the one that lists it.
# A digest describes one file, and a helper built for four platforms is four files.
module Sbom
  module Extension

    class Error < RuntimeError; end

    KINDS = %w[plugin helper module].freeze
    KEYS = %w[name kind path version purl license notes binaries children].freeze

    # One printable line with something visible in it
    TEXT = /\A[[:print:]]*[[:graph:]][[:print:]]*\z/

    PURL = %r{\Apkg:[a-z][a-z0-9.+-]*/[^\s]+\z}
    PLATFORM = /\A[a-z0-9]+(?:-[a-z0-9_]+)*\z/
    FILE = /\A[A-Za-z0-9._-]+\z/
    SHA256 = /\A[0-9a-f]{64}\z/

    module_function

    def components(list, at = 'components')
      raise Error, "#{at} must be a list" unless list.is_a?( Array )

      list.each_with_index.map { |data, index| component( data, "#{at}[#{index}]" ) }
    end

    def component(data, at)
      raise Error, "#{at} must be a mapping" unless data.is_a?( Hash )

      data = data.transform_keys( &:to_s )
      unknown = data.keys - KEYS
      raise Error, "#{at} has unknown keys: #{unknown.sort.join( ', ' )}" unless unknown.empty?

      kind = data['kind']
      raise Error, "#{at}.kind must be one of #{KINDS.join( ', ' )}" unless KINDS.include?( kind )

      path = text( data, 'path', at, required: true )
      version = text( data, 'version', at )

      Component.new(
        name: text( data, 'name', at, required: true ),
        kind: kind,
        path: path,
        version: version,
        purl: matching( data, 'purl', PURL, 'a package URL', at ),
        license: license( data, at ),
        notes: text( data, 'notes', at ),
        children: binaries( data['binaries'], path, version, "#{at}.binaries" ) +
          (data['children'].nil? ? [] : components( data['children'], "#{at}.children" ))
      )
    end

    # Sorted by platform, so the order a build wrote them in cannot reorder a document
    def binaries(data, path, version, at)
      return [] if data.nil?
      raise Error, "#{at} must be a mapping of platform to file" unless data.is_a?( Hash )

      data.transform_keys( &:to_s ).sort.map do |platform, file|
        raise Error, "#{at} names a platform that is not a platform: #{platform.inspect}" unless platform.match?( PLATFORM )

        binary( file, platform, path, version, "#{at}.#{platform}" )
      end
    end

    def binary(data, platform, path, version, at)
      data = data.transform_keys( &:to_s ) if data.is_a?( Hash )
      unless data.is_a?( Hash ) && data.keys.sort == %w[file sha256]
        raise Error, "#{at} must give exactly file and sha256"
      end
      raise Error, "#{at}.file must be a file name" unless data['file'].is_a?( String ) && data['file'].match?( FILE )
      raise Error, "#{at}.sha256 must be 64 lowercase hex digits" unless data['sha256'].is_a?( String ) && data['sha256'].match?( SHA256 )

      Component.new(
        name: data['file'],
        kind: 'binary',
        path: "#{path}/#{data['file']}",
        version: version,
        hashes: { 'SHA-256' => data['sha256'] },
        platform: platform
      )
    end

    def text(data, key, at, required: false)
      value = data[key]
      return nil if value.nil? && !required
      raise Error, "#{at}.#{key} must be one line of text" unless value.is_a?( String ) && value.match?( TEXT )

      value
    end

    # Its grammar only. An identifier not on SPDX's list reaches the schema validation.
    def license(data, at)
      value = data['license']
      return nil if value.nil?
      raise Error, "#{at}.license must be an SPDX expression, not #{value.inspect}" unless License.expression?( value )

      value
    end

    def matching(data, key, pattern, description, at)
      value = data[key]
      return nil if value.nil?
      raise Error, "#{at}.#{key} must be #{description}, not #{value.inspect}" unless value.is_a?( String ) && value.match?( pattern )

      value
    end

  end
end
