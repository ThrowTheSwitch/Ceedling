# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'ceedling/exceptions'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/filesystem/project_paths'
require 'ceedling/paths/matchinator'

class Includes
  # Class method to convert mixed list of Include objects into an order-preserving list of hashes
  #
  # @param includes [Array<Include>] List of UserInclude and SystemInclude objects
  # @return [Array<Hash>] Array of hashes, each with 'type' and 'filepath' keys
  # @example
  #   includes = [
  #     UserInclude.new("header.h"),
  #     SystemInclude.new("stdio.h"),
  #     UserInclude.new("module.h")
  #   ]
  #   Include.to_hash(includes)
  #   # => [
  #   #   { 'type' => 'user', 'filepath' => 'header.h' },
  #   #   { 'type' => 'system', 'filepath' => 'stdio.h' },
  #   #   { 'type' => 'user', 'filepath' => 'module.h' }
  #   # ]
  def self.to_hashes(includes)
    return includes.map do |include|
      type =
        case include
        when MockInclude then 'mock'
        when UserInclude then 'user'
        when SystemInclude then 'system'
        # Plain `Include` (not a subclass) is bare -- undifferentiated user vs.
        # system, e.g. straight from bare-includes extraction, before any
        # reconciliation has sorted includes into the subclasses above.
        when Include then 'bare'
        else raise ArgumentError, "Unknown Include type: #{include.class}"
        end

      hash = {
        'type' => type,
        'filepath' => include.filepath,
      }
      # `include_path` is only ever meaningful on a reconciled UserInclude/SystemInclude,
      # so it's written only when actually set -- a cached build's YAML stays
      # uncluttered for the common, plain case.
      hash['include_path'] = include.include_path if include.include_path
      hash
    end
  end

  # Class method to convert a list of hashes back into Include objects
  #
  # @param hashes [Array<Hash>] Array of hashes with 'type' and 'filepath' keys
  # @return [Array<Include>] List of UserInclude and SystemInclude objects
  # @raise [ArgumentError] If hash is missing required keys or has invalid type
  # @example
  #   hashes = [
  #     { 'type' => 'user', 'filepath' => 'header.h' },
  #     { 'type' => 'system', 'filepath' => 'stdio.h' },
  #     { 'type' => 'user', 'filepath' => 'module.h' }
  #   ]
  #   Include.from_hashes(hashes)
  #   # => [
  #   #   UserInclude.new("header.h"),
  #   #   SystemInclude.new("stdio.h"),
  #   #   UserInclude.new("module.h")
  #   # ]
  def self.from_hashes(hashes)
    return hashes.map do |hash|
      raise ArgumentError, "Hash missing 'type' key" unless hash.key?('type')
      raise ArgumentError, "Hash missing 'filepath' key" unless hash.key?('filepath')
      
      case hash['type']
      when 'user'
        UserInclude.new(hash['filepath'], include_path: hash['include_path'])
      when 'mock'
        MockInclude.new(hash['filepath'])
      when 'system'
        SystemInclude.new(hash['filepath'], include_path: hash['include_path'])
      when 'bare'
        Include.new(hash['filepath'])
      else
        raise ArgumentError, "Invalid include type: #{hash['type']}. Must be 'user', 'system', 'mock', or 'bare'"
      end
    end
  end

  # Class method to extract all matching includes by filename pattern
  def self.filter(includes, pattern)
    includes.select { |include| include.filename =~ pattern }
  end

  # Class method to extract all system includes
  def self.system(includes)
    includes.select { |include| include.is_a?(SystemInclude) }
  end

  # Class method to extract all user includes
  def self.user(includes)
    includes.select { |include| include.is_a?(UserInclude) }
  end

  # Class method to check for a filename in the collection
  def self.contains?(includes, filename)
    includes.any? { |include| include.filename == filename }
  end

  # Class method for non-mutating sanitize
  #
  # @param includes [Array<Include>] List of includes to sanitize
  # @param block [Proc] Optional block passed to reject! for custom filtering
  # @yield [include] Each include object for custom rejection logic
  # @return [Array<Include>] New sanitized list
  # @example Basic usage
  #   Includes.sanitize(includes)
  # @example Custom rejection
  #   Includes.sanitize(includes) { |include, all| ... }
  def self.sanitize(includes, &block)
    _includes = includes.clone
    self.sanitize!(_includes, &block)
    return _includes
  end

  # Class method for mutating sanitize
  #
  # @param includes [Array<Include>] List of includes to sanitize in place
  # @param block [Proc] Optional block passed to reject! for custom filtering
  # @yield [include] Each include object for custom rejection logic
  # @return [Array<Include>] The modified includes list
  # @example Basic usage
  #   Includes.sanitize!(includes)
  # @example Custom rejection
  #   Includes.sanitize!(includes) { |include, all| ... }
  def self.sanitize!(includes, &block)
    # Remove any duplicates -- by filepath, not just filename, so two genuinely
    # different files that happen to share a basename are never mistaken for the
    # same entry and collapsed down to one.
    includes.uniq!( &:filepath )

    # Apply custom rejection with access to full list if block provided
    if block_given?
      includes.reject! { |include| yield(include, includes) }
    end

    # Ensure system includes come first
    self.sort!(includes)

    return includes
  end

  # Drops any include that carries no path of its own while another entry resolves to a
  # real file of the same basename. Only a list that mixes unresolved text with resolved
  # headers needs it, as a Partial's does under fallback. In a bare or scanned list every
  # entry is an #include as written, and a pathless one can name a different header.
  #
  # An unresolved include holds only the text as written, so its filepath has no
  # directory. Beside a resolved sibling of the same basename it can only reach a file by
  # search-path accident, and which file that is depends on search order rather than on
  # anything the test author wrote. Dropping it leaves the entries that name real files.
  #
  # A header genuinely sitting at an include root is not affected. It renders bare, but
  # its filepath is resolved and carries that root, so it is a path-bearing entry here.
  def self.drop_shadowed!(includes)
    resolved_basenames = includes
      .reject { |include| File.dirname( include.filepath ) == '.' }
      .map { |include| File.basename( include.filepath ) }
      .to_set

    includes.reject! do |include|
      File.dirname( include.filepath ) == '.' &&
        resolved_basenames.include?( File.basename( include.filepath ) )
    end

    return includes
  end

  # Class method to reconcile bare, user, and system includes returning a list of
  # reconciled user and system includes.
  #
  # Purpose
  # -------
  # Bare include preprocessing extracts user and system includes, but there's no way
  # to explicitly differentiate these. Meanwhile, by necessity, user and system include
  # extraction can identify too many includes. This class method uses the knowledeg of
  # the different types of extraction to reconcile the two lists. It accomplishes:
  #  1. Paring down system includes to the include directives used in original file.
  #  2. Paring down user includes to the include directives used in original file.
  #  3. Reconciling a list of user & system includes properly distinguished.
  #
  # Method
  # ------
  # User (and mock) includes are matched against bare entries by path, not merely by
  # filename, since a project may legitimately contain two files of the same name in
  # different directories. Matching honors however much path either side carries: a bare
  # entry's literal #include text can carry more path than its candidate (a fallback text
  # scan sees only what's literally written) or less (a candidate directives-only
  # preprocessing resolved to a fuller real location than an unqualified bare #include
  # ever names). Each bare entry pairs with one candidate, the entry with the fewest
  # candidates first (`pair_candidates`), so a pathless entry never takes the header a
  # same-named entry with a folder names. An entry takes the candidate its whole path names
  # if there is one, else the first unclaimed one in `user`'s own order, which is already
  # real preprocessor-derived resolution order. `on_ambiguous`, when given, is called with
  # the bare filepath, the chosen candidate, and every candidate no entry took, so a caller
  # with somewhere to log that (reconcile itself carries no logger) can surface it.
  #
  # System includes are still matched by filename alone: a system header commonly reaches
  # the same basename through more than one real file (a compiler-provided header
  # #include_next-ing its libc counterpart, for instance) as a normal, benign toolchain
  # detail rather than a genuine project-file conflict, and a system header is never a
  # candidate module Ceedling needs to build -- there's no project-identity question here
  # worth hard-erroring over.
  #
  # A matched system include's `filepath` is its real, resolved location (possibly
  # absolute), which is what identity and deduplication need but is wrong to render
  # verbatim into a generated file. Each matched system include is therefore rebuilt
  # carrying `include_path:` recovered from `bare` -- the original, as-written directive
  # text -- via `best_bare_match`, so `<sys/stat.h>` renders as written instead of
  # collapsing to `<stat.h>`.
  #
  # A matched user include renders filename-only whenever its basename is unique
  # among this reconciliation's own results, not with the path its candidate resolved
  # to. That path is project-relative, as `src/Types.h` is. From a generated file living
  # somewhere else entirely, it reaches the header only when the project root is a search
  # path. The reconciled list records which headers a file includes. Each file Ceedling
  # generates from it spells them for itself, as the test's search paths reach each
  # header (see Include#spelled_by), so a header reached only through a folder below
  # a search path is written with that folder.
  #
  # When two or more matched user includes DO share a basename -- the genuinely
  # destructive case, since a plain basename-only render for either one would then
  # be ambiguous and silently pick just one of the real files, dropping the other's
  # declarations from the reconstructed file entirely -- `reconcile` disambiguates
  # them using each one's own REAL, RESOLVED `filepath` (from the accurate pass or
  # the fallback text scan, never a literal, unresolved directive), computing the
  # shortest trailing-path suffix that's unique among that colliding group. This
  # never needs to reach further than the two (or more) files' own real, distinct
  # containing directories, so it never risks reaching past what Ceedling's own
  # per-directory search paths can find. See `disambiguating_user_include_path`.
  #
  # `test_filepath` is the anchor a bare entry's own `..` resolves against -- a bare
  # scan sees a directory-relative #include exactly as written, `..` and all, so it's
  # resolved here against the one file any such directive could possibly belong to:
  # the test file itself. It's also carried so a caller's own `on_ambiguous` block can
  # name the one test file whose #include statement is worth a closer look, since
  # nothing further up the call stack adds that context on its own.
  #
  # `entered` gives the header an #include's line entered, as { text => path }, for each
  # #include where that is known. Such an entry pairs with that header alone, so no same-named
  # header can take its place. A nil path marks an entry that pairs by its text on purpose, so
  # its choice is never called ambiguous.
  def self.reconcile(bare:, user:, system:, test_filepath: nil, entered: {}, &on_ambiguous)
    # Validate input types

    # `bare` can only be base Include objects, no sub-classes.
    unless bare.is_a?(Array) && bare.all? { |include| include.class == Include }
      raise ArgumentError, "`bare` must be an Array of Include objects"
    end

    # Ensure `user` is an array of UserInclude objects or sub-classes
    unless user.is_a?(Array) && user.all? { |include| include.is_a?(UserInclude) }
      raise ArgumentError, "`user` must be an Array of UserInclude objects"
    end

    # Ensure `system` is an array of SystemInclude objects or sub-classes
    unless system.is_a?(Array) && system.all? { |include| include.is_a?(SystemInclude) }
      raise ArgumentError, "`system` must be an Array of SystemInclude objects"
    end

    return [] if bare.empty?

    bare_filenames = Set.new(bare.map(&:filename))

    # One entry per #include line written. A compiler's wrapper header, such as GCC's
    # <stdint.h> doing #include_next <stdint.h>, is entered at two paths that render alike.
    # The first is the one the file named.
    system_includes = system.select do |include|
      bare_filenames.include?(include.filename)
    end.map do |include|
      original = best_bare_match(bare, include.filepath)
      SystemInclude.new(include.filepath, include_path: original.filepath)
    end.uniq( &:to_s )

    # One file a preprocessor names two ways, as `drivers/./foo.h`, is one candidate
    user_filepaths = user.map(&:filepath).uniq { |filepath| Matchinator.segments(filepath) }
    user_by_filepath = {}
    user.each { |include| user_by_filepath[include.filepath] ||= include }

    anchor = test_filepath && File.dirname(test_filepath)

    # Text and header both by the place they name, as a bare entry and a candidate compare
    entered = entered.to_h { |text, path| [Matchinator.segments(PathMatcher.resolve_relative(text, anchor: anchor)), path && Matchinator.segments(path)] }
    by_text = entered.select { |_text, header| header.nil? }

    entries = bare.map do |bare_include|
      # A directory-relative #include's own literal text is anchored to the one file
      # a bare scan could have found it in -- the test file itself, never a header,
      # since bare extraction never recurses into one. Resolving here, once, means
      # every candidate below is compared against an ordinary, ..-free path exactly
      # as if it had been written that way to begin with.
      bare_filepath = PathMatcher.resolve_relative(bare_include.filepath, anchor: anchor)

      # Matching is deliberately bidirectional: a bare entry can carry either more path
      # than its candidate (literal, unresolved #include text against a bare-scanned
      # candidate from fallback preprocessing) or less (a pathless bare entry against a
      # candidate directives-only preprocessing resolved to a fuller real location) --
      # either side may be the more specific one, so whichever is shorter sets how many
      # of the longer one's trailing segments must match.
      # The candidate the entry's whole path names comes first
      matched = user_filepaths.select { |filepath| paths_correspond?(bare_filepath, filepath) }
      matched = matched.partition { |filepath| Matchinator.segments(filepath) == Matchinator.segments(bare_filepath) }.flatten

      header  = entered[Matchinator.segments(bare_filepath)]
      matched = only_entered(matched, header, user_by_filepath) if header

      [bare_include, bare_filepath, matched]
    end

    chosen = pair_candidates(entries)

    user_includes = []
    entries.each_with_index do |(bare_include, bare_filepath, matched), index|
      filepath = chosen[index]
      next if filepath.nil?

      passed_over = matched - chosen.values
      on_ambiguous&.call(bare_include.filepath, filepath, passed_over) unless passed_over.empty? || by_text.key?(Matchinator.segments(bare_filepath))

      user_includes << as_written(user_by_filepath[filepath], bare_include, bare_filepath)
    end

    # Disambiguate same-basename results -- see the class comment above. A group of
    # one (the overwhelmingly common case) is left completely untouched.
    by_basename = user_includes.group_by(&:filename)
    user_includes = user_includes.map do |include|
      siblings = by_basename[include.filename]
      next include if siblings.length <= 1
      suffix = disambiguating_user_include_path(siblings.map(&:filepath), include.filepath)
      include.class.new(include.filepath, include_path: suffix)
    end

    # Always system includes first (C best practice).
    reconciled = system_includes + user_includes
    self.sort!(reconciled)
    return reconciled
  end

  # The one candidate that is the `header` an entry's line entered, or every candidate when none
  # is. A mock's line entered the stand-in for it, so a mock is never settled this way.
  def self.only_entered(matched, header, user_by_filepath)
    found = matched.find { |filepath| Matchinator.segments(filepath) == header && !user_by_filepath[filepath].is_a?(MockInclude) }
    return found ? [found] : matched
  end
  private_class_method :only_entered

  # Pairs bare entries with candidates, as { entry index => candidate filepath }. The most
  # constrained entry claims first, so a pathless #include never takes the header an
  # #include naming its folder needs. Ties go in bare order, which puts GCC's text ahead of
  # the text scan's. A computed #include's line-marker path, longer than its candidates,
  # claims after every written text. A repeat of an earlier entry's path claims nothing, as
  # GCC's `drivers/foo.h` and the text scan's `./drivers/foo.h` name one #include.
  def self.pair_candidates(entries)
    chosen = {}
    claimants(entries).sort_by { |index| claim_order( entries[index], index ) }.each do |index|
      filepath = entries[index][2].find { |candidate| !chosen.value?(candidate) }
      chosen[index] = filepath if filepath
    end

    return chosen
  end
  private_class_method :pair_candidates

  # The entries with a candidate, less any repeat of an earlier entry's path
  def self.claimants(entries)
    firsts = {}
    entries.each_with_index { |(_, bare_filepath, _), index| firsts[Matchinator.segments(bare_filepath)] ||= index }

    return entries.each_index.select do |index|
      _, bare_filepath, matched = entries[index]
      !matched.empty? and firsts[Matchinator.segments(bare_filepath)] == index
    end
  end
  private_class_method :claimants

  def self.claim_order(entry, index)
    _, bare_filepath, matched = entry
    length   = Matchinator.segments(bare_filepath).length
    computed = matched.all? { |candidate| length > Matchinator.segments(candidate).length }
    return [computed ? 1 : 0, matched.length, index]
  end
  private_class_method :claim_order

  # A mock's #include names it for CMock and the runner, so a mock keeps its bare entry's
  # text, anchored as `bare_filepath` is. GCC's entry names it first, with the #include as
  # written less a leading `./`, or a macro's expansion. Its candidate is the mock's place
  # below its mirror root, which can carry folders the #include never wrote. A bare entry
  # carrying more path than its candidate is the line-marker path of a computed #include,
  # which wrote no text, so the candidate stays. Any other #include keeps its candidate, the
  # header's real path.
  def self.as_written(candidate, bare_include, bare_filepath)
    return candidate unless candidate.is_a?(MockInclude)
    return candidate if Matchinator.segments(bare_filepath).length > Matchinator.segments(candidate.filepath).length

    return MockInclude.new(bare_filepath, directory_relative: bare_filepath != bare_include.filepath)
  end
  private_class_method :as_written

  # Two filepaths correspond if the shorter one's path segments equal the longer one's
  # own trailing segments, exactly, in order -- checked without regard for which side is
  # shorter, since either a bare entry or its candidate may be the one carrying less path.
  # Delegates to PathMatcher's own version of this same comparison rather than
  # reimplementing segment-splitting a second time.
  def self.paths_correspond?(a, b)
    PathMatcher.correspond?(a, b)
  end
  private_class_method :paths_correspond?

  # Finds the bare entry that best identifies a resolved system include's original,
  # as-written spelling. A bare entry carries no information about whether its own
  # #include was quoted or bracketed -- PreprocessinatorBareIncludesExtractor can't see
  # that far -- so a project's own same-named quoted include (`#include "stat.h"`) can
  # sit in `bare` right alongside a system one (`#include <sys/stat.h>`). Preferring the
  # *longest* path correspondence, rather than merely the first one found, keeps a short,
  # unrelated bare entry -- which trivially "corresponds" to any longer resolved path
  # ending in the same filename -- from shadowing the correct, more specific entry.
  # Falls back to the longest same-filename candidate, even without path correspondence,
  # only when the compiler's real search-path structure doesn't literally match the
  # directive's own spelling (a symlinked or vendored include root, for instance) --
  # this still can't happen for the filename-only match itself, since `system_includes`
  # was only reached because some bare entry already shares this filename.
  def self.best_bare_match(bare, filepath)
    candidates = bare.select { |bare_include| bare_include.filename == File.basename(filepath) }
    corresponding = candidates.select { |bare_include| paths_correspond?(bare_include.filepath, filepath) }
    pool = corresponding.empty? ? candidates : corresponding
    return pool.max_by { |bare_include| Matchinator.segments( bare_include.filepath ).length }
  end
  private_class_method :best_bare_match

  # The shortest trailing-path suffix of `filepath` (a matched user include's own
  # real, resolved location) that distinguishes it from every OTHER real filepath in
  # `sibling_filepaths` -- the full set of matched user includes sharing this one's
  # basename, `filepath` included. Starts at 2 segments (1 alone is the plain
  # basename these are colliding on in the first place) and grows only as far as
  # actually needed. Two files can share a basename yet still share a longer
  # trailing run too (e.g. two same-named headers nested identically under
  # different top-level trees) -- growth continues past any length that isn't yet
  # unique among the group, falling back to `filepath` in full only if every
  # shorter suffix remains ambiguous.
  def self.disambiguating_user_include_path(sibling_filepaths, filepath)
    segments = Matchinator.segments( filepath )
    others = (sibling_filepaths - [filepath]).map { |sibling| Matchinator.segments( sibling ) }

    (2..segments.length).each do |n|
      suffix = segments.last(n)
      return suffix.join('/') unless others.any? { |other| Matchinator.ends_with?(other, suffix, key: Matchinator::EXACT) }
    end

    segments.join('/')
  end

  # Sort list so system includes are at the beginning
  # (Best practice)
  def self.sort(includes)
    _includes = includes.clone
    self.sort!(_includes)
    return _includes
  end

  # Ruby's sort/sort_by family does not guarantee a stable sort -- confirmed by Ruby
  # core team (https://redmine.ruby-lang.org/issues/20226), not a version-specific bug.
  # With only two possible keys (system vs. everything else), most elements tie, and an
  # index-decorated sort_by (this method's own prior approach) turns out not to be the
  # airtight guarantee it looks like -- observed producing a different relative order
  # among tied elements on Windows Ruby 3.0-3.2 specifically, despite the explicit
  # tiebreaker, where every other platform/version combination tested came out fine.
  # partition sidesteps the question entirely: it's a simple filter, not a comparator
  # sort, so each group's own original relative order is preserved by definition, on
  # every Ruby version and platform, with nothing to be unstable about.
  def self.sort!(includes)
    system, other = includes.partition { |include| include.is_a?(SystemInclude) }
    includes.replace(system + other)
    return includes
  end
