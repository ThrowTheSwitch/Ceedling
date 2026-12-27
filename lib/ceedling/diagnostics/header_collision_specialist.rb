# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/toolchain_output'
require 'ceedling/diagnostics/header_collision_guidance'
require 'ceedling/filesystem/project_paths'
require 'ceedling/includes/whole_file_include_guard'
require 'ceedling/paths/listed_path'
require 'ceedling/paths/matchinator'

# Explains a compile that failed with copies of a test's headers, whether or not it then worked
# without them (see HEADER_COLLISIONS.md). A header that is reached both ways is then read as a copy and as the
# original, which are two files to a compiler.
module RejectedHeaderCopies

  # The user is told of every repaired compile, so any output is a symptom of one. A failed one
  # speaks for itself unless a copy is the cause.
  def self.diagnoses(file_wrapper, test_substitutions)
    return [
      BuildStepDoctor::Diagnosis.new(
        name: :rejected_header_copies, steps: [:compile], outcomes: [:repaired], symptoms: //,
        examination: ->(kase) { prescription( kase, file_wrapper, test_substitutions ) }
      ),
      BuildStepDoctor::Diagnosis.new(
        name: :header_read_twice, steps: [:compile], symptoms: HeaderCollisionSpecialist::COLLISION_SYMPTOMS,
        examination: ->(kase) { failure_prescription( kase, file_wrapper, test_substitutions ) }
      )
    ]
  end

  # The copied header behind a failed compile, or nil where it had no copies or they aren't the cause
  def self.culprit(kase, file_wrapper, test_substitutions)
    return kase.inputs[:copied].to_h.empty? ? nil : read_twice( kase, file_wrapper, test_substitutions )
  end

  def self.failure_prescription(kase, file_wrapper, test_substitutions)
    header = culprit( kase, file_wrapper, test_substitutions )
    return header && HeaderCollisionGuidance.header_read_twice(
      source: kase.inputs[:source], header: header, searched: kase.inputs[:copied][header]
    )
  end

  def self.prescription(kase, file_wrapper, test_substitutions)
    source, copied = kase.inputs.values_at( :source, :copied )
    header = read_twice( kase, file_wrapper, test_substitutions )
    error  = ToolchainOutput.first_error( kase.output )

    return HeaderCollisionGuidance.rejected_copies(
      test: kase.inputs[:testable].filepath, source: source, copies_kept: kase.inputs[:copies_kept],
      first_error: error, said: ( ToolchainOutput.first_words( kase.output ) unless error ), header: header, searched: copied[header]
    )
  end

  # The copied header a collision comes from, and that an include guard would help, or nil
  def self.read_twice(kase, file_wrapper, test_substitutions)
    return nil unless collision?( kase.output ) && one_header?( ToolchainOutput.clashing_places( kase.output ), kase.inputs[:testable], test_substitutions )

    return copied_suspects( kase.output, kase.inputs[:copied].keys ).find { |header| guard_helps?( header, file_wrapper ) }
  end

  # Whether the first error is a collision. One further down can follow from another cause. Output
  # that places no error in a file is read whole.
  def self.collision?(output)
    clash = ToolchainOutput.first_clash( output )
    return HeaderCollisionSpecialist::COLLISION_SYMPTOMS.any? { |symptom| ( clash.empty? ? output : clash ).match?( symptom ) }
  end

  # The headers of `copied` that the output names, likeliest first
  def self.copied_suspects(output, copied)
    originals = copied.to_h { |header| [ListedPath.place( header ), header] }
    return suspects( output ).filter_map { |header| originals[ListedPath.place( header )] }
  end

  # Whether the first error finds its name declared at one line of one header, as where that header is
  # read twice. A mocked header beside its own mock's is such a reading too, of the header that
  # includes it. Output that gives no place may tell of one.
  def self.one_header?(places, testable, test_substitutions)
    places = places.map { |file, line| [ListedPath.place( file ), line] }.uniq
    return true if places.empty?

    mocks, found = places.partition { |file, _| below?( file, test_substitutions.generated_dirs( testable ) ) }
    return found.size == 1 && twice?( found.first.first, mocks.map( &:first ), test_substitutions.real_headers( testable ) )
  end

  def self.below?(file, dirs)
    return dirs.any? { |dir| Matchinator.contains?( dir, file ) }
  end

  # Whether `file` is a header, and the one that each of `mocks` stands for, if there are any. A mock's
  # copy of a header has its filename, and a fake's own header ends in it, as another mocked header's can.
  def self.twice?(file, mocks, mocked)
    return ToolchainOutput.headers( %("#{file}") ).any? if mocks.empty?

    own, *others = [file, *mocked.keys].map { |path| filename( path ) }.uniq
    return mocked.key?( file ) && mocks.map { |mock| filename( mock ) }.all? { |name| name.end_with?( own ) && !others.include?( name ) }
  end

  def self.filename(path)
    return File.basename( path ).downcase
  end

  # The headers the output names, likeliest first. The first error can name the mocked header,
  # where the real text meets the mock's. The header that includes it is then the one read twice.
  # Output with no #include chain may name that header in a later error alone.
  def self.suspects(output)
    first_error = ToolchainOutput.first_error( output )
    return ToolchainOutput.headers( first_error ) + ToolchainOutput.including_headers( output ) + ToolchainOutput.headers( output )
  end

  # A header with neither #pragma once nor a guard may be a list that its includers read again
  # on purpose, which a guard would break
  def self.guard_helps?(header, file_wrapper)
    return false unless file_wrapper.exist?( header )

    text = file_wrapper.read( header )
    return text.b.match?( /^\s*#\s*pragma\s+once\b/ ) && !WholeFileIncludeGuard.in?( text )
  end
  private_class_method :prescription, :failure_prescription, :read_twice, :collision?, :copied_suspects, :one_header?, :below?, :twice?, :filename, :suspects, :guard_helps?
end

# Explains compiler errors where one translation unit declares a name twice or two ways.
#
# A mock or Partial substitutes a header only through the #include directives a test
# names and the order of its search paths. A header's real content can still reach a
# compilation another way, and its declarations then collide with the substitute's (see
# HEADER_COLLISIONS.md). Headers that share a directory can collide the same way with no
# substitute involved, since a quoted #include finds its neighbor before any search path.
#
# Compilers word the collision differently, and no list of wordings is complete. The
# symptoms below cover the families DOCTOR.md lists and end in a generic net, since a
# missed collision costs more than guidance that turns out not to apply.
class HeaderCollisionSpecialist

  COLLISION_SYMPTOMS = [
    # GCC
    /redefinition of|redeclaration of|conflicting types|previous (?:definition|declaration)|redeclared as different kind/i,
    # Clang, armclang, and Microchip XC8 v2 and later
    /typedef redefinition|previous definition is here/i,
    # EDG front ends: IAR (Pe101), Arm armcc (#101), TI and Green Hills (error #101)
    /has already been (?:declared|defined)|invalid redeclaration|declaration is incompatible|(?:\bPe|#)0*(?:101|147|256)\b/i,
    # MSVC
    /\bC(?:2011|2084|2370|2371)\b|redefinition; different/,
    # TASKING, SDCC, and other compilers
    /redefin|redeclar|already (?:been )?(?:declared|defined)|duplicate (?:definition|declaration)/i
  ].freeze

  constructor :configurator, :test_substitutions, :gcc_dependency_parser, :file_wrapper

  def diagnoses()
    return [
      diagnosis( :substituted_header_collision, method( :examine_substituted_header ) ),
      diagnosis( :shared_directory_collision, method( :examine_shared_directory ) ),
      *RejectedHeaderCopies.diagnoses( @file_wrapper, @test_substitutions )
    ]
  end

  ### Private ###

  private

  # A header read as a copy and as the original explains the same errors, and has a diagnosis of its own
  def diagnosis(name, examination)
    return BuildStepDoctor::Diagnosis.new(
      name: name, steps: [:compile], symptoms: COLLISION_SYMPTOMS,
      examination: ->(kase) { examination.call( kase ) unless RejectedHeaderCopies.culprit( kase, @file_wrapper, @test_substitutions ) }
    )
  end

  # A header the output names that is also one the test substitutes means the real
  # header's content reached the compilation beside its substitute
  def examine_substituted_header(kase)
    testable = kase.inputs[:testable]
    culprit  = substituted_culprit( testable, ToolchainOutput.headers( kase.output ) )
    return nil if culprit.nil?

    substitute = @test_substitutions.partialized?( testable, culprit ) ? 'Partial' : 'mock'
    return substituted_header_prescription( failed_compile( kase ), culprit, substitute: substitute )
  end

  # The outcome each notice opens with, naming the file the compiler was given
  def failed_compile(kase)
    return "'#{kase.inputs[:source]}' did not compile."
  end

  # A header that can't be read is taken to have no guard
  def include_guard?(header)
    return @file_wrapper.exist?( header ) && WholeFileIncludeGuard.in?( @file_wrapper.read( header ) )
  end

  # The path of a substituted header that a mentioned path names, or nil
  def substituted_culprit(testable, mentioned)
    places = mentioned.map { |header| place( header ) }
    return @test_substitutions.real_headers( testable ).find { |place, _| places.include?( place ) }&.last
  end

  # A path as compared. A compiler may spell one in another letter case than Ceedling does,
  # which names the same place on Windows.
  def place(path)
    return ListedPath.place( path )
  end

  # A named header beside other headers, none of them substituted, may have reached its
  # neighbor through a quoted #include. Isolation acts only around a substituted header,
  # so its directory and Ceedling's own are left out. The headers the first attempt's .d
  # file lists are what this test reaches. A toolchain that writes no .d file leaves
  # only the directory's listing, which may overstate the risk.
  def examine_shared_directory(kase)
    reached  = reached_headers( kase.inputs[:dependencies] )
    excluded = excluded_dirs( kase.inputs[:testable] )

    return named_by_directory( kase.output ).filter_map do |dir, headers|
      next if within?( dir, excluded ) || !neighbors?( dir, headers, reached )

      shared_directory_prescription( failed_compile( kase ), headers, reached: !reached.nil? )
    end
  end

  # The headers the output names, each place once, as `[directory, headers]` pairs. Headers
  # group by place, and a directory keeps its first header's spelling, since a listing reads it.
  def named_by_directory(output)
    headers = ToolchainOutput.headers( output ).uniq { |header| place( header ) }
    groups  = headers.group_by { |header| File.dirname( place( header ) ) }.values

    return groups.map { |group| [File.dirname( ProjectPaths.absolute( group.first ) ), group] }
  end

  def within?(dir, roots)
    return roots.any? { |root| Matchinator.contains?( root, dir ) }
  end

  # Every header the .d file lists, or nil without a .d file
  def reached_headers(dependencies)
    return nil if dependencies.nil? || !@file_wrapper.exist?( dependencies )

    files = @gcc_dependency_parser.parse( @file_wrapper.read( dependencies ) ).values.flatten
    return files.select { |file| header?( file ) }
  end

  def excluded_dirs(testable)
    substituted = @test_substitutions.real_headers( testable ).values.map { |real_path| File.dirname( real_path ) }
    return substituted + @test_substitutions.generated_dirs( testable )
  end

  # Whether the directory holds more than one header, counting places, since the output and
  # the .d file or listing may each spell one header their own way
  def neighbors?(dir, headers, reached)
    beside = (reached || listed_headers( dir )).map { |header| place( header ) }
    beside = beside.select { |header| File.dirname( header ) == place( dir ) }

    return (beside | headers.map { |header| place( header ) }).size > 1
  end

  def listed_headers(dir)
    return [] unless @file_wrapper.directory?( dir )

    return @file_wrapper.directory_entries( dir ).select { |name| header?( name ) }.map { |name| File.join( dir, name ) }
  end

  def header?(filepath)
    return ToolchainOutput::HEADER_EXTENSIONS.include?( File.extname( filepath ).delete_prefix( '.' ).downcase )
  end

  def substituted_header_prescription(outcome, real_path, substitute:)
    basename = File.basename( real_path )
    guidance = HeaderCollisionGuidance.substituted_header( substitute: substitute, guarded: include_guard?( real_path ) )

    return "#{outcome} The compiler output appears to report a redeclaration or conflicting types in '#{basename}'. " \
           "If so, this test's #{substitute} of '#{basename}' may be colliding with its real content ('#{real_path}'), " \
           "which can reach this compilation through a second #include chain that bypasses the #{substitute}.\n" \
           "\n" + guidance
  end

  # The directory is spelled as the output spelled it, and the features the project has on word the
  # remedies
  def shared_directory_prescription(outcome, headers, reached:)
    dir      = File.dirname( headers.first )
    names    = headers.map { |header| "'#{File.basename( header )}'" }
    listing  = names.size == 1 ? names.first : "#{names[0..-2].join( ', ' )} and #{names.last}"
    subject  = names.size == 1 ? 'This header shares' : 'Each of these headers shares'
    company  = reached ? "other headers this test's compilation reaches" : 'other headers'

    return "#{outcome} The compiler output appears to report a redeclaration or conflicting types involving #{listing}. " \
           "If so, the cause may lie in how headers reach this compilation. #{subject} the directory '#{dir}' with #{company}.\n" \
           "\n" + HeaderCollisionGuidance.shared_directory( mocks: @configurator.project_use_mocks, partials: @configurator.project_use_partials )
  end
end
