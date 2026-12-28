# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/preprocess/preprocessinator'
require 'ceedling/includes/includes'
require 'ceedling/reportinator'
require 'ceedling/includes/header_search'
require 'ceedling/tools/tool_executor'

RSpec.describe Preprocessinator do

  before :each do
    @includes_handler  = double('preprocessinator_includes_handler')
    @comment_stripper  = double('preprocessinator_comment_stripper')
    @file_assembler    = double('preprocessinator_file_assembler')
    @reconstructor     = double('preprocessinator_reconstructor')
    @file_path_utils   = double('file_path_utils')
    @file_wrapper      = double('file_wrapper')
    @tool_executor     = double('tool_executor')
    @plugin_manager    = double('plugin_manager')
    @configurator      = double('configurator')
    @loginator         = double('loginator')
    @reportinator      = double('reportinator')

    allow(@loginator).to receive(:log)
    allow(@loginator).to receive(:log_list)
    allow(@reportinator).to receive(:generate_module_progress).and_return('')
    allow(@configurator).to receive(:cmock_mock_prefix).and_return('Mock')
    allow(@configurator).to receive(:cmock_mock_suffix).and_return('')
    allow(@configurator).to receive(:collection_all_tests).and_return([])
    # Whoever writes a preprocessed file creates its directory, since the path may mirror
    # a source's own namespace below the test's flat preprocess directories.
    allow(@file_wrapper).to receive(:mkdir)
    # The real rule, so a stubbed result reads exactly as it would from a real run
    allow(@tool_executor).to receive(:failed?) { |result| ToolExecutor.allocate.failed?( result ) }
  end

  # What a failed command run with :boom false really returns: a zero exit code with a
  # failed process status. A bare nonzero :exit_code cannot occur under :boom false.
  def failed_run
    { exit_code: 0, status: instance_double(Process::Status, success?: false) }
  end

  subject do
    Preprocessinator.new(
      preprocessinator_includes_handler: @includes_handler,
      preprocessinator_comment_stripper: @comment_stripper,
      preprocessinator_file_assembler:   @file_assembler,
      preprocessinator_reconstructor:    @reconstructor,
      file_path_utils:                   @file_path_utils,
      file_wrapper:                      @file_wrapper,
      tool_executor:                     @tool_executor,
      plugin_manager:                    @plugin_manager,
      configurator:                      @configurator,
      loginator:                         @loginator,
      reportinator:                      @reportinator
    )
  end

  # ===========================================================================
  describe '#preprocess_file_includes_common' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    def call_it(defines: [])
      subject.send(
        :preprocess_file_includes_common,
        test:                      'test',
        filepath:                  filepath,
        directives_only_filepath:  '/build/directives_only/module.c',
        fallback:                  false,
        flags:                     [],
        vendor_paths:              [],
        defines:                   defines
      )
    end

    before do
      # preprocess_file_includes_common is only ever called once a caller has
      # already determined, via its own DependencyTracker target, that this
      # file/test pair is stale -- no internal freshness check to route around,
      # so extraction runs for real on every call here.
      allow(@file_path_utils).to receive(:form_preprocessed_includes_list_filepath).and_return('/build/includes/module.c.yml')
      allow(@includes_handler).to receive(:write_includes_list)
      allow(@includes_handler).to receive(:read_line_markers).and_return([])
      allow(@includes_handler).to receive(:extract_entered_includes).and_return({})

      allow(@includes_handler).to receive(:extract_system_includes_preprocess).and_return([])
      # Computed-include supplement: off by default here; the dedicated cases below
      # override this return to exercise the union.
      allow(@includes_handler).to receive(:extract_computed_includes).and_return([])
    end

    # Regression coverage for #1223: the gcc-based bare pass runs against an
    # isolated copy that can never open another header, so a conditional
    # #include guarded by a macro defined by an earlier #include in the same
    # file evaluates false there and is silently dropped from that pass's own
    # result. extract_bare_includes_from_text (a plain literal-text scan, no
    # conditional evaluation at all) still sees it. Reconciliation should keep
    # it once the accurate pass (user_includes here) also confirms it's real.
    it "keeps an entry the gcc bare pass missed but the text-scan bare pass and the accurate pass both found" do
      allow(@includes_handler).to receive(:extract_bare_includes).and_return(
        [ Include.new('Types.h') ]
      )
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return(
        [ Include.new('Types.h'), Include.new('types2.h') ]
      )
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return(
        [ UserInclude.new('Types.h'), UserInclude.new('types2.h') ]
      )

      result = call_it()

      expect(result.map(&:filename)).to include('types2.h')
    end

    # The union only ever adds candidates for reconcile to match against the
    # accurate pass -- it must never single-handedly promote an entry neither
    # gcc's bare pass nor the accurate pass itself ever reported.
    it "does not introduce an entry the text-scan bare pass found but the accurate pass never confirms" do
      allow(@includes_handler).to receive(:extract_bare_includes).and_return([])
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return(
        [ Include.new('phantom.h') ]
      )
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return([])

      result = call_it()

      expect(result.map(&:filename)).not_to include('phantom.h')
    end

    # A header's text scan stands in for a failed gcc pass
    it "reconciles from the text-scan bare pass when the gcc bare pass failed" do
      allow(@includes_handler).to receive(:extract_bare_includes).and_return( nil )
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return( [ Include.new('Types.h') ] )
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return( [ UserInclude.new('Types.h') ] )

      expect(call_it().map(&:filename)).to eq( ['Types.h'] )
    end

    # Both bare sources finding the same entry must not produce a duplicate
    # (the union is deduplicated by filepath before being handed to reconcile).
    it "does not duplicate an entry both bare passes agree on" do
      allow(@includes_handler).to receive(:extract_bare_includes).and_return(
        [ Include.new('Types.h') ]
      )
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return(
        [ Include.new('Types.h') ]
      )
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return(
        [ UserInclude.new('Types.h') ]
      )

      result = call_it()

      expect(result.map(&:filename)).to eq(['Types.h'])
    end

    # The union dedups by filepath, not filename -- two bare entries that merely
    # SHARE a basename but are genuinely different files (different filepath) must
    # both survive into reconcile. Deduping by filename alone would silently drop
    # one distinct header and everything it declares from the reconstructed file.
    it "keeps two bare entries with the same basename but different filepaths distinct" do
      allow(@includes_handler).to receive(:extract_bare_includes).and_return(
        [ Include.new('hw/config.h') ]
      )
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return(
        [ Include.new('hw/config.h'), Include.new('app/config.h') ]
      )
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return(
        [ UserInclude.new('hw/config.h'), UserInclude.new('app/config.h') ]
      )

      result = call_it()

      expect(result.map(&:filepath)).to contain_exactly('hw/config.h', 'app/config.h')
    end

    # Reading a preprocessed file costs more than any question asked of it
    it "reads the line markers of the preprocessed file once, for every extraction to share" do
      allow(@includes_handler).to receive(:extract_bare_includes).and_return([])
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return([])

      expect(@includes_handler).to receive(:read_line_markers).with( preprocessed_filepath: '/build/directives_only/module.c' ).once.and_return( [:the_markers] )
      expect(@includes_handler).to receive(:extract_computed_includes).with( hash_including( markers: [:the_markers] ) ).and_return([])
      expect(@includes_handler).to receive(:extract_user_includes_preprocess).with( hash_including( markers: [:the_markers] ) ).and_return([])
      expect(@includes_handler).to receive(:extract_system_includes_preprocess).with( hash_including( markers: [:the_markers] ) ).and_return([])

      call_it()
    end

  end

  # ===========================================================================
  describe '#preprocess_file_includes_common, for two headers of one name' do
  # ===========================================================================

    let(:user)   { [UserInclude.new('src/config/sensor.h'), UserInclude.new('src/sensor/sensor.h')] }
    let(:search) { double( 'HeaderSearch' ) }

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_includes_list_filepath).and_return('/build/includes/sensor.c.yml')
      allow(@includes_handler).to receive_messages(
        write_includes_list: nil, read_line_markers: [:the_markers], extract_bare_includes: [Include.new('sensor.h')],
        extract_bare_includes_from_text: [Include.new('sensor.h'), Include.new('off/sensor.h')], extract_computed_includes: [],
        extract_user_includes_preprocess: user, extract_user_includes_from_text: user,
        extract_system_includes_preprocess: [], extract_system_includes_from_text: [], written_include: '"sensor.h"'
      )
      allow(@loginator).to receive(:log_once)
    end

    def includes(**args)
      return subject.preprocess_file_includes_common(
        test: 'test', filepath: 'src/sensor/sensor.c', directives_only_filepath: 'build/do/sensor.c', fallback: false, flags: [], vendor_paths: [], defines: [], **args
      )
    end

    it "pairs an #include with the header its own line entered" do
      allow(@includes_handler).to receive(:extract_entered_includes).and_return( { 'sensor.h' => 'src/sensor/sensor.h' } )

      expect( includes.map( &:filepath ) ).to eq( ['src/sensor/sensor.h'] )
    end

    # The preprocessor's own list has evaluated each branch. The text's has not.
    it "asks from the markers already read, with the preprocessor's own #includes as the live ones" do
      expect(@includes_handler).to receive(:extract_entered_includes).with(
        filepath: 'src/sensor/sensor.c', preprocessed_filepath: 'build/do/sensor.c', markers: [:the_markers], user: user,
        live: [Include.new('sensor.h')], search: search
      ).and_return( { 'sensor.h' => 'src/sensor/sensor.h' } )

      includes( include_search: search )
    end

    it "pairs by name in fallback, which has no line markers" do
      expect(@includes_handler).to_not receive(:extract_entered_includes)

      expect( includes( fallback: true ).map( &:filepath ) ).to eq( ['src/config/sensor.h'] )
    end
  end

  # ===========================================================================
  describe '#line_markers' do
  # ===========================================================================

    it "gives the line markers of a preprocessor's output" do
      allow(@includes_handler).to receive(:read_line_markers).with( preprocessed_filepath: 'build/do/test_a.c' ).and_return( [:the_markers] )

      expect(subject.line_markers( preprocessed_filepath: 'build/do/test_a.c' )).to eq( [:the_markers] )
    end
  end

  # ===========================================================================
  describe '#preprocessed_dependencies' do
  # ===========================================================================

    it "gives the files a preprocessor's output entered" do
      allow(@includes_handler).to receive(:extract_preprocessed_dependencies)
        .with( preprocessed_filepath: 'build/do/test_a.c' ).and_return( ['src/config.h'] )

      expect(subject.preprocessed_dependencies( preprocessed_filepath: 'build/do/test_a.c' )).to eq( ['src/config.h'] )
    end
  end

  # ===========================================================================
  describe '#supplement_with_text_includes / #supplement_with_computed_includes' do
  # ===========================================================================

    it "adds a file's literal #includes to a bare list, once each by filepath" do
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).with( filepath: 'test/test_a.c' )
        .and_return( [ Include.new('a.h'), Include.new('hw/config.h'), Include.new('app/config.h') ] )

      result = subject.supplement_with_text_includes( filepath: 'test/test_a.c', bare: [ Include.new('a.h'), Include.new('hw/config.h') ] )

      expect(result.map(&:filepath)).to eq( ['a.h', 'hw/config.h', 'app/config.h'] )
    end

    it "adds the #includes a macro names, as the directives-only output resolved them" do
      allow(@includes_handler).to receive(:extract_computed_includes)
        .with( filepath: 'test/test_a.c', directives_only_filepath: 'build/do/test_a.c', markers: [:the_markers] )
        .and_return( [ Include.new('mock_widget.h'), Include.new('a.h') ] )

      result = subject.supplement_with_computed_includes(
        filepath: 'test/test_a.c', bare: [ Include.new('a.h') ], directives_only_filepath: 'build/do/test_a.c', markers: [:the_markers]
      )

      expect(result.map(&:filepath)).to eq( ['a.h', 'mock_widget.h'] )
    end
  end

  # ===========================================================================
  describe '#generate_partial_expansion' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }
    let(:raw)      { '/build/full_expansion/module.c' }
    let(:code)     { '/build/expanded_code/module.c' }

    def call_it(**overrides)
      subject.generate_partial_expansion(
        filepath: filepath, test: 'test', flags: [], include_paths: [], vendor_paths: [], defines: [], **overrides
      )
    end

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_file_full_expansion_filepath).with(filepath, 'test').and_return(raw)
      allow(@file_path_utils).to receive(:form_preprocessed_file_expanded_code_filepath).with(filepath, 'test').and_return(code)
      allow(@configurator).to receive(:tools_test_file_full_preprocessor).and_return({})
      allow(@tool_executor).to receive(:build_command_line).and_return({ options: {} })
      allow(@file_assembler).to receive(:collect_own_lines).and_return([])
      allow(@file_assembler).to receive(:assemble_preprocessed_code_file)
      allow(@file_wrapper).to receive(:rm_f)
    end

    # Without boom: false, the real ToolExecutor#exec raises ShellException on a failed run
    # before the caller can reconcile without the expansion
    it 'sets boom: false on the command before invoking the full preprocessor' do
      captured_command = nil
      allow(@tool_executor).to receive(:exec) { |command| captured_command = command; { exit_code: 0 } }

      call_it()

      expect(captured_command[:options][:boom]).to eq(false)
    end

    # Vendor paths follow the file's own search paths, so a project header wins a name clash
    it 'runs the full preprocessor tool into the raw expansion, with search paths ahead of vendor paths' do
      allow(@configurator).to receive(:tools_test_file_full_preprocessor).and_return( { name: 'full' } )
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      call_it( flags: ['-std=c99'], include_paths: ['inc'], vendor_paths: ['vendor'], defines: ['FOO'] )

      expect(@tool_executor).to have_received(:build_command_line).with(
        { name: 'full' }, ['-std=c99'], filepath, raw, ['FOO'], ['inc', 'vendor']
      )
    end

    it 'keeps the raw expansion whole and writes the file\'s own lines beside it as plain code' do
      allow(@tool_executor).to receive(:exec).and_return({ exit_code: 0 })
      allow(@file_assembler).to receive(:collect_own_lines).with(source_filepath: filepath, preprocessed_filepath: raw).and_return(['expanded line'])

      expect( call_it() ).to eq(code)
      expect(@file_assembler).to have_received(:assemble_preprocessed_code_file).with(
        preprocessed_filepath: code, contents: ['expanded line'], extras: [], includes: []
      )
      expect(@file_wrapper).to_not have_received(:rm_f)
    end

    # An earlier run's files would otherwise pass for this run's expansion
    it 'returns nil without raising, and removes both files, when the preprocessor fails' do
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      result = :unset
      expect { result = call_it() }.to_not raise_error

      expect(result).to be_nil
      expect(@file_wrapper).to have_received(:rm_f).with(raw)
      expect(@file_wrapper).to have_received(:rm_f).with(code)
      expect(@file_assembler).to_not have_received(:assemble_preprocessed_code_file)
    end

    it 'names reconciliation in its progress line' do
      allow(@tool_executor).to receive(:exec).and_return({ exit_code: 0 })

      call_it()

      expect(@reportinator).to have_received(:generate_module_progress).with(
        operation: 'Full-preprocessing for Partial reconciliation', module_name: 'test', filename: 'module.c'
      )
    end

    it 'warns that macro-supplied decorators will be missed when the preprocessor fails' do
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      call_it()

      expect(@loginator).to have_received(:log).with(
        "The Partial of '/src/module.c' may be wrong. The preprocessor could not expand that file, so Ceedling misses any " \
        '`static` or `inline` that a macro supplies.',
        Verbosity::COMPLAIN
      )
    end

  end

  # ===========================================================================
  describe '#generate_directives_only_output' do
  # ===========================================================================

    let(:filepath) { '/src/module.c' }

    def call_it
      subject.generate_directives_only_output(
        filepath:      filepath,
        test:          'test',
        flags:         [],
        include_paths: [],
        vendor_paths:  [],
        defines:       []
      )
    end

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_file_raw_directives_only_filepath).and_return('/build/directives_only/module.c')
      allow(@file_path_utils).to receive(:form_preprocessed_file_compacted_directives_only_filepath).and_return('/build/directives_only/module_compacted.c')
      allow(@configurator).to receive(:tools_test_file_directives_only_preprocessor).and_return({})
      allow(@tool_executor).to receive(:build_command_line).and_return({ options: {} })
      allow(@comment_stripper).to receive(:strip_file)
      allow(@reconstructor).to receive(:compact_file_from_expansion)
    end

    # A preprocessed artifact's path mirrors its source's own namespace, so the directory
    # may not exist yet -- a test's flat preprocess directories are created with the rest
    # of its build paths, before any source is known. Both outputs are written here.
    it 'creates the directory for each output it writes' do
      allow(@tool_executor).to receive(:exec).and_return({ exit_code: 0, output: '' })

      expect(@file_wrapper).to receive(:mkdir).with('/build/directives_only').twice

      call_it
    end

    it "sets boom: false on the command before invoking the directives-only preprocessor" do
      captured_command = nil
      allow(@tool_executor).to receive(:exec) do |command|
        captured_command = command
        { exit_code: 0 }
      end

      call_it()

      expect(captured_command[:options][:boom]).to eq(false)
    end

    it "runs the directives-only tool on the file, its raw output, defines, and search paths ahead of vendor paths" do
      allow(@configurator).to receive(:tools_test_file_directives_only_preprocessor).and_return( { name: 'directives-only' } )
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      subject.generate_directives_only_output(
        filepath: filepath, test: 'test', flags: ['-std=c99'], include_paths: ['inc'], vendor_paths: ['vendor'], defines: ['FOO']
      )

      expect(@tool_executor).to have_received(:build_command_line).with(
        { name: 'directives-only' }, ['-std=c99'], filepath, '/build/directives_only/module.c', ['FOO'], ['inc', 'vendor']
      )
    end

    # Every stage that runs the pass reports a failure through this one warning
    it "warns that the file falls back when the preprocessor fails" do
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      call_it()

      expect(@loginator).to have_received(:log).with(
        "The preprocessor failed on '/src/module.c' with -fdirectives-only. Ceedling uses fallback preprocessing for it.", Verbosity::COMPLAIN
      )
    end

    it "on success, strips comments, compacts the expansion, and returns the raw filepath" do
      allow(@tool_executor).to receive(:exec).and_return({ exit_code: 0 })

      result = call_it()

      expect(@comment_stripper).to have_received(:strip_file).with('/build/directives_only/module.c')
      expect(@reconstructor).to have_received(:compact_file_from_expansion).with(
        input_filepath:  '/build/directives_only/module.c',
        source_filepath: filepath,
        output_filepath: '/build/directives_only/module_compacted.c',
        rejoin:          false
      )
      expect(result).to eq('/build/directives_only/module.c')
    end

    it "returns nil without stripping or compacting when the preprocessor fails" do
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      result = call_it()

      expect(@comment_stripper).to_not have_received(:strip_file)
      expect(@reconstructor).to_not have_received(:compact_file_from_expansion)
      expect(result).to be_nil
    end

  end

  # ===========================================================================
  describe '#generate_fallback_expansion_output' do
  # ===========================================================================
  # Fallback's stand-in for directives-only output: a plain expansion whose line markers
  # name the files the preprocessor entered. Nothing reads its code, so it is neither
  # stripped nor compacted.

    let(:filepath) { '/src/test_module.c' }

    def call_it
      subject.generate_fallback_expansion_output(
        filepath: filepath, test: 'test', flags: ['-std=c99'], include_paths: ['inc'], vendor_paths: ['vendor'], defines: ['FOO']
      )
    end

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_file_fallback_expansion_filepath).and_return('/build/fallback_expansion/test_module.c')
      allow(@configurator).to receive(:tools_test_file_full_preprocessor).and_return( { name: 'full' } )
      allow(@tool_executor).to receive(:build_command_line).and_return({ options: {} })
      allow(@comment_stripper).to receive(:strip_file)
      allow(@reconstructor).to receive(:compact_file_from_expansion)
    end

    it 'runs the full preprocessor tool on the file, its expansion, defines, and search paths ahead of vendor paths' do
      allow(@tool_executor).to receive(:exec).and_return({ exit_code: 0 })

      call_it

      expect(@tool_executor).to have_received(:build_command_line).with(
        { name: 'full' }, ['-std=c99'], filepath, '/build/fallback_expansion/test_module.c', ['FOO'], ['inc', 'vendor']
      )
    end

    it 'sets boom: false and creates the expansion\'s directory' do
      captured_command = nil
      allow(@tool_executor).to receive(:exec) { |command| captured_command = command; { exit_code: 0 } }

      expect(@file_wrapper).to receive(:mkdir).with('/build/fallback_expansion')

      call_it

      expect(captured_command[:options][:boom]).to eq(false)
    end

    it 'returns the expansion\'s path without stripping comments or compacting' do
      allow(@tool_executor).to receive(:exec).and_return({ exit_code: 0 })

      expect(call_it).to eq('/build/fallback_expansion/test_module.c')
      expect(@comment_stripper).to_not have_received(:strip_file)
      expect(@reconstructor).to_not have_received(:compact_file_from_expansion)
    end

    it 'returns nil without raising, and warns that text-scan #includes will be used, when the preprocessor fails' do
      allow(@tool_executor).to receive(:exec).and_return( failed_run )

      result = nil
      expect { result = call_it }.to_not raise_error

      expect(result).to be_nil
      expect(@loginator).to have_received(:log).with(
        "'/src/test_module.c' may build with the wrong headers. The preprocessor could not expand it, so Ceedling takes its " \
        '#includes from its text.', Verbosity::COMPLAIN
      )
    end

  end

  # ===========================================================================
  describe '#store_includes_list / #load_includes_list' do
  # ===========================================================================

    let(:filepath) { '/src/module.h' }

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_includes_list_filepath).and_return('/build/includes/module.h.yml')
    end

    it "writes includes to the path computed from filepath/test" do
      captured = nil
      allow(@includes_handler).to receive(:write_includes_list) { |path, includes| captured = [path, includes] }

      subject.store_includes_list( test: 'test', filepath: filepath, includes: [ UserInclude.new('a.h') ] )

      expect(captured[0]).to eq('/build/includes/module.h.yml')
      expect(captured[1].map(&:filename)).to eq(['a.h'])
    end

    it "loads includes from the same computed path" do
      loaded = [ UserInclude.new('a.h') ]
      allow(@includes_handler).to receive(:load_includes_list).with('/build/includes/module.h.yml').and_return(loaded)

      result = subject.load_includes_list( test: 'test', filepath: filepath )

      expect(result).to eq(loaded)
    end

  end

  # ===========================================================================
  describe '#preprocess_user_includes / #preprocess_system_includes' do
  # ===========================================================================
    # Each is a thin dispatcher: the accurate line-marker extraction when fallback is
    # false, the text-scan extraction when it is true.

    it "uses the line-marker (preprocess) extraction when fallback: false" do
      expect(@includes_handler).to receive(:extract_user_includes_preprocess)
        .with(name: 't', filepath: 'f.h', preprocessed_filepath: 'd.pp', markers: [:the_markers]).and_return([])
      subject.preprocess_user_includes(name: 't', filepath: 'f.h', directives_only_filepath: 'd.pp', fallback: false, markers: [:the_markers])
    end

    it "uses the text-scan (fallback) extraction when fallback: true" do
      expect(@includes_handler).to receive(:extract_system_includes_from_text)
        .with(name: 't', filepath: 'f.h', defines: ['X']).and_return([])
      subject.preprocess_system_includes(name: 't', filepath: 'f.h', directives_only_filepath: nil, fallback: true, defines: ['X'])
    end
  end

  # ===========================================================================
  describe '#reconcile_includes' do
  # ===========================================================================
    # The merge step shared by preprocess_file_includes_common and stage 4's test-file
    # pass: bare ∩ (user ∪ system), a NOTICE on a genuinely ambiguous #include, and an
    # optional mock-supersedes-real filter. Uses the real Includes.reconcile.

    it "keeps only entries the bare list and the accurate user/system lists agree on" do
      result = subject.reconcile_includes(
        bare:   [ Include.new('a.h'), Include.new('b.h') ],
        user:   [ UserInclude.new('a.h') ],
        system: [ SystemInclude.new('sys.h') ],   # not in bare -> dropped
        test_filepath: 'test/T.c'
      )
      expect(result.map(&:filename)).to eq(['a.h'])
    end

    it "logs an ℹ️ NOTICE naming the chosen file and the candidates passed over for an ambiguous #include" do
      expect(@loginator).to receive(:log_once).with(
        a_string_matching(/foo\/bar\.h/).and(a_string_matching(/baz\/bar\.h/)).and(a_string_matching(%r{test/T\.c})),
        Verbosity::COMPLAIN, LogLabels::NOTICE, cause: anything
      )
      allow(@includes_handler).to receive(:written_include).and_return( '"bar.h"' )
      subject.reconcile_includes(
        bare:   [ Include.new('bar.h') ],
        user:   [ UserInclude.new('foo/bar.h'), UserInclude.new('baz/bar.h') ],
        system: [],
        test_filepath: 'test/T.c'
      )
    end

    # What log_once received for one #include written as `text`, with `headers` in the order
    # read. `paths` are the search paths, by default the project root, each header's own directory
    # and the one above it. A Partial's file is reconciled with none, `searched: false`.
    def ambiguity(text, headers, filepath: 'src/sensor.c', paths: nil, written: "\"#{text}\"", searched: true)
      allow(@includes_handler).to receive(:written_include).with( filepath, text ).and_return( written )
      paths ||= ['.', *headers.map { |header| File.dirname( header ) }.flat_map { |dir| [File.dirname( dir ), dir] }].uniq
      search  = HeaderSearch.new( paths, ->(dir) { headers.select { |header| File.dirname( header ) == dir.delete_prefix( './' ) } } )
      logged = []
      allow(@loginator).to receive(:log_once) { |message, *, cause:| logged << [message, cause] }
      subject.reconcile_includes( bare: [Include.new( text )], user: headers.map { |path| UserInclude.new( path ) }, system: [], test_filepath: filepath, search: (search if searched) )
      return logged.first
    end

    it "opens with what may come out wrong, then lists the headers read and how to name another" do
      expect( ambiguity( 'config.h', ['src/config.h', 'src/sub/config.h'] ).first ).to eq( <<~TEXT )
        'src/sensor.c' may build with the wrong header. Its #include "config.h" matches more than one header the preprocessor read, and Ceedling chose 'src/config.h', the first one read.

        HEADERS READ:
        • 'src/config.h'
        • 'src/sub/config.h'

        If that's the wrong header, write more of its path in the #include, as in #include "sub/config.h".
      TEXT
    end

    it "suggests enough of a path to name one header alone" do
      expect( ambiguity( 'sub/config.h', ['a/sub/config.h', 'b/sub/config.h'] ).first ).to include( 'as in #include "b/sub/config.h".' )
    end

    it "suggests a header whose path has more to write, and none where no path has" do
      expect( ambiguity( 'config.h', ['src/config.h', 'lib/config.h', 'config.h'] ).first ).to end_with( "in the #include, as in #include \"src/config.h\".\n" )
      expect( ambiguity( 'sub/config.h', ['a/sub/config.h', 'config.h', 'b/sub/config.h'] ).first ).to include( 'as in #include "b/sub/config.h".' )
      expect( ambiguity( 'sub/config.h', ['a/sub/config.h', 'config.h'] ).first ).to_not include( 'as in' )
    end

    it "says which directory to list where the compiler could not find a header by a longer path yet" do
      expect( ambiguity( 'config.h', ['src/config.h', 'alt/config.h'], paths: ['src', 'alt'] ).first ).to end_with(
        "write more of its path in the #include, as in #include \"alt/config.h\", and add '.' to :paths ↳ :include so the compiler finds it.\n"
      )
      expect( ambiguity( 'config.h', ['src/config.h', 'lib/hal/alt/config.h'], paths: ['src', 'lib/hal/alt'] ).first ).to end_with(
        "as in #include \"alt/config.h\", and add 'lib/hal/' to :paths ↳ :include so the compiler finds it.\n"
      )
    end

    it "prefers a longer path the compiler already finds to one that needs another directory" do
      text = ambiguity( 'config.h', ['src/config.h', 'inc/hw/config.h'], paths: ['src', '.'] ).first
      expect( text ).to end_with( "as in #include \"inc/hw/config.h\".\n" )
    end

    it "claims no directory is missing where the search paths aren't known" do
      expect( ambiguity( 'config.h', ['src/config.h', 'src/alt/config.h'], searched: false ).first ).to end_with( "as in #include \"alt/config.h\".\n" )
    end

    # `src` leads the compiler to one of them by `hal/config.h`, which names the other as well
    it "suggests no path that two of the headers share" do
      text = ambiguity( 'config.h', ['inc/config.h', 'src/hal/config.h', 'lib/hal/config.h'], paths: ['inc', 'src', 'src/hal', 'lib/hal'] ).first
      expect( text ).to end_with( "as in #include \"src/hal/config.h\", and add '.' to :paths ↳ :include so the compiler finds it.\n" )
    end

    it "gives only the general advice where no other header has more path to write" do
      expect( ambiguity( 'sub/config.h', ['a/sub/config.h', 'config.h'], paths: [] ).first ).to end_with( "write more of its path in the #include.\n" )
    end

    it "tells a test file alone how to name the source the other header needs" do
      allow(@configurator).to receive(:collection_all_tests).and_return(['test/test_sensor.c'])
      headers = ['src/config.h', 'src/sub/config.h']

      expect( ambiguity( 'config.h', headers, filepath: 'test/test_sensor.c' ).first ).to end_with(
        "as in #include \"sub/config.h\". If the test then doesn't link that header's source file, name it with TEST_SOURCE_FILE().\n"
      )
      expect( ambiguity( 'config.h', headers ).first ).to_not include( 'TEST_SOURCE_FILE' )
    end

    it "quotes the #include as the file writes it, and its suggestion the same way" do
      text = ambiguity( 'config.h', ['src/config.h', 'src/sub/config.h'], written: '<config.h>' ).first

      expect( text ).to include( 'Its #include <config.h> matches' )
      expect( text ).to include( 'as in #include <sub/config.h>.' )
    end

    it "says why it chose a header read later" do
      expect( ambiguity( 'lib/config.h', ['x/lib/config.h', 'lib/config.h'] ).first )
        .to include( "Ceedling chose 'lib/config.h', the one whose whole path it writes.\n\nHEADERS READ:\n• 'x/lib/config.h'\n• 'lib/config.h'\n" )
    end

    it "gives each file, #include and set of headers a cause of its own" do
      headers = ['src/config.h', 'src/sub/config.h']
      causes  = [
        ambiguity( 'config.h', headers ), ambiguity( 'config.h', headers ), ambiguity( 'config.h', headers, filepath: 'src/b.c' ),
        ambiguity( './config.h', headers ), ambiguity( 'config.h', headers.reverse ), ambiguity( 'config.h', headers + ['x/config.h'] )
      ].map( &:last )

      expect( causes[0] ).to eq( causes[1] )
      expect( causes.uniq.length ).to eq( 5 )
    end

    it "pairs an #include with the header its line entered, and logs nothing" do
      expect(@loginator).to_not receive(:log_once)

      result = subject.reconcile_includes(
        bare: [Include.new('bar.h')], user: [UserInclude.new('foo/bar.h'), UserInclude.new('baz/bar.h')], system: [],
        test_filepath: 'test/T.c', entered: { 'bar.h' => 'baz/bar.h' }
      )

      expect( result.map( &:filepath ) ).to eq( ['baz/bar.h'] )
    end

    it "logs no NOTICE when every bare #include resolves uniquely" do
      expect(@loginator).to_not receive(:log_once)
      subject.reconcile_includes(
        bare:   [ Include.new('bar.h') ],
        user:   [ UserInclude.new('foo/bar.h') ],
        system: [],
        test_filepath: 'test/T.c'
      )
    end

    it "drops a header whose mock is also present when drop_mocked is true (the default)" do
      result = subject.reconcile_includes(
        bare:   [ Include.new('sensor.h'), Include.new('Mocksensor.h') ],
        user:   [ UserInclude.new('sensor.h'), UserInclude.new('Mocksensor.h') ],
        system: [],
        test_filepath: 'test/T.c'
      )
      expect(result.map(&:filename)).to eq(['Mocksensor.h'])
    end

    it "drops a header whose mock is named with a suffix" do
      allow(@configurator).to receive(:cmock_mock_suffix).and_return('_sfx')
      result = subject.reconcile_includes(
        bare:   [ Include.new('sensor.h'), Include.new('Mocksensor_sfx.h') ],
        user:   [ UserInclude.new('sensor.h'), UserInclude.new('Mocksensor_sfx.h') ],
        system: [],
        test_filepath: 'test/T.c'
      )
      expect(result.map(&:filename)).to eq(['Mocksensor_sfx.h'])
    end

    it "keeps a header alongside its mock when drop_mocked is false" do
      result = subject.reconcile_includes(
        bare:   [ Include.new('sensor.h'), Include.new('Mocksensor.h') ],
        user:   [ UserInclude.new('sensor.h'), UserInclude.new('Mocksensor.h') ],
        system: [],
        test_filepath: 'test/T.c',
        drop_mocked: false
      )
      expect(result.map(&:filename)).to contain_exactly('sensor.h', 'Mocksensor.h')
    end
  end

  # ===========================================================================
  describe '#preprocess_mockable_header_file' do
  # ===========================================================================

    let(:filepath) { '/src/module.h' }

    def call_it(extras: false)
      subject.preprocess_mockable_header_file(
        test:                      'test',
        filepath:                  filepath,
        directives_only_filepath:  '/build/directives_only/module.h',
        fallback:                  false,
        flags:                     [],
        include_paths:             [],
        vendor_paths:              [],
        defines:                   [],
        extras:                    extras
      )
    end

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return('/build/preprocessed/module.h')
      allow(@file_path_utils).to receive(:preprocessed_file_subpath).and_return('drivers/uart/module.h')
      allow(@file_path_utils).to receive(:form_preprocessed_includes_list_filepath).and_return('/build/includes/module.h.yml')
      allow(@includes_handler).to receive(:read_line_markers).and_return([])
      allow(@includes_handler).to receive(:extract_entered_includes).and_return({})
      allow(@includes_handler).to receive(:extract_bare_includes).and_return([])
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return([])
      allow(@includes_handler).to receive(:extract_computed_includes).and_return([])
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return([])
      allow(@includes_handler).to receive(:extract_system_includes_preprocess).and_return([])
      allow(@includes_handler).to receive(:write_includes_list)
      allow(@file_assembler).to receive(:collect_mockable_header_file_contents).and_return([['content'], [], nil])
      allow(@file_assembler).to receive(:assemble_preprocessed_header_file)
      allow(@plugin_manager).to receive(:pre_mock_preprocess)
      allow(@plugin_manager).to receive(:post_mock_preprocess)
    end

    it "returns the preprocessed filepath" do
      expect(call_it()).to eq('/build/preprocessed/module.h')
    end

    # A real search over `tree`, a list of header paths, as IncludePathinator lists a directory
    def header_search_over(paths, tree)
      return HeaderSearch.new( paths, ->(dir) { tree.select { |header| File.dirname( header ) == dir }.sort } )
    end

    # The #includes the assembled header writes, from a header preprocessed with `fallback`
    def assembled_includes(includes, search, fallback: false, header: filepath)
      allow(subject).to receive(:preprocess_file_includes_common).and_return( includes )
      written = nil
      allow(@file_assembler).to receive(:assemble_preprocessed_header_file) { |includes:, **| written = includes.map( &:to_s ) }

      subject.preprocess_mockable_header_file(
        test: 'test', filepath: header, directives_only_filepath: nil, fallback: fallback, flags: [], include_paths: [],
        vendor_paths: [], defines: [], include_search: search
      )
      return written
    end

    # CMock copies the header beside the mock under :treat_inlines :include, so its #includes
    # are written as the test's search paths reach each header
    it "spells the header's #includes through the test's search before assembling" do
      search = header_search_over( ['/src'], ['/src/drivers/foo.h'] )

      expect( assembled_includes( [UserInclude.new( '/src/drivers/foo.h' ), SystemInclude.new( 'stdint.h' )], search ) )
        .to eq( ['#include "drivers/foo.h"', '#include <stdint.h>'] )
    end

    it "hands the test's search to the extraction, which pairs same-named headers by it" do
      search = header_search_over( ['/src'], [] )
      expect(subject).to receive(:preprocess_file_includes_common).with( hash_including( include_search: search ) ).and_return( [] )

      subject.preprocess_mockable_header_file(
        test: 'test', filepath: filepath, directives_only_filepath: nil, fallback: false, flags: [], include_paths: [],
        vendor_paths: [], defines: [], include_search: search
      )
    end

    # A preprocessor's #include holds the path the compiler found its header by
    it "spells a preprocessed #include by the header the compiler found" do
      search = header_search_over( ['include', 'lib'], ['include/config.h', 'lib/include/config.h'] )

      expect( assembled_includes( [UserInclude.new( 'include/config.h' )], search ) ).to eq( ['#include "config.h"'] )
    end

    # Fallback's text scan holds an #include as written, which the compiler looks for beside the
    # header holding it before any search path
    it "spells a fallback #include by the header beside the mockable header" do
      search   = header_search_over( ['/src', '/src/drivers'], ['/src/config.h', '/src/drivers/config.h'] )
      includes = assembled_includes( [UserInclude.new( 'config.h' )], search, fallback: true, header: '/src/drivers/module.h' )

      expect( includes ).to eq( ['#include "drivers/config.h"'] )
    end

    it "fires pre_mock_preprocess before assembling and post_mock_preprocess after" do
      order = []
      allow(@plugin_manager).to receive(:pre_mock_preprocess) { order << :pre }
      allow(@file_assembler).to receive(:assemble_preprocessed_header_file) { order << :assemble }
      allow(@plugin_manager).to receive(:post_mock_preprocess) { order << :post }

      call_it()

      expect(order).to eq([:pre, :assemble, :post])
    end

    it "passes extracted contents, extras, and include guard through to assemble_preprocessed_header_file" do
      allow(@file_assembler).to receive(:collect_mockable_header_file_contents).and_return([['line1'], ['extra1'], 'MODULE_H'])

      captured = nil
      allow(@file_assembler).to receive(:assemble_preprocessed_header_file) { |**kwargs| captured = kwargs }

      call_it()

      expect(captured[:contents]).to eq(['line1'])
      expect(captured[:extras]).to eq(['extra1'])
      expect(captured[:include_guard]).to eq('MODULE_H')
    end

    # A synthetic guard is derived from this, and a basename alone would give two headers
    # sharing one name the same guard.
    it "passes the header's own mirrored namespace, not a bare basename" do
      captured = nil
      allow(@file_assembler).to receive(:assemble_preprocessed_header_file) { |**kwargs| captured = kwargs }

      call_it()

      expect(captured[:filepath]).to eq('drivers/uart/module.h')
    end

  end

  # ===========================================================================
  describe '#preprocess_partial_file' do
  # ===========================================================================

    let(:raw) { '/build/directives_only/raw/module.h' }

    def call_it(kind:, fallback:, filepath: '/src/module.h')
      subject.preprocess_partial_file(
        kind:                      kind,
        test:                      'test',
        filepath:                  filepath,
        directives_only_filepath:  raw,
        fallback:                  fallback,
        flags:                     [],
        include_paths:             [],
        vendor_paths:              [],
        defines:                   ['FOO']
      )
    end

    before do
      allow(@file_path_utils).to receive(:preprocessed_file_subpath) { |path| "sub/#{File.basename(path)}" }
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return('/build/preprocessed/module.h')
      allow(@file_path_utils).to receive(:form_preprocessed_includes_list_filepath).and_return('/build/includes/module.h.yml')
      allow(@includes_handler).to receive(:read_line_markers).and_return([])
      allow(@includes_handler).to receive(:extract_entered_includes).and_return({})
      allow(@includes_handler).to receive(:extract_bare_includes).and_return([])
      allow(@includes_handler).to receive(:extract_bare_includes_from_text).and_return([])
      allow(@includes_handler).to receive(:extract_computed_includes).and_return([])
      allow(@includes_handler).to receive(:extract_user_includes_preprocess).and_return([])
      allow(@includes_handler).to receive(:extract_user_includes_from_text).and_return([])
      allow(@includes_handler).to receive(:extract_system_includes_preprocess).and_return([])
      allow(@includes_handler).to receive(:extract_system_includes_from_text).and_return([])
      allow(@includes_handler).to receive(:write_includes_list)
      allow(@file_assembler).to receive(:collect_file_contents_fallback).and_return(['fallback content'])
      allow(@file_assembler).to receive(:collect_own_lines).and_return(['directives content'])
      allow(@file_assembler).to receive(:collect_macros_and_pragmas_fallback).and_return(['macro'])
      allow(@file_assembler).to receive(:assemble_preprocessed_header_file)
      allow(@file_assembler).to receive(:assemble_preprocessed_code_file)
    end

    # Fallback drops every `#` line from the content, so macros and pragmas come back as extras
    it 'reads the original file\'s text and recovers its macros in fallback' do
      expect(@includes_handler).to_not receive(:read_line_markers)

      call_it( kind: :header, fallback: true )

      expect(@file_assembler).to have_received(:collect_file_contents_fallback).with(source_filepath: '/src/module.h', defines: ['FOO'])
      expect(@file_assembler).to_not have_received(:collect_own_lines)
      expect(@file_assembler).to have_received(:assemble_preprocessed_header_file).with(
        hash_including( contents: ['fallback content'], extras: ['macro'] )
      )
    end

    # Directives-only output expands no macros, so nothing in it is rejoined
    it 'reads the file\'s own lines from its raw directives-only output, unjoined, when accurate' do
      call_it( kind: :header, fallback: false )

      expect(@file_assembler).to have_received(:collect_own_lines).with(source_filepath: '/src/module.h', preprocessed_filepath: raw, rejoin: false)
      expect(@file_assembler).to_not have_received(:collect_file_contents_fallback)
      expect(@file_assembler).to have_received(:assemble_preprocessed_header_file).with(
        hash_including( contents: ['directives content'], extras: [] )
      )
    end

    # The guard is derived from the header's path below its root, so two same-named headers differ
    it 'writes a header with a guard named for its path below its root' do
      call_it( kind: :header, fallback: false )

      expect(@file_assembler).to have_received(:assemble_preprocessed_header_file).with(
        hash_including( filepath: 'sub/module.h', preprocessed_filepath: '/build/preprocessed/module.h' )
      )
      expect(@file_assembler).to_not have_received(:assemble_preprocessed_code_file)
    end

    it 'writes a source without a guard' do
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).with('/src/module.c', 'test').and_return('/build/preprocessed/module.c')

      call_it( kind: :source, fallback: true, filepath: '/src/module.c' )

      expect(@file_assembler).to have_received(:assemble_preprocessed_code_file).with(
        hash_including( preprocessed_filepath: '/build/preprocessed/module.c', contents: ['fallback content'], extras: ['macro'] )
      )
      expect(@file_assembler).to_not have_received(:assemble_preprocessed_header_file)
    end

    it 'names the file\'s kind in its progress and #includes logs' do
      call_it( kind: :source, fallback: false, filepath: '/src/module.c' )

      expect(@reportinator).to have_received(:generate_module_progress).with(
        operation: 'Preprocessing source file for follow-on Partials handling', module_name: 'test', filename: 'module.c'
      )
      expect(@loginator).to have_received(:log_list).with( [], 'Discovered #includes for Partial source from /src/module.c:', Verbosity::OBNOXIOUS )
    end

    it 'returns the assembled copy\'s path and the discovered #includes' do
      assembled, includes = call_it( kind: :header, fallback: false )

      expect(assembled).to eq('/build/preprocessed/module.h')
      expect(includes).to eq([])
    end

  end

  # ===========================================================================
  describe '#preprocess_test_file' do
  # ===========================================================================

    let(:filepath) { '/test/test_module.c' }

    def call_it
      subject.preprocess_test_file(
        test:                      'test',
        filepath:                  filepath,
        directives_only_filepath:  '/build/directives_only/test_module.c',
        fallback:                  false,
        includes:                  [],
        flags:                     [],
        include_paths:             [],
        defines:                   []
      )
    end

    before do
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return('/build/preprocessed/test_module.c')
      allow(@file_assembler).to receive(:collect_test_file_contents).and_return([['content'], ['extra']])
      allow(@file_assembler).to receive(:assemble_preprocessed_code_file)
      allow(@plugin_manager).to receive(:pre_test_preprocess)
      allow(@plugin_manager).to receive(:post_test_preprocess)
    end

    it "returns the preprocessed filepath" do
      expect(call_it()).to eq('/build/preprocessed/test_module.c')
    end

    it "fires pre_test_preprocess before assembling and post_test_preprocess after" do
      order = []
      allow(@plugin_manager).to receive(:pre_test_preprocess) { order << :pre }
      allow(@file_assembler).to receive(:assemble_preprocessed_code_file) { order << :assemble }
      allow(@plugin_manager).to receive(:post_test_preprocess) { order << :post }

      call_it()

      expect(order).to eq([:pre, :assemble, :post])
    end

    it "does not extract includes again -- the caller already supplied them" do
      expect(@includes_handler).to_not receive(:extract_bare_includes)

      call_it()
    end

    it "passes the given includes straight through to assemble_preprocessed_code_file" do
      given_includes = [ UserInclude.new('a.h') ]

      captured = nil
      allow(@file_assembler).to receive(:assemble_preprocessed_code_file) { |**kwargs| captured = kwargs }

      subject.preprocess_test_file(
        test:                      'test',
        filepath:                  filepath,
        directives_only_filepath:  '/build/directives_only/test_module.c',
        fallback:                  false,
        includes:                  given_includes,
        flags:                     [],
        include_paths:             [],
        defines:                   []
      )

      expect(captured[:includes]).to eq(given_includes)
    end

  end

end
