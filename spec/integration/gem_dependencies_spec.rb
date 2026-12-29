# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'bundler'

# ceedling.gemspec and the Gemfile declare the same gems by hand, for different readers.
# The gemspec tells RubyGems what a user installs and names the gems the packaged suites
# need. The Gemfile builds the contributor's environment, and Gemfile.lock resolves it.
#
# Nothing else connects the two. A self-test gem missing from the Gemfile is missing from
# Gemfile.lock too, so tooling that takes exact versions from there would not find one.
describe 'Gem dependency declarations (integration)' do

  root = File.expand_path( File.join( __dir__, '..', '..' ) )

  before(:all) do
    # Both files use paths relative to the root. The gemspec sweeps the working
    # directory for its file list, and Bundler resolves the Gemfile from it.
    Dir.chdir( root ) do
      @gemspec  = Gem::Specification.load( 'ceedling.gemspec' )
      @gemfile  = Bundler::Dsl.evaluate( 'Gemfile', 'Gemfile.lock', {} ).dependencies.to_h { |d| [d.name, d] }
      @lockfile = Bundler::LockfileParser.new( File.read( 'Gemfile.lock', encoding: 'UTF-8' ) )
    end
  end

  it 'mirrors every runtime dependency in the Gemfile with the same constraint' do
    @gemspec.runtime_dependencies.each do |dependency|
      expect( @gemfile ).to include( dependency.name )
      expect( @gemfile[dependency.name].requirement ).to eq( dependency.requirement )
    end
  end

  it 'mirrors every self-test gem in the Gemfile with the same constraint' do
    expect( @gemspec.development_dependencies ).not_to be_empty

    @gemspec.development_dependencies.each do |dependency|
      expect( @gemfile ).to include( dependency.name )
      expect( @gemfile[dependency.name].requirement ).to eq( dependency.requirement )
    end
  end

  # The reverse of the two checks above. Dropping a self-test gem from the gemspec alone
  # breaks nothing here, only a suite run from an installed gem, where the Gemfile is not used.
  it 'declares every Gemfile gem in the gemspec, apart from tools only a contributor uses' do
    contributor_only = ['bundler', 'simplecov', 'parallel_tests']
    ungated = @gemfile.values.select( &:should_include? ).map( &:name )

    expect( @gemspec.dependencies.map( &:name ) ).to match_array( ungated - contributor_only )
  end

  it 'locks every self-test gem to a version its constraint allows' do
    locked = @lockfile.specs.to_h { |spec| [spec.name, spec.version] }

    @gemspec.development_dependencies.each do |dependency|
      expect( locked ).to include( dependency.name )
      expect( dependency.requirement ).to be_satisfied_by( locked[dependency.name] )
    end
  end

  # `should_include?` is Bundler's answer for an `install_if:` gate. A gated gem is absent
  # from an ordinary install, so a suite that needs one could not run there.
  it 'never declares a gated gem as a self-test gem' do
    names = @gemspec.development_dependencies.map( &:name )

    expect( names.reject { |name| @gemfile[name].should_include? } ).to be_empty
  end
end
