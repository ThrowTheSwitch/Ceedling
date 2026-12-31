# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'fileutils'
require 'ceedling/constants' # for Verbosity enumeration
require 'ceedling/exceptions'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/reportinator'

class FileFinderHelper

  CHOOSE_ANOTHER = 'To choose another, give more of its path where you name it, as in an #include, TEST_SOURCE_FILE() ' \
                   'or a Partials macro that ends in _AT().'.freeze

  constructor :loginator

  def setup
    @noticed      = []
    @notice_mutex = Mutex.new
  end

  def find_file_in_collection(filename, file_list, complain)
    found = PathMatcher.match(filename, file_list)
    return found unless found.nil?

    return not_found_in_collection(filename, file_list, complain)
  end

  # As `#find_file_in_collection`, but never raises on ambiguity. A query matching more
  # than one file resolves to the first in `file_list`'s order, or to a HeaderSearch's
  # first in search order, with an ℹ️ NOTICE naming what else matched so the choice isn't
  # silent. Every test that names the file makes the same choice, so a build notes it once.
  def resolve_file_in_collection(filename, file_list, complain)
    found, others = resolve_in_collection(filename, file_list)
    return not_found_in_collection(filename, file_list, complain) if found.nil?

    unless others.empty?
      msg   = choice_message( filename, found, others )
      first = @notice_mutex.synchronize { !@noticed.include?( msg ) && @noticed << msg }
      @loginator.log( msg, Verbosity::COMPLAIN, LogLabels::NOTICE ) if first
    end

    return found
  end

  # The winner and the other candidates for `filename`. `collection` is a list of files, a
  # CollectionIndex, or an object that finds headers in an order of its own: a HeaderSearch,
  # as the compiler does, or a PrioritizedHeaders.
  def resolve_in_collection(filename, collection)
    return PathMatcher.resolve(filename, collection) unless collection.respond_to?( :header_candidates )

    found = collection.header_candidates( filename )
    return [found.first, found.drop( 1 )]
  end

  def find_best_path_in_collection(pathname, path_list, complain, description)
    # search our collection for the specified exact path
    raise "No path list provided for #{description} search" if path_list.nil?
    return pathname if path_list.include?(pathname)

    # The closest match shares the most path segments, especially those ENDING the same. The
    # first of equally close matches wins, and the first path when none shares a segment.
    pieces = reversed_pieces( pathname )
    scores = path_list.map { |path| match_score( pieces, reversed_pieces( path ) ) }

    complain_of_no_path( "Found no path `#{pathname}` in #{description} search paths.", complain ) if scores.max.to_i.zero? and !pieces.empty?

    return path_list[best_index( scores )]
  end

  def handle_missing_file(filename, complain, extra_message = '')
    case (complain)
      when :error then blow_up(filename, extra_message)
      when :warn
        gripe(filename, extra_message)
        return nil
      when :ignore then return nil
    end

    return nil
  end

  ### Private ###

  private

  # Tells of a choice among files that the text naming one can't tell apart
  def choice_message(filename, found, others)
    return Reportinator.generate_guidance(
      lead:     "This build may use the wrong file for '#{filename}'. Ceedling chose '#{found}', the first match in the order of the search paths.",
      notes:    others.map { |other| "'#{other}'" },
      options:  CHOOSE_ANOTHER,
      headings: { notes: ['OTHER FILES THAT MATCH', 'ANOTHER FILE THAT MATCHES'] }
    )
  end

  # Shared by both #find_file_in_collection and #resolve_file_in_collection: neither
  # can find any candidate at all, so the query's own basename gets one last check
  # against every list entry case-insensitively -- catches the common slip of a
  # filename typed with the wrong case before falling through to the caller's own
  # not-found handling. An entry ending in the very same text is no such slip. It lies
  # where the search doesn't reach, as a HeaderSearch's hint files may.
  #
  # `complain` of :silent skips that check. A caller asks for silence when it can't know
  # whether the reference is even live, such as a scan of #includes that ignores #if, and
  # a later, authoritative lookup reports a real slip.
  #
  # A HeaderSearch's refusal comes first. It explains why the header lies beyond every
  # search path, which a case check can't.
  def not_found_in_collection(filename, file_list, complain)
    return nil if complain == :silent

    refusal = file_list.respond_to?( :refusal ) ? file_list.refusal( filename ) : nil
    return handle_missing_file( filename, complain, refusal ) unless refusal.nil?

    files   = file_list.respond_to?( :hint_files ) ? file_list.hint_files( filename ) : file_list
    matches = letter_case_slips( filename, files )
    if (matches.length > 0)
      blow_up(filename, "However, a filename having different capitalization was found: '#{matches[0]}'.")
    end

    return handle_missing_file(filename, complain)
  end

  # The files ending in `filename` spelled in another letter case. A slip is judged by the text
  # as typed. By segments, `./Foo.h` would match more files, and any match stops the build.
  def letter_case_slips(filename, files)
    pattern = /(?:\\|\/|^)(#{Regexp.escape(filename)})$/i
    return files.find_all { |file| (tail = file[pattern, 1]) && tail != filename }
  end

  def blow_up(filename, extra_message="")
    error = ["Found no file `#{filename}` in search paths.", extra_message].join(' ').strip
    raise CeedlingException.new( error )
  end
    
  def gripe(filename, extra_message="")
    warning = ["Found no file `#{filename}` in search paths.", extra_message].join(' ').strip
    @loginator.log( warning, Verbosity::COMPLAIN )
  end

  # Keeps empty pieces, unlike Matchinator.segments. The one before a leading `/` scores two
  # absolute paths closer than an absolute path and a relative one.
  def reversed_pieces(path)
    return path.split( /(?:\\|\/)/ ).reverse
  end

  # Three for each trailing segment matched in place, and one for each segment found anywhere
  def match_score(pieces, candidate)
    in_place = pieces.zip( candidate ).count { |piece, other| piece == other }
    return (in_place * 3) + pieces.count { |piece| candidate.include?( piece ) }
  end

  # The first of the highest scores, or the first when none scores
  def best_index(scores)
    best = scores.max.to_i
    return best.zero? ? 0 : scores.index( best )
  end

  def complain_of_no_path(message, complain)
    raise CeedlingException.new( message ) if complain == :error

    @loginator.log( message, Verbosity::COMPLAIN ) if complain == :warn
  end

end
