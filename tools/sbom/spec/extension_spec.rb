# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for reading the components a profile adds.
#
# They come from another build as data, so anything malformed has to stop generation with
# a message that says where. A component that was half understood would be published
# describing something it is not.

require 'json'

require_relative '../extension'
require_relative 'golden/fixture'

describe Sbom::Extension do

  let(:plugin) { described_class.components( [SbomGoldenFixture::PLUGIN] ).first }
  let(:helper) { plugin.children.first }

  describe 'reading a plugin build’s description' do
    it 'keeps each component’s facts' do
      expect( [plugin.name, plugin.kind, plugin.path, plugin.version, plugin.purl, plugin.license] )
        .to eq(['example_plugin', 'plugin', 'plugins/example_plugin', '2.0.0', 'pkg:generic/example/example_plugin@2.0.0', nil])
    end

    it 'nests the helper inside the plugin, and its modules inside the helper' do
      expect( helper.kind ).to eq('helper')
      expect( helper.children.select { |c| c.kind == 'module' }.map( &:name ) ).to eq(['stdlib', 'gopkg.in/yaml.v3'])
    end

    it 'makes each binary a component of its own, sorted by platform, before the modules' do
      binaries = helper.children.take( 2 )

      expect( binaries.map( &:kind ) ).to eq(%w[binary binary])
      expect( binaries.map( &:platform ) ).to eq(%w[linux-x64 windows-x64])
      expect( binaries.first.hashes ).to eq({ 'SHA-256' => 'a' * 64 })
      expect( binaries.first.path ).to eq('plugins/example_plugin/bin/example_plugin_linux_x64')
      expect( binaries.first.version ).to eq('2.0.0')
    end

    it 'reads the same description from JSON, as a plugin build writes it' do
      from_json = described_class.components( [JSON.parse( JSON.generate( SbomGoldenFixture::PLUGIN ) )] ).first

      expect( from_json.to_a.map( &:ref ) ).to eq(plugin.to_a.map( &:ref ))
    end

    it 'takes symbol keys too' do
      component = described_class.component( { name: 'x', kind: 'module', path: 'p' }, 'c' )

      expect( component.name ).to eq('x')
    end
  end

  describe 'refusing a description it cannot use' do
    def with(changes) = SbomGoldenFixture::PLUGIN.merge( changes )

    def helper_with(changes)
      with( 'children' => [SbomGoldenFixture::PLUGIN['children'].first.merge( changes )] )
    end

    {
      'a list that is not a list' => [{}, /components must be a list/],
      'a component that is not a mapping' => [['plugin'], /components\[0\] must be a mapping/],
      'an unknown key' => [[{ 'name' => 'x', 'kind' => 'plugin', 'path' => 'p', 'colour' => 'red' }], /unknown keys: colour/],
      'a kind Ceedling gives its own components' => [[{ 'name' => 'x', 'kind' => 'gem', 'path' => 'p' }], /kind must be one of/],
      'no name' => [[{ 'kind' => 'plugin', 'path' => 'p' }], /\.name must be one line/],
      'a blank name' => [[{ 'name' => ' ', 'kind' => 'plugin', 'path' => 'p' }], /\.name must be one line/],
      'a name of two lines' => [[{ 'name' => "a\nb", 'kind' => 'plugin', 'path' => 'p' }], /\.name must be one line/],
      'no path' => [[{ 'name' => 'x', 'kind' => 'plugin' }], /\.path must be one line/],
      'a version that is not text' => [[{ 'name' => 'x', 'kind' => 'plugin', 'path' => 'p', 'version' => 2 }], /\.version must be one line/]
    }.each do |description, (data, message)|
      it "refuses #{description}" do
        expect { described_class.components( data ) }.to raise_error(described_class::Error, message)
      end
    end

    {
      'a PURL that is not one' => [{ 'purl' => 'example_plugin@2.0.0' }, /\.purl must be a package URL/],
      'a PURL with a space' => [{ 'purl' => 'pkg:generic/a b' }, /\.purl must be a package URL/],
      'a license with characters no expression has' => [{ 'license' => 'MIT; rm -rf' }, /\.license must be an SPDX expression/],
      'a license that breaks the grammar' => [{ 'license' => 'MIT AND' }, /\.license must be an SPDX expression/],
      'children that are not a list' => [{ 'children' => {} }, /components\[0\]\.children must be a list/]
    }.each do |description, (changes, message)|
      it "refuses #{description}" do
        expect { described_class.components( [with( changes )] ) }.to raise_error(described_class::Error, message)
      end
    end

    {
      'binaries that are not a mapping' => [['a'], /binaries must be a mapping/],
      'a platform that is not one' => [{ 'Linux x64' => { 'file' => 'f', 'sha256' => 'a' * 64 } }, /not a platform/],
      'a binary missing its hash' => [{ 'linux-x64' => { 'file' => 'f' } }, /exactly file and sha256/],
      'a binary with more than its file and hash' => [{ 'linux-x64' => { 'file' => 'f', 'sha256' => 'a' * 64, 'md5' => 'x' } }, /exactly file and sha256/],
      'a file name with a directory' => [{ 'linux-x64' => { 'file' => 'bin/f', 'sha256' => 'a' * 64 } }, /\.file must be a file name/],
      'a short hash' => [{ 'linux-x64' => { 'file' => 'f', 'sha256' => 'a' * 63 } }, /\.sha256 must be 64/],
      'an uppercase hash' => [{ 'linux-x64' => { 'file' => 'f', 'sha256' => 'A' * 64 } }, /\.sha256 must be 64/]
    }.each do |description, (binaries, message)|
      it "refuses #{description}" do
        expect { described_class.components( [helper_with( 'binaries' => binaries )] ) }
          .to raise_error(described_class::Error, message)
      end
    end

    it 'says where in the tree the problem is' do
      expect { described_class.components( [helper_with( 'binaries' => ['a'] )] ) }
        .to raise_error(described_class::Error, /\Acomponents\[0\]\.children\[0\]\.binaries /)
    end
  end

end
