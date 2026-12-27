# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'ceedling/exceptions'
require 'ceedling/array_patches' # Redundant `require` to ensure patching in test cases
require 'ceedling/partials/partials'
require 'ceedling/c_extractor/c_extractor_declarations'
require 'ceedling/c_extractor/c_extractor_functions'
require 'ceedling/c_extractor/c_extractor_constants'
require 'strscan'
require 'ceedling/constants'
require 'ceedling/parsing_parcels'
require 'ceedling/preprocess/c_preprocessor_conditionals'
require 'ceedling/diagnostics/step_outcome'
require 'ceedling/reportinator'

class PartializerHelper

  # Content Partials relocates out of a module, so a conditional deciding whether it exists has
  # to be decided rather than assumed.
  #
  # Deliberately narrow: a leading type-definition keyword, which is how a file-scope type
  # definition opens. A type written directly on a variable (`static struct { int a; } slot;`)
  # is relocated too, but behind a storage class this pattern does not reach. Widening it far
  # enough to catch that would also match an ordinary local declaration inside a function body,
  # turning a resolvable module into a refused one -- and telling the two apart needs brace
  # tracking this check does not do. Under-reaching leaves a shape unrefused; over-reaching
  # breaks a working build.
  RELOCATED_CONTENT = /^\s*(?:typedef|struct|union|enum)\b/ unless const_defined?(:RELOCATED_CONTENT, false)

  # Any #include, however its target is spelled. Paired with the two PATTERNS filename forms, it
  # isolates the computed case: a directive whose target matches neither a quoted nor an angled
  # filename is naming a macro. PreprocessinatorIncludesHandler draws the same distinction for
  # the same reason, against its own copy of this pattern.
  ANY_INCLUDE_DIRECTIVE = /^\s*#\s*include\s+\S/ unless const_defined?(:ANY_INCLUDE_DIRECTIVE, false)

  # Code uses a function wherever it names one. A call counts, and so do an address taken, a
  # callback passed by name and an entry in a table of handlers.
  C_IDENTIFIER = /(?<![\w$])[A-Za-z_$][\w$]*/ unless const_defined?(:C_IDENTIFIER, false)

  # A struct or union member, or a struct, union or enum tag, which only shares a name with any function
  C_MEMBER_ACCESS = /(?:\.|->)\s*[A-Za-z_$][\w$]*/ unless const_defined?(:C_MEMBER_ACCESS, false)
  C_TAG           = /(?<![\w$])(?:struct|union|enum)\s+[A-Za-z_$][\w$]*/ unless const_defined?(:C_TAG, false)

  # A local variable declared at the start of a statement. Any qualifiers come first, then a
  # type name, any pointer stars, and the variable's name ahead of `=`, `;`, `,` or `[`. A
  # keyword that starts a statement is no type, so `return x;` declares nothing.
  C_LOCAL_DECLARATION = /(?:\A|[;{}(])\s*(?:(?:const|volatile|static|register|auto|signed|unsigned|struct|union|enum|long|short)\s+)*([A-Za-z_$][\w$]*)(?:\s*\*[\s*]*|\s+)(?:const\s+)?([A-Za-z_$][\w$]*)\s*(?=[=;,\[])/ unless const_defined?(:C_LOCAL_DECLARATION, false)
  C_STATEMENT_KEYWORDS = %w[return goto case default else do sizeof typedef break continue].freeze unless const_defined?(:C_STATEMENT_KEYWORDS, false)

  # A preprocessor directive line, matched from the line's start past any leading whitespace
  DIRECTIVE_START = /[\t\v\f\r ]*#/ unless const_defined?(:DIRECTIVE_START, false)

  # What one walk of a run has seen so far. Words on a directive line never set a specifier.
  DefinitionWalk = Struct.new( :directive, :inline, :static, keyword_init: true ) unless const_defined?(:DefinitionWalk, false)
  OPEN_BRACE      = '{'.ord unless const_defined?(:OPEN_BRACE, false)

  # The names a carry plan decides by, grouped once per module
  CarryFacts = Struct.new( :selected, :defined, :declared, :helpers, keyword_init: true ) unless const_defined?(:CarryFacts, false)

  # How to name a definition the extractor read no function name from
  UNREADABLE_NAME_OPTIONS = [
    'If it returns or takes a function pointer, give that type a name with a typedef and use the name in this declaration.',
    'If a macro generates the declaration, declare the function directly.'
  ].freeze unless const_defined?(:UNREADABLE_NAME_OPTIONS, false)

  # What the helper scan shares while it walks. That is the plan it fills and the facts that gate it.
  CarryScan = Struct.new( :plan, :declared, :fallback, :header_guarded, keyword_init: true ) unless const_defined?(:CarryScan, false)

  include Partials

  constructor(
    :partializer_utils,
    :c_extractor_declarations,
    :parsing_parcels,
    :loginator
  )

  def setup()
    # Aliases
    @utils = @partializer_utils
    @declaration_extractor = @c_extractor_declarations
  end

  # 1. Filter functions by visibility (:private | :public | :deduct) or seed an empty list (:accumulate)
  # 2. Transform functions to appropriate container (:impl | :interface) → `FunctionDefinition[]` or `FunctionDeclaration[]`
  def filter_and_transform_funcs(funcs, visibility, output_type)
    # DEDUCT starts with all functions regardless of visibility; subtractions are applied later by the caller
    if visibility == DEDUCT
      return funcs.filter_map { |func| @utils.transform_function(func, func.signature_stripped, output_type) }
    end

    # ACCUMULATE starts with an empty list; the caller then injects explicitly named additions
    return [] unless [PRIVATE, PUBLIC].include?(visibility)

    # PUBLIC or PRIVATE: filter to matching visibility, then transform
    funcs.filter_map do |func|
      next unless @utils.matches_visibility?(func.decorators, visibility)

      @utils.transform_function(func, func.signature_stripped, output_type)
    end
  end

  # Find a function by name, searching primary_funcs first then secondary_funcs.
  # Returns the first match transformed for the given output_type, or nil if not found.
  # For :impl output_type, pass secondary_funcs: [] — declarations have no code_block.
  def find_and_transform_func(name:, primary_funcs:, secondary_funcs:, output_type:)
    func = primary_funcs.find { |f| f.name == name }
    return @utils.transform_function(func, func.signature_stripped, output_type) if func

    func = secondary_funcs.find { |f| f.name == name }
    return @utils.transform_function(func, func.signature_stripped, output_type) if func

    nil
  end

  # Return funcs with any function whose name is in names removed.
  def subtract_funcs(funcs:, names:)
    return funcs if names.empty?
    name_set = Set.new(names)
    funcs.reject { |f| name_set.include?(f.name) }
  end

  # Associate each FunctionDefinition with its line number in the original source file.
  #
  # C source files are run through the GCC preprocessor before extraction. The
  # resulting fully expanded output file retains GCC line markers of the form:
  #   # <linenum> "<filename>" [flags]
  # These markers preserve the correspondence between preprocessed text and the
  # original source lines, even after macro expansion has altered the content.
  #
  # For each function in funcs, this method searches the preprocessor expansion
  # for an exact match of the function's `code_block`` text. When a match is
  # found, the GCC line marker immediately preceding the match is used to
  # calculate the 1-indexed source line number. This line number is then written 
  # back into the `FunctionDefinition` struct alongside the originating filepath.
  #
  # An entry whose `code_block` the preprocessor output lacks is searched for in
  # the original source. One found in neither gets a nil `line_num`.
  # 
  # `source_filepath` is always updated.
  #
  # @param funcs [Array<FunctionDefinition>] Function definitions whose source 
  # locations are to be resolved. Matched entries are mutated in place.
  # @param filepath [String] Path to the original C source file that was 
  # preprocessed, written into each matched FunctionDefinition as source_filepath.
  # @param raw_filepath [String, nil] The file's raw directives-only output. Without one, as
  # in fallback, the original source is searched instead.
  def associate_function_line_numbers(funcs:, filepath:, raw_filepath:)
    @utils.stamp_source_filepaths( funcs, filepath )

    # Every function is located with one read of each file searched
    code_blocks = funcs.map( &:code_block )
    if raw_filepath.nil?
      msg = "Using fallback C function location search for #{filepath}"
      @loginator.log( msg, Verbosity::OBNOXIOUS, LogLabels::WARNING )

      lines = @utils.locate_functions_in_source( code_blocks: code_blocks, filepath: filepath )
    else
      # Searches the original source for any function the preprocessed copy lacks
      lines = @utils.locate_functions_via_preprocessed(
        code_blocks: code_blocks, filepath: filepath, preprocessed_filepath: raw_filepath
      )
    end
    funcs.zip( lines ) { |func, line_num| func.line_num = line_num }

    funcs.each do |func|
      if func.line_num.nil?
        msg = "Could not locate function #{func.name}() in #{filepath} ➡️ Any test coverage reporting will be incomplete."
        @loginator.log( msg, Verbosity::COMPLAIN )
      end
    end

    header = "Found functions at line numbers in #{filepath}:"
    @loginator.log_list( @utils.format_line_number_list( funcs ), header, Verbosity::DEBUG )
  end

  # Record where each declaration sits in its original file.
  #
  # A carried prototype is written behind a #line naming this file and line, so a diagnostic
  # points at the user's own declaration. Callers pass the file's text, read once per file. Its
  # comments are blanked once for every declaration. A declaration that can't be found keeps no
  # line and is written without a #line.
  #
  # @param decls    [Array<CFunctionDeclaration>] Declarations extracted from one file, updated in place
  # @param filepath [String] Path of the original header or source file
  # @param text     [String] That file's full text
  def associate_declaration_line_numbers(decls:, filepath:, text:)
    lines = @utils.locate_declarations_in_text( signatures: decls.map( &:signature ), text: text )

    decls.zip( lines ) do |decl, line_num|
      decl.source_filepath = filepath
      decl.line_num        = line_num
    end
  end

  # Promotes each function's statics to module scope, where the generated files can reach them
  # (see extract_function_scope_static_vars). Each function's promoted items join the module
  # just ahead of the function, a type a statement defines ahead of that statement's variables.
  def promote_function_scope_statics(c_module, name:, module_name:, file_type:)
    c_module.function_definitions.each do |func|
      vars = extract_function_scope_static_vars( [func], name: name, module_name: module_name, file_type: file_type )
      _add_promoted( c_module, func, vars ) unless vars.empty?
    end
  end

  def _add_promoted(c_module, func, vars)
    c_module.insert_before!( func, _with_defined_types( vars ) )
  end

  # Lifts function-scoped static variables out of function bodies, to be promoted to module
  # scope.
  #
  # C functions may contain local `static` variable declarations. These variables have
  # file-level storage duration but function-level scope. When generating partials, they
  # must be lifted out of function bodies and treated as module-level variables so that
  # linker and coverage tooling see them correctly.
  #
  # For each function in `funcs`, this method:
  #   1. Reads the declarations that open the function's body, keeping each statement whose
  #      variables bear a private keyword (any of `CExtractorConstants::PRIVATE_KEYWORDS`,
  #      e.g. `static`). Reading stops at the first statement that declares nothing.
  #   2. Puts one no-op per variable where each statement stood, followed by a comment holding
  #      the statement, so the function keeps its line count for coverage. Each statement is
  #      found by position, so its text needs no search.
  #   3. Renames each promoted variable to `partial_<function>_<variable>` everywhere else in
  #      the function, so promoted variables of different functions can't collide.
  #   4. Names a type a statement defines (see Partials.type_name). A tagged one takes that
  #      name as its tag too, since a tag local to the function may collide at module scope.
  #
  # @param funcs       [Array<CFunctionDefinition>] Function definitions to scan. Each matched
  #   function's `code_block` and `body` fields are mutated in place.
  # @param name        [String] Test name, used in log messages.
  # @param module_name [String] Module name, which names a promoted type and appears in log messages.
  # @param file_type   [String] "source" or "header", used in log messages.
  #
  # @return [Array<CVariableDeclaration>] All function-scoped static variable declarations
  #   found across all supplied functions, suitable for emission at module scope. A variable's
  #   `defined_type` holds a type its statement defines.
  def extract_function_scope_static_vars(funcs, name:, module_name:, file_type:)
    return funcs.flat_map do |func|
      statements = _static_statements( func )
      next [] if statements.empty?

      _promote( func, statements, module_name ).each { |var| var.promoted_from = func.name }
        .tap { |vars| _log_promoted( func, vars, "#{file_type} to be promoted for Partial #{name}::#{module_name}" ) }
    end
  end

  def _log_promoted(func, vars, context)
    @loginator.log_list( vars.map { |var| "`#{var.original.strip}`" }, "Function-scope static variables in #{func.name}() in #{context}:", Verbosity::OBNOXIOUS )
  end

  # A statement of a function's statics: where it sits in the function's code block, by byte,
  # and the variables it declares
  StaticStatement = Struct.new( :from, :to, :vars, keyword_init: true ) unless const_defined?(:StaticStatement, false)

  # Space and comments ahead of a statement
  DEADSPACE = %r{(?:\s|/\*.*?\*/|//[^\n]*)*}m unless const_defined?(:DEADSPACE, false)

  # The statements opening a function's body that declare statics. A static the extractor read
  # no name from, such as one a macro declares, can't be renamed. Its whole statement stays in
  # the body, still a valid local, and nothing of it is promoted.
  def _static_statements(func)
    scanner    = StringScanner.new( func.code_block ).tap { |opened| opened.pos = _body_start( func ) + 1 }
    statements = []
    loop do
      scanner.skip( DEADSPACE )
      from = scanner.pos
      success, vars = @declaration_extractor.try_extract_variable( scanner )
      break unless success

      statements << StaticStatement.new( from: from, to: scanner.pos, vars: vars ) if _promotable?( vars )
    end

    return statements
  end

  def _body_start(func)
    return CExtractorFunctions.body_start( func.code_block )
  end

  # The variables of one statement share its decorators
  def _promotable?(vars)
    return false unless vars.first.decorators.any? { |d| CExtractorConstants::PRIVATE_KEYWORDS.include?( d ) }

    return vars.none? { |var| var.name.nil? }
  end

  # Promotes a function's statics under new names. Each variable's text, declarator and array
  # size take every rename, because one static's initializer may name another, as in
  # `static int a = 1, *p = &a;`. A struct or union body holding a renamed name renames its
  # members alike wherever they're used (see Partials::Rename), and a promoted type's body
  # counts, although it no longer sits in the function.
  def _promote(func, statements, module_name)
    vars    = statements.flat_map( &:vars )
    renames = vars.to_h { |var| [var.name, "partial_#{func.name}_#{var.name}"] }
    types   = _local_types( func, statements, module_name )
    rename  = _renamer( func, renames, types )

    _rewrite_function( func, statements, rename )
    _rename_promoted( types, vars, renames, rename )

    return vars
  end

  # Each promoted type takes the renames in its body and its new tag, and each variable its name
  def _rename_promoted(types, vars, renames, rename)
    types.each { |type, tag| type.text, type.tag = rename.( type.text ), rename.tags.fetch( tag, tag ) }
    vars.each { |var| _rename_variable( var, renames, rename ) }
  end

  # The function's code block with its statics' statements replaced and the rest renamed, and its
  # body read from that code block as extraction reads one
  def _rewrite_function(func, statements, rename)
    func.code_block = _spliced( func.code_block, statements, rename )
    func.body       = _blanked( _between( func.code_block, _body_start( func ), func.code_block.bytesize ) )
  end

  # Renames text for one function's promotion. It knows the tags it renames, and the names the
  # function's local bodies hold, its promoted types' included.
  Renamer = Struct.new( :renames, :shared, :tags ) do
    def call(text)
      return text && Partials::Rename.identifiers( text, renames, shared: shared, tags: tags )
    end
  end unless const_defined?(:Renamer, false)

  def _renamer(func, renames, types)
    tags   = types.filter_map { |type, tag| [tag, type.type_name] if tag }.to_h
    bodies = [func.code_block, *types.keys.map( &:text )].join( "\n" )
    return Renamer.new( renames, Partials::Rename.names_in_bodies( bodies, renames ), tags )
  end

  # A promoted variable's text, declarator and array size name it, and maybe another promoted one
  def _rename_variable(var, renames, rename)
    var.text, var.declarator, var.array_suffix = [var.text, var.declarator, var.array_suffix].map { |text| rename.( text ) }
    var.name = renames[var.name]
  end

  # Each type a promoted statement defines, named for the statement's first variable, paired
  # with its tag as written
  def _local_types(func, statements, module_name)
    return statements.filter_map do |statement|
      type = statement.vars.first.defined_type
      next unless type

      type.type_name = Partials.type_name( module_name, func.name, statement.vars.first.name )
      [type, type.tag]
    end.to_h
  end

  # The code block with each statement replaced by its no-ops and the text around them renamed
  def _spliced(text, statements, rename)
    spliced = +''
    at      = statements.reduce( 0 ) do |from, statement|
      spliced << rename.( _between( text, from, statement.from ) ) << _noops( text, statement )
      statement.to
    end

    return spliced << rename.( _between( text, at, text.bytesize ) )
  end

  def _between(text, from, to)
    return text.byteslice( from, to - from )
  end

  # One no-op per variable, the last followed by a comment holding the statement
  def _noops(text, statement)
    written = _commented( _between( text, statement.from, statement.to ) )
    return "#{'(void)0; ' * (statement.vars.size - 1)}(void)0; /* `#{written}` replaced with no-op plus variable renamed & promoted to module-scope */"
  end

  # A statement as a comment can hold it. Its own comments become spaces, keeping their line
  # breaks as written, so the function's line count holds, and a `*/` in a literal can't close
  # the comment.
  def _commented(text)
    return text.gsub( Partials::LITERAL_OR_COMMENT ) { |found| found.start_with?( '/' ) ? found.gsub( /[^\r\n]/, ' ' ) : found }.gsub( '*/', '* /' )
  end

  # A function body with its comments blanked to a space each, as extraction reads one
  def _blanked(body)
    return body.gsub( Partials::LITERAL_OR_COMMENT ) { |found| found.start_with?( '/' ) ? ' ' : found }
  end

  # The variables, each statement's type ahead of the first of them
  def _with_defined_types(vars)
    seen = Set.new.compare_by_identity
    return vars.flat_map { |var| (var.defined_type and seen.add?( var.defined_type )) ? [var.defined_type, var] : [var] }
  end

  # Refuses a module whose shape fallback preprocessing cannot resolve.
  #
  # Fallback never runs a compiler. It scans text and tracks a handful of conditional shapes
  # against a defines list, so two shapes are knowably beyond it, and generating from either
  # leaves a compiler or a linker to report something arcane several stages later. Refusing
  # here -- before anything is written -- trades a confusing failure for a specific one.
  #
  # `files` maps a filepath to that file's text, so this method reads nothing itself and a spec
  # can exercise every branch without a filesystem.
  def validate_fallback_sufficiency(name:, module_name:, files:)
    files.each do |filepath, text|
      # One tracker per file, walked alongside the lines so every line is judged in the
      # conditional state that actually encloses it.
      tracker = CPreprocessorConditionals.new( [] )

      @parsing_parcels.code_lines_with_num( text ) do |line, _line_num, end_line_num|
        tracker.process_directive( line )

        reason = _fallback_blocker( line, tracker )
        next if reason.nil?

        raise CeedlingException.new(
          "Partial #{name}::#{module_name} \u23e9\ufe0f #{filepath}:#{end_line_num} #{reason} " \
          "Partials for this module require directives-only preprocessing."
        )
      end
    end
  end

  # What puts this line beyond fallback preprocessing, or nil when fallback resolves it.
  #
  # Only an active line can matter. A directive or definition that fallback already drops with
  # the rest of an inactive block is no reason to refuse -- a real preprocessor drops it too.
  def _fallback_blocker(line, tracker)
    return nil unless tracker.active?

    # An #include naming a macro needs real expansion to resolve. Fallback has none, so the
    # include is lost outright and whatever it declared is missing from every list built from it,
    # the dependencies the shared types header carries included.
    if _computed_include?( line )
      'computes an #include target that fallback preprocessing cannot resolve.'

    # Content chosen by a condition the tracker kept without evaluating. Keeping such a block is
    # the safe default for text the Partial ignores and the wrong answer for content it
    # relocates: the types header would carry a type the build should not have, and no later
    # stage can tell it was a guess.
    elsif tracker.unevaluated? && _relocated_content?( line )
      'sits behind a conditional expression that fallback preprocessing cannot evaluate.'
    end
  end

  def _computed_include?(line)
    line.match?( ANY_INCLUDE_DIRECTIVE ) &&
      !line.match?( PATTERNS::USER_INCLUDE_DIRECTIVE_FILENAME ) &&
      !line.match?( PATTERNS::SYSTEM_INCLUDE_DIRECTIVE_FILENAME )
  end

  def _relocated_content?(line)
    line.match?( RELOCATED_CONTENT ) || line.match?( ANY_INCLUDE_DIRECTIVE )
  end


  # Marks each declaration whose function the text defines inline with external linkage. Given
  # a file's raw directives-only copy, which holds every header the file includes, a mark means
  # the declaring file holds the function's external definition under C99.
  #
  # @param decls [Array<CExtractorTypes::CFunctionDeclaration>] The file's declarations of functions the module never defines, decorators reconciled
  # @param text  [String] The file's raw directives-only copy, read as bytes
  def mark_inline_elsewhere(decls:, text:)
    defined = _inline_definitions( text, Set.new( decls.map( &:name ) ) )

    decls.each do |decl|
      decl.inline_elsewhere = (!Partials.static?( decl.decorators ) and defined.include?( decl.name ))
    end
  end

  # Decide what a Partial's implementation source carries beyond its selected functions.
  #
  # A module's code relies on more than the functions a test selects. It uses functions defined
  # elsewhere through prototypes, and small static or inline helpers its header defines. Each
  # function name falls into one category.
  #   - Selected to test or to mock. Nothing is carried.
  #   - External, declared but defined nowhere in the module. Its prototypes that are not
  #     static, when kept code uses the name. A prototype of an inline function another header
  #     defines always, since it makes this file hold the function's external definition.
  #   - A header helper, a static or inline body in the header. The body and its prototypes,
  #     when kept code uses it.
  #   - Left out, any other unselected body. Its prototypes that are neither static nor
  #     inline, when kept code uses the name.
  #
  # The result is pure data. The generator writes it into the implementation source after
  # every include, where each carried item can see everything the module's code saw.
  #
  # @param c_module       [CExtractorTypes::CModule] Merged module with origins and reconciled decorators
  # @param impl           [Array<Partials::FunctionDefinition>] Functions selected to test
  # @param interface      [Array<Partials::FunctionDeclaration>, nil] Functions selected to mock
  # @param fallback       [Boolean] Whether fallback preprocessing produced the module's copies
  # @param header_guarded [Boolean] Whether the module header has an include guard to stand in for
  # @return [Partials::CarryPlan]
  def plan_carry(c_module:, impl:, interface:, fallback:, header_guarded:)
    facts = _carry_facts( c_module, impl, interface )
    plan  = Partials::CarryPlan.new

    scan       = CarryScan.new( plan: plan, declared: facts.declared, fallback: fallback, header_guarded: header_guarded )
    references = _plan_helpers( scan, c_module, impl, facts.helpers )

    _plan_all_prototypes( plan, facts, fallback, references )

    return plan
  end

  # What a mock-only Partial's extras header keeps of the module's header beyond the mocked
  # functions. The interface header stands in for the real header wherever generated code
  # includes it, so whatever else the real header supplied has to come along:
  #   - each header helper the mock leaves out, written as it is, with its prototypes and the
  #     statics promoted from it;
  #   - the header's static variables, which keep `static`, and its extern declarations;
  #   - the header's plain prototypes of functions the mock leaves out, which a caller may need.
  #
  # The extras compile and link in every file of the test that includes the interface, so:
  #   - nothing from the source comes along, nor a definition without `static`, which each of
  #     those files would define again;
  #   - nor a static or inline prototype of a function with no helper body here;
  #   - nor a prototype a function-like macro of its name rewrites, since calls use the macro;
  #   - fallback's duplicates come along once when alike and not at all when they differ;
  #   - GCC emits an unused static variable or non-inline static function at -O0, so one
  #     naming a module function the mock leaves undefined stays behind, as does anything
  #     naming an item left behind (see _drop_unlinkable).
  # A header without an include guard may still arrive through another include, so its helpers
  # and static variables are withheld rather than copied.
  #
  # @return [Partials::InterfaceExtras]
  def plan_interface_extras(c_module:, interface:, fallback:, header_guarded:)
    scan   = _extras_scan( c_module, Set.new( Array( interface ).map( &:name ) ), fallback )
    extras = Partials::InterfaceExtras.new

    _header_items( c_module ).each do |item|
      _place_extra( extras, item, _extras_role( item, scan ), header_guarded )
    end

    return extras
  end

  # What deciding each header item's role consults
  ExtrasScan = Struct.new( :selected, :helpers, :statics, :declared, :rewritten, :conflicting, keyword_init: true ) unless const_defined?(:ExtrasScan, false)

  def _extras_scan(c_module, selected, fallback)
    scan = ExtrasScan.new(
      selected: selected, helpers: _interface_helpers( c_module, selected, fallback ), statics: _interface_statics( c_module, fallback ),
      declared: Set.new, rewritten: _function_like_macros( c_module ), conflicting: _conflicting_prototypes( c_module, fallback )
    )
    _drop_unlinkable( c_module, scan, fallback )

    return scan
  end

  # The names `text` uses as code, for a notice weighing what another Partial uses
  def names_in(text)
    return _statement_references( text )
  end

  def _header_items(c_module)
    return c_module.element_sequence.select { |item| item.respond_to?( :origin ) and item.origin == :header }
  end

  def _place_extra(extras, item, role, header_guarded)
    case role
    when :copy    then (header_guarded ? extras.items : extras.withheld) << item
    when :follow  then extras.items << item if header_guarded
    when :declare then extras.items << item
    end
  end

  # Each header helper the mock leaves out, by name, as its first definition
  def _interface_helpers(c_module, selected, fallback)
    helpers = c_module.function_definitions.group_by( &:name ).select do |name, defs|
      !selected.include?( name ) and _kept_helper?( defs, fallback )
    end

    return helpers.transform_values( &:first )
  end

  # A helper fallback found with two different bodies stays behind, since either could be wrong
  def _kept_helper?(defs, fallback)
    return (_helper?( defs ) and !(fallback and _conflicting?( defs.map( &:code_block ) )))
  end

  # The header's own static variables, by identity. Every declaration comes along, since a
  # tentative definition may precede the one that initializes it. Fallback keeps both sides of a
  # conditional, so there a name's initialized copies come along once when alike and not at all
  # when they differ.
  def _interface_statics(c_module, fallback)
    statics = c_module.variable_declarations.select { |var| _own_static?( var ) }
    return Set.new.compare_by_identity.merge( statics ) unless fallback

    kept = statics.group_by( &:name ).flat_map { |_, vars| _fallback_statics( vars ) }
    return Set.new.compare_by_identity.merge( kept )
  end

  # A name's tentative definitions, with the first initialized one. Nothing when any two declare
  # the name differently, initializers aside, or the initialized ones differ.
  def _fallback_statics(vars)
    initialized = vars.select { |var| _initialized?( var ) }
    return [] if _redeclared?( vars, initialized )

    return vars.reject { |var| _initialized?( var ) and !var.equal?( initialized.first ) }
  end

  def _initialized?(var)
    return var.text.to_s.include?( '=' )
  end

  def _redeclared?(vars, initialized)
    return (_conflicting?( vars.map { |var| _declared_as( var ) } ) or _conflicting?( initialized.map( &:text ) ))
  end

  # A variable's declaration without its initializer, as in "static const int x"
  def _declared_as(var)
    return "#{var.decorators.sort.join( ' ' )} #{var.text.to_s.sub( /\s*(?:=.*)?;\s*\z/m, '' )}"
  end

  # A static variable the header itself declares, not one promoted from a function
  def _own_static?(var)
    return (var.origin == :header and var.promoted_from.nil? and !var.extern? and var.decorators.include?( 'static' ))
  end

  # Narrows the helpers and statics to those every file including the extras can compile and
  # link. GCC emits an unused static variable, promoted static or non-inline static function at
  # -O0, so one naming a module function the mock leaves undefined stays behind. A static inline
  # helper is never emitted unused, so that rule passes it by. Whatever names a function whose
  # prototypes conflict stays behind, and so does whatever names an item left behind, since its
  # text wouldn't compile. A worklist carries each item left behind to the items naming it, so
  # each item's names are read once.
  def _drop_unlinkable(c_module, scan, fallback)
    candidates = scan.helpers.values + scan.statics.to_a + _promoted_statics( c_module, scan.helpers )
    names      = _candidate_names( c_module, candidates, fallback )

    _walk_drops( _drops_alone( c_module, scan, candidates, names ), _referrers( names ), scan.helpers, scan.statics )
  end

  # The candidates that stay behind on their own names, before any other does
  def _drops_alone(c_module, scan, candidates, names)
    undefined = _function_names( c_module ) - scan.selected - scan.helpers.keys
    return candidates.select { |item| _unlinkable_alone?( item, names[item], undefined, scan.conflicting ) }
  end

  # Leaves each queued item behind, then queues whatever names it. A promoted static left behind
  # takes its function along.
  def _walk_drops(queue, referrers, helpers, statics)
    owners = helpers.dup
    gone   = Set.new.compare_by_identity

    until queue.empty?
      item = queue.shift
      next unless gone.add?( item )

      _forget( item, helpers, statics )
      queue.concat( referrers.fetch( item.name, [] ) )
      queue << owners[item.promoted_from] if item.respond_to?( :promoted_from ) and owners.key?( item.promoted_from )
    end
  end

  def _promoted_statics(c_module, helpers)
    return c_module.variable_declarations.select { |var| var.origin == :header and helpers.key?( var.promoted_from ) }
  end

  # Whether an item stays behind on its own names, before any other item does
  def _unlinkable_alone?(item, names, undefined, conflicting)
    return true if names.intersect?( conflicting )

    emitted = !item.is_a?( CExtractorTypes::CFunctionDefinition ) || !Partials.inline?( item.decorators )
    return (emitted and names.intersect?( undefined ))
  end

  # Each candidate's names as code, by identity, through the module's own macros. They come from
  # its expansion where reconciliation found one, since the compiler reads that. Fallback may
  # pair a variable with the other side of a conditional, or not at all, so there the written
  # text counts too, and a doubtful item stays behind. Every name a body uses counts, its locals'
  # too, since a wrong guess at a local could hide an item left behind.
  def _candidate_names(c_module, candidates, fallback)
    macros = _macro_names( c_module )

    return candidates.each_with_object( {}.compare_by_identity ) do |item, names|
      names[item] = _through_macros( _statement_references( _candidate_texts( item, fallback ).compact.join( "\n" ) ), macros )
    end
  end

  def _candidate_texts(item, fallback)
    texts = _written_and_expanded( item )
    return fallback ? texts : [texts.last || texts.first]
  end

  def _written_and_expanded(item)
    return [item.code_block, _scan_text( item )] if item.is_a?( CExtractorTypes::CFunctionDefinition )

    return [item.text, item.expanded_text]
  end

  # Each macro's name, with the names its replacement uses
  def _macro_names(c_module)
    return c_module.macro_definitions.each_with_object( {} ) do |macro, names|
      name, body = macro.text.match( /\A\s*#\s*define\s+([A-Za-z_]\w*)(?:\([^)]*\))?(.*)\z/m )&.captures
      names[name] = _statement_references( body ) if name
    end
  end

  def _through_macros(names, macros)
    found   = Set.new( names )
    pending = names.select { |name| macros.key?( name ) }

    until pending.empty?
      macros.fetch( pending.shift ).each { |name| pending << name if found.add?( name ) and macros.key?( name ) }
    end

    return found
  end

  # Each name, with the candidates whose names include it
  def _referrers(names)
    return names.each_with_object( Hash.new { |index, name| index[name] = [] } ) do |(item, used), index|
      used.each { |name| index[name] << item }
    end
  end

  def _function_names(c_module)
    return Set.new( (c_module.function_definitions + c_module.function_declarations).map( &:name ) )
  end

  def _forget(item, helpers, statics)
    item.is_a?( CExtractorTypes::CFunctionDefinition ) ? helpers.delete( item.name ) : statics.delete( item )
  end

  # Names a function-like macro of the module defines
  def _function_like_macros(c_module)
    return Set.new( c_module.macro_definitions.filter_map { |macro| macro.text[/\A\s*#\s*define\s+([A-Za-z_]\w*)\(/, 1] } )
  end

  # Names fallback found with differing header prototypes
  def _conflicting_prototypes(c_module, fallback)
    return Set.new unless fallback

    decls = c_module.function_declarations.select { |decl| decl.origin == :header }.group_by( &:name )
    return Set.new( decls.select { |_, group| _conflicting?( group.map( &:signature_stripped ) ) }.keys )
  end

  # What the extras header does with one header item: :copy a helper or static variable,
  # which an unguarded header withholds; :follow a helper with its prototype or promoted
  # static; :declare an extern or a plain prototype; or nil to leave it out
  def _extras_role(item, scan)
    case item
    when CExtractorTypes::CFunctionDefinition  then return (scan.helpers[item.name].equal?( item ) ? :copy : nil)
    when CExtractorTypes::CFunctionDeclaration then return _prototype_role( item, scan )
    when CExtractorTypes::CVariableDeclaration then return _variable_role( item, scan )
    end

    return nil
  end

  def _prototype_role(decl, scan)
    return :follow if scan.helpers.key?( decl.name )
    return nil unless _plain_prototype?( decl, scan )

    return scan.declared.add?( decl.name ) ? :declare : nil
  end

  # A prototype of a function with no helper here, which the mock leaves out and nothing rewrites
  def _plain_prototype?(decl, scan)
    return false if Partials.static?( decl.decorators ) or Partials.inline?( decl.decorators )

    return [scan.selected, scan.rewritten, scan.conflicting].none? { |names| names.include?( decl.name ) }
  end

  def _variable_role(var, scan)
    return (scan.helpers.key?( var.promoted_from ) ? :follow : nil) if var.promoted_from
    return :declare if var.extern?

    return scan.statics.include?( var ) ? :copy : nil
  end

  def _plan_all_prototypes(plan, facts, fallback, references)
    facts.declared.each do |name, decls|
      next unless _prototype_candidate?( facts, name )

      _plan_prototypes(
        plan, name, decls, has_body: facts.defined.key?( name ), fallback: fallback, referenced: references.include?( name )
      )
    end
  end

  # The names a plan decides by. They are the names the test selected, those with bodies,
  # those with prototypes, and the unselected bodies that are header helpers.
  def _carry_facts(c_module, impl, interface)
    selected = Set.new( Array( impl ).map( &:name ) + Array( interface ).map( &:name ) )
    defined  = c_module.function_definitions.group_by( &:name )

    return CarryFacts.new(
      selected: selected,
      defined:  defined,
      declared: c_module.function_declarations.group_by( &:name ),
      helpers:  defined.select { |name, defs| !selected.include?( name ) and _helper?( defs ) }
    )
  end

  # A selected function is written as selected, and a helper's prototypes travel with its body
  def _prototype_candidate?(facts, name)
    return !(facts.selected.include?( name ) or facts.helpers.key?( name ))
  end

  def _plan_prototypes(plan, name, decls, has_body:, fallback:, referenced:)
    keep = _carryable_prototypes( decls, has_body, referenced )
    return if keep.empty?

    # Fallback may keep both sides of a conditional, and two different types for one name won't compile
    if fallback and _conflicting?( keep.map( &:signature_stripped ) )
      plan.skip( name, :prototype_conflict )
      return
    end

    reason = has_body ? 'left out: body not selected' : 'external: no body in module'
    keep.each { |d| plan.add_prototype( d, reason ) }
  end

  # Never a static prototype. An inline prototype promises an inline body, and a left-out body
  # isn't there. A prototype comes along when kept code uses the name. One for an inline body in
  # another header comes along regardless, since it makes this file hold the external definition.
  def _carryable_prototypes(decls, has_body, referenced)
    keep = decls.reject { |d| Partials.static?( d.decorators ) or (has_body and Partials.inline?( d.decorators )) }
    keep = keep.select { |d| !has_body and Partials.foreign_inline?( d ) } unless referenced
    return _distinct( keep )
  end

  # Scans kept code for helper names, then each carried helper in turn, until nothing new is found.
  # Only a referenced helper is carried, so carrying never forces unused code to compile.
  # Returns every name the carried code references, which decides the prototypes it needs.
  def _plan_helpers(scan, c_module, impl, helpers)
    references = Set.new
    pending    = _kept_code( c_module, impl, scan.fallback )
    handled    = Set.new

    until pending.empty?
      referrer, names = pending.shift
      references.merge( names )
      pending.concat( _follow( scan, helpers, handled, referrer, names ) )
    end

    return references
  end

  # Carries each helper the names reach for the first time. Returns their bodies' references to scan next.
  def _follow(scan, helpers, handled, referrer, names)
    reached = helpers.select { |name, _| names.include?( name ) and !handled.include?( name ) }

    return reached.filter_map do |name, defs|
      handled << name
      carried = _carry_helper( scan, name, defs, referrer )
      [name, _body_references( carried )] if carried
    end
  end

  # Carries one referenced helper, or records why it can't be. Returns the carried definition.
  def _carry_helper(scan, name, defs, referrer)
    return nil if _helper_blocked?( scan, name, defs )

    helper = defs.first
    scan.plan.add_helper( _as_written( helper ), "helper: referenced by `#{referrer}`" )
    _distinct( scan.declared.fetch( name, [] ) ).each do |d|
      scan.plan.add_prototype( d, "prototype of helper `#{name}`" )
    end

    return helper
  end

  # A helper stays behind when its header can't be stood in for, or when fallback left two bodies
  def _helper_blocked?(scan, name, defs)
    # Without a guard the real header may arrive through another include, and its copy would collide
    unless scan.header_guarded
      scan.plan.skip( name, :unguarded_helper )
      return true
    end
    return false unless scan.fallback and _conflicting?( defs.map( &:code_block ) )

    scan.plan.skip( name, :helper_conflict )
    return true
  end

  # Built from the helper's own text, with any function-scope static promoted. Transforming it
  # would strip `static inline` and give the helper external linkage it never had.
  def _as_written(helper)
    return Partials.manufacture_function_definition(
      name: helper.name, signature: helper.signature, code_block: helper.code_block,
      source_filepath: helper.source_filepath, line_num: helper.line_num
    )
  end

  # Everything the implementation source compiles that could use a function, as
  # [referrer, Set of referenced names] pairs
  def _kept_code(c_module, impl, fallback)
    statements = _kept_statements( c_module, fallback ).map { |referrer, text| [referrer, _statement_references( text )] }
    return _kept_bodies( c_module, impl ) + statements
  end

  def _kept_bodies(c_module, impl)
    defined = c_module.function_definitions.to_h { |f| [f.name, f] }
    return Array( impl ).map { |f| [f.name, _body_references( defined.fetch( f.name ) )] }
  end

  # Variables and macro invocations the implementation source writes. Fallback can't expand
  # macros reliably, so there a macro definition's text counts too.
  def _kept_statements(c_module, fallback)
    variables = c_module.variable_declarations.reject( &:extern? )
    macros    = c_module.macro_invocations + (fallback ? c_module.macro_definitions : [])

    return variables.map { |v| [v.name, v.text] } + macros.map { |m| [m.text.strip, m.text] }
  end

  # The names a definition's body uses. Its own parameters and local variables only share a
  # name with any function, so they don't count.
  def _body_references(definition)
    code = _blank_non_code( _scan_text( definition ) )
    return _identifiers( code ) - _locals( code ) - _parameters( definition )
  end

  # The names a variable initializer or macro invocation uses
  def _statement_references(text)
    return _identifiers( _blank_non_code( text.to_s ) )
  end

  def _identifiers(code)
    return Set.new( code.gsub( C_MEMBER_ACCESS, ' ' ).gsub( C_TAG, ' ' ).scan( C_IDENTIFIER ) )
  end

  def _locals(code)
    return code.scan( C_LOCAL_DECLARATION ).filter_map { |type, name| name unless C_STATEMENT_KEYWORDS.include?( type ) }
  end

  # Every name in a definition's parameter list. Type names come along too, and those are never
  # function names, so taking them all away removes just the parameters.
  def _parameters(definition)
    signature = definition.signature.to_s
    start     = CExtractorFunctions.name_position( signature, definition.name.to_s )
    return [] if start.nil?

    return _parenthesized( signature, signature.index( '(', start ) ).scan( C_IDENTIFIER )
  end

  # The text from the parenthesis at `open` through the one that closes it
  def _parenthesized(text, open)
    steps = { '(' => 1, ')' => -1 }
    depth = 0
    close = (open...text.length).find { |i| (depth += steps.fetch( text[i], 0 )).zero? }

    return text[open..close].to_s
  end

  def _conflicting?(texts)
    return texts.map { |t| _normalized( t ) }.uniq.size > 1
  end

  # A body as the compiler sees it when the expanded copy has one
  def _scan_text(definition)
    return (definition.expanded_body || definition.body || definition.code_block).to_s
  end

  # Literals and comments become spaces, newlines kept. Neither can use a function however it reads.
  def _blank_non_code(text)
    return text.gsub( Partials::LITERAL_OR_COMMENT ) { |blanked| blanked.gsub( /[^\n]/, ' ' ) }
  end

  # The wanted names the text defines inline with external linkage, found in one pass. The text
  # breaks into runs at each `;` and brace. A run that ends in a parameter list just before a `{`
  # opens a definition. Each wanted name opening a parameter list there is judged by the words
  # ahead of it. One pass keeps the cost linear in a raw copy that holds every header the file
  # includes, however many names are wanted.
  def _inline_definitions(text, wanted)
    found   = Set.new
    scanner = StringScanner.new( text )
    start   = 0

    # Scanner positions count bytes, so each run is cut out by bytes
    while scanner.skip_until( /[;{}]/ )
      _definition_names( text.byteslice( start...(scanner.pos - 1) ), wanted, found ) if text.getbyte( scanner.pos - 1 ) == OPEN_BRACE
      start = scanner.pos
    end

    return found
  end

  # Adds each wanted name the run defines inline with external linkage. A name counts when the
  # words ahead of it in the run hold an inline specifier and no `static`. Words on a directive
  # line never count. One walk carries what the words so far have said, so a run that mentions
  # many names stays linear.
  def _definition_names(run, wanted, found)
    # Every inline specifier spells `inline`, so a run without it is passed over
    return unless run.include?( 'inline' ) and run.match?( /\)\s*\z/ )

    scanner = StringScanner.new( run )
    walk    = DefinitionWalk.new( directive: _directive_line?( scanner ), inline: false, static: false )
    _walk_word( walk, scanner, wanted, found ) while scanner.skip_until( /\n|[\w$]+/ )
  end

  # One word of a run, or the newline that starts its next line
  def _walk_word(walk, scanner, wanted, found)
    word = scanner.matched
    if word == "\n"
      walk.directive = _directive_line?( scanner )
      return
    end

    found << word if _defined_inline?( walk, scanner, wanted, word )
    return if walk.directive

    walk.inline ||= Partials.inline?( [word] )
    walk.static ||= Partials.static?( [word] )
  end

  # A wanted name opening a parameter list, after words that made the definition inline and not static
  def _defined_inline?(walk, scanner, wanted, word)
    return (walk.inline and !walk.static and wanted.include?( word ) and scanner.match?( /\s*\(/ ))
  end

  def _directive_line?(scanner)
    return !scanner.match?( DIRECTIVE_START ).nil?
  end

  def _helper?(definitions)
    return definitions.all? do |f|
      f.origin == :header and (Partials.static?( f.decorators ) or Partials.inline?( f.decorators ))
    end
  end

  # One of each prototype, comparing text with whitespace collapsed
  def _distinct(decls)
    return decls.uniq { |d| _normalized( d.signature ) }
  end

  def _normalized(text)
    return text.to_s.gsub( /\s+/, ' ' ).strip
  end

  # Stops the build on a definition the extractor read no name from. Every later step finds a
  # definition by its name. A declaration needs none, since it is written word for word and CMock
  # reads its own. Extraction reads raw bytes, so the signature is made printable first.
  def validate_function_names_readable(c_module, config)
    unnamed = c_module.function_definitions.find { |func| func.name.nil? }
    return if unnamed.nil?

    signature = _normalized( unnamed.signature ).dup.force_encoding( Encoding::UTF_8 ).scrub( '?' )
    lead = "Ceedling can't read the name of the function that '#{config.module}' declares as `#{signature}`, and this test makes a Partial of it."
    lead = StepOutcome.ahead_of( lead, StepOutcome.of( config.test_filepath, "can't be built." ) )
    raise CeedlingException.new( Reportinator.generate_guidance( lead: lead, options: UNREADABLE_NAME_OPTIONS ) )
  end

  # Validate that every function name in additions and subtractions exists in c_module.
  # Case-sensitive match; if a name matches case-insensitively but not exactly, raise
  # a specific case-mismatch exception. A Test Partial carries only the functions its
  # module defines. A mock also names the functions the module declares, since a mock of
  # public functions alone reads only the header.
  def validate_function_names_exist(c_module, config, name)
    mod = config.module

    {TEST: config.tests, MOCK: config.mocks}.each do |label, pf|
      known = configurable_functions( c_module, label == :MOCK ).keys

      (pf.additions + pf.subtractions).each do |func_name|
        next if known.include?(func_name)

        if known.any? { |known_name| known_name.casecmp?( func_name ) }
          raise CeedlingException.new(
            "#{name}: #{label} Partial configuration for module '#{mod}' references function '#{func_name}' " \
            "which differs only by case from a real function name"
          )
        else
          raise CeedlingException.new(
            "#{name}: #{label} Partial configuration for module '#{mod}' references function '#{func_name}' which does not exist"
          )
        end
      end
    end
  end

  # The functions a Partial configuration can name, by name. A mock can also name what the
  # module only declares, as mock selection reads it (Partializer#_mock_candidates), less an
  # inline function whose body is in another header, which no mock can replace. A definition
  # takes the place of a same-named declaration.
  def configurable_functions(c_module, mock)
    functions = {}
    if mock
      (c_module.function_declarations || []).each do |decl|
        functions[decl.name] = decl if decl.name and !Partials.foreign_inline?( decl )
      end
    end
    c_module.function_definitions.each { |func| functions[func.name] = func }
    return functions
  end

  # Validate that no function name appears in both additions and subtractions of the
  # same tests or mocks entry.
  def validate_no_additions_subtractions_overlap(config, name)
    mod = config.module

    {TEST: config.tests, MOCK: config.mocks}.each do |label, pf|
      # Report the first overlap and abort, as above -- an `each` would imply
      # every offending function gets reported.
      overlap = Set.new(pf.additions) & Set.new(pf.subtractions)
      unless overlap.empty?
        raise CeedlingException.new(
          "#{name}: #{label} Partial configuration for module '#{mod}' ⏩️ Function '#{overlap.first}' should not be both added and subtracted"
        )
      end
    end
  end

  # Validate that subtractions match their type's own visibility classification.
  # For PUBLIC type: subtractions must be public functions.
  # For PRIVATE type: subtractions must be private functions.
  # Additions are not validated (same-visibility additions are redundant but harmless).
  # ACCUMULATE is skipped (no subtractions allowed, already enforced by extract_configs).
  def validate_additions_subtractions_visibility(c_module, config, name)
    mod = config.module

    {tests: config.tests, mocks: config.mocks}.each do |label, pf|
      next unless pf.type == PUBLIC || pf.type == PRIVATE

      func_map = configurable_functions( c_module, label == :mocks )

      subtraction_required_visibility = pf.type

      pf.subtractions.each do |func_name|
        func = func_map[func_name]
        unless @utils.matches_visibility?(func.decorators, subtraction_required_visibility)
          raise CeedlingException.new(
            "#{name}: Partial configuration for module '#{mod}': #{label} type is #{pf.type}, " \
            "so subtractions must be #{subtraction_required_visibility} functions, " \
            "but '#{func_name}' is not #{subtraction_required_visibility}"
          )
        end
      end
    end
  end

end