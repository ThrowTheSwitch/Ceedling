# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/errors'
require 'migration/source/source_text'

module Migration

  # The inverse of SourceText: lines back to bytes in the file's original encoding, line
  # ending style, and byte order mark, written so that a failure never leaves a partial file.
  module TextWriter

    # Bytes for `source`'s lines exactly as SourceText found them, with any changes made
    def self.render(source)
      text = source.lines.join( source.eol ) + (source.final_newline ? source.eol : '')
      bytes = encode( text, source.encoding )
      return bytes if source.bom.nil?

      return SourceText::BOMS[source.bom] + bytes
    end

    # Characters the original encoding cannot hold are written as '?'. Only text the
    # migration adds can contain them, and it adds only ASCII apart from moved user text.
    def self.encode(text, encoding)
      return text.encode( encoding, invalid: :replace, undef: :replace, replace: '?' ).force_encoding( Encoding::BINARY )
    end

    # Write to a temporary file beside the destination, flush it to disk, then rename it
    # over the destination. A rename within one directory is atomic on every platform
    # Ceedling supports. Windows refuses to rename over a file another process holds open,
    # so there the destination is removed first and the rename retried once. Every file
    # operation goes through `file_wrapper`.
    def self.write(filepath, bytes, file_wrapper)
      temp = temp_path( filepath )
      file_wrapper.open( temp, 'wb' ) do |file|
        file.write( bytes )
        file.flush
        file.fsync
      end
      replace( temp, filepath, file_wrapper )
    ensure
      file_wrapper.rm_f( temp ) if temp
    end

    def self.temp_path(filepath)
      return File.join( File.dirname( filepath ), ".#{File.basename( filepath )}.#{Process.pid}.#{rand( 1_000_000 )}.tmp" )
    end

    def self.replace(temp, filepath, file_wrapper)
      file_wrapper.rename( temp, filepath )
    rescue SystemCallError
      file_wrapper.rm_f( filepath )
      file_wrapper.rename( temp, filepath )
    end

    private_class_method :encode, :temp_path, :replace
  end
end
