# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'pathname'

module Migration

  # One entry of `:mixins ↳ :enabled`: its index and text, and the file it names (an
  # absolute path), or why that file is not known
  Reference = Struct.new( :index, :text, :filepath, :problem, keyword_init: true ) do
    def name?
      return !FileGraph.filepath?( text )
    end
  end

  # The files a configuration references through `:mixins ↳ :enabled`, found the way
  # Ceedling finds them: an entry with an extension or a path separator is a file path, and
  # any other entry is a name looked for in each `:mixins ↳ :load_paths` directory in turn.
  # Relative paths are taken from the configuration's own directory, where Ceedling runs.
  module FileGraph
    def self.references(data, base_dir)
      mixins = data.is_a?( Hash ) ? data[:mixins] : nil
      return [] unless mixins.is_a?( Hash ) && mixins[:enabled].is_a?( Array )

      load_paths = Array( mixins[:load_paths] ).map( &:to_s )
      extensions = yaml_extensions( data )
      return mixins[:enabled].each_with_index.map { |entry, index| reference( entry.to_s, index, load_paths, extensions, base_dir ) }
    end

    def self.filepath?(text)
      return !File.extname( text ).empty? || text.include?( '/' ) || text.include?( File::SEPARATOR )
    end

    def self.reference(text, index, load_paths, extensions, base_dir)
      if text.include?( '#{' )
        return Reference.new( index: index, text: text, problem: 'it uses inline Ruby, so the file it names is known only when Ceedling runs' )
      end

      path = resolve( text, load_paths, extensions, base_dir )
      return Reference.new( index: index, text: text, filepath: path ) unless path.nil?

      return Reference.new( index: index, text: text, problem: 'no file it names could be found' )
    end

    def self.resolve(text, load_paths, extensions, base_dir)
      candidates = if filepath?( text ) then [text]
                   else load_paths.product( extensions ).map { |path, extension| File.join( path, text + extension ) }
                   end
      return candidates.map { |path| File.expand_path( path, base_dir ) }.find { |path| File.file?( path ) }
    end

    def self.yaml_extensions(data)
      extension = data[:extension].is_a?( Hash ) ? data[:extension][:yaml] : nil
      return Array( extension || '.yml' ).map( &:to_s )
    end

    # The text to write in place of `reference` so it names `output` instead. A name becomes
    # a path relative to `base_dir`: a migrated file's name has a dot in it, which Ceedling
    # would take for an extension.
    def self.renamed(reference, output, base_dir)
      return Pathname.new( File.expand_path( output ) ).relative_path_from( Pathname.new( base_dir ) ).to_s if reference.name?

      directory = File.dirname( reference.text )
      return File.basename( output ) if directory == '.' && !reference.text.start_with?( '.' )

      return File.join( directory, File.basename( output ) )
    end

    # A path as short as it can be shown, relative to the working directory when inside it
    def self.display(path)
      relative = Pathname.new( path ).relative_path_from( Pathname.pwd ).to_s
      return relative.start_with?( '..' ) ? path : relative
    rescue ArgumentError
      return path
    end

    private_class_method :reference, :resolve, :yaml_extensions
  end
end
