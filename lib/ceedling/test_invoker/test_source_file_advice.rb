# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/path_matcher'
require 'ceedling/paths/matchinator'
require 'ceedling/test_invoker/test_source_file_answers'

# Says what to change so that a TEST_SOURCE_FILE() entry comes to one file.
#
# A user follows a message word for word. So each piece of advice is checked against what the
# entry would come to afterward, and one that wouldn't hold is nil. None suggests a path that
# climbs, which a directive reads from the test file's directory.
class TestSourceFileAdvice

  constructor :file_finder, :configurator, :test_source_file_answers

  # Last in the list, the project root takes no name from another directory
  ADD_ROOT = "add '.' to the end of :paths ↳ :source, so that other directories still come first.".freeze

  # What to do about an entry that names `file` below no source directory. `start` says where
  # a rewritten path begins.
  def for_file(entry, file, start: false)
    return 'delete the directive. Ceedling links every support file into every test' if @file_finder.support_file?( file )
    return 'delete the directive. Ceedling itself links each framework source a test needs' if framework?( file )

    dir, text = rewrite( entry, file )
    return "write #{directive( entry, text )}#{", which starts at '#{directory( dir )}'" if start}" unless text.nil?

    name = File.basename( file )
    return nil unless entry.adds && addable?( entry, file, name )

    return "add '+:#{file}' to :files ↳ :source, and write #{directive( entry, name )}#{file_release_note}"
  end

  # How to have an entry take the assembly file it passes over, as a sentence that follows another,
  # or nil
  def for_assembly(entry, file)
    return for_file( entry, file )&.then { |advice| " To use '#{file}', #{advice}." }
  end

  # How to keep every path that starts at the project root
  def for_project_root(entry, file)
    _dir, text = rewrite( entry, file )
    write      = text.nil? ? 'To keep every such path,' : "Write #{directive( entry, text )}. To keep every such path instead,"

    return "#{write} #{ADD_ROOT}#{root_release_note}"
  end

  # How to have an entry that names several files take `file`. The lookup by name reads test
  # and support directories ahead of every source directory, so a file in one of those stays
  # first in any order of :source. A directory that :paths doesn't list yet can bring in files
  # Ceedling hasn't seen, so it isn't suggested.
  def for_choice(entry, file)
    return for_exclusion( entry, file ) unless entry.adds

    earlier = @test_source_file_answers.by_name( entry ).first
    return for_removal( entry, file ) if ahead_of_sources?( earlier )
    return nil unless listed?( file ) && File.extname( earlier ) == File.extname( file )

    return "To use '#{file}', list its directory first in :paths ↳ :source."
  end

  # How to have a `-:` entry leave out `file`. Another order of :source would also change the
  # file the test links in its place, so only a longer path will do. The path from the project
  # root is one, once a source directory starts there. Only a file inside the project has one
  # without a `..`.
  def for_exclusion(entry, file)
    _dir, text = rewrite( entry, file )
    return "To leave out '#{file}' instead, write #{directive( entry, text )}." unless text.nil?
    return nil unless in_project?( file ) && names_alone?( entry, file, file, :project_root )

    return "To leave out '#{file}' instead, write #{directive( entry, file )}, and #{ADD_ROOT}#{root_release_note}"
  end

  # How to have an entry take the source `file` where it takes a support file, or have a mock take
  # its place. Both need the support file gone, since every test links it.
  def for_support(entry, file)
    removal = for_removal( entry, file )
    return [] if removal.nil?

    return [
      removal,
      "To replace '#{file}' in this test, remove the support file that way too, delete the directive, and mock the source's header."
    ]
  end

  # How to have an entry take `file` by removing the one the lookup by name finds
  def for_removal(entry, file)
    earlier = @test_source_file_answers.by_name( entry ).first
    return nil unless file_without( entry, earlier ) == file

    section, what = @file_finder.support_file?( earlier ) ? [':support', 'support file'] : [':test', 'file']
    return "To use '#{file}', add '-:#{earlier}' to :files ↳ #{section}. That removes the #{what} from every test."
  end

  # How to have an entry take `file` in place of `neighbor`, which has the same name with
  # another extension
  def for_neighbor(entry, file, neighbor)
    return nil unless file_without( entry, neighbor ) == file

    return "To #{entry.adds ? 'use' : 'leave out'} '#{file}', give '#{neighbor}' a filename of its own."
  end

  # The directive as written, or as it would be with `text` in place of its path
  def directive(entry, text = nil)
    argument = text.nil? ? entry.raw : "#{entry.raw[/\A\s*[+-]:/]}#{text}"
    return "TEST_SOURCE_FILE(\"#{argument}\")"
  end

  def directory(path)
    return path.end_with?( '/' ) ? path : "#{path}/"
  end

  private

  def file_without(entry, gone)
    return @test_source_file_answers.answer_for( entry, gone: gone )&.file
  end

  # A source directory and the path below it that names `file` alone, or nil. A path below a
  # source directory never climbs.
  def rewrite(entry, file)
    return @test_source_file_answers.source_dirs.filter_map do |dir, absolute|
      text = Matchinator.subpath_below( absolute, file )
      [dir, text] if !text.nil? && names_alone?( entry, text, file )
    end.first
  end

  # Whether a directive that gives `text` would come to `file`, with exactly `notice` to tell the
  # user. An answer with nothing to tell is one no other file could take. A directive is read as
  # ASCII, and loses any other letter.
  def names_alone?(entry, text, file, notice = nil)
    return false unless text.ascii_only?

    answer = @test_source_file_answers.answer_for( rewritten( entry, text ) )
    return answer&.file == file && answer.notice == notice
  end

  # Whether `file` becomes a source once :files ↳ :source adds it, and its name then names it
  # alone. Neither a test file nor a file below the build root can become one. A release build
  # that doesn't assemble looks for a C file by the name of an assembly file :files adds, and
  # stops.
  def addable?(entry, file, name)
    return false if @configurator.collection_all_tests.include?( file ) || Matchinator.contains?( @configurator.project_build_root, file )
    return false if @configurator.project_release_build && !@configurator.release_build_use_assembly && @configurator.extension_assembly.match?( file )

    return @test_source_file_answers.places( name ).empty? && @test_source_file_answers.by_name( rewritten( entry, name ) ).first == file
  end

  def in_project?(file)
    return !PathMatcher.absolute?( file ) && Matchinator.segments( file ).first != '..'
  end

  def rewritten(entry, text)
    return TestSourceFileAnswers::Entry.new( entry.raw, text, false, entry.adds, entry.test, entry.context )
  end

  def framework?(file)
    return Matchinator.contains?( @configurator.project_build_root, file ) && @configurator.collection_vendor_framework_sources.include?( File.basename( file ) )
  end

  def listed?(file)
    return @test_source_file_answers.configured_dirs.include?( File.dirname( file ) )
  end

  def ahead_of_sources?(file)
    dirs = @configurator.collection_paths_test.to_a + @configurator.collection_paths_support.to_a
    return dirs.include?( File.dirname( file ) )
  end

  # A source added for a test also builds into a release. This continues a sentence its caller
  # ends.
  def file_release_note
    return @configurator.project_release_build ? '. That also adds the file to the release build, which stops if another source defines the same functions' : ''
  end

  def root_release_note
    return @configurator.project_release_build ? ' That also adds the source files in the project root to the release build.' : ''
  end

end
