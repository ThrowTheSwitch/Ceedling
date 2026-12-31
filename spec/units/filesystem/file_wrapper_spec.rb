# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filesystem/file_wrapper'
require 'ceedling/filesystem/project_paths'
require 'ceedling/filesystem/win_long_paths'
require 'ceedling/constants'
require 'ceedling/system_wrapper'
require 'ceedling/exceptions'

describe FileWrapper do
  before(:each) do
    @loginator    = double('loginator')
    @verbosinator = double('verbosinator')

    @file_wrapper = described_class.new({
      :loginator    => @loginator,
      :verbosinator => @verbosinator
    })

    # Debug verbosity off by default in these examples -- explicitly enabled
    # only in the origin-prefix examples below.
    allow(@verbosinator).to receive(:should_output?).with(Verbosity::DEBUG).and_return(false)
    allow(@loginator).to receive(:log)

    # Pin the platform so limit-selection is deterministic regardless of the
    # machine actually running this spec.
    allow(SystemWrapper).to receive(:windows?).and_return(false)
    allow(SystemWrapper).to receive(:macos?).and_return(false)
  end

  # Absolute paths throughout: check_path_length measures the path's absolute spelling,
  # so a relative path would pick up the test-runner's own CWD and throw off the
  # precise threshold arithmetic these examples depend on. The padding is sized off
  # the absolute spelling of '/' rather than assumed to be 1, since Windows spells a bare
  # '/' with a drive letter (e.g. "C:/") -- without probing that overhead first, lengths
  # on Windows would run a couple characters longer than intended and throw off the
  # precise threshold boundaries these examples depend on.
  def path_of_length(n)
    overhead = ProjectPaths.absolute('/').length - 1
    '/' + ('a' * (n - 1 - overhead))
  end

  describe '#check_path_length' do
    # Linux limit (4096) is the default platform pinned in before(:each) above.

    it 'logs nothing for a path well under the limit' do
      @file_wrapper.check_path_length('/short/path.c', origin: 'Test')
      expect(@loginator).not_to have_received(:log)
    end

    it 'logs a WARNING once length is within the fixed margin (25) of the limit' do
      # 4096 - 25 == 4071 -- the first length at/over threshold
      @file_wrapper.check_path_length(path_of_length(4071), origin: 'Test')
      expect(@loginator).to have_received(:log).with(any_args, Verbosity::COMPLAIN)
    end

    it 'does not yet log a WARNING one character under the margin threshold' do
      @file_wrapper.check_path_length(path_of_length(4070), origin: 'Test')
      expect(@loginator).not_to have_received(:log)
    end

    it 'logs an ERROR once length reaches the limit' do
      @file_wrapper.check_path_length(path_of_length(4096), origin: 'Test')
      expect(@loginator).to have_received(:log).with(any_args, Verbosity::ERRORS)
    end

    it 'logs an ERROR for a length beyond the limit' do
      @file_wrapper.check_path_length(path_of_length(5000), origin: 'Test')
      expect(@loginator).to have_received(:log).with(any_args, Verbosity::ERRORS)
    end

    it 'never raises regardless of path length' do
      expect { @file_wrapper.check_path_length(path_of_length(10_000), origin: 'Test') }.not_to raise_error
    end

    context 'origin prefix' do
      it 'omits the origin from the message when verbosity is below DEBUG' do
        allow(@verbosinator).to receive(:should_output?).with(Verbosity::DEBUG).and_return(false)
        @file_wrapper.check_path_length(path_of_length(5000), origin: 'FileWrapper#mkdir_tmp')
        expect(@loginator).to have_received(:log) do |message, _verbosity|
          expect(message).not_to include('FileWrapper#mkdir_tmp')
        end
      end

      it 'includes the origin in the message when verbosity is DEBUG' do
        allow(@verbosinator).to receive(:should_output?).with(Verbosity::DEBUG).and_return(true)
        @file_wrapper.check_path_length(path_of_length(5000), origin: 'FileWrapper#mkdir_tmp')
        expect(@loginator).to have_received(:log) do |message, _verbosity|
          expect(message).to include('FileWrapper#mkdir_tmp')
        end
      end
    end

    context 'platform limit selection' do
      it 'uses the Windows limit (260) when SystemWrapper.windows? is true' do
        allow(SystemWrapper).to receive(:windows?).and_return(true)
        @file_wrapper.check_path_length(path_of_length(260), origin: 'Test')
        expect(@loginator).to have_received(:log).with(any_args, Verbosity::ERRORS)
      end

      it 'does not yet flag a path under the Windows limit' do
        allow(SystemWrapper).to receive(:windows?).and_return(true)
        @file_wrapper.check_path_length(path_of_length(200), origin: 'Test')
        expect(@loginator).not_to have_received(:log)
      end

      it 'uses the macOS limit (1024) when SystemWrapper.macos? is true' do
        allow(SystemWrapper).to receive(:macos?).and_return(true)
        @file_wrapper.check_path_length(path_of_length(1024), origin: 'Test')
        expect(@loginator).to have_received(:log).with(any_args, Verbosity::ERRORS)
      end

      it 'does not yet flag a path under the macOS limit' do
        allow(SystemWrapper).to receive(:macos?).and_return(true)
        @file_wrapper.check_path_length(path_of_length(900), origin: 'Test')
        expect(@loginator).not_to have_received(:log)
      end

      it 'falls back to the Linux limit (4096) when neither Windows nor macOS' do
        @file_wrapper.check_path_length(path_of_length(4096), origin: 'Test')
        expect(@loginator).to have_received(:log).with(any_args, Verbosity::ERRORS)
      end
    end

    # A build file is created, opened, and written through separate FileWrapper calls, and
    # each checks its path. One report per path keeps a real failure from being buried.
    context 'one report per path' do
      it 'reports a long path once, whichever operation checks it' do
        path = path_of_length(5000)
        ['FileWrapper#mkdir', 'FileWrapper#open', 'FileWrapper#write'].each do |origin|
          @file_wrapper.check_path_length(path, origin: origin)
        end

        expect(@loginator).to have_received(:log).once
      end

      it 'reports a relative and an absolute spelling of one path once' do
        relative = 'b' * 5000
        @file_wrapper.check_path_length(relative, origin: 'Test')
        @file_wrapper.check_path_length(File.join(ProjectPaths.working_dir, relative), origin: 'Test')

        expect(@loginator).to have_received(:log).once
      end

      it 'reports each of two long paths' do
        @file_wrapper.check_path_length(path_of_length(5000), origin: 'Test')
        @file_wrapper.check_path_length(path_of_length(5001), origin: 'Test')

        expect(@loginator).to have_received(:log).twice
      end

      it 'remembers nothing, and takes no lock, for a path below the warning band' do
        expect(@file_wrapper.instance_variable_get(:@path_lock)).not_to receive(:synchronize)
        expect(ProjectPaths).not_to receive(:absolute)

        @file_wrapper.check_path_length('src/short/path.c', origin: 'Test')

        expect(@file_wrapper.instance_variable_get(:@path_reports)).to be_empty
      end

      it 'measures a relative path against the remembered working directory, not the process\'s' do
        expect(File).to receive(:expand_path).with('src/file.c', ProjectPaths.working_dir).and_call_original

        @file_wrapper.check_path_length('src/file.c', origin: 'Test')
      end
    end

    # :project ↳ :win_path_limit. The prober is a double; what it decides and logs is
    # specified in win_path_prober_spec.rb.
    context 'Windows path limit' do
      before(:each) do
        allow(SystemWrapper).to receive(:windows?).and_return(true)
        @logged = []
        allow(@loginator).to receive(:log) { |message, verbosity = nil, label = nil| @logged << [message, verbosity, label] }
        @prober = double('win_path_prober')
      end

      def configure(mode, long_paths: nil)
        allow(@prober).to receive(:long_paths?).and_return(long_paths) unless long_paths.nil?
        @file_wrapper.configure_win_path_limit(mode: mode, prober: @prober)
      end

      def check(length, directory: false)
        @file_wrapper.check_path_length(path_of_length(length), origin: 'Test', directory: directory)
      end

      def verbosities
        return @logged.map { |_message, verbosity, _label| verbosity }
      end

      context ':classic' do
        before(:each) { configure(:classic) }

        it 'never asks the prober' do
          expect(@prober).not_to receive(:long_paths?)
          check(300)
        end

        it 'reports a path at 260 against Windows\' limit, pointing to the setting' do
          check(300)

          expect(@logged.length).to eq( 1 )
          message, verbosity = @logged.first
          expect(verbosity).to eq( Verbosity::ERRORS )
          expect(message).to match( /Path length \(300\) reaches or exceeds Windows' 260-character limit/ )
          expect(message).to include( ':project ↳ :win_path_limit' )
        end

        it 'warns of a file path in the band below 260' do
          check(240)
          expect(verbosities).to eq( [Verbosity::COMPLAIN] )
          expect(@logged.first.first).to match( /is approaching Windows' 260-character limit/ )
        end

        it 'reports a directory past 248 as an error, though a file of that length only warns' do
          check(252, directory: true)
          check(253)

          expect(verbosities).to eq( [Verbosity::ERRORS, Verbosity::COMPLAIN] )
          expect(@logged.first.first).to match( /Directory path length \(252\) reaches or exceeds Windows' 248-character limit for directories/ )
        end
      end

      [:long_paths, :auto].each do |mode|
        context mode.inspect do
          it 'asks the prober with this mode once a path nears the classic limit' do
            configure(mode, long_paths: true)
            check(300)

            expect(@prober).to have_received(:long_paths?).with( mode )
          end

          it 'never asks the prober for a path below the warning band' do
            configure(mode, long_paths: true)
            check(200)

            expect(@prober).not_to have_received(:long_paths?)
          end

          it 'asks once, then keeps the answer' do
            configure(mode, long_paths: false)
            check(300)
            check(301)

            expect(@prober).to have_received(:long_paths?).once
          end

          it 'reports nothing below the long limit once long paths are in effect' do
            configure(mode, long_paths: true)
            check(300)
            check(252, directory: true)

            expect(@logged).to be_empty
          end

          # Windows' own path functions can't expand a path past 32,767 characters, so the
          # measured length is given rather than taken from File.expand_path on every OS
          it 'reports a path past the long limit against it' do
            configure(mode, long_paths: true)
            path = path_of_length(300)
            allow(File).to receive(:expand_path).and_call_original
            allow(File).to receive(:expand_path).with(path, ProjectPaths.working_dir).and_return('/' + ('a' * 32_799))

            @file_wrapper.check_path_length(path, origin: 'Test')

            expect(@logged.first.first).to match( /reaches or exceeds Windows' 32,767-character long path limit/ )
          end

          it 'reports against 260, without the pointer, when long paths are not in effect' do
            configure(mode, long_paths: false)
            check(300)

            expect(verbosities).to eq( [Verbosity::ERRORS] )
            expect(@logged.first.first).to match( /260-character limit/ )
            expect(@logged.first.first).not_to include( ':project ↳ :win_path_limit' )
          end
        end
      end

      it 'ignores the setting and never asks the prober on macOS and Linux' do
        allow(SystemWrapper).to receive(:windows?).and_return(false)
        expect(@prober).not_to receive(:long_paths?)
        @file_wrapper.configure_win_path_limit(mode: :auto, prober: @prober)

        check(5000)

        expect(@logged.first.first).to match( /this platform's practical limit \(4096\)/ )
      end
    end
  end

  describe '#mkdir and #mkdir_tmp' do
    it 'checks a directory it makes as a directory' do
      allow(FileUtils).to receive(:mkdir_p)
      expect(@file_wrapper).to receive(:check_path_length).with('build/dir', origin: 'FileWrapper#mkdir', directory: true)

      @file_wrapper.mkdir('build/dir')
    end

    it 'checks a temporary directory it makes as a directory' do
      allow(Dir).to receive(:mktmpdir).and_return('build/tmp123')
      expect(@file_wrapper).to receive(:check_path_length).with('build/tmp123', origin: 'FileWrapper#mkdir_tmp', directory: true)

      @file_wrapper.mkdir_tmp('tmp', 'build')
    end
  end

  # #104 -- plain FileList.new(files)/#include treats every entry as a glob pattern to
  # (re-)resolve via Dir.glob, which drops a literal `[`/`]` survivor in an already-
  # concrete filename, and can only ever match files that already exist on disk at all
  # -- wrong for a caller that already has the real, final answer in hand (e.g. an
  # object file this same build is about to create). `<<` bypasses glob interpretation
  # entirely.
  describe '#instantiate_file_list_literal' do
    it 'returns a FileList instance' do
      expect( @file_wrapper.instantiate_file_list_literal( [] ) ).to be_a( Rake::FileList )
    end

    it 'returns an empty FileList for an empty array' do
      expect( @file_wrapper.instantiate_file_list_literal( [] ).to_a ).to eq( [] )
    end

    it 'preserves every entry exactly, including a not-yet-existing path with literal [] brackets' do
      files = ['src/[legacy]/foo.c', 'build/test/out/a_test/[legacy]/foo.o']
      expect( @file_wrapper.instantiate_file_list_literal( files ).to_a ).to eq( files )
    end

    it 'preserves entry order and duplicates as given, with no glob re-resolution' do
      files = ['b.c', 'a.c', 'a.c']
      expect( @file_wrapper.instantiate_file_list_literal( files ).to_a ).to eq( files )
    end
  end

  # Retries a transient OS-level failure a few times before giving up -- covers
  # the "shell out, then immediately read/check the file that process just
  # wrote" race (sporadic Windows AV/share-lock reports, chiefly) without ever
  # masking a real, non-transient failure. Entirely stub-based: no real
  # filesystem or real timing is involved -- `sleep` is stubbed away so these
  # run instantly regardless of the configured delays, and the real-filesystem/
  # real-timing proof of this mechanism lives at the integration tier instead
  # (`spec/integration/preprocessing_transient_io_retry_spec.rb`).
  describe '#open_with_retry' do
    before(:each) do
      allow(@file_wrapper).to receive(:sleep)
    end

    it 'behaves identically to #open when nothing fails' do
      yielded = nil
      allow(File).to receive(:open).with('/f.txt', 'r').and_yield(:the_file)

      @file_wrapper.open_with_retry('/f.txt', 'r') { |f| yielded = f }

      expect(yielded).to eq(:the_file)
      expect(@file_wrapper).not_to have_received(:sleep)
    end

    it 'retries past a SystemCallError and succeeds once the underlying open stops raising' do
      call_count = 0
      allow(File).to receive(:open) do |*_args, &block|
        call_count += 1
        raise Errno::EACCES, 'transient' if call_count < 3
        block.call(:the_file)
      end

      yielded = nil
      @file_wrapper.open_with_retry('/f.txt', 'r') { |f| yielded = f }

      expect(yielded).to eq(:the_file)
      expect(call_count).to eq(3)
      expect(@file_wrapper).to have_received(:sleep).twice
    end

    it 'raises a CeedlingException naming the filepath and retry count once every retry is exhausted, and logs it' do
      allow(File).to receive(:open).and_raise(Errno::EACCES, 'still locked')

      expect { @file_wrapper.open_with_retry('/f.txt', 'r') { |f| f } }.to raise_error(CeedlingException, /\/f\.txt/)
      expect(@loginator).to have_received(:log).with(a_string_including('/f.txt'), Verbosity::ERRORS)
      # Initial attempt + one retry per configured delay.
      expect(File).to have_received(:open).exactly(FileWrapper::TRANSIENT_IO_RETRY_DELAYS.size + 1).times
    end

    it 'does not retry a non-SystemCallError raised from inside the block -- propagates immediately' do
      allow(File).to receive(:open).and_yield(:the_file)

      expect {
        @file_wrapper.open_with_retry('/f.txt', 'r') { |_f| raise ArgumentError, 'not transient' }
      }.to raise_error(ArgumentError, 'not transient')
      expect(@file_wrapper).not_to have_received(:sleep)
    end
  end

  # The removal methods are thin pass-throughs to FileUtils. These examples exist
  # for one reason: to pin that a caller's options actually arrive. #rm_r and #rm_rf
  # previously splatted an inline assignment, which replaced the caller's hash with
  # an empty one and dropped the options on the floor.
  describe 'removal delegation' do
    it 'forwards caller options through #rm_f' do
      allow(FileUtils).to receive(:rm_f)

      @file_wrapper.rm_f('/f.txt', {:noop => true})

      expect(FileUtils).to have_received(:rm_f).with('/f.txt', :noop => true)
    end

    it 'forwards caller options through #rm_r' do
      allow(FileUtils).to receive(:rm_r)

      @file_wrapper.rm_r('/dir', {:force => true})

      expect(FileUtils).to have_received(:rm_r).with('/dir', :force => true)
    end

    it 'forwards caller options through #rm_rf' do
      allow(FileUtils).to receive(:rm_rf)

      @file_wrapper.rm_rf('/dir', {:secure => true})

      expect(FileUtils).to have_received(:rm_rf).with('/dir', :secure => true)
    end
  end

  # #mv would move a file into a destination directory; #rename must not
  describe '#rename' do
    it 'renames with File.rename, not FileUtils.mv' do
      allow(File).to receive(:rename)
      allow(FileUtils).to receive(:mv)

      @file_wrapper.rename('/a.tmp', '/a.yml')

      expect(File).to have_received(:rename).with('/a.tmp', '/a.yml')
      expect(FileUtils).not_to have_received(:mv)
    end
  end

  describe '#exist_with_retry?' do
    before(:each) do
      allow(@file_wrapper).to receive(:sleep)
    end

    it 'returns true immediately when the file exists on the first check' do
      allow(File).to receive(:exist?).with('/f.txt').and_return(true)

      expect(@file_wrapper.exist_with_retry?('/f.txt')).to be true
      expect(@file_wrapper).not_to have_received(:sleep)
    end

    it 'returns true once a later check sees the file' do
      call_count = 0
      allow(File).to receive(:exist?) do
        call_count += 1
        call_count >= 3
      end

      expect(@file_wrapper.exist_with_retry?('/f.txt')).to be true
      expect(call_count).to eq(3)
    end

    it 'returns false, and logs a NOTICE naming the filepath, only once every attempt misses' do
      allow(File).to receive(:exist?).and_return(false)

      expect(@file_wrapper.exist_with_retry?('/f.txt')).to be false
      expect(@loginator).to have_received(:log).with(a_string_including('/f.txt'), Verbosity::NORMAL)
      # Initial check + one retry per configured delay.
      expect(File).to have_received(:exist?).exactly(FileWrapper::TRANSIENT_IO_RETRY_DELAYS.size + 1).times
    end
  end

  # The hash leads every generated include guard. It is computed from the name exactly as
  # given, so names that fold to the same readable stem still receive distinct guards.
  describe '.include_guard_hash' do
    it 'yields the first eight hex digits of the name\'s SHA-256 digest, uppercased' do
      expect( FileWrapper.include_guard_hash('config.h') ).to eq('DBA8F242')
      expect( FileWrapper.include_guard_hash('drivers/uart/config.h') ).to eq('2B4E27AE')
    end

    it 'treats a backslash separator as a forward slash' do
      expect( FileWrapper.include_guard_hash('drivers\\uart\\config.h') )
        .to eq( FileWrapper.include_guard_hash('drivers/uart/config.h') )
    end

    it 'distinguishes names that differ only in punctuation or case' do
      expect( FileWrapper.include_guard_hash('a-b.h') ).to_not eq( FileWrapper.include_guard_hash('a_b.h') )
      expect( FileWrapper.include_guard_hash('Foo.h') ).to_not eq( FileWrapper.include_guard_hash('foo.h') )
    end
  end

  # Guards a reconstructed or generated header against double inclusion. The fixed hash
  # makes the formatting expectations below exact.
  describe '.generate_include_guard' do
    before(:each) do
      allow(FileWrapper).to receive(:include_guard_hash).and_return('0123ABCD')
    end

    it 'derives a guard from a bare filename' do
      expect( FileWrapper.generate_include_guard('config.h') ).to eq('GEN0123ABCD_CONFIG_H_CEEDLING')
    end

    it 'hashes the name exactly as given' do
      FileWrapper.generate_include_guard('drivers\\uart\\config.h')

      expect(FileWrapper).to have_received(:include_guard_hash).with('drivers\\uart\\config.h')
    end

    it 'folds a path into the readable stem' do
      expect( FileWrapper.generate_include_guard('drivers/uart/config.h') )
        .to eq('GEN0123ABCD_DRIVERS_UART_CONFIG_H_CEEDLING')
    end

    it 'folds a backslash separator too' do
      expect( FileWrapper.generate_include_guard('drivers\\uart\\config.h') )
        .to eq('GEN0123ABCD_DRIVERS_UART_CONFIG_H_CEEDLING')
    end

    it 'strips only the extension, keeping a dotted filename otherwise intact' do
      expect( FileWrapper.generate_include_guard('abc-XYZ.v2.h') )
        .to eq('GEN0123ABCD_ABC_XYZ_V2_H_CEEDLING')
    end

    it 'collapses runs of separators and underscores into single underscores' do
      expect( FileWrapper.generate_include_guard('../_lib--core/__x_.h') )
        .to eq('GEN0123ABCD_LIB_CORE_X_H_CEEDLING')
    end

    # A name of only separators and an extension leaves nothing to fold into the stem
    it 'omits an empty stem rather than doubling an underscore' do
      ['.h', '_.h', '--.h'].each do |name|
        expect( FileWrapper.generate_include_guard(name) ).to eq('GEN0123ABCD_H_CEEDLING')
      end
    end
  end

  describe '.generate_partial_macro' do
    it 'names a macro for a generated Partial header by its role' do
      expect( FileWrapper.generate_partial_macro( 'WANTED', 'drivers/ceedling_partial_sensor_types.h' ) )
        .to eq( "CEEDLING_PARTIAL_WANTED_#{FileWrapper.include_guard_hash( 'drivers/ceedling_partial_sensor_types.h' )}_SENSOR_TYPES" )
    end

    it 'tells apart headers that differ only by directory' do
      macros = %w[spi uart].map { |dir| FileWrapper.generate_partial_macro( 'WANTED', "#{dir}/ceedling_partial_config_types.h" ) }

      expect( macros.uniq.size ).to eq( 2 )
    end

    it 'folds what C allows in no identifier, leaving no double underscore' do
      expect( FileWrapper.generate_partial_macro( 'WANTED', 'ceedling_partial__my--uart.v2_types.h' ) ).to end_with( '_MY_UART_V2_TYPES' )
    end
  end

  # Properties every generated guard holds with its real hash. C reserves identifiers
  # beginning with an underscore and an uppercase letter or with a double underscore
  # (C99 7.1.3), and C++ reserves any identifier containing a double underscore. C90
  # guarantees only 31 significant characters in a macro name, and C99 only 63 (MISRA
  # C:2012 Rule 5.4), so guards for different names differ within their first eleven.
  describe 'generated include guard properties' do
    names = ['config.h', 'drivers/uart/config.h', 'drivers/spi/config.h', '../_lib--core/__x_.h',
             '.h', 'a-b.h', 'a_b.h', 'Foo.h', 'foo.h']

    it 'opens with GEN and eight uppercase hex digits and closes with _CEEDLING' do
      names.each do |name|
        expect( FileWrapper.generate_include_guard(name) ).to match( /\AGEN[0-9A-F]{8}_\w+_CEEDLING\z/ )
      end
    end

    it 'never contains a double underscore' do
      names.each { |name| expect( FileWrapper.generate_include_guard(name) ).to_not include('__') }
    end

    it 'is unique within its first eleven characters across distinct names' do
      leads = names.map { |name| FileWrapper.generate_include_guard(name)[0, 11] }

      expect( leads.uniq.size ).to eq(names.size)
    end

    it 'is recognized by the generated include guard pattern' do
      names.each do |name|
        expect( FileWrapper.generate_include_guard(name) ).to match( GENERATED_INCLUDE_GUARD_PATTERN )
      end
    end
  end

  # Complements #directory_listing for the one case a glob cannot serve: matching a
  # filename whose capitalization is unknown. Callers apply their own case insensitive
  # pattern to these names, since File::FNM_CASEFOLD has no effect in Dir.glob and a
  # lowercase glob pattern therefore matches LICENSE.txt only where the filesystem
  # itself happens to be case insensitive.
  describe '#directory_entries' do
    it 'returns the names within a directory, sorted' do
      allow(Dir).to receive(:children).with('/some/dir').and_return(['b.txt', 'a.txt'])

      expect( @file_wrapper.directory_entries('/some/dir') ).to eq(['a.txt', 'b.txt'])
    end

    it 'returns bare entry names rather than paths, so a pattern can anchor on them' do
      allow(Dir).to receive(:children).with('/some/dir').and_return(['LICENSE'])

      expect( @file_wrapper.directory_entries('/some/dir') ).to eq(['LICENSE'])
    end

    it 'returns an empty list for an empty directory' do
      allow(Dir).to receive(:children).with('/empty').and_return([])

      expect( @file_wrapper.directory_entries('/empty') ).to eq([])
    end
  end
end
