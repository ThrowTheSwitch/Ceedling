# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for reading the gemspec, the one Sources input a profile chooses.
#
# The rest of Sources reads Git, headers and license files from a real checkout, which the
# generator's own run in CI exercises. Which gemspec it reads is the part a profile changes,
# so that is the part specified here, against files in a temporary directory.

require 'tmpdir'

require_relative '../sources'

describe Sbom::Sources do

  def gemspec_file(dir, filename, name)
    File.write( File.join( dir, filename ), <<~RUBY )
      Gem::Specification.new do |s|
        s.name = '#{name}'
        s.version = '1.0.0'
        s.summary = 'fixture'
        s.authors = ['fixture']
        s.files = []
      end
    RUBY
  end

  it 'reads ceedling.gemspec unless told otherwise' do
    Dir.mktmpdir do |dir|
      gemspec_file( dir, 'ceedling.gemspec', 'ceedling' )

      expect( described_class.new( dir ).gemspec.name ).to eq('ceedling')
    end
  end

  it 'reads the gemspec it is given, relative to the root' do
    Dir.mktmpdir do |dir|
      gemspec_file( dir, 'ceedling.gemspec', 'ceedling' )
      gemspec_file( dir, 'example.gemspec', 'example-repack' )

      expect( described_class.new( dir ).gemspec( 'example.gemspec' ).name ).to eq('example-repack')
    end
  end

  it 'refuses a gemspec it cannot load, naming it' do
    Dir.mktmpdir do |dir|
      expect { described_class.new( dir ).gemspec( 'absent.gemspec' ) }
        .to raise_error(described_class::Error, /absent\.gemspec/)
    end
  end

end
