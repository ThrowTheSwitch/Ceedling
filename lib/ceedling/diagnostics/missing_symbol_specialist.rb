# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/reportinator'
require 'ceedling/diagnostics/guidance_phrases'
require 'ceedling/includes/mock_header_copy'

# Explains linker errors for symbols no linked object defines.
#
# A test executable links only the sources its #include directives name by Ceedling's
# convention, plus any TEST_SOURCE_FILE() adds. A missing symbol most often means that
# convention left out a source the test needs. Or a mock took the place of a header, and has no mock
# of an `extern inline` function whose body was there.
class MissingSymbolSpecialist

  # Each family's wording for a symbol no object defines, ending in a generic net. A
  # duplicate symbol is left to DuplicateSymbolSpecialist, whose advice differs.
  MISSING_SYMBOL_SYMPTOMS = [
    # GNU ld, and Microchip XC16 and XC32
    /undefined reference to/i,
    # LLD, Apple ld, and Arm armlink (L6218E)
    /undefined symbol|symbol\(s\) not found|\bL6218E\b/i,
    # MSVC
    /\bLNK20(?:19|01)\b|unresolved external symbol/i,
    # IAR ILINK
    /\bLi005\b|no definition for/i,
    # TI
    /undefined\s+first referenced|unresolved symbols remain/i,
    # Green Hills, TASKING, SDCC, and other linkers
    /undefined (?:global|external)|unresolved (?:external|symbol)/i
  ].freeze

  # Where a linker names the function that makes a call, which isn't missing: GNU ld and MSVC, LLD, and
  # Apple's
  CALLER = /\bin function\W+\w+|^>>>.*|^\s+\S+ in \S+$/i

  # A function of the header at the path `header` that its mock doesn't supply
  Dropped = Struct.new( :name, :header )

  constructor :configurator, :file_wrapper

  def diagnoses()
    return [
      BuildStepDoctor::Diagnosis.new(
        name:        :missing_symbols,
        steps:       [:link],
        symptoms:    MISSING_SYMBOL_SYMPTOMS,
        examination: ->(kase) { guidance( dropped_functions( kase ) ) }
      )
    ]
  end

  ### Private ###

  private

  # The missing functions that a mocked header defines and its mock leaves out. Linkers word their
  # output in many ways, so each such function is looked for in it by name. A path and a section can
  # hold the same name.
  def dropped_functions(kase)
    missing = kase.output.gsub( CALLER, '' )

    return kase.inputs[:mocked_headers].to_h.flat_map do |header, generated|
      names = left_out( header, *generated ).select { |name| missing.match?( %r{(?<![\w/\\])(?<![\w(]\.)_*#{name}(?![\w/\\]|\.\w)} ) }
      names.map { |name| Dropped.new( name, header.delete_prefix( './' ) ) }
    end
  end

  def left_out(*files)
    return [] unless files.all? { |path| @file_wrapper.exist?( path ) }

    return MockHeaderCopy.functions_dropped( *files.map { |path| @file_wrapper.read_binary( path ) } )
  end

  def guidance(dropped)
    return Reportinator.generate_guidance(
      lead:     'The linker output appears to report missing symbols.',
      causes:   [*dropped.map { |function| dropped_cause( function ) }, *causes()],
      notes:    notes(),
      options:  [*dropped_options( dropped ), *options( dropped )],
      closing:  'See the docs on conventions, paths, preprocessing, compilation symbols, and build directive macros.',
      headings: { causes: ['POSSIBLE CAUSES', 'POSSIBLE CAUSE'] }
    )
  end

  def dropped_cause(function)
    return "This test mocks '#{function.header}', and CMock left its inline function #{function.name}() out of the mock."
  end

  def dropped_options(dropped)
    return [] if dropped.empty?

    declarations = dropped.map { |function| "Declare #{function.name}() `static inline` in '#{function.header}', so that CMock mocks it." }
    return [*declarations, 'Set :cmock ↳ :treat_externs to `:include`, so that CMock mocks functions declared `extern`.']
  end

  def causes()
    return [
      'This test lacks #include statements corresponding to needed source files (see notes below).',
      'Project file paths omit source files corresponding to #include statements in this test.',
      macro_cause(),
      ('This test does not #include needed mocks (that triggers their generation).' if mocks?),
      ("A Partial in this test leaves out a function the test or the Partial's code calls. " \
       'A Partial carries only the functions its directive selects.' if partials?)
    ]
  end

  # Without test preprocessing, #include statements are read as text, so a macro or
  # #ifdef can hide or invent one. With it, the preprocessor evaluates them.
  def macro_cause()
    return 'Complex macros, #ifdefs, etc. have obscured correct #include statements in this test.' unless preprocessing?

    return "Macros or #ifdefs, evaluated with this test's defines, leave out an #include statement the test needs."
  end

  def notes()
    return [
      'A test file directs the build of a test executable with #include statements.',
      'By convention, Ceedling assumes header filenames correspond to source filenames.',
      'Which code files to compile and link are determined by #include statements.',
      ('An #include statement convention directs the generation of mocks from header files.' if mocks?)
    ]
  end

  def options(dropped)
    return [
      "Doublecheck this test's #include statements.",
      'Simplify complex macros or fully specify symbols for this test in :project ↳ :defines.',
      ('Enable test preprocessing with :project ↳ :use_test_preprocessor, so macros and #ifdefs decide which #include statements count.' unless preprocessing?),
      'If no header file corresponds to the needed source file, use the TEST_SOURCE_FILE() build directive macro in this test to inject a source file into the build.',
      "Mock the header that declares #{dropped.empty? ? 'a' : 'any other'} missing function, so the mock supplies it.#{GuidancePhrases.requirements( mocks: mocks? )}",
      ('Select a function a Partial left out with +name in its directive, or select the whole module with TEST_PARTIAL_ALL_MODULE.' if partials?)
    ]
  end

  def mocks?()
    return @configurator.project_use_mocks
  end

  def partials?()
    return @configurator.project_use_partials
  end

  def preprocessing?()
    return @configurator.project_use_test_preprocessor_tests
  end
end
