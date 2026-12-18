# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The default tools plugins ship in their YAML defaults, read from disk. The tools Ceedling
# and its plugins define in Ruby are checked in spec/units/tools/default_tools_quoting_spec.rb.

require 'spec_helper'
require 'shellwords'
require 'yaml'
require 'ceedling/defaults'
require 'ceedling/tools/tool_executor'
require 'ceedling/ruby_expandinator'

require 'ceedling/tools/tool_validator'
require 'ceedling/filename_extension'

Dir[File.expand_path( '../../../plugins/*/config/defaults_*.rb', __dir__ )].each { |defaults| load defaults }

# GH #1373: the default tools that run a test executable named it unquoted, so a path holding
# an apostrophe or a space broke the shell command. Each command here is split as a POSIX
# shell splits it, and every path must come back as one word, exactly as given.
describe 'Default tools from plugin YAML (integration)' do
  OTHER_PATH = "src/my dir/o'neil.c" unless defined?(OTHER_PATH)

  DEPENDENCIES_TOOLS = YAML.load_file(
    File.expand_path( '../../../plugins/dependencies/config/defaults.yml', __dir__ ), symbolize_names: true
  )[:tools]

  before(:each) do
    helper = double('tool_executor_helper').as_null_object
    allow(helper).to receive(:osify_path_separators) { |path| path }
    system_wrapper = double('system_wrapper').as_null_object
    allow(system_wrapper).to receive(:constants_include?).and_return( false )

    @tool_executor = ToolExecutor.new(
      {
        :tool_executor_helper => helper,
        :loginator            => double('loginator').as_null_object,
        :verbosinator         => double('verbosinator').as_null_object,
        :system_wrapper       => system_wrapper,
        :ruby_expandinator    => RubyExpandinator.new
      }
    )
  end

  # Configuration hands Ceedling an unfrozen copy of each default tool
  def words(tool, *args)
    Shellwords.split( @tool_executor.build_command_line( Marshal.load( Marshal.dump( tool ) ), [], *args )[:line] )
  end

  it 'names the library and each object as one word for the Dependencies archiver' do
    expect( words( DEPENDENCIES_TOOLS[:deps_linker], [OTHER_PATH, 'b.o'], 'build/my dir/libx.a' ) ).to eq(
      ['ar', 'rcs', 'build/my dir/libx.a', OTHER_PATH, 'b.o']
    )
  end

  it 'names the archive as one word for the Dependencies zip unarchiver' do
    expect( words( DEPENDENCIES_TOOLS[:deps_zip], 'vendor/my dir/x.zip' ) ).to eq( ['unzip', '-o', 'vendor/my dir/x.zip'] )
  end
end

# Tool validation checks every tool's quoting on every build, Ceedling's own tools included,
# so none of them may draw an error or a warning on any platform. Plugins' YAML defaults are
# read from disk.
describe 'Default tools quoting validation (integration)' do
  # Every tool Ceedling and its plugins define: each constant holding one, and each tool in
  # a plugin's YAML defaults
  BUILT_IN_TOOLS = (
    Object.constants.grep( /\ADEFAULT_\w+_TOOL\z/ ).map { |name| [name.to_s, Object.const_get( name )] } +
    Dir[File.expand_path( '../../../plugins/*/config/*.yml', __dir__ )].flat_map do |filepath|
      tools = YAML.load_file( filepath, symbolize_names: true )&.dig( :tools ) || {}
      tools.map { |key, tool| ["#{File.basename( File.dirname( File.dirname( filepath ) ) )} :#{key}", tool] }
    end
  ).freeze

  [false, true].each do |windows|
    it "finds every built-in tool's quoting closed and straight #{windows ? 'on' : 'off'} Windows" do
      loginator = double( 'loginator' )
      system_wrapper = double( 'system_wrapper', windows?: windows, search_paths: ['/bin'] )
      file_wrapper = double( 'file_wrapper', exist?: true )
      validator = ToolValidator.new( file_wrapper: file_wrapper, loginator: loginator, system_wrapper: system_wrapper, ruby_expandinator: RubyExpandinator.new )

      complaints = []
      allow( loginator ).to receive( :log ) { |message, *| complaints << message }

      # 50 core and plugin tools, so a narrowed collection fails here, not silently
      expect( BUILT_IN_TOOLS.size ).to be >= 50
      BUILT_IN_TOOLS.each do |name, tool|
        expect( validator.validate( tool: Marshal.load( Marshal.dump( tool ) ), name: name, extension: FilenameExtension.new( '' ) ) ).to be( true ), name
      end
      expect( complaints ).to eq( [] )
    end
  end
end
