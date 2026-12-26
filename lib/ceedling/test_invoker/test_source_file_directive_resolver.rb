# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/filesystem/file_path_utils'

# Owns everything about the TEST_SOURCE_FILE() build directive's own path
# content: collecting a test's raw directive strings, telling additive
# entries apart from subtractive ones, resolving each to a real project
# file, and validating that every entry names something real. Callers care
# about what a test's directive entries resolve to and whether they're
# valid; they don't need to know the +:/-: convention or how a raw string
# becomes a real filepath.
class TestSourceFileDirectiveResolver

  constructor :test_context_extractor, :test_source_file_locator, :configurator, :loginator

  # Splits a test's TEST_SOURCE_FILE() entries into files to add and files to
  # remove, using the same +:/-: convention :paths list entries use, then
  # resolves each side to real project files. The removal side is returned as
  # original directive text => the files it could remove. The first is the
  # file the entry names, unless another entry adds it. A second is the one
  # FileFinder's lookup by name finds, which is what links by convention in
  # some projects.
  def resolve(test_filepath, context)
    raw = @test_context_extractor.lookup_build_directive_sources_list( test_filepath )
    additive, subtractive = raw.partition { |source| FilePathUtils.add_path?( source ) }

    additive_sources    = additive.filter_map { |source| locate( source, test_filepath, context ) }
    subtractive_sources = subtractive.to_h { |source| [source, removable( source, test_filepath, context, additive_sources )] }

    return [additive_sources, subtractive_sources.reject { |_source, files| files.empty? }]
  end

  # A TEST_SOURCE_FILE() entry must name a real, recognized file whether it adds or removes.
  # A typo fails loudly on either side of the +:/-: convention, naming the test that holds
  # it. Entries are found exactly as `resolve` finds them, so any entry a build uses passes.
  def validate!(test:, test_filepath:, context:)
    @test_context_extractor.lookup_build_directive_sources_list( test_filepath ).each do |entry|
      source = FilePathUtils.no_aggregation_decorators( entry )
      validate_extension!( test, source )
      next unless locate( entry, test_filepath, context ).nil?

      raise CeedlingException.new( "File '#{source}' specified with TEST_SOURCE_FILE() in #{test} cannot be found in the source file collection" )
    end
  end

  # Applies this test's TEST_SOURCE_FILE("-:...") entries against the fully
  # assembled source list, regardless of how each removed file originally got
  # there -- the implicit header/source convention, a positive directive, or
  # a Partial. An entry removes the first of its files that the list holds.
  # Each removal is logged by name so the resulting build is never quietly
  # different from what the source list would otherwise suggest.
  def remove_subtracted(sources, subtractive:, test_filepath:)
    # Every entry weighs the whole list, so none reaches for its second file because another
    # entry already removed its first
    removed = subtractive.to_h { |raw, files| [files.find { |file| sources.include?( file ) }, raw] }
    removed.delete( nil )

    removed.each do |removed_path, raw|
      msg = "TEST_SOURCE_FILE(\"#{raw}\") removed '#{removed_path}' from " \
            "#{test_filepath}'s compile/link list."
      @loginator.log( msg, Verbosity::COMPLAIN, LogLabels::NOTICE )
    end

    return sources - removed.keys
  end

  private

  # The file an entry names, then the one the lookup by name finds where that differs. An entry
  # can name a file by the end of its path. Where another entry adds that file, the two were
  # written for different files, so only the lookup by name counts.
  def removable(entry, test_filepath, context, added)
    named = locate( entry, test_filepath, context )
    found = @test_source_file_locator.earlier( entry, test_filepath: test_filepath, context: context )

    return [(named unless added.include?( named )), found].compact.uniq
  end

  def locate(entry, test_filepath, context)
    return @test_source_file_locator.locate( entry, test_filepath: test_filepath, context: context )
  end

  def validate_extension!(test, source)
    assembly = @configurator.test_build_use_assembly
    return if @configurator.extension_source.match?( source )
    return if assembly && @configurator.extension_assembly.match?( source )

    extensions  = @configurator.extension_source.to_s
    extensions += " or #{@configurator.extension_assembly}" if assembly
    raise CeedlingException.new( "File '#{source}' specified with TEST_SOURCE_FILE() in #{test} is not a #{extensions} source file" )
  end

end
