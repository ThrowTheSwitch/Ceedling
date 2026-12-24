# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/includes/includes'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/test_invoker/standin_headerinator'
require 'ceedling/test_invoker/mock_locator'

describe StandinHeaderinator do
  before(:each) do
    @configurator    = double( "Configurator", cmock_mock_prefix: 'Mock', cmock_mock_suffix: '', get_cmock_config: {} )
    @loginator       = double( "Loginator" )
    @reportinator    = double( "Reportinator" )
    @file_wrapper    = double( "FileWrapper" )
    @file_path_utils = double( "FilePathUtils" )
    @mock_locator    = double( "MockLocator" )

    allow(@reportinator).to receive(:generate_module_progress).and_return( '' )
    allow(@loginator).to receive(:log)
    allow(@file_wrapper).to receive(:exist?).and_return( false )
    allow(@file_wrapper).to receive(:mkdir)
    allow(@file_wrapper).to receive(:write_blank_file)
    allow(@file_wrapper).to receive(:write)
    allow(@file_path_utils).to receive(:form_mock_header_filepath) { |dir, name| File.join( 'build/test/mocks', dir, name ) }
    allow(@file_path_utils).to receive(:form_partial_header_filepath) { |dir, name| File.join( 'build/test/partials', dir, name ) }
    allow(@file_path_utils).to receive(:form_mock_output_path) do |root, subdir|
      subdir.nil? || subdir.empty? ? root : File.join( root, subdir )
    end
    allow(@mock_locator).to receive(:header_search).and_return( :search )
    allow(@mock_locator).to receive(:locate).and_return( ['src/drivers/foo.h', 'drivers'] )
    allow(@mock_locator).to receive(:placement) do |mocks_root:, subdir:, **|
      dir = subdir.empty? ? mocks_root : File.join( mocks_root, subdir )
      MockLocator::MockPlacement.new( folder: nil, directory: dir, root: dir, reach: dir )
    end
    allow(@mock_locator).to receive(:search_directories) { |placement| [placement.directory] }
    allow(@mock_locator).to receive(:header_include) { |_include, header, _search| File.basename( header ) }
    allow(@mock_locator).to receive(:header_include_line) { |text| "#include \"#{text}\"" }

    @standins = described_class.new(
      configurator: @configurator, loginator: @loginator, reportinator: @reportinator,
      file_wrapper: @file_wrapper, file_path_utils: @file_path_utils, mock_locator: @mock_locator
    )

    @testable = TestInvokerTypes::Testable.new(
      name: 'a_test', filepath: 'test/TestFoo.c', paths: { mocks: 'build/test/mocks/a_test' },
      search_paths: ['build/test/mocks/a_test', 'build/test/mocks/a_test/hw', 'src'],
      mock_search_paths: ['build/test/mocks/a_test/hw']
    )
  end

  describe "#place" do
    # The real mock opens by including its header, so a macro that header defines is
    # visible through the stand-in too
    it "writes a mock's stand-in in its header's mirrored directory, including that header as the real mock will" do
      expect(@file_wrapper).to receive(:mkdir).with( 'build/test/mocks/a_test/drivers' )
      expect(@file_wrapper).to receive(:write)
        .with( 'build/test/mocks/a_test/drivers/MockFoo.h', "#{StandinHeaderinator::MARKER}\n#include \"foo.h\"\n" )

      @standins.place( @testable, [Include.new( 'MockFoo.h' )] )
    end

    # CMock names a mock's header with the header's own extension, which the test's #include repeats
    it "writes a stand-in with the extension its mock's #include names" do
      expect(@file_wrapper).to receive(:write).with( 'build/test/mocks/a_test/drivers/MockFoo.hpp', anything )
      expect(@file_wrapper).to_not receive(:write).with( 'build/test/mocks/a_test/drivers/MockFoo.h', anything )

      @standins.place( @testable, [Include.new( 'MockFoo.hpp' )] )
    end

    it "keeps the dots of a mock's name in its stand-in's path" do
      expect(@file_wrapper).to receive(:write).with( 'build/test/mocks/a_test/drivers/MockSensor.44.hpp', anything )

      @standins.place( @testable, [Include.new( 'MockSensor.44.hpp' )] )
    end

    it "includes the header by the line the real mock opens with" do
      allow(@mock_locator).to receive(:header_include_line).with( 'foo.h' ).and_return( '#include <foo.h>' )

      expect(@file_wrapper).to receive(:write).with( anything, "#{StandinHeaderinator::MARKER}\n#include <foo.h>\n" )

      @standins.place( @testable, [Include.new( 'MockFoo.h' )] )
    end

    # A stand-in written by an earlier version, or for a different header, would hide the
    # header's macros
    it "rewrites an existing stand-in whose contents are out of date" do
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      allow(@file_wrapper).to receive(:read).and_return( "// Ceedling intentionally blank file\n\n" )

      expect(@file_wrapper).to receive(:write).with( 'build/test/mocks/a_test/drivers/MockFoo.h', anything )

      @standins.place( @testable, [Include.new( 'MockFoo.h' )] )
    end

    it "reads only the start of an existing file to tell a stand-in from a real mock" do
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      expect(@file_wrapper).to receive(:read).with( 'build/test/mocks/a_test/drivers/MockFoo.h', StandinHeaderinator::MARKER_READ_LENGTH )
        .and_return( "/* AUTOGENERATED FILE. DO NOT EDIT. */\n" )
      expect(@file_wrapper).to_not receive(:read).with( 'build/test/mocks/a_test/drivers/MockFoo.h' )

      @standins.place( @testable, [Include.new( 'MockFoo.h' )] )
    end

    it "leaves an existing stand-in that is already current alone" do
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      allow(@file_wrapper).to receive(:read).and_return( "#{StandinHeaderinator::MARKER}\n#include \"foo.h\"\n" )

      expect(@file_wrapper).to_not receive(:write)

      @standins.place( @testable, [Include.new( 'MockFoo.h' )] )
    end

    it "resolves a mock's header through the test's header search" do
      expect(@mock_locator).to receive(:header_search).with( @testable ).and_return( :search )
      expect(@mock_locator).to receive(:locate).with( Include.new( 'MockFoo.h' ), collection: :search, complain: :error )
        .and_return( ['src/drivers/foo.h', 'drivers'] )

      @standins.place( @testable, [Include.new( 'MockFoo.h' )] )
    end

    it "gives the mirrored directories of the mocks it placed, once each" do
      dirs = @standins.place( @testable, [Include.new( 'MockFoo.h' ), Include.new( 'MockBar.h' )] )

      expect(dirs).to eq( ['build/test/mocks/a_test/drivers'] )
    end

    # The test's #include reaches the stand-in only from the directory the folder climbs from, so it must exist
    it "writes a climbing folder's stand-in where its mock will be, giving and making the directory it is reached from" do
      climbing = MockLocator::MockPlacement.new( folder: '../x', directory: 'build/test/mocks/a_test/_up_/x', root: 'build/test/mocks/a_test/_up_/_up_', reach: 'build/test/mocks/a_test/_up_/_up_' )
      allow(@mock_locator).to receive(:placement).with( mocks_root: 'build/test/mocks/a_test', subdir: 'drivers', include_path: '../x/MockFoo.h' ).and_return( climbing )
      allow(@mock_locator).to receive(:search_directories).with( climbing ).and_return( [climbing.directory, climbing.root] )

      expect(@file_wrapper).to receive(:mkdir).with( 'build/test/mocks/a_test/_up_/_up_' )
      expect(@file_wrapper).to receive(:write).with( 'build/test/mocks/a_test/_up_/x/MockFoo.h', anything )

      expect(@standins.place( @testable, [Include.new( '../x/MockFoo.h' )] ))
        .to eq( ['build/test/mocks/a_test/_up_/x', 'build/test/mocks/a_test/_up_/_up_'] )
    end

    # The real mock opens with the header by the text the test's search paths reach it by,
    # which a search path listing the header's own directory gives without the folder
    it "includes the header by the text its mock includes it by" do
      named = MockLocator::MockPlacement.new( folder: 'drivers', directory: 'build/test/mocks/a_test/drivers', root: 'build/test/mocks/a_test', reach: 'build/test/mocks/a_test' )
      allow(@mock_locator).to receive(:placement).and_return( named )
      allow(@mock_locator).to receive(:header_include).with( Include.new( 'drivers/MockFoo.h' ), 'src/drivers/foo.h', :search ).and_return( 'foo.h' )

      expect(@file_wrapper).to receive(:write).with( 'build/test/mocks/a_test/drivers/MockFoo.h', "#{StandinHeaderinator::MARKER}\n#include \"foo.h\"\n" )

      @standins.place( @testable, [Include.new( 'drivers/MockFoo.h' )] )
    end

    it "places no stand-in and gives no directories when the test has no mock root" do
      @testable.paths = {}

      expect(@file_wrapper).to_not receive(:write)
      expect(@standins.place( @testable, [Include.new( 'MockFoo.h' )] )).to eq( [] )
    end

    it "places a Partial mock's stand-in by its own #include path, resolving no header" do
      expect(@mock_locator).to_not receive(:locate)
      expect(@file_wrapper).to receive(:write_blank_file)
        .with( "build/test/mocks/a_test/Mock#{PARTIAL_FILENAME_PREFIX}foo_interface.h" )

      expect(@standins.place( @testable, [Include.new( "Mock#{PARTIAL_FILENAME_PREFIX}foo_interface.h" )] )).to eq( [] )
    end

    it "places a Partial's stand-in beneath its test when its #include names no directory" do
      expect(@file_wrapper).to receive(:mkdir).with( 'build/test/partials/a_test' )
      expect(@file_wrapper).to receive(:write_blank_file)
        .with( "build/test/partials/a_test/#{PARTIAL_FILENAME_PREFIX}config_impl.h" )

      @standins.place( @testable, [Include.new( "#{PARTIAL_FILENAME_PREFIX}config_impl.h" )] )
    end

    it "places a Partial's stand-in under the directory its generated #include names" do
      expect(@file_wrapper).to receive(:mkdir).with( 'build/test/partials/a_test/drivers/uart' )
      expect(@file_wrapper).to receive(:write_blank_file)
        .with( "build/test/partials/a_test/drivers/uart/#{PARTIAL_FILENAME_PREFIX}config_impl.h" )

      @standins.place( @testable, [Include.new( "drivers/uart/#{PARTIAL_FILENAME_PREFIX}config_impl.h" )] )
    end

    # Mock generation tracks the file at a mock's path as an input, so rewriting it would
    # invalidate the mock for nothing
    it "leaves a real mock or Partial already at a stand-in's path alone" do
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      allow(@file_wrapper).to receive(:read).and_return( "/* AUTOGENERATED FILE. DO NOT EDIT. */\n" )
      expect(@file_wrapper).to_not receive(:write)
      expect(@file_wrapper).to_not receive(:write_blank_file)
      expect(@file_wrapper).to_not receive(:mkdir)

      @standins.place( @testable, [Include.new( 'MockFoo.h' ), Include.new( "#{PARTIAL_FILENAME_PREFIX}config_impl.h" )] )
    end

    it "passes on how to treat a missing header, and places nothing for a mock without one" do
      expect(@mock_locator).to receive(:locate).with( Include.new( 'MockGone.h' ), collection: anything, complain: :ignore ).and_return( [nil, nil] )
      expect(@file_wrapper).to_not receive(:write)

      expect(@standins.place( @testable, [Include.new( 'MockGone.h' )], complain: :ignore )).to eq( [] )
    end

    it "writes a stand-in only for a name with both the mock prefix and suffix" do
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '_sfx' )

      expect(@file_wrapper).to receive(:write).with( 'build/test/mocks/a_test/drivers/MockFoo_sfx.h', anything )
      expect(@file_wrapper).to_not receive(:write).with( 'build/test/mocks/a_test/drivers/MockFoo.h', anything )

      @standins.place( @testable, [Include.new( 'MockFoo_sfx.h' ), Include.new( 'MockFoo.h' )] )
    end

    # With no prefix, a mocked Partial's name begins as a Partial's own does
    it "places a mocked Partial below the mock root alone when mocks have no prefix" do
      allow(@configurator).to receive_messages( cmock_mock_prefix: '', cmock_mock_suffix: '_mock' )
      expect(@file_path_utils).to_not receive(:form_partial_header_filepath)
      expect(@file_wrapper).to receive(:write_blank_file).once.with( "build/test/mocks/a_test/#{PARTIAL_FILENAME_PREFIX}config_interface_mock.h" )

      @standins.place( @testable, [Include.new( "#{PARTIAL_FILENAME_PREFIX}config_interface_mock.h" )] )
    end

    it "places nothing for an ordinary header" do
      expect(@file_wrapper).to_not receive(:write_blank_file)

      expect(@standins.place( @testable, [Include.new( 'foo.h' )] )).to eq( [] )
    end
  end
end
