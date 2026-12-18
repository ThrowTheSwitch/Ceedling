# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/interview/interview'
require 'migration/errors'
require 'migration/source/text_writer'

module Migration

  # Where the migrated file goes and whether it may go there.
  #
  # The default output sits beside the input, named for the Ceedling that migrated it
  # (`project.yml` → `project.1.2.3.yml`), or `project.migration.yml` for a build with no
  # release version. An existing file is overwritten only with --force or a yes at the
  # prompt, and --in-place keeps the original as `<file>.bak`.
  class OutputPlanner
    MAX_INPUT_BYTES = 5 * 1024 * 1024

    # The user declined to overwrite a file
    class Declined < Error; end

    def initialize(options:, release_version:, session:, file_wrapper:)
      @options = options
      @release_version = release_version
      @session = session
      @file_wrapper = file_wrapper
    end

    def output_path
      return @options.input if @options.in_place
      return @options.output unless @options.output.nil?

      return self.class.default_name( @options.input, @release_version )
    end

    def self.default_name(input, release_version)
      extension = File.extname( input )
      suffix = (release_version || 'migration').gsub( /[^0-9A-Za-z.+_-]/, '_' )
      name = "#{File.basename( input, extension )}.#{suffix}#{extension}"
      directory = File.dirname( input )
      return directory == '.' && !input.start_with?( '.' ) ? name : File.join( directory, name )
    end

    # nil when no report was asked for
    def report_path
      return nil if @options.report.nil?
      return @options.report unless @options.report.empty?

      return "#{output_path}.migration.log"
    end

    # The input's bytes, refused when unreadable or too large to be configuration
    def self.read(input, file_wrapper)
      stat = file_wrapper.stat( input )
      raise UsageError.new( "#{input} could not be read" ) if stat.nil?
      raise UsageError.new( "#{input} is larger than #{MAX_INPUT_BYTES / (1024 * 1024)} MB, too large to be a configuration file" ) if stat.size > MAX_INPUT_BYTES

      return file_wrapper.read_binary( input )
    rescue SystemCallError => e
      raise UsageError.new( "#{input} could not be read: #{e.message}" )
    end

    # Raises unless the output may be written. Asked before any other question, so no one
    # answers an interview only to be refused at the end.
    def permit!
      return if @options.dry_run || @options.force

      path = output_path
      return unless @file_wrapper.exist?( path )
      raise refusal( path ) unless @session.interactive?
      raise Declined.new( "#{path} was not overwritten" ) unless @session.ask( overwrite_question( path ) ).value
    end

    def write(bytes)
      path = output_path
      TextWriter.write( "#{path}.bak", @file_wrapper.read_binary( path ), @file_wrapper ) if @options.in_place
      TextWriter.write( path, bytes, @file_wrapper )
    rescue SystemCallError, IOError => e
      raise OutputError.new( "#{path} could not be written: #{e.message}" )
    end

    private

    def refusal(path)
      return OutputError.new( "--in-place overwrites #{path}; add --force to allow it when no one can be asked" ) if @options.in_place

      return OutputError.new( "#{path} already exists; use --force to overwrite it" )
    end

    def overwrite_question(path)
      title = @options.in_place ? "Overwrite #{path} in place (the original is kept as #{path}.bak)?" : "#{path} already exists. Overwrite it?"
      return Interview::Confirm.new( id: 'output.overwrite', title: title, default: false, safe_default: false )
    end
  end
end
