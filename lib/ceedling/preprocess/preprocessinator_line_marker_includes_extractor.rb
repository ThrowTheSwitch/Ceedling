# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/exceptions'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/paths/matchinator'
require 'set'
require 'stringio'

##
## System Includes Directives-only Preprocessor Output Parsing
## ===========================================================
##
## Format:
##  - File content excerpted between line markers nesting the expansion of files.
##  - Line marker: `# linenum filename flags`
##  - Flags:
##     - 1 = Start of new file
##     - 2 = Returning to a file
##     - 3 = System header
##     - 4 = Implicit extern C
##
## Notes:
##  - The initial line marker is "# 1" followed by the source file being preprocessed
##  - `# 0` at the top of the output is reserved for internal macros, command line macros
##    and other symbols not from #include directives.
##  - Because of the preprocessor's behavior around #include guards, the order of #include
##    directives can mask the header filenames. That is, in the following examples,
##    <stdint.h> is at depth two.
##
##  #include "ecmsi_bar.h"
##  #include "ecmsi_foo.h" // Includes <stdint.h>
##  #include <stdint.h>    // Does not appear in preprocessor output.
##                         // Transitive <stdint.h> from preceding user include at depth 2.
##
## Example output follows
## (Edited for length)
## -----------------------------------------------------------------------------------------
## # 0 "<command-line>" 2
## # 1 "src/external_calls_multi_static_inline/ecmsi_bar.c"
## 
## /****************************************************************************************
##  * Includes
##  ***************************************************************************************/
## # 1 "src/external_calls_multi_static_inline/ecmsi_bar.h" 1
## 
## #define ECMSI_BAR_H 
## 
## /****************************************************************************************
##  * Public function prototypes
##  ***************************************************************************************/
## extern void ecmsi_bar_init(void);
## 
## # 6 "src/external_calls_multi_static_inline/ecmsi_bar.c" 2
## # 1 "src/external_calls_multi_static_inline/ecmsi_foo.h" 1
## 
## #define ECMSI_FOO_H 
## 
## /****************************************************************************************
##  * Includes
##  ***************************************************************************************/
## # 1 "/usr/lib/gcc/x86_64-linux-gnu/12/include/stdint.h" 1 3 4
## 
## 
## # 1 "/usr/include/stdint.h" 1 3 4
## /* Copyright (C) 1997-2022 Free Software Foundation, Inc.
##    This file is part of the GNU C Library.
## */
## 
## #define _STDINT_H 1
## 
## #define __GLIBC_INTERNAL_STARTING_HEADER_IMPLEMENTATION 
## 
## # 318 "/usr/include/stdint.h" 3 4
## 
## # 10 "/usr/lib/gcc/x86_64-linux-gnu/12/include/stdint.h" 2 3 4
## 
## #define _GCC_WRAP_STDINT_H 
## # 9 "src/external_calls_multi_static_inline/ecmsi_foo.h" 2
##

