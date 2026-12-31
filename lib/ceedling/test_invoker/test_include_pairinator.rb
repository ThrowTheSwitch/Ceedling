# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/filesystem/project_paths'

# Decides which of a test file's #includes pair with the header their own line entered. The
# source a test links follows from that header's path, so a pairing must also lead to the
# source the test needs.
class TestIncludePairinator

  constructor :configurator, :preprocessinator, :mock_locator, :file_finder

  # The header each #include of the test file entered, as { text => path }, for those the test
  # can build with. The path is nil for a stand-in header, whose #include pairs by its text on
  # purpose. An #include left out pairs by its text for want of anything better, and the user
  # hears of it where that text matches several headers.
  #
  # `markers` are those of the second pass's output at `preprocessed`. Fallback's plain
  # expansion keeps its line markers, so it serves here too.
  def entered(testable, user:, markers:, preprocessed:)
    search  = @mock_locator.header_search( testable )
    headers = @preprocessinator.entered_includes(
      filepath: testable.filepath, directives_only_filepath: preprocessed, markers: markers,
      user: user, live: testable.preprocess[:includes], search: search
    )

    reached = headers.select { |_text, path| reachable?( path, search ) }
    return reached.filter_map { |text, path| pair( text, path, user, search, testable ) }.to_h
  end

  private

  # What an #include whose line entered `path` pairs with, as [text, path], or nil for no pair.
  # Text settles it where the header is plainly a stand-in and one other header matches.
  # Otherwise the choice is a guess, which the user should hear of.
  def pair(text, path, user, search, testable)
    others = alternatives( text, user, testable ).reject { |header| same_place?( header, path ) }
    return [text, path] if link_alike?( [path, *others], testable ) || own_source?( path, testable )

    return others.one? && standin?( path, search ) ? [text, nil] : nil
  end

  # Whether a search path of the test reaches the header at `path`. A -I among :flags can lead
  # the preprocessor to one that none reaches, which stage 5's check of a test's headers would
  # stop the build over. That check passes over a source file.
  def reachable?(path, search)
    return !@configurator.extension_header.match?( path ) || !search.header_candidates( path ).empty?
  end

  # The headers the test read that an #include's text matches. Reconciliation takes one of them
  # for an #include it pairs by text.
  def alternatives(text, user, testable)
    text = resolved( text, testable )
    return user.map( &:filepath ).select { |header| PathMatcher.correspond?( text, header ) }
  end

  # Whether the test links the same source, or none, whichever of these headers an #include
  # pairs with
  def link_alike?(headers, testable)
    return headers.map { |header| source( header, testable ) }.uniq.length == 1
  end

  # Whether the source the build would link for the header at `path` is its own. Another header
  # leads to another source, so a wrong answer costs the test the one it needs. A `config.h` kept
  # beside the tests stands in for the project's own, whose source still defines what the test
  # links. Only a source beside a header is sure to be its own. The lookup can go by filename
  # alone, and folders of the same names in two trees can hold two modules.
  def own_source?(path, testable)
    found = source( path, testable )
    return !found.nil? && same_place?( File.dirname( path ), File.dirname( found ) )
  end

  # Whether every source of the header's name lies beside another header of that name, and so most
  # likely goes with that one. Any other source may be this header's.
  def standin?(path, search)
    named = @file_finder.find_test_inputs_by_name( File.basename( path ), context: TEST_SYM )
    return named.all? do |found|
      beside = search.at( found.ext( File.extname( path ) ) )
      !beside.nil? && !same_place?( beside, path )
    end
  end

  def same_place?(path, other)
    return ProjectPaths.same?( ProjectPaths.absolute( path ), ProjectPaths.absolute( other ) )
  end

  # The source the build would link for the header at `path`, or nil
  def source(path, testable)
    return @file_finder.find_test_inputs_by_name( resolved( path, testable ), context: TEST_SYM ).first
  end

  # A path with any `..` read from the test file's directory
  def resolved(path, testable)
    return PathMatcher.resolve_relative( path, anchor: File.dirname( testable.filepath ) )
  end

end
