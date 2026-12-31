# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for the build record Ceedling generates for itself.

require 'digest'
require 'fileutils'
require 'tmpdir'
require 'yaml'
require_relative '../generator'

describe BuildInfoGenerator do
  root = File.expand_path( File.join( __dir__, '..', '..', '..' ) )

  around(:each) do |example|
    Dir.mktmpdir { |dir| @root = dir; example.run }
  end

  # A repository with two committed plugins and a version, as small as the generator allows
  before(:each) do
    ['beep', 'gcov'].each do |name|
      FileUtils.mkdir_p( File.join( @root, 'plugins', name ) )
      File.write( File.join( @root, 'plugins', name, 'README.md' ), name )
    end
    FileUtils.mkdir_p( File.join( @root, 'lib' ) )
    File.write( File.join( @root, 'lib', 'version.rb' ), "module Ceedling; module Version; TAG = '1.2.4'; end; end\n" )
    File.write( File.join( @root, 'Gemfile.lock' ), "locked\n" )

    git( 'init', '--quiet' )
    git( 'add', '.' )
    git( '-c', 'user.name=Spec', '-c', 'user.email=spec@example.com', '-c', 'commit.gpgsign=false', 'commit', '--quiet', '-m', 'Fixture' )
  end

  def git(*arguments)
    output, status = Open3.capture2e( 'git', '-C', @root, *arguments )
    raise output unless status.success?

    return output.strip
  end

  def generator
    return described_class.new( @root, ref: 'v1.2.4', time: Time.utc( 2026, 12, 10, 19 ) )
  end

  it 'records Ceedling as the only product' do
    products = generator.record['products']

    expect( products.length ).to eq( 1 )
    expect( products.first ).to include(
      'name' => 'Ceedling', 'version' => '1.2.4', 'ref' => 'v1.2.4', 'commit' => git( 'rev-parse', 'HEAD' )
    )
  end

  it 'lists every committed plugin at the version of Ceedling' do
    expect( generator.record['products'].first['plugins'] ).to eq( [
      { 'name' => 'beep', 'version' => '1.2.4', 'source' => '', 'commit' => '' },
      { 'name' => 'gcov', 'version' => '1.2.4', 'source' => '', 'commit' => '' }
    ] )
  end

  # A repackaging build adds its own plugins to the same directory
  it 'leaves out a plugin added to the checkout without being committed' do
    FileUtils.mkdir_p( File.join( @root, 'plugins', 'added' ) )
    File.write( File.join( @root, 'plugins', 'added', 'README.md' ), 'added' )

    expect( generator.record['products'].first['plugins'].map { |p| p['name'] } ).to eq( ['beep', 'gcov'] )
  end

  it 'records how the build was made, leaving repackaging inputs blank' do
    expect( generator.record['build'] ).to eq( {
      'inputs'          => { 'ceedling_ref' => '', 'plugin_source' => '' },
      'at'              => '2026-12-10T19:00:00Z',
      'ruby'            => RUBY_VERSION,
      'lockfile_sha256' => Digest::SHA256.hexdigest( "locked\n" )
    } )
  end

  it 'writes a record the packaged reader accepts unchanged' do
    filepath = generator.write

    expect( filepath ).to eq( File.join( @root, 'build_info.yml' ) )
    expect( BuildInfo.read( filepath ).validate!.to_h ).to eq( generator.record )
  end

  it 'fails outside a Git checkout' do
    FileUtils.rm_rf( File.join( @root, '.git' ) )

    expect { generator.record }.to raise_error( described_class::Error, /git .* failed/ )
  end

  # RubyGems shows the gemspec's license and `ceedling version` the record's
  it 'states the license the gemspec does' do
    gemspec = Gem::Specification.load( File.join( root, 'ceedling.gemspec' ) )

    expect( [generator.record['products'].first['license']['id']] ).to eq( gemspec.licenses )
  end

  # The record claims support for what CI tests, and this is all that connects the two
  it 'claims support for exactly the Rubies in the CI test matrices' do
    jobs = YAML.load_file( File.join( root, '.github', 'workflows', 'ci.yml' ) )['jobs']
    tested = jobs.values.flat_map { |job| job.dig( 'strategy', 'matrix', 'ruby' ) || [] }.uniq.sort

    expect( described_class::SUPPORTED['ruby'] ).to eq( tested )
  end
end
