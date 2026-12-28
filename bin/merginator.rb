# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require_relative 'recursive_merger'

class Merginator

  constructor :reportinator

  def setup
    # ...
  end


  def merge(config:, mixin:, warnings:)
    # Find any incompatible merge values in config and mixin
    validate = validate_merge( config:config, mixin:mixin, mismatches:warnings )

    # Merge mixin into config using custom recursive logic that preserves
    # priority order for both single values and lists. See RecursiveMerger
    # for the full set of merge rules.
    RecursiveMerger.merge!( config, mixin )

    return validate
  end

  ### Private

  private

  # Recursive inspection of mergeable base config & mixin
  def validate_merge(config:, mixin:, key_path:[], mismatches:)
    # Track whether all matching hash key paths have matching value types
    valid = true
    
    # Get all keys from both hashes
    all_keys = (config.keys + mixin.keys).uniq
    
    all_keys.each do |key|
      current_path = key_path + [key]
      
      # Skip if key doesn't exist in both hashes
      next unless config.key?(key) && mixin.key?(key)
      
      config_value = config[key]
      mixin_value = mixin[key]
      
      if config_value.is_a?(Hash) && mixin_value.is_a?(Hash)
        # Recursively check nested hashes
        sub_result = validate_merge(
          config: config_value,
          mixin: mixin_value,
          key_path: current_path,
          mismatches: mismatches
        )

        valid = false unless sub_result

      # When the config value is already a list, merging any mixin value into it is allowed —
      # RecursiveMerger handles all list combinations without type errors.
      elsif !config_value.is_a?(Array)
        # Compare the kinds of non-hash values
        unless same_kind?( config_value, mixin_value )
          # If mergeable values at key paths in common are not the same kind, register this
          valid = false
          key_path_str = @reportinator.generate_config_walk( current_path )
          warning = "At #{key_path_str}, the project configuration has #{describe( config_value )} and the mixin has #{describe( mixin_value )}."
 
          # Do not use `<<` as it is locally scoped
          mismatches.push( warning )
        end
      end
    end
        
    return valid
  end

  # Whether one value can stand in for the other. One setting can take single values of
  # several Ruby classes, such as `4` or `:auto`, so only the shapes of the two are compared.
  def same_kind?(config_value, mixin_value)
    return kind( config_value ) == kind( mixin_value )
  end

  # The shape of a value, whatever the class of a single one
  def kind(value)
    case value
    when Hash     then :group
    when Array    then :list
    when NilClass then :none
    else               :single
    end
  end

  # A value as a configuration file's author sees it. Only a simple one is short enough to show.
  def describe(value)
    return 'a list' if value.is_a?( Array )
    return 'a group of settings' if value.is_a?( Hash )
    return 'no value' if value.nil?
    return "`#{value.inspect}`"
  end

end