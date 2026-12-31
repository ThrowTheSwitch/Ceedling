# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'yaml'
require 'migration_helper'
require 'migration/edit/block_emitter'

describe Migration::BlockEmitter do
  include MigrationHelper

  def emitter(yaml = '')
    return described_class.new( migration_document( yaml ).style )
  end

  let(:plain) { emitter }

  it 'writes scalars' do
    expect( [nil, true, false, :all, 3, 1.5].map { |value| plain.scalar( value ) } ).to eq( ['', 'TRUE', 'FALSE', ':all', '3', '1.5'] )
  end

  it 'spells booleans as the file does' do
    expect( emitter( ":a: true\n" ).scalar( false ) ).to eq( 'false' )
  end

  it 'leaves strings plain when YAML reads them back as the same string' do
    expect( ['build', 'with space', 'a#b', "it's", 'é', 'a, b'].map { |text| plain.scalar( text ) } ).to eq( ['build', 'with space', 'a#b', "it's", 'é', 'a, b'] )
  end

  it 'quotes strings YAML would read as something else' do
    {
      '123' => "'123'", 'true' => "'true'", 'yes' => "'yes'", 'null' => "'null'", '~' => "'~'", '' => "''",
      ':sym' => "':sym'", ' lead' => "' lead'", 'a: b' => "'a: b'", '# c' => "'# c'", '- x' => "'- x'",
      '*x' => "'*x'", '&x' => "'&x'", '[x]' => "'[x]'", 'a #b' => "'a #b'", '2001-01-01' => "'2001-01-01'"
    }.each { |text, token| expect( plain.scalar( text ) ).to eq( token ), text }
  end

  it 'double-quotes text with single quotes, unless it also holds what double quotes escape' do
    expect( plain.scalar( "'a b c'" ) ).to eq( %q("'a b c'") )
    expect( plain.scalar( "'x' \\y: z" ) ).to eq( %q('''x'' \y: z') )
  end

  it 'quotes text with leading or trailing spaces, which plain YAML would drop' do
    expect( plain.scalar( ' x' ) ).to eq( "' x'" )
    expect( plain.scalar( 'x ' ) ).to eq( "'x '" )
  end

  it 'double-quotes control characters' do
    expect( plain.scalar( "tab\there" ) ).to eq( '"tab\\there"' )
    expect( plain.scalar( "a\\\"\nb\r" ) ).to eq( '"a\\\\\\"\\nb\\r"' )
  end

  it 'quotes flow indicators only inside flow collections' do
    expect( plain.scalar( 'a, b', flow: true ) ).to eq( "'a, b'" )
    expect( plain.scalar( 'a{b}', flow: true ) ).to eq( "'a{b}'" )
  end

  it 'writes strings that YAML reads back exactly' do
    ['plain', '0x1F', '1e3', 'Yes', 'off', '.inf', '-', '?', '|x', '>x', "a\u2028b", "\u00A0", '"q"', '\\', '%x', '@x', '`x', '<<'].each do |text|
      expect( YAML.safe_load( "- #{plain.scalar( text )}" ) ).to eq( [text] ), text
      expect( YAML.safe_load( "[#{plain.scalar( text, flow: true )}]" ) ).to eq( [text] ), text
    end
  end

  it 'writes keys' do
    expect( plain.key_token( :project ) ).to eq( ':project' )
    expect( plain.key_token( 'a b' ) ).to eq( 'a b' )
    expect( plain.key_token( '123' ) ).to eq( "'123'" )
  end

  it 'writes an entry in the file\'s indentation' do
    style = emitter( ":a:\n    :b: 1\n:c:\n    - x\n" )
    expect( style.entry( :k, { a: 1, b: [1, { c: 2 }] }, 0 ) ).to eq( [':k:', '    :a: 1', '    :b:', '        - 1', '        - :c: 2'] )
  end

  it 'writes sequences with dashes under the key when the file does' do
    expect( emitter( ":a:\n- x\n" ).entry( :k, ['x'], 0 ) ).to eq( [':k:', '- x'] )
  end

  it 'writes empty collections and nulls inline' do
    expect( plain.entry( :k, [], 2 ) ).to eq( ['  :k: []'] )
    expect( plain.entry( :k, {}, 2 ) ).to eq( ['  :k: {}'] )
    expect( plain.entry( :k, nil, 0 ) ).to eq( [':k:'] )
  end

  it 'writes sequence items' do
    expect( plain.item( { a: 1, b: 2 }, 2 ) ).to eq( ['  - :a: 1', '    :b: 2'] )
    expect( plain.item( 'x', 0 ) ).to eq( ['- x'] )
    expect( plain.item( nil, 0 ) ).to eq( ['-'] )
    expect( plain.item( [1, 2], 0 ) ).to eq( ['- [1, 2]'] )
  end

  it 'writes single-line flow collections' do
    expect( plain.flow( { 'a' => [1, 'b c'], 'd' => {} } ) ).to eq( '{a: [1, b c], d: {}}' )
  end

  it 'writes everything it emits as YAML that loads back to the same data' do
    data = { project: { root: 'build', on: true, count: 3, none: nil, list: ['a', 'with space', '123', { k: 'v' }], empty: [] } }
    expect( YAML.safe_load( plain.mapping( data, 0 ).join( "\n" ), permitted_classes: [Symbol] ) ).to eq( data )
  end

  it 'calls a value flowable only when no Symbol appears anywhere inside it, since libyaml rejects :sym in flow' do
    expect( plain.flowable?( ['a', { 'b' => 1 }] ) ).to be( true )
    expect( plain.flowable?( [:a] ) ).to be( false )
    expect( plain.flowable?( { 'b' => [:c] } ) ).to be( false )
    expect( plain.flowable?( { b: 1 } ) ).to be( false )
  end

  it 'writes a sequence item holding a list of Symbols as a nested block' do
    expect( plain.item( [:a], 0 ) ).to eq( ['- - :a'] )
    expect( YAML.safe_load( plain.item( [:a, :b], 0 ).join( "\n" ), permitted_classes: [Symbol] ) ).to eq( [[:a, :b]] )
  end
end