end


# Base class for C header includes
class Include
  attr_reader :filepath
  attr_reader :filename
  attr_reader :path
  attr_reader :include_path

  # Whether a scan rewrote this include's `..` against its file's own directory, so its
  # path is no longer the one written
  def directory_relative?
    return @directory_relative
  end

  # Initialize an Include object from a C include statement or simple filepath.
  #
  # @param statement [String] A C include statement. Examples:
  #  - #include "header.h"
  #  - #include <stdio.h>
  #  - A quoted/bracketed filepath (e.g., '"header.h"' or <stdio.h>')
  #  - A plain filepath (e.g., 'path/to/header.h')
  # @param include_path [String, nil] (default: nil)
  #  - When set, this exact spelling is used in the include directive, taking
  #    precedence over `filepath`/`filename`. This exists for a reconciled
  #    UserInclude/SystemInclude, whose `filepath` is deliberately the header's real,
  #    resolved location (needed elsewhere for identity -- see `Includes.sanitize!`)
  #    rather than the original, as-written directive text a reconciled render needs.
  # @raise [ArgumentError] If the statement is empty or becomes empty after cleaning
  def initialize(statement, include_path: nil, directory_relative: false)
    @filepath = clean(statement)
    @directory_relative = directory_relative

    raise ArgumentError, "Empty include statement" if @filepath.empty?

    @filename = File.basename(@filepath)
    @path = File.dirname(@filepath)
    @include_path = clean(include_path) if include_path
  end

  # Resolves any `..` in this include's own filepath against `anchor` (a directory
  # path in the same representation `filepath` itself uses), returning a new instance
  # of this same class if resolution actually changed anything, or this instance
  # unchanged otherwise. A raw text scan -- unlike a real compiler, which resolves a
  # directory-relative #include on its own while opening it -- has no way to know
  # which real file its own literal directive text reaches until this runs.
  def anchored(anchor)
    resolved = PathMatcher.resolve_relative( @filepath, anchor: anchor )
    return self if resolved == @filepath
    return self.class.new( resolved, include_path: @include_path, directory_relative: true )
  end

  # This #include by a spelling through which `search`, a HeaderSearch, reaches its header
  # (see HeaderSearch on spellings). Its own text stays wherever it already reaches the header.
  # Its path becomes the header, so a caller weighing which header it names reads the header
  # itself.
  #
  # A `resolved` #include holds the path the compiler found its header by. One as written names
  # the header beside its includer, in directory `from`, ahead of any a search path finds, as the
  # compiler's quote rule does. A header found either way that no search path reaches by any
  # spelling is written by its absolute path, which reaches it from wherever the generated file
  # lives. A header in the build root keeps its text, which the compiler's own search paths reach.
  # The compiler finds a search path's header from there, so an #include as written with no
  # header beside its includer is spelled by the one the search paths find. One whose header isn't
  # found comes back as it is.
  def spelled_by(search, from: nil, resolved: false)
    header, named = header_in( search, from, resolved )
    spelling      = header && spelling_of( search, header, resolved || named )
    return spelling ? self.class.new( header, include_path: spelling, directory_relative: @directory_relative ) : self
  end

  # Method specialized by subclasses
  def to_s()
    # Simple string representation of class contents with no additional formatting or #include decoration
    return @filename
  end

  def to_str()
    # Coerce to string for implicit conversions (e.g., string interpolation, concatenation)
    # For instance, Rake#FileList needs this to treat Include objects as strings when extending with #pathmap
    return @filename
  end

  # Equality operator -- for Include objects and strings
  def ==(other)
    case other
    when String
      include == other
    when UserInclude, MockInclude
      if self.is_a?(SystemInclude)
        false
      else
        include == other.include
      end
    when SystemInclude
      if self.is_a?(UserInclude)
        false
      else
        include == other.include
      end
    when Include
      include == other.include
    else
      false
    end
  end

  # Matching operator for pattern matching on filename
  def =~(pattern)
    @filename =~ pattern
  end

  # Not matching operator for pattern matching on filename
  def !~(pattern)
    @filename !~ pattern
  end

  # Hash method for use in sets and as hash keys
  def hash()
    include.hash
  end

  # Alias for == to support case equality
  alias eql? ==

  # Returns the configured entry to use in the include directive
  def include()
    return @include_path if @include_path
    @filename
  end

  private

  # The header this #include names in `search` (see spelled_by), and whether it is the one the
  # #include names where written, rather than one the search paths find. A resolved path with no
  # header at it, in another letter case or never resolved at all, is searched for as written.
  def header_in(search, from, resolved)
    written = resolved ? search.at( @filepath ) : header_beside( search, from )
    return written ? [written, true] : [search.header_candidates( @filepath ).first, false]
  end

  # A spelling of `header` for this #include. Where no search path reaches it, one the #include
  # names where written takes the header's absolute path, and any other stays as it is. So does
  # one in the build root, which the compiler's own search paths reach.
  def spelling_of(search, header, absolute)
    return search.spelling( header, preferring: include ) || (absolute && !search.generated?( header ) ? ProjectPaths.absolute( header ) : nil)
  end

  # The header an #include as written names beside its includer, or at its anchored path
  def header_beside(search, from)
    path = @directory_relative ? @filepath : (from && File.join( from, @filepath ))
    return path && search.at( path )
  end

  def clean(line)
    # Remove any initial `#include` statement
    _line = line.gsub(/#\s*include/, '')
    
    # Remove the quotation marks of a user include directive and the angle
    # brackets of a system include directive. One `delete!` pass over the line
    # rather than three regex substitutions -- this runs once per `#include`.
    _line.delete!('"<>')

    # Whitespace cleanup
    _line.strip!

    return _line
  end
end

# UserInclude generates #include "header.h" (with quotes)
class UserInclude < Include
  def to_s()
    "#include \"#{include}\""
  end
end

# MockInclude generates #include "<subdir>/header.h" (with quotes)
# Specialization to support include directive paths for mocks before path are supported everywhere
class MockInclude < UserInclude
  def to_s()
    "#include \"#{filepath}\""
  end

  # A mock's #include names its generated header, which no header search holds
  def spelled_by(_search, **)
    return self
  end
end


# SystemInclude generates #include <header.h> (with brackets)
class SystemInclude < Include
  def to_s()
    "#include <#{include}>"
  end

  # The compiler finds a system header through its own directories, which no header search holds
  def spelled_by(_search, **)
    return self
  end
end
