# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/generators/generator'
require 'ceedling/tools/tool_executor'
require 'ceedling/exceptions'
require 'ceedling/c_extractor/c_extractor_types'
require 'ceedling/partials/carry_plan'
require 'ceedling/constants'

# Scoped to Generator#generate_object_file_c's choice of which file the compiler receives and how
# it reports a failure, and to where Generator#generate_mock has CMock write a mock.
describe Generator do
  before(:each) do
    @tool_executor  = double('tool_executor')
    @plugin_manager = double('plugin_manager')

    allow(@tool_executor).to receive(:build_command_line).and_return( { line: 'gcc', options: {} } )
    allow(@tool_executor).to receive(:exec).and_return( { output: '', exit_code: 0 } )
    allow(@plugin_manager).to receive(:pre_compile_execute)
    allow(@plugin_manager).to receive(:post_compile_execute)

    @collaborators = collaborators = [
      :configurator, :generator_helper, :generator_mocks, :generator_test_results,
      :generator_test_results_backtrace, :generator_partials, :test_context_extractor,
      :file_finder, :file_path_utils, :reportinator, :loginator, :test_runner_manager,
      :system_wrapper, :file_wrapper
    ].to_h { |name| [name, double( name.to_s ).as_null_object] }

    @generator_mocks = double('generator_mocks')
    @cmock           = double('cmock', setup_mocks: nil)
    allow(@generator_mocks).to receive(:build_configuration).and_return( {} )
    allow(@generator_mocks).to receive(:manufacture).and_return( @cmock )
    allow(@plugin_manager).to receive(:pre_mock_generate)
    allow(@plugin_manager).to receive(:post_mock_generate)

    @generator = described_class.new(
      collaborators.merge( tool_executor: @tool_executor, plugin_manager: @plugin_manager, generator_mocks: @generator_mocks )
    )
  end

  def compile(**extra)
    @generator.generate_object_file_c(
      tool: :compiler, module_name: 'test_gpio', context: :test,
      source: 'src/gpio.c', object: 'build/gpio.o', **extra
    )
  end

  describe '#mock_generator_name' do
    it 'names the class that writes each mock' do
      allow(@generator_mocks).to receive(:generator_name).and_return( 'CMock' )

      expect( @generator.mock_generator_name ).to eq( 'CMock' )
    end
  end

  describe '#generate_object_file_c' do
    it 'hands the compiler the source itself by default' do
      compile()

      expect(@tool_executor).to have_received(:build_command_line).with( :compiler, [], 'src/gpio.c', any_args )
    end

    # An isolated copy is what compiles, but plugins and logs report the real source.
    it 'hands the compiler compile_source while plugins still see the original source' do
      compile( compile_source: 'build/tmp1/gpio.c' )

      expect(@tool_executor).to have_received(:build_command_line).with( :compiler, [], 'build/tmp1/gpio.c', any_args )
      expect(@plugin_manager).to have_received(:pre_compile_execute).with( hash_including( source: 'src/gpio.c' ) )
      expect(@plugin_manager).to have_received(:post_compile_execute).with( hash_including( source: 'src/gpio.c' ) )
    end

    it 'logs its progress line at NORMAL verbosity by default, and at the verbosity asked for' do
      allow(@collaborators[:reportinator]).to receive(:generate_module_progress).and_return( 'Compiling gpio.c...' )
      compile()
      compile( verbosity: Verbosity::OBNOXIOUS )

      expect(@collaborators[:loginator]).to have_received(:log).with( 'Compiling gpio.c...', Verbosity::NORMAL ).ordered
      expect(@collaborators[:loginator]).to have_received(:log).with( 'Compiling gpio.c...', Verbosity::OBNOXIOUS ).ordered
    end
  end

  # A compile whose failure may not stand must differ from an ordinary one in nothing but the
  # exit status. A real ToolExecutor runs over a doubled shell, so the two can be compared.
  describe '#generate_object_file_c with record_failure: false' do
    let(:shell)    { double( 'system_wrapper' ) }
    let(:logged)   { [] }
    let(:hooked)   { [] }
    let(:tool)     { { name: 'default_test_compiler', executable: 'gcc', arguments: ['-c', '${1}', '-o', '${2}'] } }
    let(:compiler) do
      helper = double( 'tool_executor_helper', osify_path_separators: 'gcc', stderr_redirect_cmdline_append: nil )
      allow(helper).to receive(:log_results) { |line, result| logged << [line, result[:exit_code]] }
      executor = ToolExecutor.new(
        tool_executor_helper: helper, loginator: double( 'loginator' ).as_null_object, verbosinator: double( 'verbosinator' ),
        system_wrapper: shell, ruby_expandinator: double( 'ruby_expandinator' ).tap { |ruby| allow(ruby).to receive(:expand) { |text, **| text } }
      )
      described_class.new( @collaborators.merge( tool_executor: executor, plugin_manager: @plugin_manager, generator_mocks: @generator_mocks ) )
    end

    before(:each) do
      allow(@plugin_manager).to receive(:post_compile_execute) { |arg_hash| hooked << arg_hash.dup }
    end

    # Reports a process that ended with `status`, as SystemWrapper#shell_capture3 does. A nil status is a signal's.
    def process_ends_with(status)
      process = double( 'status', exitstatus: status, success?: status.nil? ? nil : status.zero? )
      allow(shell).to receive(:shell_capture3) do |boom:, **|
        { output: +'gpio.c:1: error', stdout: 'out', stderr: 'err', status: process, exit_code: boom ? status : 0 }
      end
    end

    def run_compiler(**extra)
      compiler.generate_object_file_c(
        tool: tool, module_name: 'test_gpio', context: :test, source: 'src/gpio.c', object: 'build/gpio.o', **extra
      )
      return nil
    rescue ShellException => e
      return e
    end

    def untimed(shell_result)
      return shell_result.reject { |key, _| key == :time }
    end

    { 'an ordinary failure' => 1, 'an unusual status' => 42, 'a signal' => nil }.each do |ending, status|
      it "raises, logs and tells the plugins what an ordinary compile does after #{ending}" do
        process_ends_with( status )
        ordinary, unrecorded = run_compiler, run_compiler( record_failure: false )

        expect(ordinary.message).to include( "exit code [#{status}]", "'Default Test Compiler' (gcc)", 'Executed Command: gcc -c src/gpio.c -o build/gpio.o' )
        expect(unrecorded.message).to eq( ordinary.message )
        expect(untimed( unrecorded.shell_result )).to eq( untimed( ordinary.shell_result ) )
        expect(logged).to eq( [['gcc -c src/gpio.c -o build/gpio.o', status]] * 2 )
        expect(hooked.map { |arg_hash| arg_hash[:shell_result][:exit_code] }).to eq( [status, status] )
      end
    end

    it 'does the same for a compiler that cannot be started' do
      allow(shell).to receive(:shell_capture3).and_raise( Errno::ENOENT, 'gcc' )
      ordinary, unrecorded = run_compiler, run_compiler( record_failure: false )

      expect(ordinary.message).to include( 'No such file or directory' )
      expect(unrecorded.message).to eq( ordinary.message )
      expect(unrecorded.shell_result).to eq( {} )
      expect(hooked.map { |arg_hash| arg_hash[:shell_result] }).to eq( [{}, {}] )
    end

    it 'raises nothing when the compiler succeeds' do
      process_ends_with( 0 )

      expect(run_compiler( record_failure: false )).to be_nil
      expect(hooked.first[:shell_result]).to include( exit_code: 0 )
    end

    # `boom` is what has SystemWrapper set the command's exit status
    it 'runs the shell without boom, where an ordinary compile runs it with' do
      process_ends_with( 1 )
      run_compiler
      run_compiler( record_failure: false )

      expect(shell).to have_received(:shell_capture3).with( hash_including( boom: true ) ).ordered
      expect(shell).to have_received(:shell_capture3).with( hash_including( boom: false ) ).ordered
    end

    it 'tells the plugins nothing of either option' do
      process_ends_with( 0 )
      run_compiler
      run_compiler( record_failure: false, verbosity: Verbosity::OBNOXIOUS )

      expect(hooked[1].keys).to eq( hooked[0].keys )
      expect(hooked[1].keys).not_to include( :record_failure, :verbosity )
    end
  end

  describe '#generate_executable_file' do
    it 'links what a `pre_link_execute` hook leaves in the list of objects' do
      allow(@plugin_manager).to receive(:pre_link_execute) { |arg_hash| arg_hash[:objects] << '"extra.o"' }
      allow(@plugin_manager).to receive(:post_link_execute)

      @generator.generate_executable_file( :linker, :test, ['"a.o"'], [], 'a_test.out' )

      expect(@tool_executor).to have_received(:build_command_line).with( :linker, [], ['"a.o"', '"extra.o"'], 'a_test.out', '', [], [] )
    end

    it 'links the list a `pre_link_execute` hook puts in place of the objects' do
      allow(@plugin_manager).to receive(:pre_link_execute) { |arg_hash| arg_hash[:objects] = ['"other.o"'] }
      allow(@plugin_manager).to receive(:post_link_execute)

      @generator.generate_executable_file( :linker, :test, ['"a.o"'], [], 'a_test.out' )

      expect(@tool_executor).to have_received(:build_command_line).with( :linker, [], ['"other.o"'], 'a_test.out', '', [], [] )
    end
  end

  describe '#generate_partial_implementation' do
    it 'hands the carry plan and both Partials settings to Partial generation' do
      plan = Partials::CarryPlan.new

      @generator.generate_partial_implementation(
        test: 'test_engine', partial: 'engine', function_definitions: [], source_includes: [],
        header_includes: [], c_module: CExtractorTypes::CModule.new,
        output_path: 'build/partials', carry: plan, suppress_redundant_decls: false, extern_variables: :test
      )

      expect(@collaborators[:generator_partials]).to have_received(:generate_implementation).with(
        hash_including( carry: plan, suppress_redundant_decls: false, extern_variables: :test )
      )
    end
  end

  describe '#generate_test_results' do
    before(:each) do
      allow(@collaborators[:generator_helper]).to receive(:test_crash?).and_return( false )
      allow(@collaborators[:test_runner_manager]).to receive(:collect_cmdline_args).and_return( ['-n test_a'] )
      allow(@plugin_manager).to receive(:pre_test_fixture_execute)
      allow(@plugin_manager).to receive(:post_test_fixture_execute)
    end

    # A fixture tool that wraps the test executable runs it as its own last argument
    it 'hands the fixture tool Unity\'s test case filters after its own arguments' do
      @generator.generate_test_results(
        tool: :fixture, context: :test, test_name: 'test_a', test_filepath: 'test/test_a.c',
        executable: 'build/test_a.out', result: 'build/test_a.pass'
      )

      expect(@tool_executor).to have_received(:build_command_line).with( :fixture, [], 'build/test_a.out', trailing: ['-n test_a'] )
    end
  end

  describe '#generate_test_results with a crash' do
    let(:backtrace) { @collaborators[:generator_test_results_backtrace] }
    let(:results)   { @collaborators[:generator_test_results] }

    def run(tool: :fixture, use_backtrace: :none, explanation: nil, details: nil, heading: nil)
      allow(@collaborators[:configurator]).to receive(:project_config_hash).and_return( { project_use_backtrace: use_backtrace } )
      allow(@plugin_manager).to receive(:explain_test_crash) do |arg_hash|
        arg_hash[:explanation] = explanation
        arg_hash[:explanation_details] = details
        arg_hash[:explanation_heading] = heading
      end

      @generator.generate_test_results(
        tool: tool, context: :test, test_name: 'test_a', test_filepath: 'test/test_a.c',
        executable: 'build/test_a.out', result: 'build/test_a.pass'
      )
    end

    before(:each) do
      allow(@collaborators[:generator_helper]).to receive(:test_crash?).and_return( true )
      allow(@collaborators[:test_context_extractor]).to receive(:lookup_test_cases).and_return( [] )
      allow(results).to receive(:filter_test_cases) { |cases| cases }
      allow(@plugin_manager).to receive(:pre_test_fixture_execute)
      allow(@plugin_manager).to receive(:post_test_fixture_execute)
    end

    it 'fails a crashed test with the cause a plugin names for it' do
      run( explanation: 'ASan heap-buffer-overflow at src/a.c:9' )
      expect(results).to have_received(:create_crash_failure).with( 'test_a.c', anything, [], message: 'ASan heap-buffer-overflow at src/a.c:9' )
    end

    it 'fails a crashed test with the cause\'s details alongside it' do
      run( explanation: 'ASan heap-buffer-overflow at src/a.c:9', details: ['Boom log: x.log'] )
      expect(results).to have_received(:create_crash_failure).with( 'test_a.c', anything, [], message: 'ASan heap-buffer-overflow at src/a.c:9 (Boom log: x.log)' )
    end

    it 'logs a plugin\'s explanation in place of the generic crash notice' do
      run( explanation: 'ASan heap-buffer-overflow at src/a.c:9', details: ['Boom log: x.log'], heading: 'was stopped by a sanitizer finding' )

      explanation = { heading: 'was stopped by a sanitizer finding', cause: 'ASan heap-buffer-overflow at src/a.c:9', details: ['Boom log: x.log'] }
      expect(@collaborators[:generator_helper]).to have_received(:log_explained_crash).with( 'build/test_a.out', explanation )
      expect(@collaborators[:generator_helper]).not_to have_received(:log_test_results_crash)
    end

    it 'logs the generic crash notice when no plugin names a cause' do
      run()
      expect(@collaborators[:generator_helper]).to have_received(:log_test_results_crash)
      expect(@collaborators[:generator_helper]).not_to have_received(:log_explained_crash)
    end

    it 'tells the plugins which explanation reaches the crash notice' do
      notices = []
      allow(@collaborators[:configurator]).to receive(:project_config_hash).and_return( { project_use_backtrace: :none } )
      allow(@plugin_manager).to receive(:explain_test_crash) { |arg_hash| notices << arg_hash[:crash_notice] }
      @generator.generate_test_results(
        tool: :fixture, context: :test, test_name: 'test_a', test_filepath: 'test/test_a.c', executable: 'build/test_a.out', result: 'build/test_a.pass'
      )
      expect(notices).to eq( [true] )
    end

    it 'asks the plugins once for a crash without backtraces' do
      run( explanation: 'ASan heap-buffer-overflow at src/a.c:9' )
      expect(@plugin_manager).to have_received(:explain_test_crash).once
    end

    it 'fails a crashed test as a crash when no plugin names a cause' do
      run()
      expect(results).to have_received(:create_crash_failure).with( 'test_a.c', anything, [], message: 'Test executable crashed' )
    end

    it 'has each simple backtrace rerun explained by the plugins' do
      run( use_backtrace: :simple )
      expect(backtrace).to have_received(:do_simple).with( 'test_a.c', 'build/test_a.out', anything, [], tool: :fixture, explain: kind_of(Proc) )
    end

    # GH #1364: same-named tests keep separate gdb logs
    it 'places gdb backtraces by the test name' do
      run( use_backtrace: :gdb )
      expect(backtrace).to have_received(:do_gdb).with( 'test_a.c', 'build/test_a.out', anything, [], context: :test, test_name: 'test_a' )
    end

    # A tool that runs the reruns itself can't run under gdb
    it 'falls back to simple backtraces, with a notice, for a fixture tool that runs its own reruns' do
      run( tool: { name: 'wrapper', backtrace_rerun: true }, use_backtrace: :gdb )

      expect(backtrace).to have_received(:do_simple)
      expect(backtrace).not_to have_received(:do_gdb)
      expect(@collaborators[:loginator]).to have_received(:log).with( /:use_backtrace .*:gdb.*:simple/, Verbosity::NORMAL )
    end
  end

  # Test fixtures crash independently, but the fallback is the same for all of them
  describe 'the :gdb fallback notice' do
    before(:each) do
      allow(@collaborators[:generator_helper]).to receive(:test_crash?).and_return( true )
      allow(@collaborators[:test_context_extractor]).to receive(:lookup_test_cases).and_return( [] )
      allow(@collaborators[:generator_test_results]).to receive(:filter_test_cases) { |cases| cases }
      allow(@collaborators[:configurator]).to receive(:project_config_hash).and_return( { project_use_backtrace: :gdb } )
      allow(@plugin_manager).to receive(:pre_test_fixture_execute)
      allow(@plugin_manager).to receive(:post_test_fixture_execute)
      allow(@plugin_manager).to receive(:explain_test_crash)
    end

    def crash(test)
      @generator.generate_test_results(
        tool: { name: 'wrapper', backtrace_rerun: true }, context: :sanitize, test_name: test, test_filepath: "test/#{test}.c",
        executable: "build/#{test}.out", result: "build/#{test}.pass"
      )
    end

    it 'is logged once for a build with several crashes, though each falls back' do
      crash( 'test_a' )
      crash( 'test_b' )

      expect(@collaborators[:generator_test_results_backtrace]).to have_received(:do_simple).twice
      expect(@collaborators[:loginator]).to have_received(:log).with( /:use_backtrace .*:gdb.*:simple/, Verbosity::NORMAL ).once
    end

    it 'tells the crash notice that :gdb can\'t be used' do
      crash( 'test_a' )
      expect(@collaborators[:generator_helper]).to have_received(:log_test_results_crash).with( 'build/test_a.out', anything, :simple, gdb_unavailable: true )
    end
  end

  # On macOS, startup can find gdb unable to attach and fall back to :simple backtraces
  describe 'crash advice after startup ruled out :gdb' do
    before(:each) do
      allow(@collaborators[:generator_helper]).to receive(:test_crash?).and_return( true )
      allow(@collaborators[:test_context_extractor]).to receive(:lookup_test_cases).and_return( [] )
      allow(@collaborators[:generator_test_results]).to receive(:filter_test_cases) { |cases| cases }
      allow(@collaborators[:configurator]).to receive(:project_config_hash).and_return( { project_use_backtrace: :simple } )
      allow(@plugin_manager).to receive(:pre_test_fixture_execute)
      allow(@plugin_manager).to receive(:post_test_fixture_execute)
      allow(@plugin_manager).to receive(:explain_test_crash)
    end

    def crash(state)
      allow(@collaborators[:configurator]).to receive(:gdb_backtrace_state).and_return( state )
      @generator.generate_test_results(
        tool: :fixture, context: :test, test_name: 'test_a', test_filepath: 'test/test_a.c', executable: 'build/test_a.out', result: 'build/test_a.pass'
      )
    end

    it 'tells the crash notice that :gdb can\'t be used' do
      crash( :fell_back )
      expect(@collaborators[:generator_helper]).to have_received(:log_test_results_crash).with( 'build/test_a.out', anything, :simple, gdb_unavailable: true )
    end

    it 'leaves the advice to the crash notice when startup never asked about gdb' do
      crash( :unknown )
      expect(@collaborators[:generator_helper]).to have_received(:log_test_results_crash).with( 'build/test_a.out', anything, :simple, gdb_unavailable: false )
    end
  end

  describe '#generate_mock' do
    def generate(**extra)
      @generator.generate_mock(
        context: :test, mock: :mock_config, test: 'test_both', input_filepath: 'src/drivers/uart/config.h',
        output_path: 'build/test/mocks/test_both/drivers/uart', mock_root: 'build/test/mocks/test_both/drivers/uart', **extra
      )
    end

    it 'has CMock write straight into the mock\'s directory without a folder' do
      generate()

      expect(@generator_mocks).to have_received(:build_configuration).with( 'build/test/mocks/test_both/drivers/uart', overrides: {} )
      expect(@cmock).to have_received(:setup_mocks).with( 'src/drivers/uart/config.h', nil )
    end

    # CMock writes below its root at the folder
    it 'roots CMock where it is told and hands it the folder, which names the mock' do
      generate( folder: 'drivers/uart', mock_root: 'build/test/mocks/test_both' )

      expect(@generator_mocks).to have_received(:build_configuration).with( 'build/test/mocks/test_both', overrides: {} )
      expect(@cmock).to have_received(:setup_mocks).with( 'src/drivers/uart/config.h', 'drivers/uart' )
    end

    it 'still reports the mock\'s own directory to plugins' do
      generate( folder: 'drivers/uart', mock_root: 'build/test/mocks/test_both' )

      expect(@plugin_manager).to have_received(:pre_mock_generate).with( hash_including( output_path: 'build/test/mocks/test_both/drivers/uart' ) )
    end
  end
  # Windows' Installer Detection would otherwise demand administrator rights for some names
  describe '#generate_test_executable_manifest' do
    let(:file_wrapper) { @collaborators[:file_wrapper] }
    let(:loginator)    { @collaborators[:loginator] }

    def generate(test_filepath: 'test/test_a.c', windows: true, existing: nil)
      allow(@collaborators[:system_wrapper]).to receive(:windows?).and_return( windows )
      allow(file_wrapper).to receive(:exist?).and_return( !existing.nil? )
      allow(file_wrapper).to receive(:read).and_return( existing )
      allow(file_wrapper).to receive(:write)
      allow(loginator).to receive(:log)
      @generator.generate_test_executable_manifest( executable: 'build/test_a.exe', test_filepath: test_filepath )
    end

    it 'writes the manifest beside the executable on Windows' do
      generate()
      expect(file_wrapper).to have_received(:write).with( 'build/test_a.exe.manifest', TEST_EXECUTABLE_MANIFEST )
    end

    it 'writes nothing elsewhere' do
      generate( windows: false )
      expect(file_wrapper).not_to have_received(:write)
    end

    it 'leaves an identical manifest alone' do
      generate( existing: TEST_EXECUTABLE_MANIFEST )
      expect(file_wrapper).not_to have_received(:write)
    end

    it 'replaces a manifest that differs' do
      generate( existing: '<assembly/>' )
      expect(file_wrapper).to have_received(:write).with( 'build/test_a.exe.manifest', TEST_EXECUTABLE_MANIFEST )
    end

    it 'notes a test filename Windows recognizes as an installer' do
      generate( test_filepath: 'test/test_SetUp_parser.c' )
      expect(loginator).to have_received(:log).with(
        "Ceedling wrote a manifest beside the test executable for 'test/test_SetUp_parser.c', so that it runs without administrator " \
        'privileges. Windows takes an executable for an installer when its name holds install, setup, update or patch. ' \
        'Your toolchain may already embed such a manifest.',
        Verbosity::COMPLAIN
      )
    end

    it 'notes nothing for an ordinary test filename' do
      generate()
      expect(loginator).not_to have_received(:log).with( anything, Verbosity::COMPLAIN )
    end

    it 'notes nothing off Windows' do
      generate( test_filepath: 'test/test_patch.c', windows: false )
      expect(loginator).not_to have_received(:log)
    end
  end
end
