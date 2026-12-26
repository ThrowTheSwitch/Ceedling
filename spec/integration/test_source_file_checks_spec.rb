# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Checking TEST_SOURCE_FILE() entries against a real project. Real test files are scanned by
# the real context extractor, and the real resolver looks each entry up through the real
# file finder in a temporary project configured by the real configuration pipeline.

require 'spec_helper'
require 'configurator_integration_helper'
require 'ceedling/parsing_parcels'
require 'ceedling/includes/include_factory'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/filesystem/test_build_layout'
require 'ceedling/test_context_extractor'
require 'ceedling/test_invoker/test_source_file_advice'
require 'ceedling/test_invoker/test_source_file_answers'
require 'ceedling/test_invoker/test_source_file_directive_resolver'
require 'ceedling/test_invoker/test_source_file_locator'
require 'ceedling/test_invoker/test_source_file_notices'
require 'file_finder_factory'

describe 'TEST_SOURCE_FILE() checks (integration)' do
  include ConfiguratorIntegrationHelpers

  def test_file(entries)
    lines = entries.map { |entry| "TEST_SOURCE_FILE(\"#{entry}\")\n" }.join
    return "#include \"unity.h\"\n#{lines}void test_it(void) {}\n"
  end

  def project_files
    return {
      'src/calc.c'        => "int calc(void) { return 1; }\n",
      'src/calc.h'        => "int calc(void);\n",
      'src/a/dup.c'       => "int dup(void) { return 1; }\n",
      'lib/a/dup.c'       => "int dup(void) { return 2; }\n",
      'lib/extra.c'       => "int extra(void) { return 7; }\n",
      'test/test_m1.c'    => test_file( ['calc.c'] ),
      'test/test_m2.c'    => test_file( ['calc.c'] ),
      'test/unit/test_m3.c' => test_file( ['../../lib/extra.c'] )
    }
  end

  def project_yaml(preprocessor: :none)
    return <<~YAML
      :project:
        :build_root: build
        :use_test_preprocessor: :#{preprocessor}
      :paths:
        :test: [test/**]
        :source: [src/**, lib/**]
        :include: [src/**]
    YAML
  end

  def objects
    graph        = configure( project_yaml )
    configurator = graph[:configurator]
    loginator    = graph[:loginator]
    file_wrapper = graph[:file_wrapper]

    layout          = TestBuildLayout.new( configurator: configurator, file_wrapper: file_wrapper )
    file_path_utils = FilePathUtils.new( configurator: configurator, file_wrapper: file_wrapper, test_build_layout: layout )
    file_finder     = FileFinderFactory.build(
      configurator: configurator, loginator: loginator, file_wrapper: file_wrapper, file_path_utils: file_path_utils,
      test_build_layout: layout, yaml_wrapper: graph[:yaml_wrapper]
    )
    extractor = TestContextExtractor.new(
      configurator: configurator, parsing_parcels: ParsingParcels.new, include_factory: IncludeFactory.new( configurator: configurator, test_build_layout: layout ),
      partializer_config: double( 'partializer_config' ).as_null_object, file_path_utils: file_path_utils, file_wrapper: file_wrapper,
      yaml_wrapper: graph[:yaml_wrapper], loginator: loginator
    )
    answers = TestSourceFileAnswers.new( file_finder: file_finder, configurator: configurator )
    advice  = TestSourceFileAdvice.new( file_finder: file_finder, configurator: configurator, test_source_file_answers: answers )
    notices = TestSourceFileNotices.new( configurator: configurator, test_source_file_answers: answers, test_source_file_advice: advice )
    locator = TestSourceFileLocator.new(
      file_finder: file_finder, test_source_file_answers: answers, test_source_file_notices: notices, loginator: loginator
    )
    resolver = TestSourceFileDirectiveResolver.new(
      test_context_extractor: extractor, test_source_file_locator: locator, configurator: configurator, loginator: loginator
    )

    return { configurator: configurator, loginator: loginator, file_path_utils: file_path_utils, file_finder: file_finder, extractor: extractor, resolver: resolver }
  end

  def scan(extractor, tests)
    tests.each { |test| extractor.collect_simple_context_from_file( test, nil, TestContextExtractor::Context::BUILD_DIRECTIVE_SOURCE_FILES ) }
  end

  it "passes a test's real entries, including one reached through .." do
    in_temp_project( project_files ) do
      o = objects
      tests = %w[test/test_m1.c test/test_m2.c test/unit/test_m3.c]
      scan( o[:extractor], tests )

      tests.each do |test|
        expect { o[:resolver].validate!( test: test.ext( '' ), test_filepath: test, context: :test ) }.to_not raise_error
      end
    end
  end

  # The unit spec for TestSourceFileLocator holds each text. This shows which entries log one
  # through the collections a real configuration gathers.
  it 'says which entries may come to another file, once for each cause' do
    files = project_files.merge(
      'test/test_m1.c' => test_file( ['src/calc.c', 'a/dup.c'] ),
      'test/test_m2.c' => test_file( ['lib/extra.c', 'a/dup.c', 'calc.c'] )
    )

    in_temp_project( files ) do
      o      = objects
      tests  = %w[test/test_m1.c test/test_m2.c test/unit/test_m3.c]
      logged = []
      allow( o[:loginator] ).to receive( :log_once ) { |message, *, cause:| logged << [cause, message[/TEST_SOURCE_FILE\("[^"]+"\)/]] }
      scan( o[:extractor], tests )
      tests.each { |test| o[:resolver].validate!( test: test.ext( '' ), test_filepath: test, context: :test ) }

      expect( logged.uniq( &:first ).map( &:last ) ).to eq( ['TEST_SOURCE_FILE("src/calc.c")', 'TEST_SOURCE_FILE("a/dup.c")'] )
      expect( logged.length ).to eq( 4 )
    end
  end
end
