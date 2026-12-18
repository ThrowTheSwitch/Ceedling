# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'in_memory_file_wrapper'
require 'ceedling/filesystem/file_wrapper'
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
    let( :path ) { File.expand_path( '/w/out.yml' ) }
    let( :files ) { InMemoryFileWrapper.new( directories: ['/w'] ) }

    it 'writes a temporary file beside the destination, flushed to disk, then renames it over the destination' do
      file_wrapper = instance_double( 'FileWrapper' )
      io = double( 'file' )
      temp = nil
      expect( file_wrapper ).to receive( :open ).ordered do |filepath, flags, &block|
        temp = filepath
        expect( flags ).to eq( 'wb' )
        block.call( io )
      end
      expect( io ).to receive( :write ).with( 'x'.b ).ordered
      expect( io ).to receive( :flush ).ordered
      expect( io ).to receive( :fsync ).ordered
      expect( file_wrapper ).to( receive( :rename ).ordered { |from, to| expect( [from, to] ).to eq( [temp, path] ) } )
      expect( file_wrapper ).to( receive( :rm_f ).ordered { |filepath| expect( filepath ).to eq( temp ) } )

      described_class.write( path, 'x'.b, file_wrapper )
      expect( File.dirname( temp ) ).to eq( File.dirname( path ) )
      expect( File.basename( temp ) ).to match( /\A\.out\.yml\.\d+\.\d+\.tmp\z/ )
    end

    it 'writes the bytes and leaves no temporary file behind' do
      described_class.write( path, "é\n".b, files )
      expect( files[path] ).to eq( "é\n".b )
      expect( files.paths ).to eq( [path] )
    end

    it 'replaces an existing file' do
      files.add( path, 'old' )
      described_class.write( path, 'new'.b, files )
      expect( files[path] ).to eq( 'new' )
    end

    it 'leaves no temporary file behind when the write fails' do
      allow( files ).to receive( :rename ).and_raise( Errno::EACCES )
      expect { described_class.write( path, 'x'.b, files ) }.to raise_error( Errno::EACCES )
      expect( files.paths ).to eq( [] )
    end

    it 'moves a refused destination aside, renames again, then removes it' do
      file_wrapper = instance_double( 'FileWrapper', open: nil )
      temp = nil
      expect( file_wrapper ).to receive( :open ) { |filepath, _flags| temp = filepath }
      expect( file_wrapper ).to receive( :rename ).ordered.and_raise( Errno::EACCES )
      expect( file_wrapper ).to receive( :exist? ).with( path ).ordered.and_return( true )
      expect( file_wrapper ).to receive( :directory? ).with( path ).ordered.and_return( false )
      expect( file_wrapper ).to( receive( :rename ).ordered { |from, to| expect( [from, to] ).to eq( [path, "#{temp}.old"] ) } )
      expect( file_wrapper ).to( receive( :rename ).ordered { |from, to| expect( [from, to] ).to eq( [temp, path] ) } )
      expect( file_wrapper ).to( receive( :rm_f ).ordered { |filepath| expect( filepath ).to eq( "#{temp}.old" ) } )
      expect( file_wrapper ).to( receive( :rm_f ).ordered { |filepath| expect( filepath ).to eq( temp ) } )

      described_class.write( path, 'x'.b, file_wrapper )
    end

    it 'replaces a destination whose first rename is refused, leaving nothing else behind' do
      files.add( path, 'old' )
      calls = 0
      allow( files ).to receive( :rename ).and_wrap_original do |original, *args|
        calls += 1
        raise Errno::EACCES if calls == 1

        original.call( *args )
      end
      described_class.write( path, 'new'.b, files )
      expect( files[path] ).to eq( 'new' )
      expect( files.paths ).to eq( [path] )
    end

    it 'puts the destination back when the rename after moving it aside is refused too' do
      files.add( path, 'old' )
      allow( files ).to receive( :rename ).and_wrap_original do |original, from, to|
        raise Errno::EACCES if to == path && from.end_with?( '.tmp' )

        original.call( from, to )
      end
      expect { described_class.write( path, 'new'.b, files ) }.to raise_error( Errno::EACCES )
      expect( files[path] ).to eq( 'old' )
      expect( files.paths ).to eq( [path] )
    end

    it 'leaves the destination in place when it cannot be moved aside' do
      files.add( path, 'old' )
      allow( files ).to receive( :rename ).and_raise( Errno::EACCES )
      expect { described_class.write( path, 'new'.b, files ) }.to raise_error( Errno::EACCES )
      expect( files[path] ).to eq( 'old' )
      expect( files.paths ).to eq( [path] )
    end

    it 'fails, leaving it and no temporary file, when a directory is in the way' do
      files.mkdir( path )
      expect { described_class.write( path, 'x'.b, files ) }.to raise_error( SystemCallError )
      expect( files.directory?( path ) ).to be( true )
      expect( files.paths ).to eq( [] )
    end
  end
end