# Parse GCC preprocessor output (from -fdirectives-only) to extract system include directives
class PreprocessinatorLineMarkerIncludesExtractor
  # Leading whitespace is tolerated (`^\s*`, not just `^`): GCC's -fdirectives-only output
  # replaces a top-level #include with a line marker that inherits that #include's own
  # original indentation (GH #1268) -- an indented `#include "x.h"` produces an indented
  # `    # 1 "x.h" 1`, not the flush-left marker every OTHER marker GCC generates uses.
  # Without this, such an include is silently missing from the extracted list entirely.
  LINE_MARKER_REGEX = /^\s*#\s+(\d+)\s+"([^"]+)"(?:\s+(\d+(?:\s+\d+)*))?$/ unless const_defined?(:LINE_MARKER_REGEX)

  SYSTEM = :system  unless const_defined?(:SYSTEM)
  USER   = :user    unless const_defined?(:USER)

  # One line marker: the `line` of the file at `path` that follows it, its `flags`, and how many
  # `body_lines` of that file come before the next marker
  LineMarker = Struct.new( :line, :path, :flags, :body_lines ) do
    def enters?
      return flags.include?( 1 )
    end

    def system?
      return flags.include?( 3 )
    end
  end

  constructor :include_factory, :file_wrapper

  # Every line marker of a preprocessor's output, in order. The questions below each read the
  # whole output by themselves, or take this list as `markers:`. The list holds for one run of
  # the preprocessor, so a caller hands it on and never keeps it.
  # @param filepath [String] Path to the preprocessor output file
  # @return [Array<LineMarker>]
  def read_markers(filepath)
    return open_markers( filepath )
  rescue StandardError => e
    raise CeedlingException.new("Failed to read line markers from preprocessor output file '#{filepath}' ⏩️ #{e.message}")
  end

  # Parse preprocessor output from a file (production use)
  # @param filepath [String] Path to the preprocessor output file
  # @param test [String, nil] Current test's identity, needed to correctly strip its
  #   own mock subdirectory from a resolved mock include's filepath
  # @param markers [Array<LineMarker>, nil] The output's markers, when already read
  # @return [Array<UserInclude, SystemInclude>]
  def extract_includes_from_file(filepath, type, max_depth=nil, test: nil, markers: nil)
    validate_type_argument( type )
    includes = []
    begin
      includes = extract_includes(markers: markers || open_markers( filepath ), filepath: filepath, type: type, max_depth: max_depth, test: test)
    rescue StandardError => e
      raise CeedlingException.new("Failed to extract #{type} includes from preprocessor output file '#{filepath}' ⏩️ #{e.message}")
    end
    return includes
  end

  # Every user file the preprocessor entered, once each, in the order entered: the files
  # its output depends on. System headers (marker flag 3) and the preprocessor's own
  # markers, such as "<built-in>", are left out.
  def extract_entered_files_from_string(content)
    return extract_entered_files( parse_markers( StringIO.new( content ) ) )
  end

  # As extract_entered_files_from_string, reading this build's own preprocessor output, unless
  # its `markers` are already read
  def extract_entered_files_from_file(filepath, markers: nil)
    return extract_entered_files( markers || open_markers( filepath ) )
  end

  # Parse preprocessor output from a string (testing use)
  # @param content [String] Preprocessor output as a string
  # @return [Array<UserInclude, SystemInclude>]
  def extract_includes_from_string(content, filepath, type, max_depth=nil, test: nil)
    validate_type_argument( type )
    require 'stringio'
    markers = parse_markers( StringIO.new(content) )
    return extract_includes(markers: markers, filepath: filepath, type: type, max_depth: max_depth, test: test)
  end

  # Correlate `-fdirectives-only` entering line markers back to the raw source lines
  # that produced them, for a set of lines of interest. Used to recover GCC's own
  # resolution of an `#include`. One whose target is a macro invocation carries no literal
  # filename to scan for, and a literal one can match two headers of a name. The accurate
  # directives-only pass resolves either and emits an ordinary entering marker for the header.
  #
  # @param preprocessed_filepath [String] raw directives-only output (line markers
  #   intact, comments stripped or not -- physical line count is 1:1 with the source
  #   either way, which is all this walk needs), or a test file's plain fallback
  #   expansion, read as a best effort (see correlate_computed_includes)
  # @param source_basename [String] basename of the original source file. The first marker
  #   with it gives the path that all of the file's own line markers carry
  # @param source_lines [Enumerable<Integer>] 1-indexed source line numbers to report
  #   a resolution for, each the last line of an `#include`
  # @param markers [Array<LineMarker>, nil] the output's markers, when already read
  # @return [Hash{Integer => String}] source line number => path GCC resolved that
  #   line's `#include` to; only lines that actually produced an entering marker appear
  def resolve_computed_includes(preprocessed_filepath:, source_basename:, source_lines:, markers: nil)
    wanted = source_lines.to_a
    return {} if wanted.empty?

    begin
      return correlate_computed_includes( markers: markers || open_markers( preprocessed_filepath ), source_basename: source_basename, wanted: Set.new( wanted ) )
    rescue StandardError => e
      raise CeedlingException.new("Failed to correlate #includes with the headers they entered from preprocessor output file '#{preprocessed_filepath}' ⏩️ #{e.message}")
    end
  end

  private

  # Binary mode: GCC output under a non-C locale contains non-ASCII bytes (e.g. <組み込み>
  # for <built-in> under ja_JP). Text mode would interpret those bytes using the
  # locale-dependent external encoding (e.g. Windows-31J on ja_JP Windows), raising an
  # encoding error on read. LINE_MARKER_REGEX uses only ASCII delimiters, so it matches
  # raw bytes safely.
  # `filepath` is this same build's own gcc output -- open_with_retry rides out the file
  # briefly not yet being visible right after the shell-out exits.
  def open_markers(filepath)
    markers = []
    @file_wrapper.open_with_retry( filepath, 'rb' ) { |io| markers = parse_markers( io ) }
    return markers
  end

  # The preprocessor's own markers, such as "<built-in>", name no file and are left out. One
  # under another locale still starts with an ASCII '<'. Lines after one count toward the
  # file before it.
  #
  # Binary mode leaves Windows' \r\n line endings in place, and LINE_MARKER_REGEX matches no
  # line ending in \r, so each line loses its ending first. Most lines hold no `#` and need
  # no match at all. One output names the same few files again and again, so each path is
  # canonicalized once.
  def parse_markers(io)
    paths = Hash.new { |known, path| known[path] = canonicalize_marker_path( path ) }

    return io.each_with_object( [] ) do |line, markers|
      match = LINE_MARKER_REGEX.match( line.chomp ) if line.include?( '#' )

      if match
        markers << marker_from( match, paths ) unless match[2].start_with?( '<' )
      elsif markers.any?
        markers.last.body_lines += 1
      end
    end
  end

  def marker_from(match, paths)
    return LineMarker.new( match[1].to_i, paths[match[2]], match[3].to_s.split.map( &:to_i ), 0 )
  end

  # Walk the line markers tracking which source line of the file of interest
  # the current physical line maps to, and report the resolved path for every entering
  # marker attributed to a `wanted` source line.
  #
  # `src_line` names the source line the NEXT non-marker physical line will be. A
  # `# n "<file of interest>"` marker sets it to `n`, and the body lines that follow the
  # marker move it on by their count. The macro-target `#include` directive is REPLACED by the
  # entering marker for the header it pulled in, so it never shows up as a body line --
  # `src_line` therefore still reads that directive's own line number when its entering
  # marker appears. Body lines and markers of any OTHER file are skipped entirely, so
  # a header's own nesting can't drift the count.
  #
  # A plain expansion, fallback's stand-in for directives-only output, drops runs of lines
  # it has no use for, but it ends each such gap with a `# n` marker for the file, which
  # resets the count. Fallback reads it as a best effort.
  #
  # The file of interest is known by its path. It can include a file of its own name, as
  # `drv/sensor.h` includes `cfg/sensor.h`, and only the path tells their markers apart. The
  # preprocessor names the file it was given before any file that one includes.
  def correlate_computed_includes(markers:, source_basename:, wanted:)
    resolved = {}
    own_path = markers.map( &:path ).find { |path| File.basename( path ) == source_basename }
    in_file_of_interest = false
    src_line = 0

    markers.each do |marker|
      if marker.path == own_path
        # Entering or resuming the file of interest: its own markers carry the
        # authoritative line number for whatever comes next.
        src_line = marker.line + marker.body_lines
        in_file_of_interest = true
      else
        # An entering marker for another file stands in for a directive on the
        # file-of-interest line the counter currently names. After it, or any other marker
        # (returning to an intermediate header, a nested entry), no body line is the file of
        # interest's until its own marker brings us back.
        resolved[src_line] = marker.path if in_file_of_interest && marker.enters? && wanted.include?(src_line)
        in_file_of_interest = false
      end
    end

    resolved
  end

  # GCC's own marker text is real and complete but sometimes left uncanonicalized:
  # PathMatcher.resolve_relative deliberately leaves an ABSOLUTE query's own `..`
  # untouched (its own documented contract defers that case to a File.expand_path-
  # based comparison elsewhere) -- reachable whenever the file actually being
  # preprocessed has an absolute path of its own, which makes GCC's marker for a
  # directory-relative include absolute too. Collapsed here with a plain segment
  # walk rather than File.expand_path, which is CWD- and drive-dependent on Windows
  # and would silently inject the current process's own drive letter into an
  # already-absolute Unix-style path instead of leaving it alone. Only reached when
  # the result is still absolute AND still carries a literal `..` segment -- a no-op
  # for the ordinary, already-clean case.
  def canonicalize_marker_path(path)
    resolved = PathMatcher.resolve_relative( path, anchor: '' )
    segments = Matchinator.segments( resolved )

    # A relative result keeps only the leading .. segments naming a path above the
    # project root, which are already as collapsed as they can be
    return resolved unless segments.include?('..') and PathMatcher.absolute?( resolved )

    # Absolute forms this can see: a leading "/" (Unix), or a drive letter
    # ("C:\..." / "C:/..."). Either way, remember the prefix so the collapsed
    # result stays just as absolute as it started -- neither form's own marker is
    # ever a bare relative path once resolve_relative has already left it untouched.
    drive_match = resolved.match(/\A([A-Za-z]:)[\\\/]/)
    prefix = drive_match ? "#{drive_match[1]}/" : '/'
    segments.shift if drive_match

    collapsed = []
    segments.each { |segment| segment == '..' ? collapsed.pop : collapsed << segment }

    "#{prefix}#{collapsed.join('/')}"
  end

  def extract_entered_files(markers)
    return markers.select { |marker| marker.enters? && !marker.system? }.map( &:path ).uniq
  end

  def validate_type_argument(type)
    unless [SYSTEM, USER].include?(type)
      raise CeedlingException.new("Invalid type argument: #{type.inspect}. Must be :#{SYSTEM} or :#{USER}")
    end
  end

  # Extracts includes from directives-only preprocessor output
  # Returns an array of Include-derived objects
  def extract_includes(markers:, filepath:, type:, max_depth:, test: nil)
    includes = []
    seen_paths = Set.new
    initial_file_seen = false
    depth = 0

    # Extract just the filename from full path
    source_filename = File.basename(filepath)

    markers.each do |marker|
      # Look for `# 1 "<filename>"`
      if !initial_file_seen
        if (marker.line == 1) && (File.basename(marker.path) == source_filename)
          initial_file_seen = true
          depth = 1
        end
        next
      end

      # Flag 1 means entering a new file
      if marker.enters?
        depth += 1

        # Skip if we've already seen this path
        next if seen_paths.include?( marker.path )

        # Skip if max depth is defined and we've exceeded it.
        # If max depth is not defined, do not limit the depth.
        next if (max_depth && (depth > max_depth))

        seen_paths.add(marker.path)

        # Extract system includes
        if type == SYSTEM
          # Flag 3 indicates a system header
          includes << @include_factory.system_include_from_filepath( marker.path ) if marker.system?
        # Extract user includes
        elsif type == USER
          includes << @include_factory.user_include_from_filepath( marker.path, test: test ) unless marker.system?
        end
      # Flag 2 means returning to a previous file
      elsif marker.flags.include?(2)
        depth -= 1 if depth > 0
      end
    end

    return includes
  end
end
