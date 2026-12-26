# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/reportinator'
require 'ceedling/paths/matchinator'

# Writes what the user reads about a TEST_SOURCE_FILE() entry, one method for each `notice` of
# a TestSourceFileAnswers::Answer.
#
# An entry that works today and only needs rewriting gets plain sentences. One that may
# compile the wrong file gets guidance, which opens with the test that may go wrong.
class TestSourceFileNotices

  constructor :configurator, :test_source_file_answers, :test_source_file_advice

  SUPPORT_ROLE = 'Support files are for extending Unity and CMock, not for replacing a source file.'.freeze

  def message(entry, answer)
    return send( answer.notice, entry, answer )
  end

  # For an entry that names a file in another language than the assembly file of its name
  def assembly(entry, answer)
    return "#{directive( entry )} in '#{entry.test}' compiles '#{answer.file}' and not '#{answer.assembly}'.#{@test_source_file_advice.for_assembly( entry, answer.assembly )}"
  end

  private

  def project_root(entry, answer)
    return "#{stops_later( entry )} because its path starts at the project root and not at a :paths ↳ :source directory. " \
           "#{@test_source_file_advice.for_project_root( entry, answer.file )} " \
           'Ceedling logs this once per command at the `warnings` and `normal` verbosity levels.'
  end

  def path_end(entry, answer)
    advice  = @test_source_file_advice.for_file( entry, answer.file )
    message = "#{stops_later( entry )} because no :paths ↳ :source directory holds that path. " \
              "Ceedling found '#{answer.file}' by the end of its path."

    return advice.nil? ? message : "#{message} #{advice.sub( /\A./, &:upcase )}."
  end

  def name_alone(entry, answer)
    advice = @test_source_file_advice.for_file( entry, answer.file, start: true )

    return Reportinator.generate_guidance(
      lead:    "#{doubt( entry )} #{takes( entry, answer.file )}, and only #{shared( entry.text, answer.file )} matches.",
      causes:  entry.place ? "No source file is at '#{entry.text}'." : "No source file has a path that ends with '#{entry.text}'.",
      notes:   'A future release will stop the build here.',
      options: ("If '#{answer.file}' is the right file, #{advice}." unless advice.nil?)
    )
  end

  # A future release reads an entry below source directories alone, so only a file found
  # there is one it will compile
  def support(entry, answer)
    named = answer.others.first
    later = answer.places.any?( &:dir ) ? "compile '#{named}'" : 'stop the build here'

    return Reportinator.generate_guidance(
      lead:    "'#{entry.test}' builds without the source file it names. For #{directive( entry )}, Ceedling compiles " \
               "the support file '#{answer.file}' in place of '#{named}'.",
      causes:  "Only #{shared( entry.text, answer.file )} matches. Ceedling links every support file into every test, " \
               'so a second file with the same functions would not link.',
      notes:   [SUPPORT_ROLE, "A future release will #{later}."],
      options: @test_source_file_advice.for_support( entry, named )
    )
  end

  def tie(entry, answer)
    names = "#{'both ' if answer.others.length == 1}#{list( [answer.file, *answer.others] )}"

    return Reportinator.generate_guidance(
      lead:    "#{doubt( entry )} #{directive( entry )} names #{names}, and Ceedling #{chooses( entry, answer )}.",
      causes:  tie_cause( entry, answer ),
      options: answer.others.map { |file| @test_source_file_advice.for_choice( entry, file ) }
    )
  end

  # The order of :source explains a choice only where the user listed the directory each file
  # lies below, and the chosen file lies below the first
  def tie_cause(entry, answer)
    dirs   = answer.places.map( &:dir )
    listed = (dirs - @test_source_file_answers.configured_dirs).empty?

    return listed && answer.places.first.file == answer.file ? order( dirs ) : precedence( entry, answer )
  end

  def order(dirs)
    names = list( dirs.map { |dir| @test_source_file_advice.directory( dir ) } )
    all   = dirs.length == 2 ? "Both #{names} are" : "#{names} are all"
    return "#{all} in :paths ↳ :source, and '#{@test_source_file_advice.directory( dirs.first )}' comes first."
  end

  def precedence(entry, answer)
    paths  = answer.others.length == 1 ? 'Both paths' : 'All of these paths'
    reason = answer.kept ? 'keeps the file that earlier releases compile' : 'looks below each :paths ↳ :source directory before any other place'
    return "#{paths} end with '#{entry.text}'. Ceedling #{reason}."
  end

  def neighbor(entry, answer)
    named = answer.others.first
    first = @configurator.extension_assembly.match?( answer.file ) ? 'takes an assembly file ahead of any other' : 'tries each extension in the order of :extension ↳ :source'

    return Reportinator.generate_guidance(
      lead:    "#{doubt( entry )} #{directive( entry )} names '#{named}', but Ceedling #{chooses( entry, answer )}.",
      causes:  "Ceedling looks up a source file by its name without the extension, and #{first}.",
      options: @test_source_file_advice.for_neighbor( entry, named, answer.file )
    )
  end

  def stops_later(entry)
    return "#{directive( entry )} in '#{entry.test}' will stop the build in a future release,"
  end

  def doubt(entry)
    return "'#{entry.test}' may #{entry.adds ? 'test the wrong code' : 'leave out the wrong file'}."
  end

  # A `-:` entry compiles nothing, and removes the file only from a test that links it
  def chooses(entry, answer)
    return entry.adds ? "compiles '#{answer.file}'" : "takes it for '#{answer.file}'"
  end

  def takes(entry, file)
    return "Ceedling compiles '#{file}' for #{directive( entry )}" if entry.adds

    return "Ceedling takes #{directive( entry )} for '#{file}'"
  end

  # How much of the entry's text the end of `file` holds
  def shared(text, file)
    tail = Matchinator.shared_ending( text, file )

    return 'its filename without the extension' if tail.empty?
    return 'its filename' if tail.length == 1

    return "the end of its path, '#{tail.join( '/' )}',"
  end

  def directive(entry)
    return @test_source_file_advice.directive( entry )
  end

  def list(paths)
    *most, last = paths.map { |path| "'#{path}'" }
    return "#{most.join( ', ' )} and #{last}"
  end

end
