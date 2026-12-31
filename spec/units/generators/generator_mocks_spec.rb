# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/generators/generator_mocks'

describe GeneratorMocks do
  before(:each) do
    @configurator = double( 'Configurator' )
    @mocks = described_class.new( { configurator: @configurator } )
  end

  describe '#build_configuration' do

    it 'sets :mock_path to the given output path' do
      allow(@configurator).to receive(:get_cmock_config).and_return( {} )
      allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::NORMAL )

      config = @mocks.build_configuration( 'build/test/mocks/a_test' )

      expect( config[:mock_path] ).to eq( 'build/test/mocks/a_test' )
    end

    describe 'verbosity mapping' do
      # CMock's own verbosity scale is coarser than Ceedling's: 0 errors only,
      # 1 warnings and errors, 2 normal, 3 verbose. Only the two ends of
      # Ceedling's own scale get a distinct mapping; everything in the middle
      # settles on CMock's "warnings and errors" as a reasonable default.
      it 'maps SILENT to 0' do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::SILENT )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 0 )
      end

      it 'defaults to 1 at COMPLAIN' do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::COMPLAIN )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 1 )
      end

      it 'defaults to 1 at NORMAL' do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::NORMAL )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 1 )
      end

      it 'defaults to 1 at OBNOXIOUS' do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::OBNOXIOUS )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 1 )
      end

      it 'maps DEBUG to 3' do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::DEBUG )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 3 )
      end

      # CMock has no level quieter than "errors only" -- it is never fully silent.
      it 'also maps ERRORS to 0, the same as SILENT' do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::ERRORS )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 0 )
      end
    end

    describe 'configuration overrides' do
      it "merges a given override onto the computed configuration, the override winning" do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::NORMAL )

        config = @mocks.build_configuration( 'out', overrides: { verbosity: 3 } )

        expect( config[:verbosity] ).to eq( 3 )
      end

      it "leaves the computed configuration untouched when no override is given" do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::NORMAL )

        config = @mocks.build_configuration( 'out' )

        expect( config[:verbosity] ).to eq( 1 )
      end

      it "merges an override key that isn't otherwise computed here at all" do
        allow(@configurator).to receive(:get_cmock_config).and_return( {} )
        allow(@configurator).to receive(:project_verbosity).and_return( Verbosity::NORMAL )

        config = @mocks.build_configuration( 'out', overrides: { treat_inlines: :exclude } )

        expect( config[:treat_inlines] ).to eq( :exclude )
      end
    end

  end

  # A real CMock looks on disk for the Unity it uses, so building one is covered in
  # spec/integration/generators/generator_mocks_spec.rb
  describe '#manufacture' do
    # In a build, Ceedling's own progress line names each mock, so the build's hook logs a
    # framework's progress at DEBUG
    it "builds a CMock instance from the given configuration and the build's logging hook" do
      config = { mock_path: 'out' }
      cmock  = instance_double( CMock )
      expect( CMock ).to receive( :new ).with( { mock_path: 'out', logger: FrameworkLogging.build_hook } ).and_return( cmock )

      expect( @mocks.manufacture( config ) ).to be( cmock )
    end

    it "leaves the caller's configuration without the hook" do
      config = { mock_path: 'out' }
      allow( CMock ).to receive( :new ).and_return( instance_double( CMock ) )

      @mocks.manufacture( config )

      expect( config ).to eq( { mock_path: 'out' } )
    end
  end

  # A plugin such as FFF replaces CMock with a class of its own under CMock's name
  describe '#generator_name' do
    it 'names the class that writes each mock' do
      expect( @mocks.generator_name ).to eq( 'CMock' )
    end

    it 'names a replacement class' do
      stub_const( 'CMock', Class.new { def self.name() 'FffCMockWrapper' end } )

      expect( @mocks.generator_name ).to eq( 'FffCMockWrapper' )
    end
  end

end
