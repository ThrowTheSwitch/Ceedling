# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'digest/sha2'
require 'ceedling/diagnostics/toolchain_output'

# What a compiler last said against a test's header copies where the source wasn't to blame, kept in
# a file beside the object's .d file. It outlives the object, so that the next compile can be weighed
# against it.
#
# The file's first line is a digest of what the compiler said, and its second of the places where
# each file it missed is found. Two lines follow for each such file: the one that asked for it, and
# its name. No .d file names a missing file, so nothing else shows that it has come.
class RejectionRecord

  # `dirs` gives the directories where a missing file could turn up. It is asked only when needed.
  def initialize(path, file_wrapper, &dirs)
    @path         = path
    @file_wrapper = file_wrapper
    @dirs         = dirs
  end

  # Whether the compiler said the same at the last build. Keeps what it said now.
  def repeated?(outputs)
    missing = outputs.filter_map { |output| ToolchainOutput.missing_file( output ) }.uniq
    content = [digest( words_of( outputs ) ), digest( places_of( missing ) ), *missing.flatten].join( "\n" )
    return true if @file_wrapper.exist?( @path ) and @file_wrapper.read( @path ) == content

    @file_wrapper.write( @path, content )
    return false
  end

  # Whether a file that the compiler missed has since come or gone somewhere it could be found
  def outdated?
    return false unless @file_wrapper.exist?( @path )

    _, places, *missing = @file_wrapper.read( @path ).split( "\n" )
    return places != digest( places_of( missing.each_slice( 2 ).to_a ) )
  end

  def remove
    @file_wrapper.rm_f( @path )
  end

  private

  # A word that holds a digit can change at each build, as a process ID or a temporary file's name
  # does. The text can be in any encoding.
  def words_of(outputs)
    return outputs.map { |output| output.to_s.scrub.gsub( /\S*\d\S*/, '0' ) }
  end

  # Where each of `missing`, as `[asker, name]`, is found. The one that asked looks beside itself first.
  def places_of(missing)
    return [] if missing.empty?

    dirs  = @dirs.call
    paths = missing.flat_map { |asker, name| [File.dirname( asker ), *dirs].map { |dir| File.join( dir, name ) } }
    return paths.uniq.sort.select { |path| @file_wrapper.exist?( path ) }
  end

  def digest(lines)
    return Digest::SHA256.hexdigest( lines.join( "\n" ) )
  end

end
