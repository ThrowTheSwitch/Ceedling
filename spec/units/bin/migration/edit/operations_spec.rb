# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/edit/operations'
require 'migration/verify/verifier'

describe Migration::Operations do
  include MigrationHelper

  # The text after applying an operation's result, verified against its declared effects
  def applied(doc, result)
    set = Migration::ChangeSet.new( protected_spans: doc.index.protected_spans )
    raise 'change refused' unless set.add( result.change )

    lines, = set.apply( doc.lines, (1..doc.lines.length).to_a )
    after = doc.with_lines( lines, loader: migration_loader )
    Migration::Verifier.check!( before: doc.data, effects: set.effects, after: after.data, rule: 'spec' )
    return lines.map { |line| "#{line}\n" }.join
  end

  def operate(yaml)
    doc = migration_document( yaml )
    return applied( doc, yield( Migration::Operations.new( doc ) ) )
  end

  def loaded(text)
    return migration_document( text ).data
  end

  let(:yaml) { ":project:\n  # about root\n  :build_root: build  # t\n  :x: 1\n\n:only:\n  :one: 1\n" }
  let(:doc) { migration_document( yaml ) }
  let(:operations) { described_class.new( doc ) }

  describe '#rename_key' do
    it 'renames the key token alone, keeping comments and value' do
      expect( operate( yaml ) { |ops| ops.rename_key( [:project, :build_root], :root ) } ).to eq(
        ":project:\n  # about root\n  :root: build  # t\n  :x: 1\n\n:only:\n  :one: 1\n"
      )
    end

    it 'refuses a key that already exists, and a sequence item' do
      expect { operations.rename_key( [:project, :build_root], :x ) }.to raise_error( Migration::Unsupported, /already exists/ )
      list = migration_document( ":a:\n  - x\n" )
      expect { described_class.new( list ).rename_key( [:a, 0], :q ) }.to raise_error( Migration::Unsupported, /sequence item/ )
    end

    it 'refuses a key with no text of its own' do
      merged = migration_document( ":base: &b\n  :k: 1\n:use:\n  <<: *b\n" )
      expect { described_class.new( merged ).rename_key( [:use, :k], :j ) }.to raise_error( Migration::Unsupported, /alias or merge/ )
    end
  end

  describe '#rename_key inside a flow mapping' do
    it 'renames a key to a Symbol' do
      pending( 'framework bug: a Symbol key written into a flow mapping as plain :name does not parse' )
      expect( loaded( operate( ":a: {k: x, n: 1}\n" ) { |ops| ops.rename_key( [:a, 'n'], :r ) } ) ).to eq( { a: { 'k' => 'x', r: 1 } } )
    end
  end

  describe '#replace_value' do
    it 'replaces a scalar token, quoting as needed and keeping the trailing comment' do
      expect( operate( yaml ) { |ops| ops.replace_value( [:project, :build_root], '123' ) } ).to include( "  :build_root: '123'  # t\n" )
    end

    it 'fills a value written as nothing' do
      expect( operate( ":a:\n:b: 1\n" ) { |ops| ops.replace_value( [:a], 'v' ) } ).to eq( ":a: v\n:b: 1\n" )
    end

    it 'replaces a sequence item' do
      expect( operate( ":a:\n  - x\n  - y\n" ) { |ops| ops.replace_value( [:a, 1], :z ) } ).to eq( ":a:\n  - x\n  - :z\n" )
    end

    it 'rewrites the entry for a collection value, relocating its comments' do
      expect( operate( yaml ) { |ops| ops.replace_value( [:project, :build_root], [1, 2] ) } ).to eq(
        ":project:\n  # about root\n  # [migrated from line 3] t\n  :build_root:\n    - 1\n    - 2\n  :x: 1\n\n:only:\n  :one: 1\n"
      )
    end

    it 'rewrites a block scalar whole' do
      expect( operate( ":a: |\n  x\n:b: 1\n" ) { |ops| ops.replace_value( [:a], 'v' ) } ).to eq( ":a: v\n:b: 1\n" )
    end

    it 'replaces a scalar inside a flow sequence' do
      expect( operate( ":a: [x, y]\n" ) { |ops| ops.replace_value( [:a, 0], 'q,r' ) } ).to eq( ":a: ['q,r', y]\n" )
    end

    it 'keeps a one-line flow value one-line flow when the new value can be flow' do
      expect( operate( ":a: [x, y]  # c\n:b: 1\n" ) { |ops| ops.replace_value( [:a], ['q'] ) } ).to eq( ":a: [q]  # c\n:b: 1\n" )
    end

    it 'rewrites a one-line flow value as a block when the new value holds a Symbol' do
      expect( operate( ":a: [x, y]  # c\n:b: 1\n" ) { |ops| ops.replace_value( [:a], [:q] ) } ).to eq(
        "# [migrated from line 1] c\n:a:\n  - :q\n:b: 1\n"
      )
    end

    it 'replaces a scalar inside a flow sequence with a Symbol' do
      pending( 'framework bug: a Symbol written into flow context as plain :name does not parse' )
      expect( operate( ":a: [x, y]\n" ) { |ops| ops.replace_value( [:a, 0], :all ) } ).to include( 'all' )
    end

    it 'replaces a scalar inside a flow sequence with null' do
      pending( 'framework bug: a null written into flow context leaves an empty item, which does not parse' )
      expect( loaded( operate( ":a: [x, y]\n" ) { |ops| ops.replace_value( [:a, 0], nil ) } ) ).to eq( { a: [nil, 'y'] } )
    end
  end

  describe '#remove' do
    it 'removes the entry and the comments above it, reporting them dropped' do
      result = operations.remove( [:project, :build_root] )
      expect( applied( doc, result ) ).to eq( ":project:\n  :x: 1\n\n:only:\n  :one: 1\n" )
      expect( result.dropped ).to eq( [[1, '# about root'], [2, '# t']] )
      expect( result.path ).to eq( [:project, :build_root] )
    end

    it 'takes an emptied section with it and says so in the path' do
      result = operations.remove( [:only, :one] )
      expect( result.path ).to eq( [:only] )
      expect( applied( doc, result ) ).to eq( ":project:\n  # about root\n  :build_root: build  # t\n  :x: 1\n" )
    end

    it 'removes an item from a flow sequence' do
      expect( operate( ":a: [x, y, z]  # c\n" ) { |ops| ops.remove( [:a, 1] ) } ).to eq( ":a: [x, z]  # c\n" )
    end

    it 'removes a block sequence item' do
      expect( operate( ":a:\n  - x\n  - y\n" ) { |ops| ops.remove( [:a, 0] ) } ).to eq( ":a:\n  - y\n" )
    end

    it 'removes the only entry of a file ending with a document end marker' do
      pending( 'framework bug: a lone `...` left behind does not parse' )
      expect { operate( ":a: 1\n...\n" ) { |ops| ops.remove( [:a] ) } }.not_to raise_error
    end
  end

  describe '#insert' do
    it 'adds at the end of a section in the file\'s style' do
      expect( operate( yaml ) { |ops| ops.insert( [:project], :new, true ) } ).to include( "  :x: 1\n  :new: TRUE\n\n:only:" )
    end

    it 'adds after a sibling' do
      expect( operate( yaml ) { |ops| ops.insert( [:project], :new, 'v', after: :build_root ) } ).to include( "  :build_root: build  # t\n  :new: v\n  :x: 1\n" )
    end

    it 'creates missing sections' do
      expect( operate( yaml ) { |ops| ops.insert( [:fresh, :deep], :new, ['a'] ) } ).to end_with( ":one: 1\n\n:fresh:\n  :deep:\n    :new:\n      - a\n" )
    end

    it 'refuses a key that already exists' do
      expect { operations.insert( [:project], :x, 2 ) }.to raise_error( Migration::Unsupported, /already exists/ )
    end

    it 'adds to a single-line flow mapping' do
      expect( operate( ":a: {x: 1}\n" ) { |ops| ops.insert( [:a], 'y', 2 ) } ).to eq( ":a: {x: 1, y: 2}\n" )
    end

    it 'refuses to add to the end of anchored text an alias refers to' do
      pending( 'framework bug: an insertion just after an aliased mapping lands inside it, changing every alias' )
      aliased = described_class.new( migration_document( ":a: &x\n  :b: 1\n:c: *x\n" ) )
      expect { aliased.insert( [:a], :d, 2 ) }.to raise_error( Migration::Unsupported )
    end

    it 'adds after a block scalar ending a file with no final newline' do
      pending( 'framework bug: a line added after a block scalar on the last line gives it a newline it lacked' )
      source = Migration::SourceText.read( ":d:\n  :n: |\n    t" )
      bare = Migration::ConfigDocument.build( source: source, filename: 'project.yml', loader: migration_loader )
      expect( loaded( applied( bare, described_class.new( bare ).insert( [:d], :m, 'v' ) ) ) ).to eq( { d: { n: 't', m: 'v' } } )
    end
  end

  describe '#move' do
    it 'moves the entry and its comments to a new section' do
      result = operations.move( [:project, :build_root], [:paths, :build_root] )
      expect( applied( doc, result ) ).to eq( ":project:\n  :x: 1\n\n:only:\n  :one: 1\n\n:paths:\n  # about root\n  :build_root: build  # t\n" )
      expect( result.dropped ).to eq( [] )
      expect( result.path ).to eq( [:paths, :build_root] )
    end

    it 'refuses to move an entry into itself' do
      pending( 'framework bug: Operations#move does not refuse a destination inside the moved entry, and verification then fails' )
      expect { operations.move( [:project], [:project, :inner] ) }.to raise_error( Migration::Unsupported )
    end

    it 'moves the only entry of a section within that section' do
      pending( 'framework bug: removing the only entry also removes its section, which was the destination' )
      expect( loaded( operate( ":a:\n  :b: x  # c\n" ) { |ops| ops.move( [:a, :b], [:a, :m] ) } ) ).to eq( { a: { m: 'x' } } )
    end

    it 'refuses to move into a flow mapping' do
      pending( 'framework bug: Mover writes block lines after a flow mapping, which does not parse' )
      flow = described_class.new( migration_document( ":a: {k: 1}\n:b:\n  :c: 2\n" ) )
      expect { flow.move( [:b], [:a, :m] ) }.to raise_error( Migration::Unsupported )
    end

    it 'refuses to move an alias above its anchor' do
      pending( 'framework bug: Mover puts an alias before the anchor it refers to, which does not load' )
      anchored = described_class.new( migration_document( ":a:\n  :x: 1\n:b: &n\n  :y: 2\n:c: *n\n" ) )
      expect { anchored.move( [:c], [:a, :c] ) }.to raise_error( Migration::Unsupported )
    end

    it 'renames the key while moving it into an existing section' do
      expect( operate( yaml ) { |ops| ops.move( [:project, :build_root], [:only, :br] ) } ).to end_with( ":only:\n  :one: 1\n  # about root\n  :br: build  # t\n" )
    end
  end

  describe '#rewrite' do
    it 'writes the entry anew under a new key, keeping its comments above it' do
      result = operations.rewrite( [:project], :proj, { a: 1 } )
      expect( applied( doc, result ) ).to eq( "# [migrated from line 2] about root\n# [migrated from line 3] t\n:proj:\n  :a: 1\n\n:only:\n  :one: 1\n" )
      expect( result.relocated ).to eq( [[1, '# about root'], [2, '# t']] )
      expect( result.path ).to eq( [:proj] )
    end

    it 'rewrites a sequence item' do
      expect( operate( ":a:\n  - x\n  - y\n" ) { |ops| ops.rewrite( [:a, 0], 0, { k: 1 } ) } ).to eq( ":a:\n  - :k: 1\n  - y\n" )
    end

    it 'refuses an entry that does not occupy whole lines' do
      list = migration_document( ":a:\n  - :b: 1\n    :c: 2\n" )
      expect { described_class.new( list ).rewrite( [:a, 0, :b], :b, 2 ) }.to raise_error( Migration::Unsupported, /whole lines/ )
    end
  end
end
