# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/directory_names'
require 'ceedling/filesystem/disk_places'
require 'ceedling/includes/header_reach'
require 'ceedling/includes/mock_header_copy'
require 'ceedling/includes/quoted_includes'
require 'ceedling/includes/settled_defaults'

# What the headers of a project say of one another, as text and by where they stand.
#
# Remembers each answer for the whole command, since the tests of a project ask alike. A header
# must not change once asked about. Locks keep the answers, so one instance serves every thread.
class HeaderLookup

  # How a mock's copy of a header compares with it. `leaves_bodies_out` says CMock dropped function
  # bodies, and `shares_guard` that a file reading both reads one. A copy without either difference
  # is no better to read than the header. It is worse where CMock read `preprocessed` text, since
  # that has settled what the header would take from its surroundings, such as a default.
  unless const_defined?(:MockCopyTraits, false)
    MockCopyTraits = Struct.new( :leaves_bodies_out, :shares_guard, :preprocessed ) do
      def differs?
        return leaves_bodies_out || !shares_guard
      end

      def worse?
        return !differs? && preprocessed
      end
    end
  end

  # An answer in an array once it is known, and the lock of the thread that works it out
  Kept = Struct.new( :lock, :answer ) unless const_defined?(:Kept, false)
  private_constant :Kept

  def initialize(file_wrapper)
    @file_wrapper = file_wrapper
    @names   = DirectoryNames.new( file_wrapper )
    @places  = DiskPlaces.new( file_wrapper )
    @quoted  = {}
    @traits  = {}
    @settled = {}
    @reaches = {}
    @lock    = Mutex.new
  end

  # The paths `file` quotes in its #include directives, as text
  def quoted_includes(file)
    return remembered( @quoted, file ) do
      ( @file_wrapper.exist?( file ) ? QuotedIncludes.paths( @file_wrapper.read_binary( file ) ) : [] ).freeze
    end
  end

  # Whether some #include of `file` finds its header by more than a quoted or bracketed path
  def unquoted_includes?(file)
    return QuotedIncludes.unquoted?( @file_wrapper.read_binary( file ) )
  end

  # The place of a file that a compiler names (see DiskPlaces)
  def place_of(path)
    return @places.of( path )
  end

  # `input` is the text CMock read, which preprocessing can make from `header`
  def mock_copy_traits(header:, input:, copy:)
    return remembered( @traits, copy ) do
      texts = [header, input, copy].to_h { |path| [path, @file_wrapper.read_binary( path )] }
      MockCopyTraits.new(
        MockHeaderCopy.leaves_bodies_out?( texts[input], texts[copy] ), MockHeaderCopy.shares_guard?( texts[header], texts[copy] ), input != header
      )
    end
  end

  # The defaults of `header` that its mock's `copy` holds outright, by macro (see SettledDefaults)
  def settled_defaults(header:, copy:)
    return remembered( @settled, copy ) { SettledDefaults.in( *[header, copy].map { |path| @file_wrapper.read_binary( path ) } ) }
  end

  # What the quoted #includes of one test's build reach (see HeaderReach). A test asks when its
  # headers are picked and again when their copies are planned, and gets one instance for both.
  # The block says whether the mock's copy of the header at a place differs from it.
  def header_reach(search_paths:, mock_copies:, &differs)
    return remembered( @reaches, [search_paths, mock_copies] ) do
      HeaderReach.new(
        search_paths: search_paths, mock_copies: mock_copies,
        file_wrapper: @file_wrapper, names: @names, places: @places, includes_of: method( :quoted_includes ), &differs
      )
    end
  end

  private

  # The answer kept for `key`, or the block's. The first thread to ask works it out, and any other
  # that asks meanwhile waits for it. A test build asks for one answer from many threads at once, and
  # reading a large header takes longer than waiting.
  def remembered(answers, key)
    kept = @lock.synchronize { answers[key] ||= Kept.new( Mutex.new ) }
    return kept.lock.synchronize { ( kept.answer ||= [yield] ).first }
  end

end
