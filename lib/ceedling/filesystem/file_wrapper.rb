# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'rubygems'
require 'rake' # for FileList
require 'fileutils'
require 'pathname'
require 'tmpdir'
# Generated include guards are built inside parallel worker threads. Loading SHA-256 here,
# once and single-threaded, settles the class before any thread first reaches for it,
# which Digest's lazy autoload does not survive under contention.
require 'digest/sha2'
require 'set'
require 'ceedling/c_identifier'
require 'ceedling/constants'
require 'ceedling/system_wrapper'
require 'ceedling/exceptions'
require 'ceedling/filesystem/file_tree'
require 'ceedling/filesystem/project_paths'
require 'ceedling/filesystem/win_long_paths'
require 'ceedling/filesystem/win_path_limit'
require 'ceedling/paths/path_list'


class FileWrapper

  constructor :loginator, :verbosinator

  # The paths already reported by check_path_length. Only a path in the warning band or past
  # the limit is ever recorded, so the record holds the few long paths a build makes, not
  # every path it checks.
  #
  # The Windows path limit starts as the classic one. Setup configures it once the
  # project's configuration exists (see #configure_win_path_limit). Whether long paths are
  # in effect stays unknown until a path first nears the classic limit and the prober answers.
  def setup
    @path_reports   = Set.new
    @path_lock      = Mutex.new
    @win_path_limit = :classic
    @prober         = nil
    @long_paths     = nil
  end

  # :project ↳ :win_path_limit, and the WinPathProber that decides whether long paths are in
  # effect for it
  def configure_win_path_limit(mode:, prober:)
    @win_path_limit = mode
    @prober         = prober
  end

  # Platform practical filepath length ceilings, used only as a diagnostic heuristic --
  # neither Ruby nor the host OS exposes a portable, runtime-queryable API for this.
  # POSIX pathconf(2) is the real mechanism (PATH_MAX can vary by filesystem/mount
  # point, so it's a per-path query, not a system-wide sysconf() value), but Ruby's Etc
  # module defines the PC_PATH_MAX/PC_NAME_MAX pathconf constants without exposing a
  # pathconf method to use them. Windows has no Ruby-accessible equivalent at all
  # without an FFI dependency. These are the stable, documented OS/libc defaults
  # instead: Windows' legacy MAX_PATH, and macOS/Linux's PATH_MAX from their own libc
  # headers (a project can opt into longer paths on some platforms, but that's not
  # safely assumable here, so these stay conservative).
  PATH_LENGTH_LIMITS = {
    windows: WinLongPaths::LIMITS[:classic],
    macos:   1024,
    linux:   4096,
  }.freeze unless const_defined?(:PATH_LENGTH_LIMITS, false)

  # The leading, uniquely identifying portion of a generated include guard: the first eight
  # hex digits of the SHA-256 digest of `name`, uppercased. Backslashes count as forward
  # slashes, so a header receives the same hash on every platform. The hash comes from the
  # name as given, before any folding, so names differing only in case or punctuation
  # still differ here.
  def self.include_guard_hash(name)
    digest = Digest::SHA256.hexdigest( name.tr('\\', '/') )

    return digest[0, GENERATED_INCLUDE_GUARD_HASH_LENGTH].upcase
  end

  # drivers/uart/config.h --> GEN2B4E27AE_DRIVERS_UART_CONFIG_H_CEEDLING
  #
  # A guard carries its distinguishing hash within its first eleven characters. C90
  # guarantees only 31 significant characters in a macro name and C99 only 63, and MISRA
  # C:2012 Rule 5.4 asks macro names to differ within those limits; guards for different
  # names differ inside any of them, barring a collision of the eight-digit hash.
  #
  # The guard opens with the letter G. A hash alone could open with a digit, which no
  # identifier may, or with E and a digit or uppercase letter, a form C reserves for
  # <errno.h>. No reserved C or POSIX prefix opens with GEN (POSIX's GLOB_ and gl_ are
  # the nearest), and GEN says what the guard belongs to. Neither does any guard begin with
  # an underscore, a form C reserves with an uppercase letter or second underscore
  # following (C99 7.1.3).
  #
  # The readable stem folds in whatever path `name` carries, each run of non-word
  # characters and underscores becoming one underscore. Underscores stay single, since C++
  # reserves any identifier holding a double underscore, and a name contributing nothing
  # drops out of the join.
  # The trailing _CEEDLING lets Ceedling recognize its own guards by a pattern anchored
  # at both ends (GENERATED_INCLUDE_GUARD_PATTERN).
  def self.generate_include_guard(name)
    base = name.sub(/\.[^.\/\\]*\z/, '') # Remove any extension, keeping any path
    base = CIdentifier.fold( base ).squeeze('_').delete_prefix('_').delete_suffix('_')

    head = GENERATED_INCLUDE_GUARD_PREFIX + include_guard_hash( name )

    return [head, base.upcase, 'H'].reject(&:empty?).join('_') + GENERATED_INCLUDE_GUARD_SUFFIX
  end

  # drivers/ceedling_partial_sensor_types.h --> CEEDLING_PARTIAL_WANTED_CAADF630_SENSOR_TYPES
  #
  # A macro by which generated Partial headers tell one another something about `header`, one
  # of them. `kind` says what. The hash covers the header's whole path, so modules sharing a
  # basename get macros of their own, and it comes early for the reasons a guard's does.
  def self.generate_partial_macro(kind, header)
    role = File.basename( header ).delete_prefix( PARTIAL_FILENAME_PREFIX ).sub( /\.[^.]*\z/, '' )

    return "CEEDLING_PARTIAL_#{kind}_#{include_guard_hash( header )}_#{CIdentifier.fold( role ).upcase}".squeeze( '_' )
  end

  def get_expanded_path(path)
    return File.expand_path(path)
  end

  def basename(path, extension=nil)
    return File.basename(path, extension) if extension
    return File.basename(path)
  end

  # A file's status (size, modification time, ...), or nil when it can't be read
  def stat(filepath)
    return File.stat( filepath )
  rescue SystemCallError
    return nil
  end

  def exist?(filepath)
    return true if (filepath == NULL_FILE_PATH)
    return File.exist?(filepath)
  end

  def extname(filepath)
    return File.extname(filepath)
  end

  # Is path a directory and does it exist?
  def directory?(path)
    return File.directory?(path)
  end

  def relative?(path)
    return Pathname.new( path).relative?
  end

  def dirname(path)
    return File.dirname(path)
  end

  # Everything on the disk that matches `glob`, sorted by whole path.
  #
  # Ruby sorts a glob's matches only within each directory, which puts `a/b.c` ahead of
  # `a.c`. The sort here goes by whole path, so the order is that of the text alone, on every
  # platform.
  def directory_listing(glob)
    # FNM_PATHNAME keeps a wildcard from matching across path separators. Globs here are
    # case sensitive wherever the filesystem is, which rules this out for matching a name
    # whose capitalization varies -- see `directory_entries()`.
    return Dir.glob(glob, File::FNM_PATHNAME).sort()
  end

  # The files and directories matching `patterns`, each held once, read before this returns.
  #
  # Patterns keep the order given, since a lookup takes the first file that answers it. The
  # matches of each are sorted. A pattern names only what is on the disk, with a wildcard or
  # without. A caller escapes a literal bracket with FilePathUtils.glob.
  def path_list(*patterns)
    return PathList.new( patterns.flatten.flat_map { |pattern| directory_listing( pattern ) } )
  end

  # Every regular file below dir as a full path, sorted. Unlike a glob, the walk classifies
  # entries by `stat`, follows links, and reads names without pattern syntax (see FileTree).
  # An entry whose name `skip` accepts is neither listed nor entered.
  def tree_files(dir, skip: nil)
    return FileTree.each_file( dir, skip: skip ).map { |_relative, path| path }.sort
  end

  # Entry names within a single directory, `.` and `..` excluded.
  #
  # Complements `directory_listing()` for the case a glob cannot serve: matching a
  # filename whose capitalization is unknown. A caller can apply a case insensitive
  # pattern to these names, which a glob cannot do portably. `File::FNM_CASEFOLD` has
  # no effect in `Dir.glob`.
  def directory_entries(path)
    # Ruby gives these in whatever order the filesystem holds them, so they are sorted here
    return Dir.children(path).sort()
  end

  def rm_f(filepath, options={})
    FileUtils.rm_f(filepath, **options)
  end

  def rm_r(filepath, options={})
    FileUtils.rm_r(filepath, **options)
  end

  def rm_rf(path, options={})
    FileUtils.rm_rf(path, **options)
  end

  def cp(source, destination, options={})
    check_path_length(destination, origin: 'FileWrapper#cp')
    FileUtils.cp(source, destination, **options)
  end

  def cp_r(source, destination, options={})
    FileUtils.cp_r(source, destination, **options)
  end

  def mv(source, destination, options={})
    FileUtils.mv(source, destination, **options)
  end

  # Renames source to destination in one step, replacing a destination file. Unlike #mv, a
  # destination directory is an error, not a place to move source into.
  def rename(source, destination)
    File.rename(source, destination)
  end

  # Recursive so a directory argument applies the mode to its whole tree.
  def chmod(path, mode, options={})
    FileUtils.chmod_R(mode, path, **options)
  end

  def compare(from, to)
    return FileUtils.compare_file(from, to)
  end

  # Is filepath A newer than B?
  def newer?(filepathA, filepathB)
    return false unless File.exist?(filepathA)
    return false unless File.exist?(filepathB)

    return (File.mtime(filepathA) > File.mtime(filepathB))
  end

  def open(filepath, flags)
    # Only writing/creating/appending can run into a platform's filepath length ceiling --
    # a read-mode open is against a path that (if it exists) already fit on disk.
    check_path_length(filepath, origin: 'FileWrapper#open') if flags.to_s.match?(/[wa+]/)
    File.open(filepath, flags) do |file|
      yield(file)
    end
  end

  # A handful of scheduled backoff delays (seconds) shared by #open_with_retry and
  # #exist_with_retry? below -- both exist for the same reason: a shell-out that has
  # already exited 0 doesn't guarantee the file it just wrote is visible to the very
  # next read/exist? check (a transient AV/EDR share-lock or cloud-sync filter driver
  # holding the file a beat longer than the process itself did, chiefly on Windows).
  # Four retries, capped a little under half a second total, is enough to ride out that
  # kind of transient delay without masking a real, permanent failure for long.
  TRANSIENT_IO_RETRY_DELAYS = [0.02, 0.05, 0.1, 0.2].freeze unless const_defined?(:TRANSIENT_IO_RETRY_DELAYS, false)

  # As #open, but retries the whole open-and-yield on a transient OS-level error
  # (Errno::EACCES, Errno::ENOENT, ...) instead of surfacing it on the first attempt --
  # the direct fix for a file a shell-out just wrote not yet being visible to the very
  # next read. Deliberately scoped to SystemCallError, not StandardError: a programming
  # bug elsewhere in the block (a parse error, a bad argument) must never be silently
  # retried or masked, only a genuine OS-level access error. A failure that never
  # clears still surfaces just as loudly as a bare #open would -- as a CeedlingException
  # naming the file and how many attempts were made, not a bare, unhelpful SystemCallError.
  def open_with_retry(filepath, flags)
    attempts_remaining = TRANSIENT_IO_RETRY_DELAYS.dup
    begin
      # This calls FileWrapper#open above, not Kernel#open, so it is neither the
      # security risk RuboCop reads it as nor safe to rewrite as File.open. Going
      # direct would skip this class's own path-length check and, more importantly,
      # bypass the one seam the transient-I/O retry specs inject faults through --
      # which is how a previous attempt at "fixing" this cop was caught.
      open(filepath, flags) { |file| yield(file) } # rubocop:disable Security/Open
    rescue SystemCallError => e
      retries_exhausted!(filepath, e) if attempts_remaining.empty?
      delay = attempts_remaining.shift
      @loginator.log("Retrying read of '#{filepath}' after a transient error: #{e.message}", Verbosity::DEBUG)
      sleep(delay)
      retry
    end
  end

  # As #exist?, but a false result is retried a few times before being trusted -- the
  # same transient-visibility race #open_with_retry guards against, for the many call
  # sites that gate on presence (`exist?(path) ? register... : skip`) rather than
  # opening the file directly. Returns true the moment any attempt sees the file. If
  # every attempt still misses, logs a NOTICE naming the file and how long it waited
  # before handing callers the same `false` a bare #exist? would -- so a genuine,
  # permanent absence is at least visible in the log, not silently indistinguishable
  # from a file that was only ever checked once.
  def exist_with_retry?(filepath)
    return true if exist?(filepath)
    TRANSIENT_IO_RETRY_DELAYS.each do |delay|
      sleep(delay)
      return true if exist?(filepath)
    end
    waited = TRANSIENT_IO_RETRY_DELAYS.sum
    @loginator.log("'#{filepath}' still not present after waiting #{waited}s across #{TRANSIENT_IO_RETRY_DELAYS.size} retries", Verbosity::NORMAL)
    false
  end

  # Brings every file beneath source_dir up to date beneath destination_dir (see FileTree.sync).
  # A file that already matches its source is not written, so a reader elsewhere never sees it
  # change. One that differs or is missing is replaced whole (see #replace_file). An entry of
  # the wrong type is replaced. Files the destination has beyond the source are left alone.
  #
  # A write is retried on an error that clears on its own, such as another process holding a
  # file open on Windows. One that never clears surfaces as a CeedlingException naming the file.
  def sync_tree(source_dir, destination_dir)
    FileTree.sync( source_dir, destination_dir, **sync_options )
  end

  # As #sync_tree, for a single file copied into destination_dir
  def sync_file(source, destination_dir)
    FileTree.sync_file( source, destination_dir, **sync_options )
  end

  # Copies source to a temporary name beside destination, then renames it over destination.
  # A concurrent reader sees the old file or the new one, never a partial one. The copy is
  # owner-writable, and so is a destination file it replaces, since Windows refuses to rename
  # over a read-only file. A destination link is replaced, and the file it names left alone.
  def replace_file(source, destination)
    temp = File.join( File.dirname( destination ), ".#{File.basename( destination )}.#{Process.pid}.#{Thread.current.object_id}.tmp" )
    check_path_length( temp, origin: 'FileWrapper#replace_file' )
    FileUtils.cp( source, temp )
    owner_writable( temp )
    owner_writable( destination ) if File.file?( destination ) && !File.symlink?( destination )
    File.rename( temp, destination )
  ensure
    FileUtils.rm_f( temp ) if temp
  end

  def read(filepath, length=nil)
    return File.read(filepath, length)
  end

  # Reads raw bytes with no text-mode translation. `File.read`'s default text
  # mode silently converts CRLF to LF on Windows but not on Unix-like
  # platforms, so the same on-disk bytes can read back differently depending
  # on the host OS. Callers needing a deterministic, platform-independent view
  # of a file's actual bytes -- content hashing chief among them -- use this
  # instead.
  def read_binary(filepath)
    return File.binread(filepath)
  end

  def touch(filepath, options={})
    FileUtils.touch(filepath, **options)
  end

  def write_blank_file(filepath)
    check_path_length(filepath, origin: 'FileWrapper#write_blank_file')
    File.open(filepath, 'w') do |file|
      file.write("// Ceedling intentionally blank file\n\n")
    end
  end

  def write(filepath, contents, flags='w')
    check_path_length(filepath, origin: 'FileWrapper#write')
    File.open(filepath, flags) do |file|
      file.write(contents)
    end
  end

  def readlines(filepath)
    return File.readlines(filepath)
  end

  def instantiate_file_list(files=[])
    return FileList.new(files)
  end

  # #104 -- `FileList.new(files)` (and `FileList#include`) treats every string in `files`
  # as a glob *pattern* to (re-)resolve against the real filesystem via Dir.glob, even
  # when the caller already has a fully concrete, computed filepath in hand -- so a
  # literal `[`/`]` surviving in one is silently dropped by that re-resolution, and a
  # not-yet-existing path (e.g. an object file this same build is about to create) is
  # dropped outright regardless of brackets, since Dir.glob only ever matches files that
  # already exist. `<<` (unlike `.new`/`.include`) adds an entry to a FileList literally,
  # with no glob interpretation at all -- the right tool whenever every entry is already
  # exactly the real path wanted, existing or not. Only use this for that case; callers
  # that actually want pattern matching (a directory to search, a real user-authored
  # glob) still want `instantiate_file_list` + `.include`, same as always.
  def instantiate_file_list_literal(files=[])
    list = FileList.new
    files.each { |file| list << file }
    return list
  end

  def mkdir(folder)
    check_path_length(folder, origin: 'FileWrapper#mkdir', directory: true)
    return FileUtils.mkdir_p(folder)
  end

  # Makes the directory a file is about to be written in and returns the filepath. Safe
  # when build threads make the same directory at once.
  def mkdir_for(filepath)
    mkdir( File.dirname( filepath ) )
    return filepath
  end

  # Creates a uniquely-named, empty directory nested inside `parent` and returns its path.
  # `parent` must already exist. Collision-free even across concurrent callers targeting
  # the same `parent` -- Dir.mktmpdir retries internally on name clash.
  def mkdir_tmp(prefix, parent)
    path = Dir.mktmpdir(prefix, parent)
    check_path_length(path, origin: 'FileWrapper#mkdir_tmp', directory: true)
    return path
  end

  # Path length gets flagged once it's within this many characters of the platform limit --
  # a fixed margin rather than a percentage, since a near-miss matters the same whether the
  # limit itself is Windows' cramped 260 or Linux's roomy 4096.
  WARNING_MARGIN = 25 unless const_defined?(:WARNING_MARGIN, false)

  # Warn as a path's length approaches its platform's practical ceiling, and flag if it
  # reaches or exceeds it. Logging only -- never raises or blocks the caller's own
  # operation, which will surface its own real failure on its own if the OS actually
  # rejects the path. The calling context (`origin:`) is only included at DEBUG
  # verbosity -- otherwise the message stays plain, since the path itself is normally
  # enough and repeated origin labels add noise at everyday verbosity levels.
  #
  # A path is measured expanded against the remembered working directory, which costs no
  # system call and remembers nothing. A path below the warning band, nearly every path,
  # returns there, before any lock. One in the band is reported once per process, however
  # many operations check it, keyed by its `ProjectPaths.absolute` spelling so two
  # spellings of one place count once. Only those reported paths are remembered.
  #
  # On Windows, a directory (`directory: true`) stops at 248 characters under the classic
  # limits. The first path to near the classic limit asks the prober whether long paths are
  # in effect, if the project asked for them, and the limit is read again from its answer.
  def check_path_length(path, origin:, directory: false)
    length = File.expand_path( path.to_s, ProjectPaths.working_dir ).length
    limit  = path_length_limit( directory )

    return if length < (limit - WARNING_MARGIN)

    limit = probed_limit( directory ) if probe_wanted?
    return if length < (limit - WARNING_MARGIN)

    absolute = ProjectPaths.absolute( path.to_s )
    return unless @path_lock.synchronize { @path_reports.add?( absolute ) }

    log_path_length( path, length, limit, origin )
  end

  private

  def sync_options
    return {
      publish:      method( :replace_file ),
      retry_delays: TRANSIENT_IO_RETRY_DELAYS,
      sleep:        ->( delay ) { sleep( delay ) },
      log:          ->( message, verbosity, label ) { @loginator.log( message, verbosity, label ) }
    }
  end

  # #open_with_retry's last attempt failed too
  def retries_exhausted!(filepath, error)
    msg = "Failed to open '#{filepath}' after #{TRANSIENT_IO_RETRY_DELAYS.size} retries ⏩️ #{error.message}"
    @loginator.log(msg, Verbosity::ERRORS)
    raise CeedlingException, msg
  end

  def owner_writable(path)
    mode = File.stat( path ).mode & 0o7777
    File.chmod( mode | 0o200, path ) if (mode & 0o200).zero?
  end

  def path_length_limit(directory = false)
    return windows_path_limit( directory ) if SystemWrapper.windows?
    return PATH_LENGTH_LIMITS[:macos] if SystemWrapper.macos?
    return PATH_LENGTH_LIMITS[:linux]
  end

  def windows_path_limit(directory)
    return WinLongPaths::LIMITS[:long_paths] if @long_paths
    return WinLongPaths::LIMITS[directory ? :classic_directory : :classic]
  end

  # Only a configured FileWrapper has a prober; the launcher's keeps the classic limits
  def probe_wanted?
    return SystemWrapper.windows? && (@win_path_limit != :classic) && @long_paths.nil? && !@prober.nil?
  end

  # The limit once the prober has answered. Threads that ask together get one answer, since
  # the prober probes once.
  def probed_limit(directory)
    @long_paths = @prober.long_paths?( @win_path_limit )
    return path_length_limit( directory )
  end

  def log_path_length(path, length, limit, origin)
    prefix         = @verbosinator.should_output?(Verbosity::DEBUG) ? "#{origin} ⏩️ " : ''
    subject, bound = length_terms( limit )

    return @loginator.log( "#{prefix}#{subject} (#{length}) is approaching #{bound}: '#{path}'", Verbosity::COMPLAIN ) if length < limit

    message = "#{prefix}#{subject} (#{length}) reaches or exceeds #{bound}: '#{path}'"
    message += "\nIf this host has long paths enabled, see :project ↳ :win_path_limit." if pointer_wanted?( limit )
    @loginator.log( message, Verbosity::ERRORS )
  end

  # What a length message calls the path, and the limit it nears or passes
  def length_terms(limit)
    return ['Path length', "this platform's practical limit (#{limit})"] unless SystemWrapper.windows?

    subject = (limit == WinLongPaths::LIMITS[:classic_directory]) ? 'Directory path length' : 'Path length'
    return [subject, WinPathLimit.limit_name( limit )]
  end

  # The setting can help only a project still on the classic limits by its own choice
  def pointer_wanted?(limit)
    return SystemWrapper.windows? && (@win_path_limit == :classic) && (limit != WinLongPaths::LIMITS[:long_paths])
  end

end
