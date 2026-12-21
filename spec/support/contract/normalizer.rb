# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'pathname'
require 'contract/contract'

module Contract

  # Turns the paths a build or a compiler writes into one comparable spelling.
  #
  # A normalized path is relative to the project root, with forward slashes and no `.`
  # segments. A path beside the project keeps its `../`, one in the far directory starts
  # `%{far}/`, and one in this checkout starts `%{ceedling}/`. Anything else outside the
  # workspace is a system file, `<system>`. Temporary directory names a build makes are
  # written `<tmp>`, so two runs compare equal.
  class Normalizer

    SYSTEM = '<system>'.freeze

    # Dir.mktmpdir names, as Ruby forms them
    TMPNAME = /d\d{8}-\d+-[0-9a-z]+/.freeze

    # A build directory that stands for a shortened root, `_<name>_<8 hex digits>`. The
    # digits hash the root's spelling, which holds a far directory's temporary name.
    MARKER = %r{(?<![^/])(_[^/]+_)[0-9A-F]{8}(?![^/])}.freeze

    # `base` is the directory a relative path in a build's output is relative to, which is
    # the directory Ceedling ran in. It defaults to the project root.
    def initialize(workspace, base: nil)
      @app   = Normalizer.slashed( workspace.app )
      @base  = Normalizer.slashed( base || workspace.app )
      @roots = [
        [workspace.app,  ''],
        [workspace.far,  '%{far}/'],
        [workspace.root, '../'],
        [CHECKOUT,       '%{ceedling}/']
      ].map { |dir, prefix| [Normalizer.slashed( dir ), prefix] }
      @climbs = climbs( workspace.app )
    end

    # One path in the comparable spelling
    def path(raw)
      text = Normalizer.slashed( Normalizer.unquote( raw.to_s.strip ) )
      return text if text.empty?

      # A relative path names a place under the directory Ceedling ran in
      text = Normalizer.slashed( File.expand_path( text, @base ) ) if @base != @app && !Normalizer.absolute?( text )

      # A climb out of the project into the checkout or the far directory is spelled as
      # those roots are, since its length depends on where the workspace sits. A climb
      # that returns to the project is spelled from the project root.
      if text.start_with?( '../' )
        expanded = Normalizer.slashed( File.expand_path( text, @app ) )
        text = expanded if @roots.any? { |dir, prefix| (prefix.empty? || prefix.start_with?( '%' )) && Normalizer.within?( expanded, dir ) }
      end

      if Normalizer.absolute?( text )
        root, prefix = @roots.find { |dir, _| Normalizer.within?( text, dir ) }
        return SYSTEM if root.nil?

        text = prefix + text[root.length..-1].delete_prefix( '/' )
      end

      return Normalizer.mask_markers( Normalizer.clean( text ).gsub( TMPNAME, '<tmp>' ) )
    end

    # A path with the workspace and checkout prefixes replaced, its separators and `./`
    # kept as written. A climb to the far directory or the checkout goes first, since a climb
    # through the file system's root holds the root's absolute spelling, and replacing that
    # alone would leave the climb's `..` behind.
    def raw(text)
      text = text.to_s.strip
      @climbs.each do |climb, prefix|
        text = text.gsub( "#{climb}/", prefix ).gsub( climb, prefix.chomp( '/' ) )
      end
      @roots.each do |dir, prefix|
        [dir, dir.tr( '/', '\\' )].uniq.each do |spelling|
          text = text.gsub( "#{spelling}/", prefix ).gsub( "#{spelling}\\", prefix.tr( '/', '\\' ) ).gsub( spelling, prefix.chomp( '/' ) )
        end
      end
      return Normalizer.mask_markers( text.gsub( TMPNAME, '<tmp>' ) )
    end

    # Free text, such as an error line, with every workspace path made relative. Times
    # and a linker's section offsets, which vary with nothing a row controls, are masked.
    # Typographic quotes become plain ones, since a compiler picks them by locale. A
    # diagnostic's trailing option tag is dropped, since GCC 13 writes `[-Werror=x]` where
    # GCC 14 writes `[-Wx]`. Apple's undefined-symbols headline varies by linker version
    # and architecture, so it is written one way.
    def text(line)
      return raw( line )
        .gsub( /\b\d+(\.\d+)? (milliseconds|seconds|sec)\b/, '<time>' )
        .gsub( /\(All: [^)]*\)/, '(<time>)' )
        .gsub( /\+0x\h+/, '+<offset>' )
        .tr( "‘’“”", %q(''"") )
        .sub( / \[-W[^\]]+\]\z/, '' )
        .sub( /\A(ld: )?Undefined symbols( for architecture \w+)?:/, 'Undefined symbols:' )
    end

    # -------------------------------------------------------------------------

    # A marker's digits replaced, so a root's marker names it without the hash of its spelling
    def self.mask_markers(text)
      return text.gsub( MARKER, '\\1<hash>' )
    end

    def self.slashed(path)
      return path.tr( '\\', '/' )
    end

    def self.unquote(path)
      return path[1..-2] if path.length >= 2 && path.start_with?( '"' ) && path.end_with?( '"' )
      return path
    end

    def self.absolute?(path)
      return path.start_with?( '/' ) || path.match?( %r{\A[A-Za-z]:/} )
    end

    # Whether `path` is `dir` or below it. Windows paths compare without letter case.
    def self.within?(path, dir)
      return false if dir.empty?

      if path.match?( %r{\A[A-Za-z]:/} )
        path = path.downcase
        dir  = dir.downcase
      end
      return path == dir || path.start_with?( "#{dir.chomp( '/' )}/" )
    end

    # Drops empty and `.` segments. `..` stays, since a lexical climb can name a symlink's
    # parent rather than the parent written.
    def self.clean(path)
      lead     = path.start_with?( '/' ) ? '/' : ''
      segments = path.split( '/' ).reject { |segment| segment.empty? || segment == '.' }
      cleaned  = lead + segments.join( '/' )
      return cleaned.empty? ? '.' : cleaned
    end

    # The prerequisites of every rule in a make dependency file, as written.
    #
    # A `\` before a newline continues the line, and `\ ` is a space in a name. A target
    # ends at the first colon followed by space or the line's end, so a drive letter's
    # colon stays in its name.
    def self.parse_d(text)
      joined = text.to_s.gsub( "\r\n", "\n" ).gsub( /\\\n/, ' ' )
      deps   = []

      joined.each_line do |line|
        line = line.chomp
        next if line.strip.empty?

        separator = line.index( /:(\s|\z)/ )
        next if separator.nil?

        tokens( line[(separator + 1)..-1] ).each { |token| deps << token unless deps.include?( token ) }
      end

      return deps
    end

    # Whitespace-separated make tokens, with `\ ` taken as a space and `$$` as `$`
    def self.tokens(text)
      found   = []
      current = +''
      chars   = text.chars
      index   = 0

      while index < chars.size
        char = chars[index]
        if char == '\\' && chars[index + 1] == ' '
          current << ' '
          index += 2
          next
        end

        if char.match?( /\s/ )
          found << current unless current.empty?
          current = +''
        else
          current << char
        end
        index += 1
      end

      found << current unless current.empty?
      return found.map { |token| token.gsub( '$$', '$' ) }
    end

    # Each filename a preprocessor's line markers name, as the marker's string literal
    # holds it, in order of first appearance. Names in angle brackets, such as
    # `<built-in>`, are left out.
    def self.parse_markers(text)
      names = []
      text.to_s.each_line do |line|
        match = line.match( /\A#\s*(?:line\s+)?\d+\s+"((?:\\.|[^"\\])*)"/ )
        next if match.nil?

        name = match[1]
        next if name.start_with?( '<' )

        names << name unless names.include?( name )
      end
      return names
    end

    # A C string literal's content with its escapes undone, as `\\` to `\`
    def self.unescape_c(literal)
      return literal.gsub( /\\(.)/m ) do
        case Regexp.last_match( 1 )
        when 'n' then "\n"
        when 't' then "\t"
        else Regexp.last_match( 1 )
        end
      end
    end

    private

    # The spelling of each far or checkout root as a climb from the project root, which a
    # raw path may hold in place of the root's absolute spelling
    def climbs(app)
      return @roots.filter_map do |dir, prefix|
        next unless prefix.start_with?( '%' )

        [Normalizer.slashed( Pathname.new( dir ).relative_path_from( Pathname.new( app ) ).to_s ), prefix]
      rescue ArgumentError
        nil
      end
    end

  end

end
