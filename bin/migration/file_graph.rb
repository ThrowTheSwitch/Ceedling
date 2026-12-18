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
    # Where and how a name is looked for
    Finder = Struct.new( :load_paths, :extensions, :base_dir, :file_wrapper, keyword_init: true ) do
      # The paths a name could be, one per load path and extension
      def candidates(name)
        return load_paths.product( extensions ).map { |path, extension| File.join( path, name + extension ) }
      end

      # The first of `paths`, taken from the configuration directory, that is a file
      def first_file(paths)
        return paths.map { |path| File.expand_path( path, base_dir ) }.find { |path| file_wrapper.exist?( path ) && !file_wrapper.directory?( path ) }
      end
    end

    # `file_wrapper` answers whether each candidate file exists
    def self.references(data, base_dir, file_wrapper)
      entries = enabled( data )
      return [] if entries.empty?

      finder = Finder.new( load_paths: Array( data[:mixins][:load_paths] ).map( &:to_s ), extensions: yaml_extensions( data ),
                           base_dir: base_dir, file_wrapper: file_wrapper )
      return entries.each_with_index.map { |entry, index| reference( entry.to_s, index, finder ) }
    end

    # The `:mixins ↳ :enabled` entries, as written
    def self.enabled(data)
      mixins = data.is_a?( Hash ) ? data[:mixins] : nil
      return mixins.is_a?( Hash ) && mixins[:enabled].is_a?( Array ) ? mixins[:enabled] : []
    end

    def self.filepath?(text)
      return !File.extname( text ).empty? || text.include?( '/' ) || text.include?( File::SEPARATOR )
    end

    def self.reference(text, index, finder)
      if text.include?( '#{' )
        return Reference.new( index: index, text: text, problem: 'it uses inline Ruby, so the file it names is known only when Ceedling runs' )
      end

      path = resolve( text, finder )
      return Reference.new( index: index, text: text, filepath: path ) unless path.nil?

      return Reference.new( index: index, text: text, problem: 'no file it names could be found' )
    end

    def self.resolve(text, finder)
      return finder.first_file( filepath?( text ) ? [text] : finder.candidates( text ) )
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
