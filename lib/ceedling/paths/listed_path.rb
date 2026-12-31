# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/path_spellings'
require 'ceedling/filesystem/project_paths'

# What a list of files keeps of each path: its text, and the place that text names. PathList
# and CollectionIndex share this, so they always agree on which paths are one file.
#
# Pure functions over text.
module ListedPath

  # The place and text of one path, its text frozen and spelled as given
  def self.of(path)
    text = text_of( path )
    raise ::ArgumentError, "#{path.inspect} is not a path" if text.nil?

    text = String.new( text ).freeze unless text.frozen?
    return [locate( text ), text]
  end

  # The same text for every spelling of the file `path` names, or nil for what isn't a path
  def self.place(path)
    text = text_of( path )
    return text.nil? ? nil : locate( text )
  end

  # The absolute path of the file `text` names. ProjectPaths trims what a project file says of
  # space at either end, or after a `+:` or `-:`, but ` a.c` and `a.c` are two files on a disk.
  # A `./` ahead and a `/.` behind name the same file, and leave no such space at an end.
  def self.absolute(text)
    text = "./#{text}" if text.match?( /\A(?:\s|[+-]:)/ )
    text = "#{text}/." if text.match?( /\s\z/ )

    return ProjectPaths.absolute( text )
  end

  # The text of a String, or of what stands for one as a Pathname and an Include do. Nil
  # for anything else.
  def self.text_of(path)
    return nameable?( path ) ? path : nil if path.is_a?( String )

    reader = [:to_path, :to_str].find { |name| path.respond_to?( name ) }
    return nil if reader.nil?

    text = path.public_send( reader )
    return text.is_a?( String ) && nameable?( text ) ? text : nil
  end

  # Whether text can name a file at all. Broken or wide encodings and a null can't be
  # resolved to a place.
  def self.nameable?(text)
    return text.valid_encoding? && text.encoding.ascii_compatible? && !text.include?( "\0" )
  end

  def self.locate(text)
    return PathSpellings.key( absolute( text ) )
  end

  private_class_method :nameable?, :locate

end
