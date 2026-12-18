# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/errors'
require 'migration/version_detector'

module Migration

  # What the migrate command was asked to do, checked once so nothing past this point has
  # to second-guess the command line.
  #  - input:     the file to migrate
  #  - output:    an explicit output path, or nil for the default name
  #  - report:    nil for no report, '' for the default report path, or a path
  #  - from:      the source era forced by --from, or nil to detect it
  #  - verbosity: a Verbosity level
  Options = Struct.new( :input, :output, :in_place, :force, :dry_run, :follow, :yes, :report, :from, :verbosity,
                        keyword_init: true ) do

    # From the command's Thor options, with symbol or string keys
    # `file_wrapper` checks that the input exists
    def self.build(options, filepath, file_wrapper)
      get = ->(key) { options[key] || options[key.to_s] }
      report = get.call( :report )
      built = new( input: filepath, output: get.call( :output ), report: report == true ? '' : report, verbosity: get.call( :verbosity ),
                   from: Options.era( get.call( :from ) ),
                   **%i[in_place force dry_run follow yes].to_h { |flag| [flag, get.call( flag ) == true] } )
      return built.validate!( file_wrapper )
    end

    # The era --from names, or nil when it was not given
    def self.era(from)
      return nil if from.nil?

      era = VersionDetector.era_of( from )
      return era unless era.nil?

      raise UsageError.new( "--from #{from} is not a version this command migrates from (#{Registry::ERAS.join( ', ' )})" )
    end

    def validate!(file_wrapper)
      raise UsageError.new( '--output and --in-place cannot be used together' ) if in_place && !output.nil?
      raise UsageError.new( "#{input} was not found" ) unless file_wrapper.exist?( input ) && !file_wrapper.directory?( input )

      return self
    end
  end
end
