# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'forwardable'
require 'ceedling/constants'
require 'ceedling/includes/header_copy_plan'
require 'ceedling/includes/header_lookup'
require 'ceedling/paths/listed_path'
require 'ceedling/quote_include_isolation'

# Stages files away from their neighbors so a quoted #include cannot reach one.
#
# C's `#include "..."` checks the including file's own directory before any -I search
# path. A file staged alone in a fresh directory has no neighbors there, so its quoted
# includes fall through to the search paths. Mocks and Partials substitute a header only
# by search-path order, so Ceedling stages a file whenever a real header beside it would
# otherwise win (see test_invoker/HEADER_COLLISIONS.md).
#
# Callers decide when isolation applies and which search paths follow it. This class
# owns staging, release, and mapping a copy's path back to its original. One instance serves every
# thread, since HeaderLookup alone remembers anything.
class QuoteIncludeIsolator

  extend Forwardable

  constructor :file_wrapper, :loginator

  def setup()
    @headers = HeaderLookup.new( @file_wrapper )
  end

  # What a caller needs to know of a project's headers to say which to copy
  def_delegators :@headers, :quoted_includes, :unquoted_includes?, :place_of, :mock_copy_traits, :settled_defaults, :header_reach

  # A UTF-8 file's optional first bytes, which a compiler accepts nowhere else
  BYTE_ORDER_MARK = "\xEF\xBB\xBF".b.freeze unless const_defined?(:BYTE_ORDER_MARK, false)

  # Copies each of `files` alone into one fresh directory nested inside `parent`.
  #
  # A copy is named by basename alone so the directory holds nothing but what was staged.
  # `preserve_location` opens each copy with a `#line` directive naming its original.
  # Diagnostics, `__FILE__`, debug info and coverage data then report the original file
  # at its original line numbers. The caller releases the result.
  def isolate(parent:, files:, preserve_location: false)
    dir    = @file_wrapper.mkdir_tmp( nil, parent )
    copies = files.to_h { |file| [file, stage_copy( file, dir, preserve_location )] }

    return Isolation.new( dir, copies )
  end

  # Plans a copy of each of `headers` in one fresh directory nested inside `parent`, which goes
  # ahead of the search paths of `reach`. HeaderCopyPlan explains the `kinds` of header. The files
  # wait for #write_copies, since a build with nothing to compile reads none. The caller releases
  # the result.
  def isolate_headers(parent:, headers:, reach:, **kinds)
    dir  = @file_wrapper.mkdir_tmp( nil, parent )
    plan = HeaderCopyPlan.new( dir: dir, headers: headers, reach: reach, **kinds )

    return Isolation.new( dir, plan.copies, plan.stand_ins, plan.neighbors, plan )
  end

  # Writes the planned copies, once however many compiles ask. HeaderCopyPlan says what each
  # includes. A `#line` directive in each names its original.
  def write_copies(isolation)
    isolation.plan.write_once do
      isolation.stand_ins.each { |path, header| write_stand_in( path, isolation.copy_of( header ) ) }
      isolation.copies.each { |header, copy| write_planned_copy( isolation.plan, header, copy ) }
    end
  end

  # The originals whose copies a dependency file names, which it leaves as it is
  def copies_named(isolation, filepath)
    return [] unless @file_wrapper.exist_with_retry?( filepath )

    copied = []
    isolation.restore_paths( @file_wrapper.read_binary( filepath ) ) { |original| copied << original }
    return copied.uniq
  end

  # Stages `files` for the duration of the block alone.
  def within(parent:, files:, preserve_location: false)
    isolation = isolate( parent: parent, files: files, preserve_location: preserve_location )
    yield isolation
  ensure
    release( isolation.dir ) if isolation
  end

  def release(dir)
    @loginator.log( "Removing isolated directory '#{dir}'", Verbosity::DEBUG )
    @file_wrapper.rm_rf( dir )
  end

  # Rewrites a dependency file so it names each original rather than its copy.
  #
  # A compiler records the file it was handed, which for an isolated compile is the copy.
  # The copy disappears on release, so a dependency list still naming it would read as a
  # vanished antecedent on the next build. Bytes are preserved, line endings included.
  def restore_dependencies(isolation, filepath)
    return unless @file_wrapper.exist_with_retry?( filepath )

    content  = @file_wrapper.read_binary( filepath )
    restored = isolation.restore_paths( content )

    @file_wrapper.write( filepath, restored, 'wb' ) unless restored == content
  end

  # Whether `file` quote-includes a header named `basename`.
  #
  # This is the mechanism that lets `file` reach a real header beside it. A path prefix
  # ahead of the name still matches. The scan is literal text, with no macro expansion
  # and no conditional evaluation, so a computed #include can be missed and one behind a
  # false condition can match. Either miss only changes whether a rare case is isolated.
  # It never invents a substitution risk where none exists.
  def includes_by_name?(file, basename)
    return false unless @file_wrapper.exist?( file )

    # A comment can be in any encoding
    content = @file_wrapper.read( file ).scrub
    content.match?( /#include\s*"(?:[^"]*\/)?#{Regexp.escape( basename )}"/ )
  end

  private

  def stage_copy(file, dir, preserve_location)
    copy = File.join( dir, File.basename( file ) )
    return write_copy( file, copy, @file_wrapper.read_binary( file ) ) if preserve_location

    @file_wrapper.cp( file, copy )
    return log_copy( file, copy )
  end

  def write_planned_copy(plan, header, copy)
    @file_wrapper.mkdir_for( copy )
    write_copy( header, copy, plan.respell( header, @file_wrapper.read_binary( header ) ) )
  end

  # Writes `content` as the copy of `file`, below a directive that names the original
  def write_copy(file, copy, content)
    mark = content.start_with?( BYTE_ORDER_MARK ) ? BYTE_ORDER_MARK : ''.b
    @file_wrapper.write( copy, mark + line_directive( file ) + content.delete_prefix( mark ), 'wb' )
    return log_copy( file, copy )
  end

  def log_copy(file, copy)
    @loginator.log( "Staged isolated copy: '#{file}' -> '#{copy}'", Verbosity::DEBUG )
    return copy
  end

  def write_stand_in(path, copy)
    @file_wrapper.write( @file_wrapper.mkdir_for( path ), "#include \"#{ListedPath.absolute( copy )}\"\n" )
  end

  # A C string literal needs its backslashes and quotes escaped, as in a Windows path.
  def line_directive(file)
    escaped = file.gsub( '\\' ) { '\\\\' }.gsub( '"' ) { '\\"' }
    "#line 1 \"#{escaped}\"\n".b
  end

end
