# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'rake' # .ext()
require 'ceedling/includes/includes'
require 'ceedling/partials/partials'
require 'ceedling/partials/partializer_runtime'
require 'ceedling/c_extractor/c_extractor'
require 'ceedling/c_extractor/c_extractor_constants'
require 'ceedling/c_extractor/c_extractor_types'
require 'ceedling/constants'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/filesystem/project_paths'
require 'ceedling/filesystem/path_mirror'
require 'ceedling/includes/header_search'
require 'ceedling/paths/matchinator'
require 'ceedling/partials/withheld_include'
require 'ceedling/encodinator'
require 'ceedling/reportinator'

class Partializer

  # Holds the place between a generated header's include groups while a list is remapped.
  # Matched by identity, and named so no real include or module can match it.
  INCLUDE_BOUNDARY = UserInclude.new( '<ceedling include group boundary>' ) unless const_defined?(:INCLUDE_BOUNDARY, false)

  # Holds the place of a module's own header in a list from a source that never includes it.
  # Matched by identity, so it names no module. Whatever replaces the header takes its place.
  OWN_HEADER_PLACE = UserInclude.new( '<ceedling own header place>' ) unless const_defined?(:OWN_HEADER_PLACE, false)

  # A typedef of a struct or union, whose type a variable may hold before it is complete
  AGGREGATE_TYPEDEF = /\Atypedef\s+(?:struct|union)(?![\w$])/ unless const_defined?(:AGGREGATE_TYPEDEF, false)

  # The word each choice of functions adds to a directive's name, as in TEST_PARTIAL_ALL_MODULE()
  DIRECTIVE_SCOPES = { Partials::PUBLIC => 'PUBLIC_', Partials::PRIVATE => 'PRIVATE_', Partials::DEDUCT => 'ALL_' }.freeze unless const_defined?(:DIRECTIVE_SCOPES, false)

  # Closes every notice that sends the reader to the Partials docs
  PARTIALS_CONVENTIONS_NOTICE_CLOSING = 'See the docs on Partials conventions.' unless const_defined?(:PARTIALS_CONVENTIONS_NOTICE_CLOSING, false)

  # The notices below are templates laid out by Reportinator.generate_guidance. Each %<name>s
  # is filled from the values its caller gives.

  # Explains helpers a Partial leaves behind because the module header can't be stood in for
  UNGUARDED_HELPERS_NOTICE = {
    lead:    "%<test>s may not build. Its Partial of '%<module>s' leaves out the %<noun>s %<helpers>s from '%<header>s'.",
    causes:  [
      'Selected functions call %<these>s.',
      '%<unguarded>s',
      "A Partial stands in for a header everywhere it's included by defining the header's include guard. Ceedling relies on include guards for this.",
      'Without one, a carried copy could collide with the real one.'
    ],
    options: [
      '%<fix>s so the Partial can stand in for it.',
      'Select the %<noun>s with `+name` (for example `+%<first>s`). This works only when no other header this module includes pulls in \'%<header>s\'.'
    ]
  }.freeze unless const_defined?(:UNGUARDED_HELPERS_NOTICE, false)

  # Explains what a mock-only Partial leaves behind because its module header can't be stood in for
  UNGUARDED_EXTRAS_NOTICE = {
    lead:    "%<test>s may not build. Its mock of '%<module>s' leaves out %<items>s from '%<header>s'.",
    causes:  [
      '%<unguarded>s',
      "A mock stands in for a header everywhere it's included by defining the header's include guard. Ceedling relies on include guards for this.",
      'Without one, a kept copy could collide with the real one, so the mock leaves %<them>s out.',
      'Code that uses %<these>s compiles only where another #include brings in the real header.'
    ],
    options: ['%<fix>s so the mock keeps %<them>s.']
  }.freeze unless const_defined?(:UNGUARDED_EXTRAS_NOTICE, false)

  # Explains what other Partials go without from a module a test both tests and mocks
  TESTED_MOCK_NOTICE = {
    lead:    "%<test>s may not build. Other Partials in it include '%<header>s', whose mock leaves out %<items>s.",
    causes:  [
      "A module both tested and mocked in one test keeps its header's helpers and static variables in its own implementation.",
      "Every other Partial that includes '%<header>s' gets the mock's interface in its place, which declares only the mocked functions.",
      'Code in those Partials that uses %<them>s fails to compile or link.'
    ],
    options: [
      "Test '%<module>s' in a test file of its own, and only mock it in this one.",
      "Move what the other Partials use into a header that '%<header>s' includes, which the mock keeps."
    ]
  }.freeze unless const_defined?(:TESTED_MOCK_NOTICE, false)

  # What a Partial leaves out because fallback preprocessing can't tell which text of it counts.
  # The first is a helper's definition, and the second a prototype.
  NOT_CARRIED_NOTICES = {
    helper_conflict:    {
      lead:    "%<test>s may not build. Its Partial of '%<module>s' leaves out the helper `%<name>s()`, since fallback preprocessing found more than one definition.",
      options: 'If a function under test calls it, add `+%<name>s` to the directive that names the module.'
    },
    prototype_conflict: {
      lead: "%<test>s may not build. Its Partial of '%<module>s' leaves out the prototype of `%<name>s()`, since fallback preprocessing found conflicting ones."
    }
  }.freeze unless const_defined?(:NOT_CARRIED_NOTICES, false)

  # A directive that takes away every function it selects. %<use>s is what the Partial was made for.
  NOTHING_SELECTED_NOTICE = {
    lead:    "%<test>s may not build. Its Partial of '%<module>s' has no function left to %<use>s, since the test removes each one by name.",
    options: "Take out a `-name` that the test gives for '%<module>s'."
  }.freeze unless const_defined?(:NOTHING_SELECTED_NOTICE, false)

  include Partials

  constructor :configurator, :partializer_helper, :partializer_reconciler, :file_finder, :c_extractor, :file_path_utils,
              :preprocessinator_reconstructor, :file_wrapper, :reportinator, :loginator

  def setup()
    # Alias
    @helper = @partializer_helper
  end

  def validate_config(c_module:, config:, name:)
    msg = @reportinator.generate_progress("Validating Partial config for '#{name}'")
    @loginator.log(msg, Verbosity::DEBUG)
    @helper.validate_function_names_exist(c_module, config, name)
    @helper.validate_no_additions_subtractions_overlap(config, name)
    @helper.validate_additions_subtractions_visibility(c_module, config, name)

    # Fallback preprocessing resolves strictly less than the accurate pass, and two module
    # shapes are knowably beyond it. Reading the original text happens here, at the I/O edge,
    # so the check itself stays pure.
    return unless config.fallback?

    @helper.validate_fallback_sufficiency(
      name: name,
      module_name: config.module,
      files: _module_file_texts(config)
    )
  end

  # Removes the include guards the module's macros carry, from both macro_definitions and the
  # element_sequence that references them. A generated guard belongs to a header Ceedling wrote.
  # The real header's own guard survives preprocessing too, and every generated file already
  # states it deliberately, so a carried copy would only repeat it. Only a guard defined bare
  # counts, so a macro whose name merely begins with the guard's, or one giving it a value, stays.
  def sanitize(c_module, include_guard: nil)
    real    = include_guard && /\A\s*#\s*define\s+#{Regexp.escape( include_guard )}\s*\z/
    c_module.remove!( c_module.macro_definitions.select { |m| m.text.match?( GENERATED_INCLUDE_GUARD_PATTERN ) or (real and m.text.match?( real )) } )
  end

  # Decides what the Partial's implementation source carries beyond its selected functions.
  # See PartializerHelper#plan_carry for the categories it applies.
  #
  # @param test           [String] Test name (for log messages)
  # @param c_module       [CExtractorTypes::CModule] The module's merged contents
  # @param impl           [Array<Partials::FunctionDefinition>] Functions selected to test
  # @param interface      [Array<Partials::FunctionDeclaration>, nil] Functions selected to mock
  # @param header_guarded [Boolean] Whether the module header has an include guard
  # @param config         [PartializerConfig::Config] The Partial, whose files are searched for
  #   carried prototypes and named in notices
  # @return [Partials::CarryPlan]
  def plan_carry(test:, c_module:, impl:, interface:, header_guarded:, config:)
    plan = @helper.plan_carry(
      c_module: c_module, impl: impl, interface: interface, fallback: config.fallback?, header_guarded: header_guarded
    )

    _locate_carried( plan, { header: config.header.filepath, source: config.source.filepath } )
    plan.incomplete.merge( _incomplete_variables( c_module, config ) )

    _log_plan( test, config, plan )
    return plan
  end

  # Decides what a mock-only Partial's extras header keeps of its real header beyond the mocked
  # functions. See PartializerHelper#plan_interface_extras for what it keeps and withholds.
  #
  # @param test           [String] Test name (for log messages)
  # @param c_module       [CExtractorTypes::CModule] The module's merged contents
  # @param interface      [Array<Partials::FunctionDeclaration>] Functions selected to mock
  # @param header_guarded [Boolean] Whether the module header has an include guard
  # @param config         [PartializerConfig::Config] The Partial, named in notices
  # @return [Partials::InterfaceExtras]
  def plan_interface_extras(test:, c_module:, interface:, header_guarded:, config:)
    extras = @helper.plan_interface_extras(
      c_module: c_module, interface: interface, fallback: config.fallback?, header_guarded: header_guarded
    )

    _log_extras( test, config, extras )
    return extras
  end

  # Explains what other Partials go without from a module the test both tests and mocks: its
  # implementation carries what its own code uses, but its interface keeps no extras, so another
  # Partial including its header gets only the mocked functions. Names only what the code of
  # the other Partials including the header uses, and says nothing when that's nothing.
  def explain_tested_mock(c_module:, interface:, header_guarded:, config:, partials:)
    items = _extras_others_use( c_module, interface, header_guarded, config, partials )
    return if items.empty?

    values = {
      test: _test_subject( config.test_filepath ), header: config.header.filepath, module: config.module,
      items: _withheld_phrase( items ), them: items.size > 1 ? 'them' : 'it'
    }
    notice = _partials_notice( TESTED_MOCK_NOTICE, **values )
    @loginator.log( notice, Verbosity::COMPLAIN, LogLabels::NOTICE )
  end

  def validate_extracted_functions(name:, partial:, impl:, interface:)
    # Validation is only meaningful and possible if both references are non-nil.
    return if impl.nil? || interface.nil?

    # Validation is only meaningful if both lists have content.
    return if impl.empty? || interface.empty?

    impl_names      = Set.new(impl.map(&:name))
    interface_names = Set.new(interface.map(&:name))

    msg = @reportinator.generate_module_progress(
      module_name: name,
      filename: partial,
      operation: 'Validating Partial functions for'
    )
    @loginator.log(msg, Verbosity::DEBUG)

    # Report the first overlap and abort. An `each` here would read as though
    # every offending function gets reported, which it cannot -- the raise ends
    # the build on the first one.
    overlap = impl_names & interface_names
    unless overlap.empty?
      raise CeedlingException.new(
        "#{name}: Partial '#{partial}' ⏩️ Function '#{overlap.first}' cannot be both testable and mockable"
      )
    end
  end

  # A Partial module is resolved the way every other file reference in a test is, by
  # matching trailing path segments. Two things make that correct here.
  #
  # `collection` holds the headers in the order this one test would search them (see
  # PrioritizedHeaders), so a TEST_INCLUDE_PATH() in that test decides which module it
  # gets. Resolving against one project-wide collection instead lets two modules sharing a
  # basename collapse to whichever appears first, no matter which test asked.
  #
  # The source is then found by way of the resolved header, so a bare module name
  # cannot pair one module's header with another module's source.
  #
  # `search` is the test's HeaderSearch, which finds a header as the compiler does. It adds a
  # header the lookup misses, and tells of one the compiler would read in another's place.
  # `collection` must rank headers as a PrioritizedHeaders does wherever `search` is given.
  # `defines` are the test's, which a directive's text can hold by chance.
  def populate_filepaths(configs, collection: nil, search: nil, test_filepath: nil, defines: [])
    configs.each do |_module, config|
      config.test_filepath = test_filepath

      # Every partial involves processing header files
      config.header.filepath = @file_finder.find_header_file(_module, :ignore, collection: collection)

      # Mocking only public functions needs no source when a header declares them. A module
      # with no header holds its public functions in its source.
      unless !config.tests.present? && config.mocks.type == PUBLIC && !config.header.filepath.nil?
        config.source.filepath = _find_module_source(_module, config.header.filepath)
      end

      other = _compare_with_search( _module, config, collection, search, defines ) unless search.nil?
      _explain_other_header( _module, config, other, test_filepath ) if other
      _validate_named_directory_resolved!( _module, config, test_filepath )
    end

    return configs
  end

  # Sets the compiler's way to find a header beside Ceedling's own. Returns the OtherHeader the
  # compiler would read, or nil.
  def _compare_with_search(_module, config, collection, search, defines)
    _record_searched_header( _module, config, search )
    other = _other_header( _module, config, search )
    return nil if other.nil?

    other.ahead  = _earlier_search_path( config.header.filepath, other.filepath, search )
    other.advice = _choose_header_advice( _module, config, other.filepath, collection, search ) if _survives_macros?( File.dirname( other.filepath ), defines )
    return other
  end

  # Records the header only the compiler's search finds. A module named by directory with no
  # source has nothing else to build from, so the header is its own. Any other Partial builds
  # without it, so it's kept apart in `searched_filepath`, and `filepath` stays nil.
  def _record_searched_header(_module, config, search)
    return unless config.header.filepath.nil?

    searched = _header_texts( _module ).filter_map { |text| _joined_header( text, search ) }.first
    if config.source.filepath.nil? and _names_directory?( _module )
      config.header.filepath = searched
    else
      config.header.searched_filepath = searched
    end
  end

  # The texts an #include could name a module's header by, one for each header extension
  def _header_texts(_module)
    return @configurator.extension_header.candidates( _module )
  end

  # The header the compiler reads for `text`, joined with each search path in order, or nil.
  # A search's other ways to match a text are Ceedling's own, so only a true join counts.
  def _joined_header(text, search)
    return nil unless search.joins?( text )

    return HeaderSearch.normalized( search.header_candidates( text ).first )
  end

  # The header at `filepath` that the compiler would read for the #include `text`, in place of a
  # Partial's own. `ahead` is the search path that put the Partial's own first, if one did.
  # `advice` says how to use the other header instead, or is nil.
  OtherHeader = Struct.new( :text, :filepath, :ahead, :advice ) unless const_defined?(:OtherHeader, false)

  # The other header the compiler would read for the text that names a module's header, or nil
  # where the two agree. The lookup matches the end of a path at any depth, so they can differ.
  def _other_header(_module, config, search)
    header = config.header.filepath
    return nil if header.nil?

    text   = _header_texts( _module ).find { |candidate| File.extname( candidate ) == File.extname( header ) }
    joined = text && _joined_header( text, search )
    return ( joined.nil? or _same_file?( header, joined ) ) ? nil : OtherHeader.new( text, ProjectPaths.canonical( joined ) )
  end

  # Tells of a Partial made from one header where the compiler would read the `other`
  def _explain_other_header(_module, config, other, test_filepath)
    header, read, ahead = config.header.filepath, other.filepath, other.ahead
    message = Reportinator.generate_guidance(
      lead:    "#{_test_subject( test_filepath )} may #{config.tests.type ? 'test a Partial of' : 'mock'} the wrong module. " \
               "#{_directive( _module, config )} uses '#{header}', but the compiler would read '#{read}' for #include \"#{other.text}\".",
      causes:  "Ceedling matched the end of the header's path, as earlier releases do#{", and '#{ahead}/' comes first" if ahead}.",
      notes:   'A future release will use the header the compiler reads.',
      options: other.advice
    )

    @loginator.log_once( message, Verbosity::COMPLAIN, LogLabels::NOTICE, cause: [:partial_header, other.text, header, read] )
  end

  # The search path that put `header` ahead of `other`: the first one above `header`, where it
  # comes before every one above `other`. Nil where search order didn't decide.
  def _earlier_search_path(header, other, search)
    ours, theirs = [header, other].map { |file| search.paths.index { |path| Matchinator.contains?( path, file ) } }
    return nil if ours.nil? or theirs.nil? or ours >= theirs

    return ProjectPaths.relative( ProjectPaths.absolute( search.paths[ours] ) )
  end

  # How to name the module whose header is `read`, by that header's whole directory. Nil where
  # that name can't be written in a directive, or would find another header or lose the source.
  def _choose_header_advice(_module, config, read, collection, search)
    return nil if PathMatcher.absolute?( read ) or read.start_with?( '../' )

    name   = File.join( File.dirname( read ), File.basename( _module ) )
    joined = _joined_header( name.ext( File.extname( read ) ), search )
    return nil unless _names_same_files?( name, config, read, collection, joined )

    return "To use '#{read}' now, #{_rename_advice( _module, name, config )}#{", and add '.' to :paths ↳ :include" if joined.nil?}."
  end

  # Whether a directive's macro keeps a directory's text. The preprocessor replaces any name in it
  # that is a macro. Those are the test's defines, most names in capitals, and a few names GCC
  # defines on some systems. A space, a comma or a quote doesn't survive either.
  def _survives_macros?(directory, defines)
    return false unless directory.match?( %r{\A[\w./+()@-]+\z} )

    defined = defines.map { |define| define[/\A\w+/] }
    return directory.scan( /[A-Za-z_]\w*/ ).none? { |name| defined.include?( name ) or name.match?( /\A(?:[A-Z_][A-Z0-9_]*|linux|unix|i386)\z/ ) }
  end

  # Whether a module named `name` gets the header `read`, and a source if it has one now. Neither
  # the lookup nor the compiler may find another header by that name. `joined` is what the
  # compiler finds. Where it's nil, the search finds `read` through the `.` the advice adds.
  def _names_same_files?(name, config, read, collection, joined)
    matched = collection.header_candidates( name.ext( File.extname( read ) ) ).first
    return false unless [matched, joined].compact.all? { |found| _same_file?( found, read ) }

    return ( config.source.filepath.nil? or !@file_finder.find_source_file( name, :silent ).nil? )
  end

  # The change to a test's directives that names `_module` as `name`
  def _rename_advice(_module, name, config)
    return "write '#{File.dirname( name )}' for '#{File.dirname( _module )}' in each Partial directive for this module" if _names_directory?( _module )

    return "write the `_AT` form of each Partial directive for this module, as in #{_directive( name, config )}"
  end

  # Whether two paths name one file, whichever symlinks they pass through
  def _same_file?(path, other)
    return ProjectPaths.same?( ProjectPaths.canonical( path ), ProjectPaths.canonical( other ) )
  end

  # The directive that made a Partial, as a test writes it. The choice of functions names the
  # macro. A module both tested and mocked is named by its test directive.
  def _directive(_module, config)
    kind, functions = config.tests.type ? ['TEST', config.tests] : ['MOCK', config.mocks]
    macro = "#{kind}_PARTIAL_#{DIRECTIVE_SCOPES[functions.type]}MODULE"
    return "#{macro}(#{_module})" unless _names_directory?( _module )

    return "#{macro}_AT(#{File.dirname( _module )}, #{File.basename( _module )})"
  end

  # How a message opens with its test
  def _test_subject(test_filepath)
    return test_filepath.nil? ? 'This test' : "'#{test_filepath}'"
  end

  # A module named by directory was spelled out by its author, so it is looked up
  # verbatim with no fallback. A bare name is narrowed by its resolved header's own
  # directory, which is what keeps one module's header from pairing with another
  # module's source. The fallback after that serves a project whose source and include
  # trees do not mirror one another, where a header sits under a directory its source
  # does not.
  def _find_module_source(_module, header_filepath)
    return @file_finder.find_source_file(_module, :ignore) if _names_directory?(_module)

    subdir = header_filepath.nil? ? '' : PathMirror.relative_subdir_from_clean_roots( header_filepath, _header_roots )

    unless subdir.empty?
      found = @file_finder.find_source_file(File.join(subdir, _module), :ignore)
      return found unless found.nil?
    end

    return @file_finder.find_source_file(_module, :ignore)
  end

  # Roots a header can sit beneath, which is what its mirrored directory is measured
  # against: those the project-wide header collection is built from, spelled canonically.
  def _header_roots
    @configurator.collection_mirror_roots_headers
  end

  # Either separator counts. The qualifier validation already rejects a backslash-rooted
  # absolute path, so a backslash reaching here is a relative directory like any other.
  def _names_directory?(_module)
    _module.match?( %r{[\\/]} )
  end

  # A bare module name that matches nothing keeps its older behavior, generating a
  # degenerate Partial. A directory that matches neither a header nor a source is a typo
  # worth saying so, since naming the directory was a deliberate act and no older
  # behavior is at stake.
  def _validate_named_directory_resolved!(_module, config, test_filepath)
    return unless _names_directory?(_module)
    return unless [config.header.filepath, config.source.filepath].compact.empty?

    raise CeedlingException.new( _no_files_message( _module, config, test_filepath ) )
  end

  def _no_files_message(_module, config, test_filepath)
    texts = _header_texts( _module ).map { |text| "'#{text}'" }.join( ' or ' )

    return Reportinator.generate_guidance(
      lead:    "#{_test_subject( test_filepath )} can't be built. #{_directive( _module, config )} names no header or source file.",
      causes:  "Ceedling looked for #{texts} in each of this test's search paths, then for a header or source file " \
               "whose path ends with '#{_module}'.",
      options: ['Check the spelling of the module and its directory.',
                "List the module's own directory in :paths ↳ :include, and in :paths ↳ :source too if it holds a source file."]
    )
  end

  # Includes for the generated implementation header, in groups (see _remap_include_groups). This
  # module's own header is replaced by the shared types header at its original list position;
  # every other partialized module's include is dropped.
  #
  # The header's second form (see Partials::TwoForms) keeps the others instead. A mocked module
  # gives its generated interface header, and any other its real header. It closes with every
  # other mocked module's interface header. A real header it keeps may lead to a mocked module's
  # own, and an interface header that comes after its real one stops the compile where the mock
  # could not answer. `own_header`, the include of a real header the module is read without (see
  # searched_header), stands ahead of the module's own content.
  #
  # When `test:` is provided, logs the resulting includes at OBNOXIOUS.
  def remap_implementation_header_includes(name:, source_includes:, partials:, header_includes: [], types_header: nil, test: nil, second_form: false, own_header: nil)
    return _remap_include_groups(
      name:        name,
      source:      source_includes,
      header:      header_includes,
      partials:    partials,
      replacement: types_header,
      noun:        'Header includes to inject for testable Partial',
      test:        test,
      **_form_options( :drop, second_form, own_header, close: true )
    )
  end

  # Includes for the generated mockable interface header. Same treatment as the implementation
  # header: both files carry the shared types header, which is how a module tested and mocked
  # in one test file still gets exactly one definition of each of its types. The second form is
  # the implementation header's too.
  #
  # When `test:` is provided, logs the resulting includes at OBNOXIOUS.
  def remap_interface_header_includes(name:, source_includes:, partials:, header_includes: [], types_header: nil, test: nil, second_form: false, own_header: nil)
    _remap_include_groups(
      name:        name,
      source:      source_includes,
      header:      header_includes,
      partials:    partials,
      replacement: types_header,
      noun:        'Header includes to inject for mockable Partial',
      test:        test,
      **_form_options( :drop, second_form, own_header )
    )
  end

  # Includes for the generated implementation source. This module's own header is replaced by
  # the generated implementation header, which carries the types header internally. Another
  # partialized module that is mocked is redirected to its generated interface header; one that
  # is not mocked keeps its real header, which the generated code still needs.
  #
  # When `test:` is provided, logs the resulting includes at OBNOXIOUS.
  def remap_implementation_source_includes(name:, includes:, partials:, test: nil)
    _remap_includes(
      name:        name,
      includes:    _own_header_index( name, includes, partials ) ? includes : includes + [OWN_HEADER_PLACE],
      partials:    partials,
      replacement: @file_path_utils.form_partial_implementation_header_filename(name),
      others:      :mock_or_keep,
      noun:        'Source includes to inject for testable Partial',
      test:        test
    )
  end

  # Includes the shared types header carries so the extracted types resolve wherever that file
  # lands. Nothing replaces this module's own header here -- the types header cannot include
  # itself -- so it is simply dropped. Another partialized module is redirected to its generated
  # interface header when mocked and dropped otherwise: its real header would reintroduce the
  # very content that module's own Partial replaced. The second form keeps that real header, for
  # types this module's own may need.
  #
  # When `test:` is provided, logs the resulting includes at OBNOXIOUS.
  def remap_types_header_includes(name:, source_includes:, partials:, header_includes: [], test: nil, second_form: false, own_header: nil)
    _remap_include_groups(
      name:        name,
      source:      source_includes,
      header:      header_includes,
      partials:    partials,
      replacement: nil,
      noun:        'Dependency includes to carry into the shared types header for Partial',
      test:        test,
      **_form_options( :mock_or_drop, second_form, own_header )
    )
  end

  # The #include of a real header that only the compiler's search finds (see
  # ConfigFileInfo#searched_filepath), for its module's generated headers to carry whole. Nil
  # without one.
  #
  # A header that could answer wrongly is withheld instead (see Partials::WithheldInclude). The
  # module was read without this header, so nothing in it has been moved into the Partial.
  def searched_header(config)
    filepath = config.header.searched_filepath
    return nil if filepath.nil?
    return Partials::WithheldInclude.new( filepath ) unless _shareable?( filepath, mocked: !config.mocks.type.nil? )

    return UserInclude.new( filepath )
  end

  # Whether every file may read the header beside a Partial's own. One that gives something
  # storage gives each file its own copy, and a test could check the wrong one. A function's body
  # in a mocked module's header answers for the mock. A header that can't be read as C may hold
  # either.
  def _shareable?(filepath, mocked:)
    items = @c_extractor.from_file( filepath ).element_sequence
    return false if items.any? { |item| Partials.storage?( item ) }

    return !( mocked and items.any?( CExtractorTypes::CFunctionDefinition ) )
  rescue CeedlingException
    return false
  end

  # The include guard macro the module's real header defines, or nil when it has none.
  #
  # Read from the original header rather than from the reconstituted copy or from extracted
  # macros. The reconstituted copy carries a synthetic guard that #sanitize strips, and the
  # fallback preprocessing path deliberately excludes a guard from the macros it recovers, so
  # neither is a dependable source. A nil return means the header guards itself some other way
  # -- `#pragma once` -- and offers no macro for a generated file to spoof.
  def extract_module_include_guard(filepath)
    return nil if filepath.nil?

    text = @file_wrapper.read( filepath ).clean_encoding
    @preprocessinator_reconstructor.extract_include_guard( text )
  end

  # Extracts and combines C code contents from a Partial config's header and source files
  #
  # This method uses CExtractor to parse C files and extract their contents including
  # function definitions, function declarations, and variable declarations. If both
  # header and source files are provided, their contents are merged into a single
  # CModule structure.
  #
  # @param name [String] The test this extraction is running for (log/error context).
  # @param config [PartializerConfig::Config] The Partial's own config, carrying `header`/
  #   `source` (each a ConfigFileInfo) and `module`, the module name.
  #
  # @return [CExtractorTypes::CModule] A merged CModule containing all extracted contents
  #   from both files. The structure includes:
  #   - function_definitions: Array of function definitions with full implementations
  #   - function_declarations: Array of function declarations (prototypes)
  #   - variable_declarations: Array of variable declarations
  #
  # @note The method always starts with an empty CModule and merges in contents
  #   from any provided files using the CModule's + operator for combining structures.
  def extract_module_contents(name, config)
    # Array for CModule structs
    contents = [CExtractorTypes::CModule.new()]

    # Process the C module source and/or header associated with the Partial config
    [config.header, config.source].zip(['header', 'source']).each do |c_file, file_type|
      # Skip a file preprocessing never assembled, such as the absent source of a header-only Partial mock
      next unless c_file.assembled_filepath

      contents << _extract_file_contents( name, config, c_file, file_type )
    end

    # Use `+` operator for CModule to merge everything
    contents = contents.reduce(&:+)

    # Only the merged module knows which functions have a body
    _mark_inline_elsewhere( config, contents )

    return contents
  end

  # Returns Array<Partials::FunctionDefinition> for the testable partial implementation.
  #
  # Processes the `tests` PartialFunctions config against extracted C function definitions:
  #   PUBLIC     -- initial list is all non-private functions; additions inject named private functions
  #   PRIVATE    -- initial list is all private functions; additions inject named public functions
  #   ACCUMULATE -- initial list is empty; additions fill it entirely
  #   nil        -- returns nil
  # Subtractions remove named functions from the assembled list.
  # Any functions in mocks.additions are also removed from the final result.
  # Parameters are expected to be pre-validated (no unknown names, no overlap, etc.).
  #
  # @param test        [String] Test file name (for log messages)
  # @param partial     [String] Partial module name (for log messages)
  # @param definitions [Array<CFunctionDefinition>] Extracted function definitions
  # @param config      [PartializerConfig::Config] Full partial config for the module
  # @return [Array<Partials::FunctionDefinition>]
  def extract_implementation_functions(test:, partial:, definitions:, config:)
    pf = config.tests
    return nil if pf.type.nil?

    @loginator.log(
      "Extracting testable Partial functions for #{test}::#{partial}: " \
      "type=#{pf.type} additions=#{pf.additions} subtractions=#{pf.subtractions}",
      Verbosity::DEBUG
    )

    # Build initial list by visibility; ACCUMULATE yields []
    funcs = @helper.filter_and_transform_funcs(definitions, pf.type, :impl)

    # Additions: only search definitions — code_block required for impl transform
    pf.additions.each do |name|
      next if funcs.any? { |f| f.name == name }
      func = @helper.find_and_transform_func(
        name:            name,
        primary_funcs:   definitions,
        secondary_funcs: [],
        output_type:     :impl
      )
      funcs << func if func
    end

    # Subtractions: remove named functions from list
    result = @helper.subtract_funcs(funcs: funcs, names: pf.subtractions)
    if !funcs.empty? && result.empty?
      _log_nothing_selected( config, 'test' )
    end

    # Remove any functions explicitly claimed by the mock side
    result = @helper.subtract_funcs(funcs: result, names: config.mocks.additions)

    _log_impl_functions(test, partial, result)

    return result
  end

  # Returns Array<Partials::FunctionDeclaration> for the mockable partial interface.
  #
  # Processes the `mocks` PartialFunctions config against extracted C functions:
  #   PUBLIC     -- initial list is all non-private functions; additions inject named private functions
  #   PRIVATE    -- initial list is all private functions; additions inject named public functions
  #   ACCUMULATE -- initial list is empty; additions fill it entirely
  #   nil        -- returns nil
  # Subtractions remove named functions from the assembled list.
  # Any functions in tests.additions are also removed from the final result.
  # Parameters are expected to be pre-validated (no unknown names, no overlap, etc.).
  # Additions search definitions first, then declarations; only the first match is used.
  #
  # @param test         [String] Test file name (for log messages)
  # @param partial      [String] Partial module name (for log messages)
  # @param definitions  [Array<CFunctionDefinition>] Extracted function definitions
  # @param declarations [Array<CFunctionDeclaration>] Extracted function declarations
  # @param config       [PartializerConfig::Config] Full partial config for the module
  # @return [Array<Partials::FunctionDeclaration>]
  def extract_interface_functions(test:, partial:, definitions:, declarations:, config:)
    pf = config.mocks
    return nil if pf.type.nil?

    @loginator.log(
      "Extracting mockable Partial functions for #{test}::#{partial}: " \
      "type=#{pf.type} additions=#{pf.additions} subtractions=#{pf.subtractions}",
      Verbosity::DEBUG
    )

    candidates = _mock_candidates( test, partial, definitions, declarations )

    # Build initial list by visibility; ACCUMULATE yields []
    funcs = @helper.filter_and_transform_funcs(candidates, pf.type, :interface)

    # Additions: search definitions first, then declarations
    pf.additions.each do |name|
      next if funcs.any? { |f| f.name == name }
      func = @helper.find_and_transform_func(
        name:            name,
        primary_funcs:   definitions,
        secondary_funcs: declarations,
        output_type:     :interface
      )
      funcs << func if func
    end

    # Subtractions: remove named functions from list
    result = @helper.subtract_funcs(funcs: funcs, names: pf.subtractions)
    if !funcs.empty? && result.empty?
      _log_nothing_selected( config, 'mock' )
    end

    # Remove any functions explicitly claimed by the test side
    result = @helper.subtract_funcs(funcs: result, names: config.tests.additions)

    _log_interface_functions(test, partial, result)

    return result
  end

  private

  # Extracts one of a module's files, a header or a source, ready to merge with the other.
  def _extract_file_contents(name, config, c_file, file_type)
    c_module = @c_extractor.from_file( c_file.assembled_filepath )
    @helper.validate_function_names_readable( c_module, config )

    _log_module_contents(name, config.module, file_type, c_module)

    _reconcile( name, config, c_file, file_type, c_module ) if c_file.expansion_filepath
    _locate_contents( c_file, c_module )
    _promote_function_scope_statics( name, config, file_type, c_module )
    Partials.name_defined_types( c_module, config.module )

    return c_module.stamp_origin!( file_type.to_sym )
  end

  # Each item takes from its twin in the file's expanded code what a macro can hide, before
  # visibility filtering reads it. What line location reads stays as written.
  def _reconcile(name, config, c_file, file_type, c_module)
    @partializer_reconciler.reconcile(
      c_module: c_module, expansion_filepath: c_file.expansion_filepath, name: name, module_name: config.module, file_type: file_type
    )
  end

  # A header a file includes may define inline a function the module declares but never
  # defines. Under C99 the declaring file then holds that function's external definition. Each
  # file's raw directives-only copy holds every header it includes, so the inline body is
  # looked for there. A function the module defines is never looked for, since nothing reads
  # its mark. The copy is read as bytes, which is all the scan needs.
  def _mark_inline_elsewhere(config, c_module)
    undefined = _declaration_only( c_module.function_definitions, c_module.function_declarations )

    { header: config.header, source: config.source }.each do |origin, c_file|
      decls = undefined.select { |decl| decl.origin == origin }
      _mark_from_raw_copy( c_file, decls ) unless decls.empty?
    end
  end

  # A file preprocessed in fallback has no raw copy, so nothing is marked from it
  def _mark_from_raw_copy(c_file, decls)
    raw = c_file.raw_directives_only_filepath
    return if raw.nil?

    @helper.mark_inline_elsewhere( decls: decls, text: @file_wrapper.read_binary( raw ) )
  end

  # The declarations of functions with no definition among `definitions`
  def _declaration_only(definitions, declarations)
    defined = Set.new( definitions.map( &:name ) )
    return declarations.reject { |decl| defined.include?( decl.name ) }
  end

  def _locate_contents(c_file, c_module)
    # Align extracted function definitions with line markers in preprocessor output.
    # This perfectly remaps functions found in expanded preprocessor output with 
    # original source location.
    # This routine depends on original, unaltered function definitions.
    @helper.associate_function_line_numbers(
      funcs: c_module.function_definitions, filepath: c_file.filepath, raw_filepath: c_file.raw_directives_only_filepath
    )
  end

  # 1. Find any function-scope static variable declarations.
  # 2. Replace them in function definitions with no-ops (for proper coverage reporting).
  # 3. Promote the function-scoped variables to be module-level variables.
  def _promote_function_scope_statics(name, config, file_type, c_module)
    @helper.promote_function_scope_statics( c_module, name: name, module_name: config.module, file_type: file_type )
  end

  # A mock interface only ever needs a signature, never a body, so a declaration-only
  # function (no body found anywhere in this module's merged content) is just as valid a
  # candidate as one with a definition -- unlike extract_implementation_functions, which
  # needs real code to inject and so stays definitions-only. A function named in both
  # (declared in the header, defined in the paired source) is only counted once.
  #
  # An inline function the module only declares has its body in a header it includes. A mock
  # can never replace that body, so mocking it would only define the function twice. It stays
  # out, and the implementation source carries its prototype when the module is also tested.
  def _mock_candidates(test, partial, definitions, declarations)
    declaration_only = _declaration_only( definitions, declarations )
    foreign_inline   = Set.new( declaration_only.select { |d| Partials.foreign_inline?( d ) }.map( &:name ) )

    _log_not_mockable( test, partial, foreign_inline )
    return definitions + declaration_only.reject { |d| foreign_inline.include?( d.name ) }
  end

  def _log_not_mockable(test, partial, names)
    return if names.empty?

    @loginator.log_list(
      names.map { |n| "`#{n}`" },
      "Not mockable for Partial #{test}::#{partial} (inline, body outside module):",
      Verbosity::DEBUG
    )
  end

  # Variables the module declares `extern` whose struct or union type is never completed,
  # directly or through a typedef the module makes. No definition of one compiles, weak or not.
  # The module's own files are searched for the completing definition, and so are their raw
  # directives-only copies where those exist, since a copy holds every header its file includes.
  def _incomplete_variables(c_module, config)
    candidates = _extern_aggregates( c_module )
    return Set.new if candidates.empty?

    texts = _translation_unit_texts( config )
    return Set.new( candidates.filter_map { |var, tag| var.name unless _completed?( tag, texts ) } )
  end

  # Each extern variable whose type names a struct or union by value, paired with its tag. A
  # declarator in parentheses makes a pointer, which holds no struct by value.
  def _extern_aggregates(c_module)
    tags  = _aggregate_tags( c_module )
    plain = c_module.variable_declarations.select { |v| v.extern? and v.declarator.nil? }
    return plain.filter_map { |v| [v, tags[Partials.named_type( v )]] if tags.key?( Partials.named_type( v ) ) }
  end

  # Each type a variable may name by value that is a struct or union tag, keyed to its tag. A
  # pointer to an incomplete type is complete itself, so only `struct x` and typedef names count.
  def _aggregate_tags(c_module)
    tags = {}
    c_module.variable_declarations.each do |v|
      tag = Partials.named_type( v )[/\A(?:struct|union)\s+([\w$]+)\z/, 1]
      tags[Partials.named_type( v )] = tag if tag
    end
    c_module.type_definitions.each do |typedef|
      tags[typedef.type_name] = typedef.tag if typedef.tag and typedef.type_name and typedef.text.match?( AGGREGATE_TYPEDEF )
    end

    return tags
  end

  # Each of the module's files and its raw copy where one exists, read as bytes, which is all
  # the search needs.
  # Transcoding a raw copy would cost far more than reading it.
  def _translation_unit_texts(config)
    files = [config.header, config.source].select( &:filepath )
    paths = files.map( &:filepath ) + files.filter_map( &:raw_directives_only_filepath )
    return paths.map { |path| @file_wrapper.read_binary( path ) }
  end

  def _completed?(tag, texts)
    return texts.any? { |text| text.match?( /(?<![\w$])(?:struct|union)\s+#{Regexp.escape( tag )}\s*\{/ ) }
  end

  # A carried prototype is written behind a #line naming its own file and line. Each is found in
  # its original file's own text, where no included header's lines can be mistaken for it. Only
  # carried prototypes are located, since each costs a search of the file.
  def _locate_carried(plan, filepaths)
    plan.prototypes.map( &:item ).group_by( &:origin ).each do |origin, decls|
      filepath = filepaths[origin]
      next if filepath.nil?

      @helper.associate_declaration_line_numbers(
        decls: decls, filepath: filepath, text: @file_wrapper.read( filepath ).clean_encoding
      )
    end
  end

  def _log_plan(test, config, plan)
    _log_carried( test, config.module, plan )
    plan.skipped.each { |skipped| _log_not_carried( config, skipped ) }

    unguarded = plan.skipped.select { |skipped| skipped.kind == :unguarded_helper }.map( &:item )
    _log_unguarded_helpers( config, unguarded ) unless unguarded.empty?
  end

  # Lists what a Partial carries and why, so a user can trace what its implementation holds
  def _log_carried(test, partial, plan)
    entries  = plan.prototypes.map { |carried| "`#{carried.item.signature.strip}` (#{carried.reason})" }
    entries += plan.helpers.map { |name, carried| "`#{name}()` (#{carried.reason})" }
    return if entries.empty?

    @loginator.log_list( entries, "Carried into Partial #{test}::#{partial} implementation:", Verbosity::DEBUG )
  end

  # A skipped name is one a selected function may need, so each gets a notice saying why
  def _log_not_carried(config, skipped)
    template = NOT_CARRIED_NOTICES[skipped.kind]
    _log_partials_notice( template, config, name: skipped.item ) if template
  end

  def _log_nothing_selected(config, use)
    _log_partials_notice( NOTHING_SELECTED_NOTICE, config, use: use )
  end

  # A header without an include guard can't be stood in for, so its helpers stay behind. The
  # notice follows the linker failure guidance: what happened, why, then numbered options.
  def _log_unguarded_helpers(config, names)
    many   = names.size > 1
    header = config.header.filepath
    values = {
      header: header, first: names.first, helpers: names.map { |n| "`#{n}()`" }.join( ', ' ),
      noun: many ? 'helpers' : 'helper', these: many ? 'these helpers' : 'this helper'
    }

    _log_partials_notice( UNGUARDED_HELPERS_NOTICE, config, **values, **_guard_values( header ) )
  end

  # Logs a notice that a test may not build with its Partial of a module, naming both
  def _log_partials_notice(template, config, **values)
    notice = _partials_notice( template, test: _test_subject( config.test_filepath ), module: config.module, **values )
    @loginator.log( notice, Verbosity::COMPLAIN, LogLabels::NOTICE )
  end

  # Fills a notice template from its values and lays it out as guidance
  def _partials_notice(template, **values)
    filled = template.transform_values do |text|
      text.is_a?( Array ) ? text.map { |item| format( item, **values ) } : format( text, **values )
    end

    return Reportinator.generate_guidance( **filled, closing: PARTIALS_CONVENTIONS_NOTICE_CLOSING )
  end

  # Why a header can't be stood in for, and what fixes that. It has no include guard, or
  # `#pragma once` guards it, which no generated file can define the way it defines a guard.
  def _guard_values(header)
    return { unguarded: "'#{header}' has no include guard.", fix: "Give '#{header}' an include guard" } unless _pragma_once?( header )

    return {
      unguarded: "'#{header}' uses `#pragma once`, which is not an include guard.",
      fix:       "Replace `#pragma once` in '#{header}' with an include guard"
    }
  end

  # Lists what a mock-only Partial keeps, and explains what an unguarded header's mock leaves behind
  def _log_extras(test, config, extras)
    entries = extras.items.map { |item| _extras_entry( item ) }
    @loginator.log_list( entries, "Kept in the mock of Partial #{test}::#{config.module}:", Verbosity::DEBUG ) unless entries.empty?
    return if extras.withheld.empty?

    many   = extras.withheld.size > 1
    header = config.header.filepath
    values = {
      header: header, items: _withheld_phrase( extras.withheld ),
      these: many ? 'these' : 'it', them: many ? 'them' : 'it'
    }

    _log_partials_notice( UNGUARDED_EXTRAS_NOTICE, config, **values, **_guard_values( header ) )
  end

  # The header is read again only when something stays behind, to say what guards it
  def _pragma_once?(header)
    return @preprocessinator_reconstructor.pragma_once?( @file_wrapper.read( header ).clean_encoding )
  end

  def _extras_entry(item)
    case item
    when CExtractorTypes::CFunctionDefinition  then return "`#{item.name}()` (helper)"
    when CExtractorTypes::CFunctionDeclaration then return "`#{item.name}()` (prototype)"
    end

    return "`#{item.name}` (#{item.extern? ? 'extern declaration' : 'static variable'})"
  end

  # As in "helper `twice()` and variables `a`, `b`", or "helper `twice()`, variable `a` and prototype `get()`"
  def _withheld_phrase(items)
    phrases = EXTRAS_NOUNS.filter_map do |kind, noun|
      named = items.select { |item| item.is_a?( kind ) }
      _named( noun, named.map { |item| kind == CExtractorTypes::CVariableDeclaration ? "`#{item.name}`" : "`#{item.name}()`" } ) unless named.empty?
    end

    return phrases.size > 1 ? "#{phrases[0..-2].join( ', ' )} and #{phrases.last}" : phrases.join
  end

  # What an extras item is called in a notice
  EXTRAS_NOUNS = {
    CExtractorTypes::CFunctionDefinition  => 'helper',
    CExtractorTypes::CVariableDeclaration => 'variable',
    CExtractorTypes::CFunctionDeclaration => 'prototype'
  }.freeze unless const_defined?(:EXTRAS_NOUNS, false)

  # What a module's mock would keep in extras that the code of other Partials including its header uses
  def _extras_others_use(c_module, interface, header_guarded, config, partials)
    extras = @helper.plan_interface_extras(
      c_module: c_module, interface: interface, fallback: config.fallback?, header_guarded: header_guarded
    )
    return [] if extras.items.empty?

    used = _names_used_by_includers( config.module, partials )
    return extras.items.select { |item| used.include?( item.name ) }
  end

  # The names the code of every other Partial including the module's header uses, from each
  # file's full expansion, which shows a use through a macro, or else the file stages 6 and 7
  # assembled for it
  def _names_used_by_includers(_module, partials)
    paths = _includers( _module, partials ).flat_map { |config| _module_files( config ) }.filter_map do |file|
      file.expansion_filepath || file.assembled_filepath
    end

    return paths.each_with_object( Set.new ) { |path, used| used.merge( @helper.names_in( @file_wrapper.read( path ).clean_encoding ) ) }
  end

  # Every other Partial whose files include the module's header
  def _includers(_module, partials)
    return partials.reject { |other, _| other == _module }.values.select do |config|
      _module_files( config ).flat_map { |file| Array( file.includes ) }.any? { |include| _names_module?( include, _module, partials ) }
    end
  end

  def _module_files(config)
    return [config.source, config.header].compact
  end

  def _named(noun, names)
    return "#{noun}#{'s' if names.size > 1} #{names.join( ', ' )}"
  end

  # Log all user-defined (non-function) C content extracted from a module's source/header at OBNOXIOUS level.
  # Covers the four categories that are injected into generated Partial files:
  # variable declarations, type definitions, macro definitions, and aggregate definitions
  # (structs, unions, enums not wrapped in a typedef).
  def _log_module_contents(name, module_name, source, contents)
    _vars = contents.variable_declarations.map { |v| "`#{v.text}`" }
    @loginator.log_list(
      _vars,
      "Variable declarations for Partial #{name}::#{module_name} from #{source}:",
      Verbosity::OBNOXIOUS
    )

    _types = contents.type_definitions.map { |t| "`#{t.text}`" }
    @loginator.log_list(
      _types,
      "Type definitions for Partial #{name}::#{module_name} from #{source}:",
      Verbosity::OBNOXIOUS
    )

    _macros = contents.macro_definitions.map { |m| "`#{m.text}`" }
    @loginator.log_list(
      _macros,
      "Macro definitions for Partial #{name}::#{module_name} from #{source}:",
      Verbosity::OBNOXIOUS
    )

    _aggregates = contents.aggregate_definitions.map { |a| "`#{a.text}`" }
    @loginator.log_list(
      _aggregates,
      "Aggregate definitions (structs/unions/enums) for Partial #{name}::#{module_name} from #{source}:",
      Verbosity::OBNOXIOUS
    )
  end

  # Log testable (implementation) functions at OBNOXIOUS level.
  def _log_impl_functions(test, partial, funcs)
    _funcs = funcs.nil? ? [] : funcs.map { |f| "`#{f.signature}`" }
    @loginator.log_list(
      _funcs,
      "Testable functions for Partial #{test}::#{partial}:",
      Verbosity::OBNOXIOUS
    )
  end

  # Log mockable (interface) functions at OBNOXIOUS level.
  def _log_interface_functions(test, partial, funcs)
    _funcs = funcs.nil? ? [] : funcs.map { |f| "`#{f.signature}`" }
    @loginator.log_list(
      _funcs,
      "Mockable functions for Partial #{test}::#{partial}:",
      Verbosity::OBNOXIOUS
    )
  end

  # The text of each module file preprocessed in fallback, keyed by filepath. Fallback's limits
  # belong to the file that fell back, so a file preprocessed accurately isn't checked. A
  # declaration-only Partial has no paired source, which leaves that filepath legitimately nil.
  def _module_file_texts(config)
    [config.header, config.source].filter_map do |file_info|
      next if file_info.nil? || file_info.filepath.nil? || !file_info.fallback

      [file_info.filepath, @file_wrapper.read( file_info.filepath ).clean_encoding]
    end.to_h
  end

  # A generated header's includes in the order the source compiles them: the source's includes
  # ahead of the module's header, the header's own, then the source's after it. The last make
  # up the following group (see Partials::IncludeGroups).
  #
  # A source that never includes its own header, or a header-only module's absent source, is
  # read as including it last. OWN_HEADER_PLACE holds that place, so whatever replaces the
  # module's header lands there, in the leading group, ahead of the declarations. The following
  # group is then empty.
  #
  # The whole list is remapped at once, so deduplication, redirects, and sorting see every
  # include. An include in both groups keeps its earlier place. A marker holds the boundary.
  #
  # `close` ends the groups with each other mocked module's interface header not yet among them.
  def _remap_include_groups(name:, source:, header:, close: false, **remap)
    leading, following = _split_at_own_header( name, source, remap[:partials] )
    remapped = _remap_includes( name: name, includes: leading + header + [INCLUDE_BOUNDARY] + following, **remap )

    groups = Partials::IncludeGroups.split( remapped, INCLUDE_BOUNDARY )
    groups.closing = _closing_includes( name, remap[:partials], remapped ) if close
    return groups
  end

  # A source's includes up to the module's own header, and those after it. A source that never
  # includes that header is taken to include it last.
  def _split_at_own_header(name, source, partials)
    index = _own_header_index( name, source, partials )
    return source + [OWN_HEADER_PLACE], [] if index.nil?

    return source[0..index], source[(index + 1)..]
  end

  # The interface header of each other mocked module that `includes` doesn't name already
  def _closing_includes(name, partials, includes)
    return _interface_headers( _mocked_others( name, partials ) ) - includes
  end

  # How a generated header's form treats the test's other Partial modules (see _remap_includes).
  # `first` is the first form's way. Only a second form closes its groups.
  def _form_options(first, second_form, own_header, close: false)
    return { others: second_form ? :mock_or_real : first, own_header: own_header, close: ( second_form and close ) }
  end

  # Where the source includes the module's own header, or nil when it never does
  def _own_header_index(name, source, partials)
    return source.index { |include| _names_module?( include, name, partials ) }
  end

  # One body behind all four public remaps. Each differs only in what replaces this module's
  # own header, what becomes of other partialized modules, and the noun it logs under -- the
  # splice, the sanitize, and the logging are identical in every case.
  #
  # `others` selects the treatment of every OTHER partialized module in the same test file:
  #   :drop         -- remove its include outright, with no substitute
  #   :mock_or_keep -- redirect to its interface header when mocked, else leave its real header
  #   :mock_or_drop -- redirect to its interface header when mocked, else drop it
  #   :mock_or_real -- as :mock_or_keep for a generated header, with every mocked module's
  #                    interface header ahead of the first real header kept, `own_header` included
  def _remap_includes(name:, includes:, partials:, replacement:, others:, noun:, own_header: nil, test: nil)
    # A nil replacement strips this module's own header and substitutes nothing.
    _includes = splice_in_replacement( includes: includes.clone(), name: name, replacement: replacement, partials: partials )
    _includes = _hold_own_place( _includes, includes, name, partials, own_header )

    _includes =
      case others
      when :drop
        remove_matching_includes( includes: _includes, modules: (partials.keys - [name]), partials: partials )
      when :mock_or_keep, :mock_or_drop, :mock_or_real
        # A generated header skips this module: the interface header includes the types header,
        # so carrying the interface back in would fold that file's declarations into this one.
        # The generated source needs the opposite -- a module tested and mocked in one test file
        # keeps its public bodies in the implementation and the private declarations they call in
        # the interface, so it needs both.
        #
        # The types header's first form also drops an unmocked partialized dependency rather than
        # keeping its real header, which would reintroduce content that module's own Partial
        # replaced.
        _redirect_mocked_partials(
          includes: _includes,
          original: includes,
          name: name,
          partials: partials,
          drop_unmocked: ( others == :mock_or_drop ),
          skip_self: ( others != :mock_or_keep ),
          replacement: replacement
        )
      else
        PartializerRuntime.raise_on_option( others )
      end

    _settle_real_headers( _includes, name, partials, own_header ) if others == :mock_or_real

    # Remove any duplicates, and fallback's unresolved text beside the header it names
    Includes.sanitize!(_includes)
    Includes.drop_shadowed!(_includes)

    @loginator.log_list(
      _includes.reject { |include| include.equal?( INCLUDE_BOUNDARY ) },
      "#{noun} #{test}::#{name}:",
      Verbosity::OBNOXIOUS
    ) if test

    return _includes
  end

  # Puts the generated interface header of each mocked partialized module the original list
  # named where that module's real header was, then removes any other copies of the real
  # headers. `skip_self` decides whether the module being generated counts as one of them,
  # which it does everywhere except the types header -- see the call site.
  #
  # Mutates `includes`, which always arrives fresh from splice_in_replacement.
  #
  # Any real (non-nil) mock mode counts. PUBLIC/PRIVATE alone once covered every mode that
  # existed, but DEDUCT (MOCK_PARTIAL_ALL_MODULE) and ACCUMULATE (MOCK_PARTIAL_MODULE) were
  # added later without updating the check, so a module mocked via either was silently never
  # redirected: its real header, and any static inline or static function bodies in it, stayed
  # #include'd verbatim and compiled straight past the mock.
  def _redirect_mocked_partials(includes:, original:, name:, partials:, drop_unmocked:, skip_self:, replacement:)
    retired = []

    partials.each do |_module, config|
      next if skip_self && _module == name
      next unless _named_in?( original, _module, name, partials )

      if config.mocks.type.nil?
        retired << _module if drop_unmocked
      else
        _place_interface_header( includes, _module, (_module == name) ? replacement : nil, partials )
        retired << _module
      end
    end

    remove_matching_includes( includes: includes, modules: retired, partials: partials )
  end

  # Marks the place of a module's own real header while other modules' headers come and go
  # around it. That place is where the `original` list names it, or last.
  def _hold_own_place(includes, original, name, partials, own_header)
    return includes if own_header.nil?

    index = original.index { |include| _own_header?( include, name, partials ) }
    return includes.insert( index || includes.size, OWN_HEADER_PLACE )
  end

  # Gives `own_header` its place, then leads with the interface headers it must follow.
  # Mutates `includes`.
  def _settle_real_headers(includes, name, partials, own_header)
    includes[includes.index { |include| include.equal?( OWN_HEADER_PLACE ) }] = own_header if own_header
    _lead_with_interfaces( includes, name, partials, own_header )
  end

  # Puts every mocked module's interface header ahead of the first real header kept, whether
  # another partialized module's or `own_header`. That header may lead to a mocked module's
  # real one, whose inline functions would then answer in place of the mock. An interface
  # header that comes first claims the real header's guard.
  #
  # A mocked module whose own files include a partialized module keeps its place, since its
  # interface needs what that module declares. Mutates `includes`. The caller removes the
  # duplicates this leaves.
  def _lead_with_interfaces(includes, name, partials, own_header)
    mocked = _mocked_others( name, partials )
    kept   = partials.keys - mocked - [name]
    index  = includes.index { |include| include.equal?( own_header ) or kept.any? { |_module| _names_module?( include, _module, partials ) } }
    return if index.nil?

    leading = mocked.reject { |_module| _includes_partial?( _module, partials ) }
    includes.insert( index, *_interface_headers( leading ) )
  end

  # The partialized modules the test mocks, other than the one being generated
  def _mocked_others(name, partials)
    return partials.reject { |_module, config| _module == name or config.mocks.type.nil? }.keys
  end

  def _interface_headers(modules)
    return modules.map { |_module| UserInclude.new( @file_path_utils.form_partial_interface_header_filename( _module ) ) }
  end

  # Whether a partialized module's own files include another partialized module's header
  def _includes_partial?(_module, partials)
    includes = _module_files( partials[_module] ).flat_map { |file| Array( file.includes ) }
    return (partials.keys - [_module]).any? { |other| includes.any? { |include| _names_module?( include, other, partials ) } }
  end

  # Whether a list names a partialized module. The module being generated is named by the
  # place a source that never includes its own header holds for it, too.
  def _named_in?(includes, _module, name, partials)
    return includes.any? { |include| (_module == name) ? _own_header?( include, name, partials ) : _names_module?( include, _module, partials ) }
  end

  # An interface header declares what its module's real header declared, which the includes
  # after it may rely on. So it takes that header's place. The module being generated has
  # already had its header replaced, so its interface header follows the replacement. With
  # neither in the list, it goes last.
  def _place_interface_header(includes, _module, replacement, partials)
    interface = UserInclude.new( @file_path_utils.form_partial_interface_header_filename(_module) )

    index = includes.index { |include| _names_module?( include, _module, partials ) }
    return includes[index] = interface if index

    index = replacement && includes.index { |include| include.filename == File.basename( replacement ) }
    return includes.insert( index + 1, interface ) if index

    includes << interface
  end

  # Swaps `name`'s own header include for `replacement` at that same list position,
  # instead of stripping it out and appending the replacement at the very end.
  #
  # Both call sites' generated replacements (the shared types header; the generated
  # implementation header, which itself carries the types header) spoof the real
  # header's own include guard (a top-of-file `#define <ORIGINAL_GUARD>`) so that if the
  # real header is *also* reached a second way -- e.g. a transitively-included,
  # differently-named header that itself does a genuine `#include` of this module's
  # real header -- the real header's guard is already
  # tripped and its content (a second, conflicting copy of the same typedefs/structs)
  # never gets processed. That only works if the spoofing macro is defined *before*
  # such a transitive re-inclusion is reached, not after. Appending at the very end put
  # it after any such re-inclusion instead of before it. Keeping the replacement at the
  # original header's own list position preserves everything the generated content
  # depends on that came before it in the source's own working include order (e.g. a
  # shared Types.h), while still landing ahead of anything transitively re-reaching the
  # real header afterward.
  def splice_in_replacement(includes:, name:, replacement:, partials: {})
    spliced = includes.dup
    index   = spliced.index { |include| _own_header?( include, name, partials ) }

    # Every remap holds a place for the module's own header (see OWN_HEADER_PLACE). A list
    # without one has no position to preserve, so the replacement goes last.
    if replacement
      index ? (spliced[index] = UserInclude.new( replacement )) : (spliced << UserInclude.new( replacement ))
    end

    # A duplicate/case-variant entry beyond the first match (e.g. both 'module.h' and
    # 'MODULE.H' present) has no meaningful position of its own to preserve -- drop it too.
    return spliced.reject { |include| _own_header?( include, name, partials ) }
  end

  # The module's own header, or the place a source that never includes it holds for it
  def _own_header?(include, name, partials)
    return (include.equal?( OWN_HEADER_PLACE ) or _names_module?( include, name, partials ))
  end

  # Remove includes that name any of the given modules (see _names_module?)
  # Returns a new array with matching includes removed
  def remove_matching_includes(includes:, modules:, partials: {})
    return includes.reject do |include|
      modules.any? { |_module| _names_module?( include, _module, partials ) }
    end
  end

  # Whether `include` names partialized module `_module`: its filename, less extension and in
  # any case, is the module's basename.
  #
  # A module named without a directory is named by its basename alone, as its own #include
  # spells it, short of a header a same-named module named by directory claims. Naming a
  # module by directory says its basename isn't enough, since another header, partialized or
  # not, may share it, so that module's header path decides (see _same_header_path?). One
  # whose header path is unknown is named by basename alone.
  def _names_module?(include, _module, partials)
    return false unless include.filename.ext().downcase() == module_basename( _module )
    return !_claimed_by_directory?( include, _module, partials ) if File.dirname( _module ) == '.'

    header = partials.dig( _module )&.header&.filepath
    return true if header.nil? or _unanchored?( include )

    return _same_header_path?( include.filepath, header )
  end

  # Fallback anchors a `..` #include to its file's own directory. One naming no file there was
  # found elsewhere through a search path, so its path says nothing and its filename decides.
  def _unanchored?(include)
    return (include.directory_relative? and !@file_wrapper.exist?( include.filepath ))
  end

  # Whether a module sharing `_module`'s basename, named by directory, claims `include` by its header's path
  def _claimed_by_directory?(include, _module, partials)
    headers = partials.filter_map do |other, config|
      config&.header&.filepath if File.dirname( other ) != '.' and module_basename( other ) == module_basename( _module )
    end

    return headers.any? { |header| _same_header_path?( include.filepath, header ) }
  end

  # Whether an include's path ends the way a header's path does, in any case, as a
  # case-insensitive filesystem reaches the header by either. A bare #include, as fallback
  # preprocessing leaves one, ends any such path. An absolute path and a relative one, such as
  # `../shared/x.h` from a project's paths, are compared as the absolute paths they name.
  def _same_header_path?(include_path, header_path)
    return true if PathMatcher.correspond?( include_path.downcase(), header_path.downcase() )
    return false unless PathMatcher.absolute?( include_path ) or PathMatcher.absolute?( header_path )

    return ProjectPaths.absolute( include_path ).downcase() == ProjectPaths.absolute( header_path ).downcase()
  end

  # A module name reduced to what an #include actually carries. An #include names a
  # file, not a module, so a module named by directory still has to be recognized by
  # the basename its own header include spells out.
  def module_basename(_module)
    File.basename( _module ).ext().downcase()
  end

end