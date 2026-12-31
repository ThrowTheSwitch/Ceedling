# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/registry'

module Migration

  # The source era detected for a file, and how:
  #  - era:      '0.31', '1.0', '1.1', '1.2', or nil when unknown
  #  - source:   :from (the --from option), :fingerprints, :hint (only :ceedling_version), or :none
  #  - evidence: the fingerprints found, as short descriptions
  #  - hint:     the era :project ↳ :ceedling_version names, or nil
  SourceEra = Struct.new( :era, :source, :evidence, :hint, keyword_init: true ) do
    # True when :ceedling_version names an era other than the one detected
    def hint_disagrees?
      return !hint.nil? && !era.nil? && hint != era
    end
  end

  # Works out which Ceedling a configuration was written for, from the old configuration it
  # contains. Fingerprints are the evidence; :project ↳ :ceedling_version is a weak hint
  # that decides only when there are none, since few files have it and fewer keep it true.
  # When several eras leave fingerprints, the oldest wins: its steps cover the rest.
  module VersionDetector
    OLD_PLUGINS = %w[fake_function_framework compile_commands_json raw_output_report stdout_gtestlike_tests_report
                     stdout_ide_tests_report stdout_pretty_tests_report teamcity_tests_report stdout_teamcity_tests_report
                     warnings_report json_tests_report junit_tests_report xml_tests_report colour_report].freeze

    DEEP_DEPENDENCIES = %i[use_deep_dependencies generate_deep_dependencies auto_link_deep_dependencies].freeze

    def self.detect(data, text, from: nil)
      return SourceEra.new( era: from, source: :from, evidence: [], hint: hint( data ) ) unless from.nil?

      era, evidence = fingerprinted( data, text )
      hinted = hint( data )
      return SourceEra.new( era: era, source: :fingerprints, evidence: evidence, hint: hinted ) unless era.nil?
      return SourceEra.new( era: hinted, source: :hint, evidence: [], hint: hinted ) unless hinted.nil?

      return SourceEra.new( era: nil, source: :none, evidence: [], hint: nil )
    end

    # The era a version string names: '0.31.1' → '0.31', '1.2.0-rc1' → '1.2'. Versions
    # before 0.31 count as 0.31; versions after the last known era as nil.
    def self.era_of(version)
      match = version.to_s.match( /\A\s*(\d+)\.(\d+)/ )
      return nil if match.nil?

      major, minor = match.captures.map( &:to_i )
      return '0.31' if major.zero?

      era = "#{major}.#{minor}"
      return Registry::ERAS.include?( era ) ? era : nil
    end

    def self.hint(data)
      project = data[:project]
      return nil unless project.is_a?( Hash ) && project.key?( :ceedling_version )

      return era_of( project[:ceedling_version] )
    end

    def self.fingerprinted(data, text)
      found = { '0.31' => Fingerprints.v0_31( data, text ), '1.0' => Fingerprints.v1_0( data ) }
      era, evidence = found.find { |_era, list| !list.empty? }
      return [era, evidence || []]
    end

    private_class_method :hint, :fingerprinted
  end

  # The old configuration each era leaves behind, as short descriptions of what was found
  module Fingerprints
    def self.v0_31(data, text)
      found = project_0_31( dig( data, :project ) )
      found += (%i[import graceful_fail default_tasks] & data.keys).map { |key| ":#{key} at the top level" }
      found << ':defines ↳ :test_preprocess' if dig( data, :defines, :test_preprocess )
      found << 'COLLECTION_DEFINES_* / COLLECTION_PATHS_* in :tools' if text.match?( /COLLECTION_(?:DEFINES|PATHS)_/ )
      found << 'Ceedling.load_path in inline Ruby' if text.include?( 'Ceedling.load_path' )
      return found + plugins_0_31( data )
    end

    def self.project_0_31(project)
      return [] unless project.is_a?( Hash )

      found = ((VersionDetector::DEEP_DEPENDENCIES + [:options_paths]) & project.keys).map { |key| ":project ↳ :#{key}" }
      found << ':project ↳ :use_test_preprocessor as TRUE/FALSE' if [true, false].include?( project[:use_test_preprocessor] )
      return found
    end

    def self.plugins_0_31(data)
      enabled = dig( data, :plugins, :enabled )
      found = enabled.is_a?( Array ) ? (enabled.map( &:to_s ) & VersionDetector::OLD_PLUGINS).map { |name| "plugin #{name}" } : []
      tools = dig( data, :tools )
      found << ':tools ↳ :pre_* / :post_* hooks' if tools.is_a?( Hash ) && tools.keys.any? { |key| key.to_s.match?( /\A(?:pre|post)_/ ) }
      return found
    end

    def self.v1_0(data)
      found = []
      found << ':project ↳ :use_deep_preprocessor' if dig( data, :project, :use_deep_preprocessor )
      hooks = dig( data, :command_hooks )
      found << ':command_hooks ↳ :pre_release / :post_release' if hooks.is_a?( Hash ) && (hooks.key?( :pre_release ) || hooks.key?( :post_release ))
      untested = dig( data, :gcov, :untested_sources )
      found << ':gcov ↳ :untested_sources as TRUE/FALSE/:warn' if [true, false, :warn].include?( untested )
      return found
    end

    # Like Hash#dig, but nil wherever a level is not a Hash
    def self.dig(data, *path)
      return path.reduce( data ) { |level, key| level.is_a?( Hash ) ? level[key] : nil }
    end

    private_class_method :project_0_31, :plugins_0_31
  end
end
