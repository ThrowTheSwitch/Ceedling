# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'tmpdir'
require 'migration/source/source_text'
require 'migration/source/text_writer'

describe Migration::TextWriter do
  def round_trip(bytes)
    return described_class.render( Migration::SourceText.read( bytes.b ) )
  end

  [
    ['LF', ":a: 1\n:b: 2\n"],
    ['CRLF', ":a: 1\r\n:b: 2\r\n"],
    ['CR', ":a: 1\r:b: 2\r"],
    ['no final newline', ":a: 1\n:b: 2"],
    ['blank lines', "\n\n:a: 1\n\n"],
    ['UTF-8 BOM', "\xEF\xBB\xBF:a: é\n"],
    ['empty', ''],
    ['a lone newline', "\n"]
  ].each do |name, bytes|
    it "writes back exactly the bytes it read (#{name})" do
      expect( round_trip( bytes ) ).to eq( bytes.b )
    end
  end

  it 'writes UTF-16 back as UTF-16 with its byte order mark' do
    bytes = "\xFF\xFE".b + ":a: é\r\n".encode( Encoding::UTF_16LE ).b
    expect( round_trip( bytes ) ).to eq( bytes )
  end

  it 'writes Windows-1252 text back in Windows-1252' do
    bytes = ":b: caf\xE9 \x80\n".b
    expect( round_trip( bytes ) ).to eq( bytes )
  end

  it 'normalizes mixed line endings to the dominant one' do
    expect( round_trip( "a\r\nb\nc\r\n" ) ).to eq( "a\r\nb\r\nc\r\n".b )
  end

  it 'writes edited lines with the original ending and encoding' do
    source = Migration::SourceText.read( "a\r\n".b ).with_lines( ['x', 'y'] )
    expect( described_class.render( source ) ).to eq( "x\r\ny\r\n".b )
  end

  it 'writes characters the original encoding lacks as ?' do
    source = Migration::SourceText.read( ":b: caf\xE9\n".b ).with_lines( [':b: 😀'] )
    expect( described_class.render( source ) ).to eq( ":b: ?\n".b )
  end

  it 'returns binary bytes' do
    expect( round_trip( "a\n" ).encoding ).to eq( Encoding::BINARY )
  end

  describe '.write' do
    it 'writes the bytes and leaves no temporary file behind' do
      Dir.mktmpdir do |dir|
        path = File.join( dir, 'out.yml' )
        described_class.write( path, "é\n".b )
        expect( File.binread( path ) ).to eq( "é\n".b )
        expect( Dir.children( dir ) ).to eq( ['out.yml'] )
      end
    end

    it 'replaces an existing file' do
      Dir.mktmpdir do |dir|
        path = File.join( dir, 'out.yml' )
        File.write( path, 'old' )
        described_class.write( path, 'new'.b )
        expect( File.binread( path ) ).to eq( 'new' )
      end
    end

    it 'leaves no temporary file behind when the write fails' do
      Dir.mktmpdir do |dir|
        path = File.join( dir, 'out.yml' )
        allow( File ).to receive( :rename ).and_raise( Errno::EACCES )
        expect { described_class.write( path, 'x'.b ) }.to raise_error( Errno::EACCES )
        expect( Dir.children( dir ) ).to eq( [] )
      end
    end

    it 'removes the destination and retries when a rename over it is refused' do
      Dir.mktmpdir do |dir|
        path = File.join( dir, 'out.yml' )
        File.write( path, 'old' )
        calls = 0
        allow( File ).to receive( :rename ).and_wrap_original do |original, *args|
          calls += 1
          raise Errno::EACCES if calls == 1

          original.call( *args )
        end
        described_class.write( path, 'new'.b )
        expect( File.binread( path ) ).to eq( 'new' )
        expect( Dir.children( dir ) ).to eq( ['out.yml'] )
      end
    end
  end
end
