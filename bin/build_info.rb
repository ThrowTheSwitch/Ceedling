# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'yaml'

# The build record a released gem carries in its root: which products the gem holds, the
# commit each was built from, its license in brief, and how the gem was assembled. The
# schema is documented in docs/mkdocs/development/build-record.md.
#
# Ceedling may be repackaged inside another product's gem, with more than Ceedling in it.
# The record is what lets that gem name itself and Ceedling both, while Ceedling knows
# nothing of the products that package it.
#
# Two kinds of caller read it, with different needs:
#
#   - The command line reads whatever installation it runs or selects, which may be older
#     or newer than itself. .read() refuses only a record it cannot interpret.
#   - A build pipeline checks the record it just wrote. #validate! holds that record to
#     every rule in the schema.
#
# Release tooling loads this file by itself, so it depends on nothing else in Ceedling.
class BuildInfo

  class Error < RuntimeError; end

  FILENAME = 'build_info.yml'

  # Changes only when a reader of the old format would misread the new one
  FORMAT_REVISION = '1'

  # What a Ceedling with no build record calls itself
  DEFAULT_PRODUCT_NAME = 'Ceedling'

  # Length of an abbreviated commit. Fixed, since Git's own varies by repository.
  SHORT_COMMIT_LENGTH = 8

  # The fields a record must have, and the check that it has them
  module Schema

    # A nested Hash is a mapping, an Array holds the shape of each list item, and :text is
    # a string. Every field is required. One that does not apply is blank.
    PRODUCT = {
      'name'       => :text,
      'version'    => :text,
      'repository' => :text,
      'ref'        => :text,
      'commit'     => :text,
      'license'    => { 'id' => :text, 'summary' => :text },
      'supported'  => { 'ruby' => [:text], 'platforms' => [:text] },
      'plugins'    => [{ 'name' => :text, 'version' => :text, 'source' => :text, 'commit' => :text }]
    }.freeze

    RECORD = {
      'format_revision' => :text,
      'products'        => [PRODUCT],
      'build'           => {
        'inputs'          => { 'ceedling_ref' => :text, 'plugin_source' => :text },
        'at'              => :text,
        'ruby'            => :text,
        'lockfile_sha256' => :text
      }
    }.freeze

    # Every departure of a value from a shape, each naming its place in the record
    def self.problems(value, shape=RECORD, path=nil)
      case shape
      when Hash  then mapping_problems( value, shape, path )
      when Array then list_problems( value, shape.first, path )
      else value.is_a?( String ) ? [] : ["`#{path}` is not text"]
      end
    end

    def self.mapping_problems(value, shape, path)
      return ["`#{path}` is not a mapping"] unless value.is_a?( Hash )

      return shape.flat_map do |key, inner|
        field = [path, key].compact.join( '.' )
        value.key?( key ) ? problems( value[key], inner, field ) : ["`#{field}` is missing"]
      end
    end

    def self.list_problems(value, shape, path)
      return ["`#{path}` is not a list"] unless value.is_a?( Array )

      return value.each_with_index.flat_map { |item, i| problems( item, shape, "#{path}[#{i}]" ) }
    end

    private_class_method :mapping_problems, :list_problems
  end

  # The record in an installation's root, or nil for one that has none, such as a checkout
  def self.find(root_path)
    filepath = File.join( root_path, FILENAME )
    return File.exist?( filepath ) ? read( filepath ) : nil
  end

  # What an installation calls itself, for output that has no use for the rest of the record
  def self.product_name(root_path)
    record = find( root_path )
    return record.nil? ? DEFAULT_PRODUCT_NAME : record.product_name
  rescue Error
    return DEFAULT_PRODUCT_NAME
  end

  def self.read(filepath)
    return new( parse( File.read( filepath, encoding: 'UTF-8' ) ) )
  rescue SystemCallError, Psych::SyntaxError => e
    raise Error, "It could not be read: #{e.message}"
  end

  # Every scalar is taken as the text it was written as. YAML's own typing would turn an
  # unquoted commit of only digits into a number, and 3.10 into 3.1.
  def self.parse(content)
    document = YAML.parse( content )
    return document ? plain( document.root ) : nil
  end

  def self.plain(node)
    case node
    when Psych::Nodes::Mapping  then node.children.each_slice( 2 ).to_h { |key, value| [plain( key ), plain( value )] }
    when Psych::Nodes::Sequence then node.children.map { |child| plain( child ) }
    when Psych::Nodes::Scalar   then node.value
    else raise Error, 'It uses a YAML alias, which the format does not allow'
    end
  end
  private_class_method :plain

  # The record as plain nested hashes, for a build that ingests one into its own
  attr_reader :to_h

  def initialize(content)
    raise Error, 'It is not a build record' unless content.is_a?( Hash )

    revision = content['format_revision']
    unless revision == FORMAT_REVISION
      raise Error, "It uses format revision '#{revision}', and this Ceedling reads revision '#{FORMAT_REVISION}'"
    end

    @to_h = content
    raise Error, 'It names no product' unless named_products?
  end

  # Every product in the gem. The first is the one the user installed, and each later one
  # is a component of the one before it.
  def products
    return @to_h['products']
  end

  def product_name
    return products.first['name']
  end

  # [[name, "<version>-<commit>"], ...] in record order
  def product_builds
    return products.map do |product|
      commit = product['commit'].to_s[0, SHORT_COMMIT_LENGTH].to_s
      [product['name'], [product['version'], commit].reject { |part| part.to_s.empty? }.join( '-' )]
    end
  end

  # [[name, license summary], ...] in record order. An older record may hold no licenses,
  # and a product without one is left out.
  def product_licenses
    return products.filter_map do |product|
      summary = product['license'].is_a?( Hash ) ? product['license']['summary'].to_s.strip : ''
      [product['name'], summary] unless summary.empty?
    end
  end

  # Every way the record departs from the schema, in words
  def problems
    shape = Schema.problems( @to_h )

    # These look inside values, so the values must first be known to have the right shape
    return shape.empty? ? license_problems() + supported_problems() : shape
  end

  def validate!
    found = problems()
    return self if found.empty?

    raise Error, "The build record breaks its schema:\n  - #{found.join( "\n  - " )}"
  end

  private

  def named_products?
    return false unless products.is_a?( Array ) && !products.empty?
    return products.all? { |product| product.is_a?( Hash ) && product['name'].is_a?( String ) && !product['name'].empty? }
  end

  # `ceedling version` prints the summary, on a line of its own. The identifier may be blank,
  # since a license can be in use before it has one.
  def license_problems
    return products.each_with_index.filter_map do |product, i|
      summary = product['license']['summary']
      next "`products[#{i}].license.summary` is blank" if summary.strip.empty?
      next "`products[#{i}].license.summary` is more than one line" if summary.strip.include?( "\n" )
    end
  end

  # A product supports no more than the component it is built around does
  def supported_problems
    return products.each_cons( 2 ).flat_map do |outer, inner|
      ['ruby', 'platforms'].flat_map { |list| claim_problems( outer, inner, list ) }
    end
  end

  def claim_problems(outer, inner, list)
    claimed, allowed = outer['supported'][list], inner['supported'][list]

    # An empty list makes no claim, so there is nothing to compare with it
    return [] if allowed.empty?

    # The first product's list is the one that applies, so leaving it blank would drop a claim
    # the component makes. Blank in between, it would end the comparison with the products below.
    return ["#{outer['name']} lists nothing it supports (#{list}), though #{inner['name']} does"] if claimed.empty?

    return claimed.reject { |entry| within?( entry, allowed, list ) }.map do |entry|
      "#{outer['name']} claims support for '#{entry}' (#{list}), which #{inner['name']} does not"
    end
  end

  # 'linux-arm64' is within 'linux'. Ruby series have no such families and must match.
  def within?(entry, allowed, list)
    return allowed.include?( entry ) || (list == 'platforms' && allowed.include?( entry.split( '-' ).first ))
  end

end
