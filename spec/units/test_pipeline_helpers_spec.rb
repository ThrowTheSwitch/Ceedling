# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/test_invoker/test_pipeline_helpers'

# A bare includer, exactly as any real pipeline stage class would mix this
# module in -- `dependency_meta` reads `@configurator` from whatever host
# object includes it, so this stand-in only needs that one ivar.
class TestPipelineHelpersIncluder
  include TestPipelineHelpers

  attr_accessor :configurator, :preprocessinator, :dependinator

  def initialize(configurator, preprocessinator = nil, dependinator = nil)
    @configurator     = configurator
    @preprocessinator = preprocessinator
    @dependinator     = dependinator
  end
end

describe TestPipelineHelpers do
  before(:each) do
    @configurator = double( "Configurator" )
    allow(@configurator).to receive(:test_build_preprocess_force_fallback).and_return( false )

    @host = TestPipelineHelpersIncluder.new( @configurator )
  end

  describe "#dependency_meta" do
    it "returns flags, defines, and search paths given no other keyword" do
      meta = @host.dependency_meta( flags: ['-Wall'], defines: ['TEST'], search_paths: ['src'] )

      expect( meta[:flags] ).to eq( ['-Wall'] )
      expect( meta[:defines] ).to eq( ['TEST'] )
      expect( meta[:search_paths] ).to eq( ['src'] )
    end

    it "defaults tools to an empty list when not given" do
      meta = @host.dependency_meta( flags: [], defines: [], search_paths: [] )

      expect( meta[:tools] ).to eq( [] )
    end

    it "carries whatever tools list is given" do
      tool = { name: 'fake compiler' }
      meta = @host.dependency_meta( flags: [], defines: [], search_paths: [], tools: [tool] )

      expect( meta[:tools] ).to eq( [tool] )
    end

    it "defaults preprocess_force_fallback to the configurator's current setting when not given" do
      allow(@configurator).to receive(:test_build_preprocess_force_fallback).and_return( true )

      meta = @host.dependency_meta( flags: [], defines: [], search_paths: [] )

      expect( meta[:preprocess_force_fallback] ).to be(true)
    end

    it "carries an explicitly given preprocess_force_fallback instead of asking the configurator" do
      meta = @host.dependency_meta( flags: [], defines: [], search_paths: [], preprocess_force_fallback: true )

      expect( meta[:preprocess_force_fallback] ).to be(true)
    end

    it "omits :partials entirely when not given, rather than carrying a meaningless nil" do
      meta = @host.dependency_meta( flags: [], defines: [], search_paths: [] )

      expect( meta ).to_not have_key( :partials )
    end

    it "carries whatever :partials config is given" do
      partials_config = { max_extraction_length: 5000 }
      meta = @host.dependency_meta( flags: [], defines: [], search_paths: [], partials: partials_config )

      expect( meta[:partials] ).to eq( partials_config )
    end
  end

  # A preprocessor output depends on every project file it read. The files Ceedling
  # generates derive from those and would only ever look changed.
  describe "#register_preprocessed_dependencies" do
    # A test whose mocks, when it has a mock root, are generated in its own directory there
    def testable(mocks: nil)
      return TestInvokerTypes::Testable.new( name: 'test_a', paths: { mocks: mocks }.compact )
    end

    it "registers the project files an output entered, leaving out those below the build root" do
      preprocessinator = double( "Preprocessinator" )
      dependinator     = double( "Dependinator" )
      allow(@configurator).to receive(:project_build_root).and_return( 'build' )
      allow(preprocessinator).to receive(:preprocessed_dependencies).with( preprocessed_filepath: 'build/out/test_a.c' )
        .and_return( ['test/test_a.c', 'build/test/mocks/test_a/mock_config.h', 'src/config.h', 'builder/b.h'] )

      expect(dependinator).to receive(:register).with( 'build/target', files: ['test/test_a.c', 'src/config.h', 'builder/b.h'] )

      TestPipelineHelpersIncluder.new( @configurator, preprocessinator, dependinator )
        .register_preprocessed_dependencies( 'build/target', 'build/out/test_a.c', testable )
    end

    # The files registered of those an output entered, with mocks generated in `mocks/test_a/_t_`
    def registered(entered, build_root: 'build')
      preprocessinator = double( "Preprocessinator", preprocessed_dependencies: entered )
      dependinator     = double( "Dependinator" )
      allow(@configurator).to receive(:project_build_root).and_return( build_root )

      kept = nil
      allow(dependinator).to receive(:register) { |_target, files:| kept = files }

      TestPipelineHelpersIncluder.new( @configurator, preprocessinator, dependinator )
        .register_preprocessed_dependencies( 'build/target', 'build/out/test_a.c', testable( mocks: 'mocks/test_a/_t_' ) )

      return kept
    end

    it "leaves out a mock generated in the test's own mock root outside the build root" do
      expect( registered( ['test/test_a.c', 'mocks/test_a/_t_/mock_b.h', 'mocks/hand/config.h'] ) ).to eq( ['test/test_a.c', 'mocks/hand/config.h'] )
    end

    it "leaves out files below the build root however they are spelled" do
      entered = ['src/a.h', './build/test/mocks/mock_b.h', File.expand_path( 'build/test/mocks/mock_c.h' )]

      expect( registered( entered ) ).to eq( ['src/a.h'] )
    end

    it "leaves out files below the build root in another letter case on Windows" do
      stub_const( 'ProjectPaths::WINDOWS', true )

      expect( registered( ['src/a.h', 'Build/test/mocks/mock_b.h'] ) ).to eq( ['src/a.h'] )
    end
  end
end
