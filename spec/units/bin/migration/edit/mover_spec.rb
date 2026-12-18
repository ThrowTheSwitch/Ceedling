# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/edit/mover'
require 'migration/edit/block_emitter'
require 'migration/verify/verifier'

describe Migration::Mover do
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

  def move(yaml, path, to_path)
    doc = migration_document( yaml )
    result = described_class.new( doc, Migration::BlockEmitter.new( doc.style ) ).move( path, to_path )
    return [applied( doc, result ), result]
  end

  it 'moves a top-level entry into a section, re-indented' do
    text, = move( ":graceful_fail: TRUE\n:project:\n  :build_root: b\n", [:graceful_fail], [:test_build, :graceful_fail] )
    expect( text ).to eq( ":project:\n  :build_root: b\n\n:test_build:\n  :graceful_fail: TRUE\n" )
  end

  it 'moves a nested collection out to the top level, keeping its inner comments' do
    text, = move( ":a:\n  :keep: 1\n  :list:\n    # inner\n    - x  # t\n", [:a, :list], [:list] )
    expect( text ).to eq( ":a:\n  :keep: 1\n\n:list:\n  # inner\n  - x  # t\n" )
  end

  it 'carries the comments above the entry along' do
    text, result = move( ":old:\n  # about k\n  :k: 1\n:new: 2\n", [:old, :k], [:z, :k] )
    expect( text ).to eq( ":new: 2\n\n:z:\n  # about k\n  :k: 1\n" )
    expect( result.dropped ).to eq( [] )
  end

  it 'reports a comment lost with an emptied parent as dropped' do
    _text, result = move( ":old:  # on the parent\n  :k: 1\n:other: 1\n", [:old, :k], [:z, :k] )
    expect( result.dropped ).to eq( [[0, '# on the parent']] )
  end

  it 'refuses a destination that exists, a sequence item, and an entry sharing its line' do
    doc = migration_document( ":a: 1\n:b: 2\n:c:\n  - x\n  - :d: 1\n    :e: 2\n" )
    mover = described_class.new( doc, Migration::BlockEmitter.new( doc.style ) )
    expect { mover.move( [:a], [:b] ) }.to raise_error( Migration::Unsupported, /already exists/ )
    expect { mover.move( [:c, 0], [:z] ) }.to raise_error( Migration::Unsupported, /line by line/ )
    expect { mover.move( [:c, 1, :d], [:z] ) }.to raise_error( Migration::Unsupported, /line by line/ )
  end
end
