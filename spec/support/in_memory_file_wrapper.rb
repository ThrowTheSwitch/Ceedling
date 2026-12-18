# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'stringio'

# Stands in for FileWrapper in unit specs that need more than a few stubs: files and
# directories held in memory, so the spec never touches the disk.
#
# It has only the FileWrapper methods (METHODS) the code under test uses, each with
# FileWrapper's own parameters, and each fails as the disk would, with the same Errno.
# spec/units/bin/migration/in_memory_file_wrapper_spec.rb holds it to FileWrapper's
# signatures. spec/integration/in_memory_file_wrapper_spec.rb holds it to the disk's
# behavior.
#
# Paths are expanded, so '/w/a.yml' and a path naming the same file from elsewhere are one
# file. A file's parent directories exist once the file is added.
class InMemoryFileWrapper
  METHODS = %i[exist? directory? stat read read_binary open rm_f rename].freeze

  # What #stat returns: a file's size, as File::Stat gives it
  class Stat
    attr_reader :size

    def initialize(size)
      @size = size
    end
  end

  def initialize(files = {}, directories: [])
    @files = {}
    @directories = Set.new
    directories.each { |path| mkdir( path ) }
    files.each { |path, content| add( path, content ) }
  end

  # Test setup and inspection

  def add(path, content)
    mkdir( File.dirname( path ) )
    @files[key( path )] = content.b
    return self
  end

  def mkdir(path)
    path = key( path )
    until @directories.include?( path ) || path == File.dirname( path )
      @directories << path
      path = File.dirname( path )
    end
    return self
  end

  def [](path)
    return @files[key( path )]
  end

  # Every file's path, sorted
  def paths
    return @files.keys.sort
  end

  # FileWrapper

  def exist?(filepath)
    return file?( filepath ) || directory?( filepath )
  end

  def directory?(path)
    path = key( path )
    return @directories.include?( path ) || path == File.dirname( path )
  end

  def stat(filepath)
    return Stat.new( 0 ) if directory?( filepath )

    return file?( filepath ) ? Stat.new( @files[key( filepath )].bytesize ) : nil
  end

  # As text, as File.read gives it; with a length, that many bytes
  def read(filepath, length=nil)
    content = read_binary( filepath )
    return length.nil? ? content.force_encoding( Encoding.default_external ) : content.byteslice( 0, length )
  end

  def read_binary(filepath)
    raise Errno::EISDIR.new( filepath ) if directory?( filepath )
    raise Errno::ENOENT.new( filepath ) unless file?( filepath )

    return @files[key( filepath )].dup
  end

  # Write modes ('w', 'wb') store what the block wrote when it returns; read modes yield
  # the file's content
  def open(filepath, flags)
    return yield( StringIO.new( read_binary( filepath ) ) ) unless flags.to_s.include?( 'w' )

    writable!( filepath )
    io = StringIO.new( ''.b )
    result = yield( io )
    @files[key( filepath )] = io.string
    return result
  end

  def rm_f(filepath, _options = {})
    @files.delete( key( filepath ) )
  end

  def rename(source, destination)
    raise Errno::ENOENT.new( source ) unless file?( source )

    writable!( destination )
    @files[key( destination )] = @files.delete( key( source ) )
    return 0
  end

  private

  def key(path)
    return File.expand_path( path.to_s )
  end

  def file?(path)
    return @files.key?( key( path ) )
  end

  def writable!(path)
    raise Errno::EISDIR.new( path ) if directory?( path )
    raise Errno::ENOENT.new( path ) unless directory?( File.dirname( key( path ) ) )
  end
end
