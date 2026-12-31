# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filename_extension'
require 'ceedling/test_invoker/test_source_file_directive_resolver'
require 'ceedling/test_invoker/test_source_file_locator'
require 'ceedling/exceptions'

describe TestSourceFileDirectiveResolver do
  before(:each) do
    @test_context_extractor = double( "TestContextExtractor" )
    @locator                = instance_double( "TestSourceFileLocator", earlier: nil )
    @configurator               = double( "Configurator" )
    @loginator                     = double( "Loginator" )

    @resolver = described_class.new(
      {
        :test_context_extractor => @test_context_extractor,
        :test_source_file_locator => @locator,
        :configurator               => @configurator,
        :loginator                     => @loginator
      }
    )
  end

  describe "#resolve" do
    it "resolves additive-only entries into the first return value, leaving the second empty" do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
        .with( 'test/TestFoo.c' ).and_return( ['foo.c'] )
      allow(@locator).to receive(:locate)
        .with( 'foo.c', test_filepath: 'test/TestFoo.c', context: :test ).and_return( 'src/foo.c' )

      additive, subtractive = @resolver.resolve( 'test/TestFoo.c', :test )

      expect(additive).to eq( ['src/foo.c'] )
      expect(subtractive).to eq( {} )
    end

    it "drops an additive entry the locator could not resolve" do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list).and_return( ['missing.c'] )
      allow(@locator).to receive(:locate).and_return( nil )

      expect(@resolver.resolve( 'test/TestFoo.c', :test )).to eq( [[], {}] )
    end

    it "drops a subtractive entry the locator could not resolve, rather than keeping it with no file" do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
        .with( 'test/TestFoo.c' ).and_return( ['-:missing.c'] )
      allow(@locator).to receive(:locate)
        .with( '-:missing.c', test_filepath: 'test/TestFoo.c', context: :test ).and_return( nil )

      _, subtractive = @resolver.resolve( 'test/TestFoo.c', :test )

      expect(subtractive).to eq( {} )
    end

    it "gives each subtractive entry the file it names, for the test that holds it" do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
        .with( 'test/unit/TestFoo.c' ).and_return( ['-:../common/extra.c'] )
      allow(@locator).to receive(:locate)
        .with( '-:../common/extra.c', test_filepath: 'test/unit/TestFoo.c', context: :test ).and_return( 'test/common/extra.c' )

      _, subtractive = @resolver.resolve( 'test/unit/TestFoo.c', :test )

      expect(subtractive).to eq( { '-:../common/extra.c' => ['test/common/extra.c'] } )
    end
  end

  describe "#resolve for an entry the lookup by name takes another way" do
    before(:each) do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list).and_return( [entry] )
      allow(@locator).to receive(:locate).with( entry, test_filepath: 'test/TestFoo.c', context: :test ).and_return( 'src/uart.c' )
      allow(@locator).to receive(:earlier).with( entry, test_filepath: 'test/TestFoo.c', context: :test ).and_return( 'lib/uart.c' )
    end

    context "when the entry excludes a file" do
      let(:entry) { '-:src/uart.c' }

      it "lists the file it names first, then the other" do
        expect(@resolver.resolve( 'test/TestFoo.c', :test )).to eq( [[], { '-:src/uart.c' => ['src/uart.c', 'lib/uart.c'] }] )
      end
    end

    context "when another entry adds the file the excluding entry names" do
      let(:entry) { '-:src/uart.c' }

      before(:each) do
        allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list).and_return( ['spi.c', 'acme/src/uart.c', entry] )
        allow(@locator).to receive(:locate).with( entry, any_args ).and_return( 'lib/acme/src/uart.c' )
        allow(@locator).to receive(:locate).with( 'spi.c', any_args ).and_return( 'src/spi.c' )
        allow(@locator).to receive(:locate).with( 'acme/src/uart.c', any_args ).and_return( 'lib/acme/src/uart.c' )
      end

      it "lists only the file the lookup by name finds" do
        expect(@resolver.resolve( 'test/TestFoo.c', :test )).to eq( [['src/spi.c', 'lib/acme/src/uart.c'], { entry => ['lib/uart.c'] }] )
      end

      it "still lists that file where the lookup by name finds it too" do
        allow(@locator).to receive(:earlier).and_return( 'lib/acme/src/uart.c' )
        expect(@resolver.resolve( 'test/TestFoo.c', :test ).last).to eq( { entry => ['lib/acme/src/uart.c'] } )
      end
    end

    context "when the entry adds a file" do
      let(:entry) { 'src/uart.c' }

      it "adds the file it names alone" do
        expect(@resolver.resolve( 'test/TestFoo.c', :test )).to eq( [['src/uart.c'], {}] )
      end
    end
  end

  describe "#validate!" do
    before(:each) do
      allow(@configurator).to receive(:extension_source).and_return( FilenameExtension.new('.c') )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
    end

    it "raises for a -: entry with an unrecognized extension, exactly as it would for an additive entry" do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
        .with( 'test/TestFoo.c' ).and_return( ['-:foo.txt'] )

      expect {
        @resolver.validate!( test: 'TestFoo', test_filepath: 'test/TestFoo.c', context: TEST_SYM )
      }.to raise_error( CeedlingException, /'foo\.txt'.*not a .*\.c.*source file/ )
    end

    it "looks entries up in the build's own context" do
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
        .with( 'test/TestFoo.c' ).and_return( ['foo.c'] )
      expect(@locator).to receive(:locate)
        .with( 'foo.c', test_filepath: 'test/TestFoo.c', context: :gcov ).and_return( 'src/foo.c' )

      @resolver.validate!( test: 'TestFoo', test_filepath: 'test/TestFoo.c', context: :gcov )
    end

    context "when assembly support is enabled" do
      before(:each) do
        allow(@configurator).to receive(:test_build_use_assembly).and_return( true )
        allow(@configurator).to receive(:extension_assembly).and_return( FilenameExtension.new('.asm') )
      end

      it "does not raise for an entry with the assembly extension" do
        allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
          .with( 'test/TestFoo.c' ).and_return( ['foo.asm'] )
        allow(@locator).to receive(:locate)
          .with( 'foo.asm', test_filepath: 'test/TestFoo.c', context: TEST_SYM ).and_return( 'src/foo.asm' )

        expect {
          @resolver.validate!( test: 'TestFoo', test_filepath: 'test/TestFoo.c', context: TEST_SYM )
        }.to_not raise_error
      end

      it "still does not raise for an entry with the ordinary source extension" do
        allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
          .with( 'test/TestFoo.c' ).and_return( ['foo.c'] )
        allow(@locator).to receive(:locate)
          .with( 'foo.c', test_filepath: 'test/TestFoo.c', context: TEST_SYM ).and_return( 'src/foo.c' )

        expect {
          @resolver.validate!( test: 'TestFoo', test_filepath: 'test/TestFoo.c', context: TEST_SYM )
        }.to_not raise_error
      end

      it "raises naming both accepted extensions for an entry matching neither" do
        allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
          .with( 'test/TestFoo.c' ).and_return( ['foo.txt'] )

        expect {
          @resolver.validate!( test: 'TestFoo', test_filepath: 'test/TestFoo.c', context: TEST_SYM )
        }.to raise_error( CeedlingException, /not a \.c or \.asm source file/ )
      end
    end
  end

  describe "#remove_subtracted" do
    it "removes a resolved subtractive path present in sources, logging one NOTICE naming the raw entry and the removed path" do
      sources = ['src/foo.c', 'src/bar.c']
      subtractive = { '-:bar.c' => ['src/bar.c'] }

      expect(@loginator).to receive(:log).with(
        a_string_matching(/-:bar\.c/).and(a_string_matching(/src\/bar\.c/)).and(a_string_matching(/test\/TestFoo\.c/)),
        Verbosity::COMPLAIN,
        LogLabels::NOTICE
      )

      result = @resolver.remove_subtracted( sources, subtractive: subtractive, test_filepath: 'test/TestFoo.c' )

      expect(result).to eq( ['src/foo.c'] )
    end

    it "does nothing and logs nothing for a subtractive entry not present in sources" do
      sources = ['src/foo.c']
      subtractive = { '-:nonexistent.c' => ['src/nonexistent.c'] }

      expect(@loginator).to_not receive(:log)

      result = @resolver.remove_subtracted( sources, subtractive: subtractive, test_filepath: 'test/TestFoo.c' )

      expect(result).to eq( ['src/foo.c'] )
    end

    it "removes more than one subtractive entry correctly" do
      sources = ['src/foo.c', 'src/bar.c', 'src/baz.c']
      subtractive = { '-:bar.c' => ['src/bar.c'], '-:baz.c' => ['src/baz.c'] }

      allow(@loginator).to receive(:log)

      result = @resolver.remove_subtracted( sources, subtractive: subtractive, test_filepath: 'test/TestFoo.c' )

      expect(result).to eq( ['src/foo.c'] )
    end

    it "removes only the file an entry names when the test links that and the other" do
      expect(@loginator).to receive(:log).with( /in 'test\/TestFoo\.c' leaves 'src\/uart\.c' out/, Verbosity::COMPLAIN, LogLabels::NOTICE )

      result = @resolver.remove_subtracted(
        ['lib/uart.c', 'src/uart.c'], subtractive: { '-:src/uart.c' => ['src/uart.c', 'lib/uart.c'] }, test_filepath: 'test/TestFoo.c'
      )

      expect(result).to eq( ['lib/uart.c'] )
    end

    it "removes the other file when the test doesn't link the one an entry names" do
      expect(@loginator).to receive(:log).with( /in 'test\/TestFoo\.c' leaves 'lib\/uart\.c' out/, Verbosity::COMPLAIN, LogLabels::NOTICE )

      result = @resolver.remove_subtracted(
        ['src/foo.c', 'lib/uart.c'], subtractive: { '-:src/uart.c' => ['src/uart.c', 'lib/uart.c'] }, test_filepath: 'test/TestFoo.c'
      )

      expect(result).to eq( ['src/foo.c'] )
    end

    it "removes a file two entries name once, and nothing in its place" do
      expect(@loginator).to receive(:log).once
      files = ['src/uart.c', 'lib/uart.c']

      result = @resolver.remove_subtracted(
        files, subtractive: { '-:src/uart.c' => files, '-:./src/uart.c' => files }, test_filepath: 'test/TestFoo.c'
      )

      expect(result).to eq( ['lib/uart.c'] )
    end
  end
end
