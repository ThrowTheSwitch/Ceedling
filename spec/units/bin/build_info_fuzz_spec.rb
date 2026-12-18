# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'yaml'
require 'build_info'

# versionator.rb's bare requires resolve only with lib/ceedling/ on the load path, as in
# bin/ceedling's own bootstrap
here = File.dirname( __FILE__ )
$LOAD_PATH << File.join( here, '../../../lib/ceedling' )
$LOAD_PATH << File.join( here, '../../../lib' )

require 'versionator'

# Fuzz specs for reading a build record. Every command reads the record of the installation
# it runs, which may be damaged, hand edited, or written by a newer Ceedling. Whatever the file
# holds, reading it may refuse it but must never fail any other way, and everything taken from
# it for the console must be one printable line.
#
# The record's file is stood in for, so every run reads what File.read would give for the
# bytes written, without the disk.
#
# The inputs are random but repeatable. Set BUILD_INFO_FUZZ_SEED to try others, and
# BUILD_INFO_FUZZ_RUNS for more of them. A failure names the seed that found it.
describe 'Reading a fuzzed build record' do
  def seed
    return Integer( ENV.fetch( 'BUILD_INFO_FUZZ_SEED', '1475' ) )
  end

  def runs
    return Integer( ENV.fetch( 'BUILD_INFO_FUZZ_RUNS', '300' ) )
  end

  # Text YAML reads as something other than a string, text a terminal acts on, and text
  # that looks like a record's own values
  let(:awkward) do [
    '', ' ', "\u00A0", "\t", "a\nb", "a\rb", "\e[31mred", "\u0000", "a\u2028b", "\u0085", "\u200B", "\u202E",
    'é', '😀', '0123', '1234567', '3.10', '1e3', 'yes', 'null', '~', 'true', ':sym', '0x1F', '- a', 'a: b',
    '{', '&x', '*x', '!tag', '#c', "'", '"', '\\', '1.2.4', 'linux', 'linux-arm64', '3.3', 'MIT License'
  ] end

  let(:random) { Random.new( seed ) }

  let(:root) { File.expand_path( '/ceedling' ) }

  before(:each) do
    allow(Installation).to receive(:new).with( root ).and_return( instance_double( Installation, version: '1.2.4', root: root ) )
    allow(File).to receive(:exist?).with( File.join( root, GIT_COMMIT_SHA_FILENAME ) ).and_return( true )
    allow(File).to receive(:read).with( File.join( root, GIT_COMMIT_SHA_FILENAME ) ).and_return( "abc1234\n" )
    allow(File).to receive(:exist?).with( File.join( root, BuildInfo::FILENAME ) ).and_return( true )
  end

  # The record's file holds these bytes, as File.read in UTF-8 gives them
  def write_record(bytes)
    allow(File).to receive(:read).with( File.join( root, BuildInfo::FILENAME ), encoding: 'UTF-8' ) { bytes.dup.force_encoding( 'UTF-8' ) }
  end

  def text
    return case random.rand( 3 )
           when 0 then awkward.sample( random: random )
           when 1 then Array.new( random.rand( 0..10 ) ) { random.rand( 0x20..0x7E ) }.pack( 'U*' )
           else Array.new( random.rand( 0..6 ) ) { [random.rand( 0..0x1F ), random.rand( 0x20..0x7E ), random.rand( 0xA0..0x2FFF )].sample( random: random ) }.pack( 'U*' )
           end
  end

  def texts
    return Array.new( random.rand( 0..3 ) ) { text }
  end

  def product
    return {
      'name' => text, 'version' => text, 'repository' => text, 'ref' => text, 'commit' => text,
      'license'   => { 'id' => text, 'summary' => text },
      'supported' => { 'ruby' => texts, 'platforms' => texts },
      'plugins'   => Array.new( random.rand( 0..2 ) ) { { 'name' => text, 'version' => text, 'source' => text, 'commit' => text } }
    }
  end

  def record
    return {
      'format_revision' => BuildInfo::FORMAT_REVISION,
      'products'        => Array.new( random.rand( 1..3 ) ) { product },
      'build'           => { 'inputs' => { 'ceedling_ref' => text, 'plugin_source' => text }, 'at' => text, 'ruby' => text, 'lockfile_sha256' => text }
    }
  end

  # Anything YAML can hold, to stand in for a value of the wrong kind
  def anything(depth=0)
    return text if depth > 2

    return [
      -> { nil }, -> { random.rand( 100_000 ) }, -> { random.rand }, -> { true }, -> { text },
      -> { Array.new( random.rand( 0..2 ) ) { anything( depth + 1 ) } },
      -> { Array.new( random.rand( 0..2 ) ) { [text, anything( depth + 1 )] }.to_h }
    ].sample( random: random ).call
  end

  # Every place in a nested value, as the keys and indexes that lead to it
  def places(value, path=[])
    inside = case value
             when Hash  then value.flat_map { |key, inner| places( inner, path + [key] ) }
             when Array then value.each_with_index.flat_map { |inner, index| places( inner, path + [index] ) }
             else []
             end
    return [path] + inside
  end

  # A record with a few of its values deleted or replaced by anything at all
  def damaged(content)
    random.rand( 1..3 ).times do
      path = places( content ).reject( &:empty? ).sample( random: random )
      break if path.nil?

      parent = path.length > 1 ? content.dig( *path[0..-2] ) : content
      if random.rand( 3 ).zero?
        parent.is_a?( Hash ) ? parent.delete( path.last ) : parent.delete_at( path.last )
      else
        parent[path.last] = anything
      end
    end
    return content
  end

  # The file's text, sometimes made into something that is not YAML or not a record at all
  def file_text(content)
    yaml = YAML.dump( content )
    return case random.rand( 8 )
           when 0 then yaml.bytes.map { |byte| random.rand( 30 ).zero? ? random.rand( 256 ) : byte }.pack( 'C*' )
           when 1 then yaml[0, random.rand( 0..yaml.length )]
           when 2 then yaml.sub( /^products:/, 'products: &all' ) + "copy: *all\n"
           when 3 then "\uFEFF#{yaml}---\nnext: document\n"
           when 4 then yaml.gsub( /: "/, ': !ruby/object:Object "' )
           when 5 then ('[' * random.rand( 1..500 )) + (']' * random.rand( 0..500 ))
           else yaml
           end
  end

  def printable?(value)
    return BuildInfo::Schema.line?( value )
  end

  def each_case
    runs.times do |run|
      content = random.rand( 4 ).zero? ? record : damaged( record )
      content['format_revision'] = [anything, text].sample( random: random ) if random.rand( 10 ).zero?
      written = file_text( content )
      write_record( written )

      yield written
    rescue RSpec::Expectations::ExpectationNotMetError => e
      raise e.exception( "#{e.message}\n\nRun #{run + 1} of seed #{seed} wrote:\n#{written.inspect}" )
    end
  end

  # The record, or nil when it is refused
  def read
    return BuildInfo.find( root )
  rescue BuildInfo::Error
    return nil
  end

  it 'either reads a record or refuses it, and never fails otherwise' do
    each_case do
      expect { read }.not_to raise_error
    end
  end

  it 'always gives the installation a printable name' do
    each_case do
      expect( BuildInfo.product_name( root ) ).to satisfy( 'be one printable line' ) { |name| printable?( name ) }
    end
  end

  it 'reports a version with only printable lines, and says why it left a record out' do
    each_case do
      versionator = Versionator.new( root )

      versionator.products.each do |name, build|
        expect( name ).to satisfy( 'be one printable line' ) { |value| printable?( value ) }
        expect( build ).to satisfy( 'be blank or one printable line' ) { |value| value.empty? || printable?( value ) }
      end
      expect( versionator.licenses.flatten ).to all( satisfy( 'be one printable line' ) { |value| printable?( value ) } )
      expect( versionator.build_info_problem ).to satisfy( 'be nil or one printable line' ) { |value| value.nil? || printable?( value ) }
    end
  end

  it 'validates a record it reads, raising only its own error when the record breaks the schema' do
    each_case do
      info = read
      next if info.nil?

      if info.problems.empty?
        expect( info.validate! ).to equal( info )
      else
        expect { info.validate! }.to raise_error( BuildInfo::Error, /breaks its schema/ )
      end
    end
  end

  it 'reads back a valid record exactly as it was written, whatever its text looks like' do
    runs.times do
      content = record
      content['products'].each do |entry|
        ['name', 'version'].each { |key| entry[key] = 'Product' unless printable?( entry[key] ) }
        entry['license']['summary'] = 'MIT License' unless printable?( entry['license']['summary'] )
        entry['supported'] = { 'ruby' => [], 'platforms' => [] }
      end
      write_record( YAML.dump( content ) )

      info = BuildInfo.find( root )

      expect( info.to_h ).to eq( content ), "seed #{seed} wrote:\n#{YAML.dump( content )}"
      expect( info.problems ).to be_empty, "seed #{seed} wrote:\n#{YAML.dump( content )}"
    end
  end
end
