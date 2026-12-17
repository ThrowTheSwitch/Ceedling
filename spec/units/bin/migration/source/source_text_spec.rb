# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/source/source_text'

describe Migration::SourceText do
  def read(bytes)
    return described_class.read( bytes.b )
  end

  it 'splits UTF-8 text into lines without terminators and remembers the final newline' do
    source = read( ":a: 1\n:b: 2\n" )
    expect( source.lines ).to eq( [':a: 1', ':b: 2'] )
    expect( source.final_newline ).to be( true )
    expect( source.eol ).to eq( "\n" )
    expect( source.encoding ).to eq( Encoding::UTF_8 )
    expect( source.text ).to eq( ":a: 1\n:b: 2\n" )
  end

  it 'reads a file without a final newline' do
    source = read( ":a: 1\n:b: 2" )
    expect( source.lines ).to eq( [':a: 1', ':b: 2'] )
    expect( source.final_newline ).to be( false )
    expect( source.text ).to eq( ":a: 1\n:b: 2" )
  end

  it 'reads an empty file as no lines' do
    source = read( '' )
    expect( source.lines ).to eq( [] )
    expect( source.text ).to eq( '' )
    expect( source.final_newline ).to be( false )
  end

  it 'reads a file of only a newline as one empty line' do
    source = read( "\n" )
    expect( source.lines ).to eq( [''] )
    expect( source.final_newline ).to be( true )
  end

  it 'keeps blank lines' do
    expect( read( "a\n\n\nb\n" ).lines ).to eq( ['a', '', '', 'b'] )
  end

  it 'takes CRLF as the line ending of a CRLF file and normalizes text to LF' do
    source = read( "a\r\nb\r\n" )
    expect( source.eol ).to eq( "\r\n" )
    expect( source.lines ).to eq( ['a', 'b'] )
    expect( source.text ).to eq( "a\nb\n" )
    expect( source.mixed_eol? ).to be( false )
  end

  it 'takes old Mac CR line endings' do
    source = read( "a\rb\r" )
    expect( source.eol ).to eq( "\r" )
    expect( source.lines ).to eq( ['a', 'b'] )
  end

  it 'picks the dominant ending of mixed line endings and records the others (1-based)' do
    source = read( "a\r\nb\r\nc\nd\r\n" )
    expect( source.eol ).to eq( "\r\n" )
    expect( source.mixed_eol? ).to be( true )
    expect( source.mixed_eol_lines ).to eq( [3] )
  end

  it 'prefers LF when endings are tied' do
    expect( read( "a\r\nb\n" ).eol ).to eq( "\n" )
  end

  it 'strips and remembers a UTF-8 byte order mark' do
    source = read( "\xEF\xBB\xBF:a: 1\n" )
    expect( source.bom ).to eq( :utf8 )
    expect( source.lines ).to eq( [':a: 1'] )
    expect( source.encoding ).to eq( Encoding::UTF_8 )
  end

  it 'transcodes UTF-16 with a byte order mark' do
    le = "\xFF\xFE".b + ":a: é\n".encode( Encoding::UTF_16LE ).b
    be = "\xFE\xFF".b + ":a: é\n".encode( Encoding::UTF_16BE ).b
    expect( described_class.read( le ).lines ).to eq( [':a: é'] )
    expect( described_class.read( le ).encoding ).to eq( Encoding::UTF_16LE )
    expect( described_class.read( be ).lines ).to eq( [':a: é'] )
    expect( described_class.read( be ).bom ).to eq( :utf16be )
  end

  it 'refuses a UTF-16 byte order mark followed by text that is not UTF-16' do
    expect { described_class.read( "\xFF\xFE\x00".b ) }.to raise_error( Migration::ParseError, /byte order mark/ )
  end

  it 'falls back to Windows-1252 for bytes that are not UTF-8 and records the first such line' do
    source = described_class.read( ":a: ok\n:b: caf\xE9\n:c: \x80\n".b )
    expect( source.encoding ).to eq( Encoding::Windows_1252 )
    expect( source.transcoded? ).to be( true )
    expect( source.first_invalid_line ).to eq( 2 )
    expect( source.lines ).to eq( [':a: ok', ':b: café', ':c: €'] )
  end

  it 'falls back to ISO-8859-1 for bytes Windows-1252 leaves undefined' do
    source = described_class.read( ":a: \x81\xE9\n".b )
    expect( source.encoding ).to eq( Encoding::ISO_8859_1 )
    expect( source.first_invalid_line ).to eq( 1 )
  end

  it 'does not depend on the default external encoding' do
    original = Encoding.default_external
    begin
      Encoding.default_external = Encoding::US_ASCII
      expect( read( ":a: é\n" ).lines ).to eq( [':a: é'] )
    ensure
      Encoding.default_external = original
    end
  end

  it 'gives edited lines the same file metadata' do
    source = read( "\xEF\xBB\xBFa\r\nb\r\n" )
    edited = source.with_lines( ['x', 'y', 'z'] )
    expect( edited.lines ).to eq( ['x', 'y', 'z'] )
    expect( edited.eol ).to eq( "\r\n" )
    expect( edited.bom ).to eq( :utf8 )
    expect( source.lines ).to eq( ['a', 'b'] )
  end

  it 'gives lines added to an empty file a final newline' do
    expect( read( '' ).with_lines( ['a'] ).final_newline ).to be( true )
  end

  it 'keeps a file without a final newline without one when edited' do
    expect( read( ':a: 1' ).with_lines( [':a: 2', ':b: 3'] ).final_newline ).to be( false )
  end

  it 'freezes its lines' do
    expect( read( "a\n" ).lines ).to be_frozen
  end
end
