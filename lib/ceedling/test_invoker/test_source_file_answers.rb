# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/project_paths'
require 'ceedling/paths/listed_path'
require 'ceedling/paths/matchinator'

# Works out which file a TEST_SOURCE_FILE() entry comes to, and why.
#
# An entry is a path below a :paths ↳ :source directory. FileFinder's lookup by name is
# looser. It drops an entry's directories down to a header root, and so can find a file the
# entry never named. Projects rely on what it finds, so its file stays while that file's path
# ends with the whole entry. Otherwise the first of these decides:
#
#   1. The support file the lookup by name finds, since every test links it anyway
#   2. The source at the entry's place below a source directory, in their order
#   3. The source at the entry's place from the project root
#   4. Any file a test build compiles whose path ends with the entry
#   5. The lookup by name
#
# An entry that climbs with `..`, or an absolute one, names one exact place instead.
#
# An object's name carries no source extension, so a file like the one that 2, 3, 4 or an exact
# place names, but for its extension, can compile in its place. That file is then the answer.
#
# Nothing here logs, so advice can be checked by asking what an entry would come to.
class TestSourceFileAnswers

  constructor :file_finder, :configurator

  # A directive as a message quotes it, and the path it gives. `text` has no decorator and no
  # `..`, which the test file's directory resolves. `place` is true for a path that names one
  # exact place.
  Entry = Struct.new( :raw, :text, :place, :adds, :test, :context )

  # A source at an entry's place below the source directory `dir`, or from the project root
  # where `dir` is nil
  Place = Struct.new( :file, :dir )

  # The file an entry comes to. `notice` is what to tell the user, or nil for nothing.
  # `others` are the other files the entry names. `places` are the sources at its place.
  # `kept` is true for the file the lookup by name finds, where the entry names it too.
  # `assembly` is the assembly file the lookup by name finds, where a file in another language
  # compiles, or nil.
  Answer = Struct.new( :file, :notice, :others, :places, :kept, :assembly )

  # The answer for an entry, or nil where no file matches at all. `gone` is a file the entry
  # comes to today. Leaving it out shows what a user gets by following advice to move or
  # remove it. Only `file` holds in that answer, since `places` still counts the one gone.
  def answer_for(entry, gone: nil)
    earlier = (by_name( entry ) - [gone]).first
    answer  = entry.place ? at_place( entry, earlier, gone ) : below_sources( entry, earlier, gone )

    answer.assembly = earlier if entry.adds && assembly?( earlier ) && !assembly?( answer.file )
    return answer
  end

  # Every file the lookup by name could take for an entry, its choice first
  def by_name(entry)
    return @file_finder.find_test_inputs_by_name( entry.text, context: entry.context )
  end

  # Each source at `text` below a source directory, in their order, then the one from the
  # project root. A project can have hundreds of source directories, and few files of one
  # name, so this starts from the files.
  def places(text)
    below  = "/#{Matchinator.segments( text ).join( '/' )}"
    ranked = @file_finder.find_test_sources_named( File.basename( below ) ).filter_map do |file|
      absolute  = ListedPath.absolute( file )
      rank, dir = starting_points[absolute.delete_suffix( below )] if absolute.end_with?( below )
      [rank, Place.new( file, dir )] unless rank.nil?
    end

    return ranked.sort_by( &:first ).map( &:last )
  end

  # Each source directory beside its absolute path: those of :paths, then that of each source
  # only :files adds. Threads share this, and each would build the same.
  def source_dirs
    return @source_dirs ||= (configured_dirs + added_dirs).to_h { |dir| [dir, ProjectPaths.absolute( dir )] }
  end

  # The directories of :paths ↳ :source
  def configured_dirs
    return @configurator.collection_paths_source.to_a
  end

  private

  def below_sources(entry, earlier, gone)
    places = places( entry.text )
    return weigh( earlier, places, kept: true ) if names?( entry, earlier )

    return by_path( entry, earlier, places, gone )
  end

  def assembly?(file)
    return !file.nil? && @configurator.extension_assembly.match?( file )
  end

  # Where an entry's path can start, as { absolute path => [rank, directory] }. The project root
  # comes last, with no directory, unless it is a source directory too.
  def starting_points
    return @starting_points ||= begin
      dirs = source_dirs.map { |dir, absolute| [absolute.chomp( '/' ), dir] } << [ProjectPaths.absolute( '.' ), nil]
      dirs.uniq( &:first ).each_with_index.to_h { |(absolute, dir), rank| [absolute, [rank, dir]] }
    end
  end

  def added_dirs
    return @configurator.collection_all_source.map { |file| File.dirname( file ) }.uniq - configured_dirs
  end

  def names?(entry, file)
    return !file.nil? && Matchinator.trailing?( file, entry.text, key: Matchinator::EXACT )
  end

  # Decides between the first file the entry's whole path names and `earlier`, the one the
  # lookup by name finds, which that path doesn't name
  def by_path(entry, earlier, places, gone)
    named = places.first&.file || @file_finder.find_test_inputs_ending( entry.text ).first
    return name_alone( earlier ) if named.nil?

    return support( entry, named, earlier, places ) || neighbor( named, gone ) || weigh( named, places )
  end

  def at_place(entry, earlier, gone)
    named = @file_finder.find_test_input_at( entry.text )
    return name_alone( earlier ) if named.nil?

    return neighbor( named, gone ) || Answer.new( named )
  end

  # The lookup by name found a file where the entry names none, or found nothing
  def name_alone(earlier)
    return earlier.nil? ? nil : Answer.new( earlier, :name_alone, [], [] )
  end

  # The file that compiles in place of the named one, for sharing its name without the
  # extension, or nil
  def neighbor(named, gone)
    compiled = (@file_finder.find_compiled_test_inputs( named ) - [gone]).first
    return compiled == named ? nil : Answer.new( compiled, :neighbor, [named], [] )
  end

  # The support file the lookup by name finds, or nil. A `-:` entry can't remove one.
  def support(entry, named, earlier, places)
    return nil unless entry.adds && !earlier.nil? && @file_finder.support_file?( earlier )

    return Answer.new( earlier, :support, [named], places )
  end

  def weigh(file, places, kept: false)
    place  = places.find { |candidate| candidate.file == file }
    others = places.map( &:file ) - [file]
    notice = if    !others.empty?   then :tie
             elsif place.nil?       then :path_end
             elsif place.dir.nil?   then :project_root
             end

    return Answer.new( file, notice, others, places, kept )
  end

end
