# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'yaml'

# DIY builds Ceedling's objects from lib/ceedling/objects.yml, and an object fails to
# construct when its entry composes other than what its constructor takes. Unit specs
# build their subjects by hand, so only a real build would otherwise notice a missed
# entry. This checks the test pipeline's classes against objects.yml as it ships, read
# from disk.
describe 'Test pipeline object wiring (integration)' do
  OBJECTS_WIRING = YAML.load_file( File.expand_path( '../../../lib/ceedling/objects.yml', __dir__ ) ).freeze

  %w[
    test_invoker test_pipeline_manager test_build_setup test_includes_extractinator test_bare_includes_extractinator
    test_includes_preprocessinator test_includes_reconcilinator test_include_pairinator test_build_planner
    partial_files_preprocessinator partials_manager
    test_build_executor test_file_preprocessinator test_runner_generatinator test_search_paths mock_locator
    standin_headerinator test_source_file_directive_resolver test_source_file_locator test_source_file_answers
    test_source_file_advice test_source_file_notices test_substitutions compilation_retryinator
  ].map { |name| [name, "ceedling/test_invoker/#{name}"] }.concat( [
    ['build_log_writer',                 'ceedling/build_log_writer'],
    ['generator_test_results_backtrace', 'ceedling/generators/generator_test_results_backtrace'],
    ['build_step_doctor',                'ceedling/diagnostics/build_step_doctor'],
    ['header_collision_specialist',      'ceedling/diagnostics/header_collision_specialist'],
    ['missing_symbol_specialist',        'ceedling/diagnostics/missing_symbol_specialist'],
    ['duplicate_symbol_specialist',      'ceedling/diagnostics/duplicate_symbol_specialist'],
    ['partial_name_specialist',          'ceedling/diagnostics/partial_name_specialist'],
    ['include_depth_specialist',         'ceedling/diagnostics/include_depth_specialist'],
    ['prerequisite_header_specialist',   'ceedling/diagnostics/prerequisite_header_specialist'],
    ['preprocessinator_file_assembler',  'ceedling/preprocess/preprocessinator_file_assembler'],
    ['partializer',                      'ceedling/partials/partializer'],
    ['partializer_helper',               'ceedling/partials/partializer_helper'],
    ['partializer_reconciler',           'ceedling/partials/partializer_reconciler'],
    ['partializer_utils',                'ceedling/partials/partializer_utils'],
    ['generator_partials',               'ceedling/generators/generator_partials'],
    ['test_build_layout',                'ceedling/filesystem/test_build_layout'],
    ['dependinator',                     'ceedling/dependencies/dependinator'],
    ['file_path_utils',                  'ceedling/filesystem/file_path_utils'],
    ['file_finder',                      'ceedling/filesystem/file_finder'],
    ['include_factory',                  'ceedling/includes/include_factory']
  ] ).each do |name, path|
    it "composes exactly what #{name}'s constructor takes" do
      require path
      klass = Object.const_get( name.split( '_' ).map( &:capitalize ).join )

      expect(OBJECTS_WIRING.dig( name, 'compose' )).to match_array( klass.constructor_keys.map( &:to_s ) )
    end
  end
end
