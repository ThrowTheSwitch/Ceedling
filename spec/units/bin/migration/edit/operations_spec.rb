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
      expect( loaded( operate( ":a: {k: x, n: 1}\n" ) { |ops| ops.rename_key( [:a, 'n'], :r ) } ) ).to eq( { a: { 'k' => 'x', r: 1 } } )
    end
  end

  describe '#replace_value' do
    it 'replaces a scalar token, quoting as needed and keeping the trailing comment' do
      expect( operate( yaml ) { |ops| ops.replace_value( [:project, :build_root], '123' ) } ).to include( "  :build_root: '123'  # t\n" )
    end

    it 'replaces an explicit null without doubling the space before it' do
      expect( operate( ":a: ~\n:b: 1\n" ) { |ops| ops.replace_value( [:a], 'v' ) } ).to eq( ":a: v\n:b: 1\n" )
      expect( operate( ":a: null  # c\n" ) { |ops| ops.replace_value( [:a], 'v' ) } ).to eq( ":a: v  # c\n" )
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
      expect( operate( ":a: [x, y]\n" ) { |ops| ops.replace_value( [:a, 0], :all ) } ).to include( 'all' )
    end

    it 'replaces a scalar inside a flow sequence with null' do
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

    it 'adds to a section that holds anchored text without being inside it' do
      expect( loaded( operate( ":a:\n  :x: &n 1\n:b: *n\n" ) { |ops| ops.insert( [:a], :y, 2 ) } ) ).to eq( { a: { x: 1, y: 2 }, b: 1 } )
    end

    it 'refuses to add to the end of anchored text an alias refers to' do
      aliased = described_class.new( migration_document( ":a: &x\n  :b: 1\n:c: *x\n" ) )
      expect { aliased.insert( [:a], :d, 2 ) }.to raise_error( Migration::Unsupported )
    end

    it 'refuses to add after a block scalar ending a file with no final newline, which would change its value' do
      source = Migration::SourceText.read( ":d:\n  :n: |\n    t" )
      bare = Migration::ConfigDocument.build( source: source, filename: 'project.yml', loader: migration_loader )
      expect { described_class.new( bare ).insert( [:d], :m, 'v' ) }.to raise_error( Migration::Unsupported, /no final newline/ )
      expect { described_class.new( bare ).remove( [:d, :n] ) }.not_to raise_error
    end

    it 'refuses to move a block scalar to or from the end of a file with no final newline' do
      source = Migration::SourceText.read( ":a:\n  :x: 1\n:d:\n  :n: |\n    t" )
      bare = Migration::ConfigDocument.build( source: source, filename: 'project.yml', loader: migration_loader )
      expect { described_class.new( bare ).move( [:d, :n], [:a, :n] ) }.to raise_error( Migration::Unsupported, /no final newline/ )
      ended = Migration::ConfigDocument.build( source: Migration::SourceText.read( ":a:\n  :x: 1\n:d:\n  :n: |\n    t\n" ), filename: 'p.yml', loader: migration_loader )
      expect( loaded( applied( ended, described_class.new( ended ).move( [:d, :n], [:a, :n] ) ) ) ).to eq( { a: { x: 1, n: "t\n" } } )
    end

    it 'removes the last entry of a file with no final newline when no block scalar precedes it' do
      source = Migration::SourceText.read( ":a: 1\n:b: 2" )
      bare = Migration::ConfigDocument.build( source: source, filename: 'project.yml', loader: migration_loader )
      expect( loaded( applied( bare, described_class.new( bare ).remove( [:b] ) ) ) ).to eq( { a: 1 } )
    end

    it 'refuses to remove what follows a block scalar ending a file with no final newline' do
      source = Migration::SourceText.read( ":d:\n  :n: |\n    t\n:e: 1" )
      bare = Migration::ConfigDocument.build( source: source, filename: 'project.yml', loader: migration_loader )
      expect { described_class.new( bare ).remove( [:e] ) }.to raise_error( Migration::Unsupported, /no final newline/ )
    end
  end

  describe '#move' do
    it 'takes every comment line directly above the entry with it' do
      text = operate( ":a:\n  # one\n  # two\n  :b: 1\n  :c: 2\n" ) { |ops| ops.move( [:a, :b], [:d, :b] ) }
      expect( text ).to eq( ":a:\n  :c: 2\n\n:d:\n  # one\n  # two\n  :b: 1\n" )
    end

    it 'moves the entry and its comments to a new section' do
      result = operations.move( [:project, :build_root], [:paths, :build_root] )
      expect( applied( doc, result ) ).to eq( ":project:\n  :x: 1\n\n:only:\n  :one: 1\n\n:paths:\n  # about root\n  :build_root: build  # t\n" )
      expect( result.dropped ).to eq( [] )
      expect( result.path ).to eq( [:paths, :build_root] )
    end

    it 'refuses to move an entry into itself' do
      expect { operations.move( [:project], [:project, :inner] ) }.to raise_error( Migration::Unsupported )
    end

    it 'moves the only entry of a section within that section' do
      expect( loaded( operate( ":a:\n  :b: x  # c\n" ) { |ops| ops.move( [:a, :b], [:a, :m] ) } ) ).to eq( { a: { m: 'x' } } )
    end

    it 'refuses to move into a flow mapping' do
      flow = described_class.new( migration_document( ":a: {k: 1}\n:b:\n  :c: 2\n" ) )
      expect { flow.move( [:b], [:a, :m] ) }.to raise_error( Migration::Unsupported )
    end

    it 'refuses to move an alias above its anchor' do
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
