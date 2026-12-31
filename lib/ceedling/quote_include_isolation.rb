# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/paths/listed_path'

class QuoteIncludeIsolator
  # One staged directory and the originals copied into it, keyed original => copy.
  #
  # `stand_ins` maps each file that only includes a copy to that copy's original. `neighbors` maps
  # the full path by which a copy names a neighbor to the path its original gives it. `reasons`
  # is the caller's, for what it says of each copy. `plan` is the HeaderCopyPlan of files still to
  # write.
  Isolation = Struct.new( :dir, :copies, :stand_ins, :neighbors, :plan, :reasons )

  class Isolation
    # One path in a dependency file, with the blanks a backslash escapes
    TOKEN = /(?:\\[ \t#]|\S)+/n unless const_defined?(:TOKEN, false)

    def copy_of(original)
      copies.fetch( original )
    end

    # Rewrites a dependency file's text to name each original in place of its copy, and each
    # neighbor as the original names it. The block gets each original whose copy the text named.
    #
    # Only a whole path is replaced, since one copy's name can begin another's.
    def restore_paths(text)
      restored = text.b.gsub( TOKEN ) do |token|
        path, colon = unescaped( token )
        original    = original_of( path )
        yield original if original && block_given?
        original ||= neighbor_of( path )
        original ? escaped( original ) + colon : token
      end
      return restored.force_encoding( text.encoding )
    end

    private

    # Any copy's path holds the staged directory's own name, a cheap first test
    def original_of(path)
      return path.include?( File.basename( dir ) ) ? originals[ListedPath.place( path )] : nil
    end

    def neighbor_of(path)
      return ( neighbors || {} )[path]
    end

    def originals
      return @originals ||= copies.invert.merge( stand_ins || {} ).to_h { |copy, original| [ListedPath.place( copy ), original] }
    end

    # The path a token names, with `/` for the separators a Windows compiler writes, and the
    # colon of a target
    def unescaped(token)
      path = token.dup.force_encoding( Encoding::UTF_8 )
      return ['', ''] unless path.valid_encoding?

      name = path.delete_suffix( ':' )
      return [name.gsub( /\\([ \t#])/ ) { $1 }.gsub( '$$', '$' ).tr( '\\', '/' ), path[name.length..].b]
    end

    def escaped(path)
      return path.gsub( /[ \t#]/ ) { |character| "\\#{character}" }.gsub( '$', '$$' ).b
    end
  end
end
