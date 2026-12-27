# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/reportinator'
require 'ceedling/diagnostics/guidance_phrases'

# The education and options that follow each HeaderCollisionSpecialist prescription's
# lead sentence. Each opens with how C produces the collision, then numbers the ways to
# resolve it. Reportinator.generate_guidance lays the text out.
module HeaderCollisionGuidance

  # The causes after the first of a substituted-header collision, which names the substitute
  SUBSTITUTED_HEADER_CAUSES = [
    "A quoted #include looks in the including file's own directory before any search path, so a neighbor of the real header reaches it directly.",
    'A substitute is usually a separate file with its own include guard; the guard does not keep the real header out.',
    "Ceedling isolates the real header's direct neighbors, one level deep. A chain that passes through further headers or directories is beyond that isolation."
  ].freeze

  SUBSTITUTED_HEADER_OPTIONS = [
    'Trace the #include chain that brings in the real header.',
    "Change the source's #include so it reaches the header the way the test does."
  ].freeze

  # The words rule out anything between the #ifndef and its #define, which Ceedling doesn't
  # read as a guard
  INCLUDE_GUARD = 'include guard: #ifndef, #define on the next line, and #endif at the end of the file.'.freeze

  # A guard can't tell a test's copy of a variable, or a mocked function, from the real one
  INCLUDE_GUARD_OPTION = "If the real header defines no variables or function bodies, give it its own #{INCLUDE_GUARD} " \
                         "#pragma once alone isn't enough.".freeze

  # A build settles on a compile without the copies once the tool has failed twice in the same words
  CLEAN_BUILD_OPTION = 'If the source is not at fault, as when a compile server was down, fix that, run `ceedling clobber` and build again.'.freeze

  SHARED_DIRECTORY_CAUSES = [
    'One translation unit may define a type, a tag, or an enum value only once, and every declaration of a name must agree.',
    'An include guard keeps a header out the second time only when both arrivals are the same file. Two copies of a header, or two headers that declare one name, pass every guard.',
    "A quoted #include looks in the including file's own directory before any search path. A header there reaches its neighbor directly, whatever order the search paths set.",
    "Ceedling isolates a header's neighbors only when the header is mocked or Partialized. No header in this directory is, so no isolation applies here.",
    'Isolation reaches only one level: a neighbor that #includes a substituted header directly. A chain that passes through further headers or directories is beyond this isolation.'
  ].freeze

  # The options around the second, which the project's features word
  SHARED_DIRECTORY_OPTIONS = [
    'Trace the #include chains into this directory to the declaration that arrives twice or to the two declarations that disagree.',
    'Change the #include or the search path that brings in the second copy.',
    'Add or fix the include guard of a header that arrives twice.'
  ].freeze

  # `substitute` is 'mock' or 'Partial', whichever this test made of the header. `guarded` leaves
  # out the include guard option for a header that already has one.
  def self.substituted_header(substitute:, guarded:)
    return Reportinator.generate_guidance(
      causes:  ["A #{substitute} replaces a header only where an #include names it and the search paths find the substitute first.", *SUBSTITUTED_HEADER_CAUSES],
      options: [*SUBSTITUTED_HEADER_OPTIONS, (INCLUDE_GUARD_OPTION unless guarded)]
    )
  end

  # The remedy that mocks or Partializes a header names the setting a disabled feature needs
  def self.shared_directory(mocks:, partials:)
    remedy = 'the header whose content should be substituted so that Ceedling isolates its neighbors.'
    first, *rest = SHARED_DIRECTORY_OPTIONS

    return Reportinator.generate_guidance(
      causes:  SHARED_DIRECTORY_CAUSES,
      options: [first, GuidancePhrases.substitute( remedy, mocks: mocks, partials: partials ), *rest]
    )
  end

  # A macro that the compile of a test's `source` sets and that the mock's copy of a header gives the
  # header's own default (see LostSettings)
  def self.lost_setting(source:, test:, loss:)
    return Reportinator.generate_guidance(
      lead:    "'#{source}' may use the wrong value of #{loss.macro}.",
      causes:  "'#{loss.header}' #{setting( loss.macro, loss.kept )} by default, and '#{loss.setter}' #{setting( 'it', loss.value )}. '#{test}' mocks " \
               "'#{loss.header}', and test preprocessing wrote the default into the mock's version of that header.",
      options: "Add #{define_entry( loss )} If your project has :defines ↳ :preprocess, add it there too. Every file of a test then gets this value, its sources included."
    )
  end

  # Words that mean the same in every file
  KEYWORDS = %w[const volatile static extern inline signed unsigned char short int long float double void sizeof restrict _Bool].freeze

  # What a file does with a macro, whose value is nil where it isn't known
  def self.setting(macro, value)
    return "defines #{macro} otherwise" if value.nil?

    return value.empty? ? "defines #{macro} as nothing" : "sets #{macro} to `#{value}`"
  end

  # What to add to a project file. Ceedling puts an entry between double quotes in a command, and no one
  # spelling serves every shell and YAML for some characters, of which the last stands for a byte in
  # another encoding.
  def self.define_entry(loss)
    if loss.value.nil? || loss.value.match?( /[$`\\%!:#\uFFFD]/ )
      return "#{loss.macro}, with the value it needs, to :defines ↳ :test."
    elsif names?( loss.value )
      return "#{loss.macro} to :defines ↳ :test, with a value that every file of the test can use. " \
             "Some files may not know the names in `#{loss.value}`, so write out what they stand for."
    end

    return "`#{loss.macro}=#{loss.value.gsub( '"', '\\"' )}` to :defines ↳ :test."
  end

  # Whether a value uses a name that only some files may have. A number can hold letters, and so can a
  # string or a character, with a prefix.
  def self.names?(value)
    words = value.gsub( /(?:\b(?:u8|[LuU]))?(?:"[^"]*"|'[^']*')/, '' ).scan( /(?<![\w.])[A-Za-z_]\w*/ )
    return ( words - KEYWORDS ).any?
  end

  # A compile that fails with a test's header copies and that the build repaired by leaving out
  # all or some of them. `header` is the original of a copy that was read twice, once as each, or
  # nil for any other error. `searched` is the path by which the search paths find it, or nil where
  # they don't, and no advice then holds. `source` is the file that did not compile. `said` is what
  # the tool said where it reported no error at a line, which may be no fault of the source.
  def self.rejected_copies(test:, source:, copies_kept:, first_error:, said: nil, header: nil, searched: nil)
    lead = "'#{test}' may call real inline functions in place of their mocks. '#{source}' does not compile with the header copies " \
           "that keep them out of this test, so Ceedling built it without #{'some of ' if copies_kept}the copies."

    return Reportinator.generate_guidance(
      lead:    lead,
      causes:  rejection_cause( header, first_error, said ),
      options: [(copied_header_option( header, searched: searched ) if searched), (CLEAN_BUILD_OPTION unless first_error || header)]
    )
  end

  # A compile that failed with a test's header copies and without them. `header` is the original of
  # the copy that was read twice, and `searched` as for rejected_copies.
  def self.header_read_twice(source:, header:, searched:)
    return Reportinator.generate_guidance(
      lead:    "'#{source}' did not compile. The compiler output appears to report '#{header}' read twice, as a copy and as the original.",
      causes:  "Ceedling compiles this test with copies of the headers that would reach a mocked header's real inline functions. " \
               'Two files with one text define the same names twice.',
      options: copied_header_option( header, searched: searched )
    )
  end

  def self.rejection_cause(header, first_error, said)
    return "The compile with the copies failed, and the one without them worked. The failed one reported no error at a line of a file. It said: #{said}" if said

    return [
      'The compiler rejects the copies and accepts the originals.',
      ('Its output appears to report one header read twice, as a copy and as the original.' if header),
      ("Its first error was: #{first_error}" if first_error)
    ].compact.join( ' ' )
  end

  # Both arrivals are one file's text, so its guard loses no variable or function body. The guard
  # alone would let the original win where it is read first, and the mock would be bypassed with
  # no warning. A quoted #include can read the original from the file's own directory, and angle
  # brackets skip that directory.
  def self.copied_header_option(header, searched:)
    return "Give '#{header}' an #{INCLUDE_GUARD} '#pragma once' does not match a copy with its original. " \
           'The guard keeps the one read first, and only the copy reaches the mock.' \
           "#{" In the file that did not compile, #include this header as <#{searched}>, ahead of any header that includes it." if searched}"
  end
  private_class_method :setting, :define_entry, :names?, :rejection_cause, :copied_header_option
end
