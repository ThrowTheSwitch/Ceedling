# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'build_info'

describe BuildInfo do
  # Not text, nothing to see (a no-break space is not trimmed as a space is), or more than
  # one line. A lone carriage return overwrites the line it is printed on.
  UNPRINTABLE_SUMMARIES = [['a', 'b'], { 'en' => 'a' }, '', ' ', "\u00A0", "a\nb", "a\rb", "a\u0085b", "a\u2028b"].freeze

  def plugin(name, version)
    return { 'name' => name, 'version' => version, 'source' => '', 'commit' => '' }
  end

  def product(name, version, commit: '', license: { 'id' => 'MIT', 'summary' => 'MIT License' }, ruby: ['3.3', '3.4'], platforms: ['linux'])
    return {
      'name' => name, 'version' => version, 'repository' => '', 'ref' => '', 'commit' => commit, 'license' => license,
      'supported' => { 'ruby' => ruby, 'platforms' => platforms },
      'plugins' => [plugin( 'beep', version )]
    }
  end

  def record(*products)
    return {
      'format_revision' => '1',
      'products' => products,
      'build' => { 'inputs' => { 'ceedling_ref' => '', 'plugin_source' => '' }, 'at' => '', 'ruby' => '', 'lockfile_sha256' => '' }
    }
  end

  # An enclosing product, then the Ceedling it packages
  def two_products(outer={}, inner={})
    return record( product( 'Outer', '2.0.0', **outer ), product( 'Ceedling', '1.2.4', **inner ) )
  end

  # The record's file as File gives it, on no disk: nil for none, or its text
  def stub_record(root, text)
    filepath = File.join( root, described_class::FILENAME )
    allow(File).to receive(:exist?).with( filepath ).and_return( !text.nil? )
    allow(File).to receive(:read).with( filepath, encoding: 'UTF-8' ).and_return( text.dup.force_encoding( 'UTF-8' ) ) unless text.nil?
  end

  describe '.find' do
    let(:root) { File.expand_path( '/ceedling' ) }

    it 'finds nothing in an installation without a record' do
      stub_record( root, nil )

      expect( described_class.find( root ) ).to be_nil
    end

    it 'reads the record in an installation\'s root' do
      stub_record( root, YAML.dump( two_products ) )

      expect( described_class.find( root ).products.map { |p| p['name'] } ).to eq( ['Outer', 'Ceedling'] )
    end

    it 'refuses a file that is not YAML' do
      stub_record( root, "products: [\n" )

      expect { described_class.find( root ) }.to raise_error( described_class::Error, /could not be read/ )
    end

    it 'refuses a file it cannot read, saying why' do
      stub_record( root, '' )
      allow(File).to receive(:read).and_raise( Errno::EACCES, File.join( root, described_class::FILENAME ) )

      expect { described_class.find( root ) }.to raise_error( described_class::Error, /could not be read: Permission denied/ )
    end

    it 'refuses an empty file' do
      stub_record( root, '' )

      expect { described_class.find( root ) }.to raise_error( described_class::Error, /not a build record/ )
    end
  end

  describe '.parse' do
    # YAML reads these as an octal number, an integer, a float, and a float
    ['0123456', '1234567', '12e5678', '3.10'].each do |text|
      it "keeps an unquoted #{text} as the text written" do
        expect( described_class.parse( "value: #{text}" ) ).to eq( { 'value' => text } )
      end
    end

    it 'refuses an alias' do
      expect { described_class.parse( "a: &x [1]\nb: *x\n" ) }.to raise_error( described_class::Error, /alias/ )
    end
  end

  describe '.new' do
    it 'refuses a revision it does not know, naming both' do
      content = two_products.merge( 'format_revision' => '2' )

      expect { described_class.new( content ) }.to raise_error( described_class::Error, /revision '2'.*revision '1'/ )
    end

    it 'refuses a revision that only begins with the one it reads' do
      ['10', '1.1', ' 1'].each do |revision|
        content = two_products.merge( 'format_revision' => revision )

        expect { described_class.new( content ) }.to raise_error( described_class::Error, /this Ceedling reads revision '1'/ ), revision.inspect
      end
    end

    it 'refuses a revision it cannot print without quoting it' do
      content = two_products.merge( 'format_revision' => "2\e[2J" )

      expect { described_class.new( content ) }.to raise_error( described_class::Error ) { |error|
        expect( error.message ).to eq( "It uses an unknown format revision, and this Ceedling reads revision '1'" )
      }
    end

    it 'refuses a record with no products' do
      expect { described_class.new( record ) }.to raise_error( described_class::Error, /names no product/ )
    end

    it 'refuses a product with no name' do
      expect { described_class.new( record( product( '', '1.0.0' ) ) ) }.to raise_error( described_class::Error, /product 1 has no name/ )
    end

    # Every product's name is printed, the later ones by `ceedling version`
    it 'refuses any product whose name is not one line of text, naming its place' do
      UNPRINTABLE_SUMMARIES.each do |name|
        content = two_products
        content['products'][1]['name'] = name

        expect { described_class.new( content ) }.to raise_error( described_class::Error, /product 2 has no name of one line of text/ ), name.inspect
      end
    end

    it 'refuses a product that is not a mapping' do
      content = two_products
      content['products'][1] = 'Ceedling'

      expect { described_class.new( content ) }.to raise_error( described_class::Error, /product 2 has no name/ )
    end

    # The command line reads other installations, some newer or older than itself
    it 'accepts a record missing fields it does not need' do
      content = two_products
      content.delete( 'build' )

      expect( described_class.new( content ).product_name ).to eq( 'Outer' )
    end
  end

  describe '.product_name' do
    let(:root) { File.expand_path( '/ceedling' ) }

    it 'is the first product\'s name, without surrounding space' do
      content = two_products
      content['products'][0]['name'] = ' Outer '
      stub_record( root, YAML.dump( content ) )

      expect( described_class.product_name( root ) ).to eq( 'Outer' )
    end

    it 'is Ceedling with no record, or with one it cannot read' do
      stub_record( root, nil )
      expect( described_class.product_name( root ) ).to eq( 'Ceedling' )

      stub_record( root, 'format_revision: 99' )
      expect( described_class.product_name( root ) ).to eq( 'Ceedling' )
    end
  end

  describe '#product_builds' do
    it 'pairs each product with its version and abbreviated commit, in record order' do
      info = described_class.new( two_products( { commit: '0123456789abcdef' }, { commit: 'fedcba9876543210' } ) )

      expect( info.product_builds ).to eq( [['Outer', '2.0.0-01234567'], ['Ceedling', '1.2.4-fedcba98']] )
    end

    it 'leaves out a blank commit' do
      expect( described_class.new( two_products ).product_builds ).to eq( [['Outer', '2.0.0'], ['Ceedling', '1.2.4']] )
    end

    it 'leaves out a version or commit that is not one line of text' do
      content = two_products( { commit: "0123\n4567" }, { commit: 'fedcba9876543210' } )
      content['products'][1]['version'] = "1.2.4\e[2J"

      expect( described_class.new( content ).product_builds ).to eq( [['Outer', '2.0.0'], ['Ceedling', 'fedcba98']] )
    end

    it 'prints names, versions and commits without surrounding space' do
      content = two_products( { commit: ' 0123456789abcdef ' } )
      content['products'][0]['name'] = ' Outer '
      content['products'][0]['version'] = ' 2.0.0 '

      expect( described_class.new( content ).product_builds.first ).to eq( ['Outer', '2.0.0-01234567'] )
    end
  end

  describe '#product_licenses' do
    it 'pairs each product with its license summary, in record order' do
      outer = { license: { 'id' => '', 'summary' => 'Commercial license' } }

      expect( described_class.new( two_products( outer ) ).product_licenses ).to eq( [['Outer', 'Commercial license'], ['Ceedling', 'MIT License']] )
    end

    # The command line reads whatever record an installation holds, validated or not
    it 'leaves out a product whose license is missing or not a mapping' do
      [nil, 'MIT', {}].each do |license|
        expect( described_class.new( two_products( { license: license } ) ).product_licenses ).to eq( [['Ceedling', 'MIT License']] )
      end
    end

    it 'leaves out a summary that is not one line of text' do
      UNPRINTABLE_SUMMARIES.each do |summary|
        content = two_products( { license: { 'id' => 'MIT', 'summary' => summary } } )

        expect( described_class.new( content ).product_licenses ).to eq( [['Ceedling', 'MIT License']] ), summary.inspect
      end
    end

    it 'prints names and summaries without surrounding space' do
      content = two_products( { license: { 'id' => '', 'summary' => ' Commercial license ' } } )
      content['products'][0]['name'] = ' Outer '

      expect( described_class.new( content ).product_licenses.first ).to eq( ['Outer', 'Commercial license'] )
    end

    it 'keeps a summary that is not ASCII' do
      content = two_products( { license: { 'id' => '', 'summary' => 'Licence © Société' } } )

      expect( described_class.new( content ).product_licenses.first ).to eq( ['Outer', 'Licence © Société'] )
    end
  end

  describe '#validate!' do
    def problems(content)
      return described_class.new( content ).problems
    end

    it 'rejects a version that is not one line of text' do
      UNPRINTABLE_SUMMARIES.each do |version|
        content = two_products
        content['products'][0]['version'] = version

        expect( problems( content ) ).to eq( ['`products[0].version` is not one line of text'] ), version.inspect
      end
    end

    it 'accepts a complete record' do
      info = described_class.new( two_products )

      expect( info.validate! ).to equal( info )
    end

    it 'names a missing field by its place in the record' do
      content = two_products
      content['products'][1].delete( 'ref' )
      content['products'][0]['plugins'][0].delete( 'commit' )
      content['build'].delete( 'ruby' )

      expect( problems( content ) ).to eq( [
        '`products[0].plugins[0].commit` is missing',
        '`products[1].ref` is missing',
        '`build.ruby` is missing'
      ] )
    end

    # Each field of a complete record, as the path a problem names it by
    def fields(value, path=nil)
      case value
      when Hash  then value.flat_map { |key, inner| [[path, key].compact.join( '.' )] + fields( inner, [path, key].compact.join( '.' ) ) }
      when Array then value.each_with_index.flat_map { |inner, index| fields( inner, "#{path}[#{index}]" ) }
      else []
      end
    end

    # The reader itself refuses a record without these, before it can be validated
    REFUSED_WITHOUT = /\A(format_revision|products|products\[\d+\]\.name)\z/

    it 'requires every field the schema names' do
      fields( two_products ).each do |field|
        content = two_products
        *parents, key = field.split( /\.|(?=\[)/ ).map { |part| part.start_with?( '[' ) ? part[1..-2].to_i : part }
        (parents.empty? ? content : content.dig( *parents )).delete( key )

        if field.match?( REFUSED_WITHOUT )
          expect { described_class.new( content ) }.to raise_error( described_class::Error ), field
        else
          expect( problems( content ) ).to eq( ["`#{field}` is missing"] ), field
        end
      end
    end

    it 'reports a section that is not a mapping' do
      content = two_products.merge( 'build' => 'yesterday' )
      content['products'][0]['license'] = 'MIT'

      expect( problems( content ) ).to eq( ['`products[0].license` is not a mapping', '`build` is not a mapping'] )
    end

    it 'holds every product name to one line of text' do
      content = two_products
      content['products'][1]['name'] = "Ceedling\n"

      expect( described_class::Schema.problems( content ) ).to eq( ['`products[1].name` is not one line of text'] )
    end

    it 'reports a value of the wrong kind' do
      content = two_products
      content['products'][0]['supported']['ruby'] = '3.3'
      content['build']['at'] = []

      expect( problems( content ) ).to eq( ['`products[0].supported.ruby` is not a list', '`build.at` is not text'] )
    end

    it 'raises with every problem' do
      content = two_products
      content.delete( 'build' )

      expect { described_class.new( content ).validate! }.to raise_error( described_class::Error, /`build` is missing/ )
    end

    it 'accepts a license with no identifier' do
      expect( problems( two_products( { license: { 'id' => '', 'summary' => 'Commercial license' } } ) ) ).to be_empty
    end

    it 'rejects a license with the identifier missing rather than blank' do
      content = two_products( { license: { 'summary' => 'Commercial license' } } )

      expect( problems( content ) ).to eq( ['`products[0].license.id` is missing'] )
    end

    it 'rejects a license summary that is not one line of text' do
      UNPRINTABLE_SUMMARIES.each do |summary|
        content = two_products( {}, { license: { 'id' => 'MIT', 'summary' => summary } } )

        expect( problems( content ) ).to eq( ['`products[1].license.summary` is not one line of text'] ), summary.inspect
      end
    end

    it 'accepts a product supporting less than the one it is built around' do
      outer = { ruby: ['3.4'], platforms: ['linux-arm64', 'macos-arm64'] }
      inner = { ruby: ['3.3', '3.4'], platforms: ['linux', 'macos', 'windows'] }

      expect( problems( two_products( outer, inner ) ) ).to be_empty
    end

    it 'rejects a product supporting more than the one it is built around' do
      outer = { ruby: ['3.4', '3.5'], platforms: ['linux-x64', 'freebsd-x64'] }
      inner = { ruby: ['3.3', '3.4'], platforms: ['linux'] }

      expect( problems( two_products( outer, inner ) ) ).to contain_exactly(
        a_string_including( "Outer claims support for '3.5'" ),
        a_string_including( "Outer claims support for 'freebsd-x64'" )
      )
    end

    it 'rejects a whole OS family where only one of its platforms is supported' do
      content = two_products( { platforms: ['linux'] }, { platforms: ['linux-x64'] } )

      expect( problems( content ) ).to contain_exactly( a_string_including( "'linux'" ) )
    end

    it 'takes a blank list as no claim' do
      expect( problems( two_products( {}, { ruby: [], platforms: [] } ) ) ).to be_empty
    end

    it 'rejects a blank list ahead of one that is not' do
      content = two_products( { ruby: [], platforms: [] }, { ruby: ['3.4'], platforms: ['linux'] } )

      expect( problems( content ) ).to contain_exactly( a_string_including( '(ruby)' ), a_string_including( '(platforms)' ) )
    end

    it 'gives a Ruby series no family' do
      content = two_products( { ruby: ['3.3-preview1'] }, { ruby: ['3.3'] } )

      expect( problems( content ) ).to contain_exactly( a_string_including( "'3.3-preview1'" ) )
    end
  end
end
