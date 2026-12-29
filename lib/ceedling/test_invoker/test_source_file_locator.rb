# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/paths/matchinator'
require 'ceedling/test_invoker/test_source_file_answers'

# Finds the file a TEST_SOURCE_FILE() entry names, and tells the user when that file may not
# be the one they mean or when a future release will read the entry another way.
#
# TestSourceFileAnswers holds the rules, and TestSourceFileNotices the texts.
class TestSourceFileLocator

  constructor :file_finder, :test_source_file_answers, :test_source_file_notices, :loginator

  # The file to compile, or to leave out for a `-:` entry, or nil. Stops the build over an
  # entry in the wrong letter case.
  def locate(raw, test_filepath:, context:)
    entry  = read( raw, test_filepath, context )
    answer = @test_source_file_answers.answer_for( entry )

    if answer.nil?
      # Called only to raise over the letter case. It knows generated files too, which no
      # directive can name.
      @file_finder.find_build_input_file( filepath: entry.text, complain: :ignore, context: context )
      return nil
    end

    report( entry, answer ) unless answer.notice.nil?
    report_assembly( entry, answer ) unless answer.assembly.nil?
    return answer.file
  end

  # The file FileFinder's lookup by name finds for an entry, or nil
  def earlier(raw, test_filepath:, context:)
    return @test_source_file_answers.by_name( read( raw, test_filepath, context ) ).first
  end

  private

  def read(raw, test_filepath, context)
    text  = FilePathUtils.no_aggregation_decorators( raw )
    place = PathMatcher.absolute?( text ) || Matchinator.segments( text ).include?( '..' )
    text  = PathMatcher.resolve_relative( text, anchor: File.dirname( test_filepath ) )

    return TestSourceFileAnswers::Entry.new( raw, text, place, FilePathUtils.add_path?( raw ), test_filepath, context )
  end

  # Every test that holds the entry repeats its cause. A path from the project root is one
  # cause however many entries have one, since a project tends to write them all that way.
  def report(entry, answer)
    cause   = [:test_source_file, answer.notice]
    cause  += [entry.raw, answer.file, answer.others] unless answer.notice == :project_root
    message = @test_source_file_notices.message( entry, answer )

    log( message, cause )
  end

  # A C file and an assembly file of one name can define the same function, so a test links with
  # either, and only its results tell them apart
  def report_assembly(entry, answer)
    log( @test_source_file_notices.assembly( entry, answer ), [:test_source_file, :assembly, entry.raw, answer.file, answer.assembly] )
  end

  def log(message, cause)
    @loginator.log_once( message, Verbosity::COMPLAIN, LogLabels::NOTICE, cause: cause )
  end

end
