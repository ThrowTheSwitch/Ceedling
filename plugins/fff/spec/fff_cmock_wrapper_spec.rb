# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'tmpdir'
require 'fileutils'

repo_root = File.expand_path( '../../..', __dir__ )
$LOAD_PATH.unshift( File.join( repo_root, 'lib' ), File.join( repo_root, 'vendor/cmock/lib' ) )

require 'fff.rb'

# GH #1377: A fake gets the extra includes CMock would give a mock of the same header.
# Each example runs the wrapper Ceedling swaps in for CMock, with Ceedling's own
# :includes default, and reads back the files it writes.
describe FffCMockWrapper do

  around(:each) do |example|
    Dir.mktmpdir do |root|
      @root = root
      @header = File.join( root, 'src', 'bar.h' )
      FileUtils.mkdir_p( File.dirname( @header ) )
      File.write( @header, "void bar_turn_on(void);\n" )
      example.run
    end
  end

  def fake(options = {})
    mock_path = File.join( @root, 'mocks' )
    config = { :mock_prefix => 'mock_', :mock_path => mock_path, :includes => [], :verbosity => 0 }
    FffCMockWrapper.new( config.merge( options ) ).setup_mocks( @header )
    return {
      :h => File.readlines( File.join( mock_path, 'mock_bar.h' ), chomp: true ),
      :c => File.readlines( File.join( mock_path, 'mock_bar.c' ), chomp: true )
    }
  end

  def position(lines, line)
    index = lines.index( line )
    expect( index ).not_to be_nil, "expected #{line.inspect} in:\n#{lines.join( "\n" )}"
    return index
  end

  def extra_includes(lines)
    standard = ['#include <string.h>', '#include "fff.h"', '#include "fff_unity_helper.h"', '#include "bar.h"', '#include "mock_bar.h"']
    return lines.grep( /\A#include / ) - standard
  end

  # A search path may reach the header only through the folder the fake's own #include names
  it 'includes the original header by the folder its #include names, as CMock does' do
    mock_path = File.join( @root, 'mocks' )
    FffCMockWrapper.new( { :mock_prefix => 'mock_', :mock_path => mock_path, :includes => [], :verbosity => 0 } ).setup_mocks( @header, 'drivers' )

    expect( File.readlines( File.join( mock_path, 'drivers', 'mock_bar.h' ), chomp: true ) ).to include( '#include "drivers/bar.h"' )
  end

  # Ceedling gives the text a search path listing the header's own directory reaches it by
  it 'includes the original header by the text Ceedling gives in place of its folder' do
    mock_path = File.join( @root, 'mocks' )
    config    = { :mock_prefix => 'mock_', :mock_path => mock_path, :includes => [], :verbosity => 0, :orig_header_include => 'bar.h' }
    FffCMockWrapper.new( config ).setup_mocks( @header, 'drivers' )

    lines = File.readlines( File.join( mock_path, 'drivers', 'mock_bar.h' ), chomp: true )
    expect( lines ).to include( '#include "bar.h"' )
    expect( lines ).not_to include( '#include "drivers/bar.h"' )
  end

  # CMock writes the header's inline-free text beside a mock under :treat_inlines :include, and
  # the mock's #include reaches that copy in place of the header's inline definitions
  context 'with a header holding an inline function' do
    before(:each) do
      File.write( @header, "static inline int bar_peek(void) { return 7; }\nvoid bar_turn_on(void);\n" )
      @mock_path = File.join( @root, 'mocks' )
    end

    def fake_in(folder, options)
      config = { :mock_prefix => 'mock_', :mock_path => @mock_path, :includes => [], :verbosity => 0 }
      FffCMockWrapper.new( config.merge( options ) ).setup_mocks( @header, folder )
    end

    it 'writes the header without its inline bodies beside the fake under :treat_inlines :include' do
      fake_in( 'drivers', :treat_inlines => :include )

      copy = File.read( File.join( @mock_path, 'drivers', 'bar.h' ) )
      expect( copy ).to include( 'int bar_peek(void);' )
      expect( copy ).not_to include( 'return 7' )
    end

    it 'writes no copy of the header under :treat_inlines :exclude' do
      fake_in( 'drivers', :treat_inlines => :exclude )

      expect( File.exist?( File.join( @mock_path, 'drivers', 'bar.h' ) ) ).to be false
    end
  end

  # As CMock does, the suffix goes ahead of the header's last extension
  it 'names a fake with the mock suffix after the header\'s whole name' do
    dotted    = File.join( @root, 'src', 'a.b.h' )
    mock_path = File.join( @root, 'mocks' )
    File.write( dotted, "void ab_turn_on(void);\n" )

    { '_sfx' => @header, '2' => dotted }.each do |suffix, header|
      FffCMockWrapper.new( :mock_prefix => 'mock_', :mock_suffix => suffix, :mock_path => mock_path, :includes => [], :verbosity => 0 ).setup_mocks( header )
    end

    expect( Dir.children( mock_path ).sort ).to eq( ['mock_a.b2.c', 'mock_a.b2.h', 'mock_bar_sfx.c', 'mock_bar_sfx.h'] )
  end

  # CMock names a mock by the header's own extension, as `mock_foox.hpp` and `mock_foox.c`
  def use_hpp_header
    @header    = File.join( @root, 'src', 'drivers', 'foox.hpp' )
    @mock_path = File.join( @root, 'mocks' )
    FileUtils.mkdir_p( File.dirname( @header ) )
    File.write( @header, "static inline int foox_peek(void) { return 7; }\nint foox_read(void);\n" )
  end

  def fake_hpp(options = {})
    config = { :mock_prefix => 'mock_', :mock_path => @mock_path, :includes => [], :verbosity => 0 }
    FffCMockWrapper.new( config.merge( options ) ).setup_mocks( @header, 'drivers' )
  end

  def written(name)
    return File.readlines( File.join( @mock_path, 'drivers', name ), chomp: true )
  end

  context 'with a header whose extension is not .h, the fake\'s files' do
    before(:each) { use_hpp_header }

    it 'are the mock\'s name with the header\'s extension and with .c' do
      fake_hpp

      expect( Dir.children( File.join( @mock_path, 'drivers' ) ).sort ).to eq( ['mock_foox.c', 'mock_foox.hpp'] )
    end

    it 'include the fake\'s header from the source by its own name' do
      fake_hpp

      expect( written( 'mock_foox.c' ) ).to include( '#include "mock_foox.hpp"' )
    end

    it 'include the original header by the folder its #include names and its own name' do
      fake_hpp

      expect( written( 'mock_foox.hpp' ) ).to include( '#include "drivers/foox.hpp"' )
    end

    it 'include the original header by the text Ceedling gives in place of its folder' do
      fake_hpp( :orig_header_include => 'foox.hpp' )

      expect( written( 'mock_foox.hpp' ) ).to include( '#include "foox.hpp"' )
    end
  end

  context 'with a header whose extension is not .h, the fake\'s names and copy' do
    before(:each) { use_hpp_header }

    it 'name the guard and control functions by the mock\'s name' do
      fake_hpp

      expect( written( 'mock_foox.hpp' ) ).to include( '#ifndef mock_foox_H', 'void mock_foox_Init(void);' )
      expect( written( 'mock_foox.c' ) ).to include( 'void mock_foox_Init(void)' )
    end

    it 'name the guard and control functions by the folder under :mock_name_include_folder' do
      fake_hpp( :mock_name_include_folder => true )

      expect( written( 'mock_foox.hpp' ) ).to include( '#ifndef drivers_mock_foox_H', 'void drivers_mock_foox_Init(void);' )
      expect( written( 'mock_foox.c' ) ).to include( 'void drivers_mock_foox_Init(void)' )
    end

    it 'write the header\'s copy as drivers/foox.hpp under :treat_inlines :include' do
      fake_hpp( :treat_inlines => :include )

      copy = File.read( File.join( @mock_path, 'drivers', 'foox.hpp' ) )
      expect( copy ).to include( 'int foox_peek(void);' )
      expect( copy ).not_to include( 'return 7' )
    end

    it 'are named at verbose' do
      path = File.join( @mock_path, 'drivers', 'mock_foox' )

      expect { fake_hpp( :verbosity => 3 ) }.to output(
        "Creating fake functions for foox...\n" \
        "Creating fake functions: #{path}.hpp and #{path}.c\n"
      ).to_stdout
    end
  end

  # A name with dots is sanitized to a C identifier, with or without a folder
  it 'forms a C name for a dotted module name with no folder' do
    wrapper = FffCMockWrapper.new( { :mock_prefix => 'mock_', :mock_path => @root, :includes => [], :verbosity => 0 } )

    expect( wrapper.c_name_for( 'mock_Sensor.44', nil ) ).to eq( 'mock_Sensor_44' )
  end

  it 'adds no includes when no setting names any' do
    files = fake

    expect( extra_includes( files[:h] ) ).to eq( [] )
    expect( extra_includes( files[:c] ) ).to eq( [] )
  end

  it 'includes :includes_c_pre_header in the source before the fake header' do
    files = fake( :includes_c_pre_header => ['extra_c.h'] )

    expect( position( files[:c], '#include "extra_c.h"' ) ).to be < position( files[:c], '#include "mock_bar.h"' )
  end

  it 'includes :includes_c_post_header in the source after the fake header' do
    files = fake( :includes_c_post_header => ['extra_c.h'] )

    expect( position( files[:c], '#include "extra_c.h"' ) ).to be > position( files[:c], '#include "mock_bar.h"' )
  end

  it 'includes :includes_h_pre_orig_header in the header before the original header' do
    files = fake( :includes_h_pre_orig_header => ['extra_h.h'] )

    expect( position( files[:h], '#include "extra_h.h"' ) ).to be < position( files[:h], '#include "bar.h"' )
  end

  it 'includes :includes_h_post_orig_header in the header after the original header' do
    files = fake( :includes_h_post_orig_header => ['extra_h.h'] )

    expect( position( files[:h], '#include "extra_h.h"' ) ).to be > position( files[:h], '#include "bar.h"' )
  end

  it 'merges :includes with :includes_h_pre_orig_header, :includes first, each once' do
    files = fake( :includes => ['first.h', 'both.h'], :includes_h_pre_orig_header => ['both.h', 'second.h'] )

    expect( extra_includes( files[:h] ) ).to eq( ['#include "first.h"', '#include "both.h"', '#include "second.h"'] )
  end

  it 'keeps an angle-bracket include as written and quotes a bare name' do
    files = fake( :includes_c_pre_header => ['<stdint.h>', 'extra_c.h'] )

    expect( extra_includes( files[:c] ) ).to eq( ['#include <stdint.h>', '#include "extra_c.h"'] )
  end

  it 'includes a Unity helper in the source after the fake header, by its path from the mock root' do
    helper = File.join( @root, 'support', 'helper.h' )
    FileUtils.mkdir_p( File.dirname( helper ) )
    File.write( helper, "\n" )

    files = fake( :unity_helper_path => [helper] )

    expect( position( files[:c], '#include "../support/helper.h"' ) ).to be > position( files[:c], '#include "mock_bar.h"' )
  end

  # CMock's :verbosity levels: 0 errors only, 1 warnings, 2 normal, 3 verbose
  context 'at CMock\'s verbosity levels' do

    it 'prints nothing for errors only or warnings' do
      expect { fake( :verbosity => 0 ) }.not_to output.to_stdout
      expect { fake( :verbosity => 1 ) }.not_to output.to_stdout
    end

    it 'announces each fake at normal verbosity, as CMock announces each mock' do
      expect { fake( :verbosity => 2 ) }.to output( "Creating fake functions for bar...\n" ).to_stdout
    end

    it 'also names the files written at verbose' do
      path = File.join( @root, 'mocks', 'mock_bar' )

      expect { fake( :verbosity => 3 ) }.to output(
        "Creating fake functions for bar...\n" \
        "Creating fake functions: #{path}.h and #{path}.c\n"
      ).to_stdout
    end

  end

  # A host such as Ceedling hands a :logger, which takes each message with its level and
  # decides itself what to show, so the fake prints nothing and its verbosity gates nothing
  context 'with a logging hook' do

    def logged_by_fake(verbosity)
      logged = []
      expect { fake( :verbosity => verbosity, :logger => ->( level, message ) { logged << [level, message] } ) }.not_to output.to_stdout
      return logged
    end

    it 'hands the hook each message with its level, at every verbosity' do
      path = File.join( @root, 'mocks', 'mock_bar' )

      [0, 1, 2, 3].each do |verbosity|
        expect( logged_by_fake( verbosity ) ).to eq( [
          [:info,  'Creating fake functions for bar...'],
          [:debug, "Creating fake functions: #{path}.h and #{path}.c"]
        ] )
      end
    end

    it 'still writes the fake' do
      files = fake( :logger => ->( _level, _message ) {} )

      expect( files[:h].join( "\n" ) ).to include( 'DECLARE_FAKE_VOID_FUNC0(bar_turn_on' )
    end

  end

  # The wrapper takes CMock's name, so whatever Ceedling asks of CMock it asks of the wrapper,
  # such as the module generator's skeleton of a header. A skeleton is CMock's alone, so the
  # real CMock, kept as RealCMock, writes it.
  context 'standing in for CMock' do

    # A namespace where CMock is loaded, as Ceedling loads it before its plugins
    let(:real)      { Class.new }
    let(:namespace) { Module.new.tap { |namespace| namespace.const_set( :CMock, real ) } }

    it 'keeps the real CMock as RealCMock' do
      expect( RealCMock ).not_to be( FffCMockWrapper )
      expect( RealCMock.instance_method( :setup_skeletons ) ).not_to be_nil
    end

    it 'keeps a CMock loaded before it as RealCMock, and takes its name' do
      expect { FffCMockWrapper.stand_in_for_cmock( namespace ) }.not_to output.to_stderr

      expect( namespace::RealCMock ).to be( real )
      expect( namespace::CMock ).to be( FffCMockWrapper )
    end

    # Loading the plugin has already stood in for CMock at the top level
    it 'leaves the top level as loading the plugin left it' do
      FffCMockWrapper.stand_in_for_cmock

      expect( CMock ).to be( FffCMockWrapper )
      expect( RealCMock ).not_to be( FffCMockWrapper )
    end

    it 'stands in once, however often it is asked' do
      2.times { FffCMockWrapper.stand_in_for_cmock( namespace ) }

      expect( namespace::RealCMock ).to be( real )
    end

    it 'writes a skeleton of a header as CMock does' do
      src = File.join( @root, 'skeletons' )
      FffCMockWrapper.new( :mock_path => File.join( @root, 'mocks' ), :skeleton_path => src, :verbosity => 0 ).setup_skeletons( @header )

      expect( File.read( File.join( src, 'bar.c' ) ) ).to include( 'void bar_turn_on(void)' )
    end

  end

  # CMock takes its options as nothing, a hash or a YAML file's name, so the fake does too,
  # and only a hash can hold a logger
  context 'from each kind of options CMock takes' do

    it 'takes the logger from any kind of hash' do
      logged  = []
      options = Class.new( Hash ).new.merge!( :logger => ->( level, message ) { logged << [level, message] } )
      wrapper = FffCMockWrapper.new( options )

      expect { wrapper.send( :log, :info, 'plain' ) }.not_to output.to_stdout
      expect( logged ).to eq( [[:info, 'plain']] )
    end

    it 'prints as CMock does when built from no options' do
      wrapper = FffCMockWrapper.new( nil )

      expect { wrapper.send( :log, :info, 'plain' ) }.to output( "plain\n" ).to_stdout
    end

    it 'prints as CMock does when built from a YAML file of options' do
      yaml = File.join( @root, 'cmock.yml' )
      File.write( yaml, ":cmock:\n  :verbosity: 3\n" )
      wrapper = FffCMockWrapper.new( yaml )

      expect { wrapper.send( :log, :debug, 'detail' ) }.to output( "detail\n" ).to_stdout
    end

  end

end
