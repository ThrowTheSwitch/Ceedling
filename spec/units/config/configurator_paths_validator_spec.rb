# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'config_yaml_helper'
require 'ceedling/config/configurator_paths_validator'
require 'ceedling/config/config_walkinator'
require 'ceedling/reportinator'
require 'ceedling/filesystem/project_paths'

# Unit coverage for ConfiguratorPathsValidator through a doubled file layer. What these
# validations make of a real project tree is proven in
# spec/integration/configurator_validation_spec.rb.
describe ConfiguratorPathsValidator do
  include ConfigYamlHelper

  before(:each) do
    @file_wrapper = double('file_wrapper')
    @loginator    = double('loginator', log: nil)

    # Paths resolve without the disk, as though no symlinks lay along them. ProjectPaths'
    # own spec covers resolving them.
    allow(ProjectPaths).to receive(:real_absolute) { |path| ProjectPaths.absolute( path ) }

    @validator = described_class.new(
      {
        config_walkinator: ConfigWalkinator.new,
        file_wrapper:      @file_wrapper,
        loginator:         @loginator,
        reportinator:      Reportinator.new
      }
    )
  end

  def existing(*paths)
    allow(@file_wrapper).to receive(:exist?) { |path| paths.include?( path ) }
  end

  def directories(*paths)
    allow(@file_wrapper).to receive(:directory?) { |path| paths.include?( path ) }
  end

  describe '#validate_path_list' do
    let(:config) { config_from_yaml( ":paths:\n  :test:\n    - +:test/**\n    - -:test/ignore\n    - '**/generated'\n" ) }

    it 'checks each path stripped of its aggregation decorator and glob' do
      existing('test', 'test/ignore')
      expect(@validator.validate_path_list( config, :paths, :test )).to be true
    end

    it 'skips a path that begins with a glob' do
      existing('test', 'test/ignore')
      @validator.validate_path_list( config, :paths, :test )
      expect(@file_wrapper).to_not have_received(:exist?).with('')
    end

    it 'logs each path that does not exist' do
      existing()
      expect(@validator.validate_path_list( config, :paths, :test )).to be false
      expect(@loginator).to have_received(:log).with("Config path :paths ↳ :test => 'test' does not exist in the filesystem.", Verbosity::ERRORS)
    end

    # The path handling audit around GH #1370: a `-:` entry may name nothing to leave out
    it 'leaves a `-:` path to the entries validation' do
      existing('test')
      expect(@validator.validate_path_list( config, :paths, :test )).to be true
    end

    it 'fails a missing entry' do
      expect(@validator.validate_path_list( config, :paths, :source )).to be false
    end
  end

  # An entry naming no path, or wrapping its path in quotes, is rejected before any
  # filesystem check. Both usually come from quoting only the path after a +: or -:
  # decoration, so each rejection carries a hint about quoting.
  shared_examples 'an entry that names no usable path' do |walk|
    {
      'a bare subtractive decoration' => "    - '-:'\n",
      'a bare additive decoration'    => "    - '+:'\n",
      'an empty string'               => "    - ''\n",
      'whitespace alone'              => "    - '   '\n",
      'a YAML null'                   => "    -\n",
    }.each_pair do |label, yaml|
      it "rejects #{label} as naming no path, with a quoting hint" do
        expect(validate( yaml )).to be false
        expect(@loginator).to have_received(:log).with(/#{Regexp.escape(walk)} => '.*' names no path/, Verbosity::ERRORS)
        expect(@loginator).to have_received(:log).with(/Quote the whole entry/, Verbosity::ERRORS)
      end
    end

    # YAML reads an unquoted decoration with nothing after it as a one-key mapping
    it 'rejects an entry YAML read as something other than a path, with a quoting hint' do
      expect(validate( "    - -:\n" )).to be false
      expect(@loginator).to have_received(:log).with(/#{Regexp.escape(walk)} => '.*' is not a path \(YAML read it as a Hash\)/, Verbosity::ERRORS)
      expect(@loginator).to have_received(:log).with(/Quote the whole entry/, Verbosity::ERRORS)
    end

    it 'rejects a path wrapped in quotes after its decoration, with a quoting hint' do
      expect(validate( "    - '-:\"src/a.c\"'\n" )).to be false
      expect(@loginator).to have_received(:log).with(/#{Regexp.escape(walk)} => '-:"src\/a.c"' wraps its path in quotes/, Verbosity::ERRORS)
      expect(@loginator).to have_received(:log).with(/Quote the whole entry/, Verbosity::ERRORS)
    end
  end

  describe '#validate_paths_entries' do
    def validate(yaml_list)
      @validator.validate_paths_entries( config_from_yaml( ":paths:\n  :source:\n#{yaml_list}" ), :source )
    end

    it 'accepts a glob that yields directories' do
      existing; directories('src', 'src/a')
      allow(@file_wrapper).to receive(:directory_listing).with('src/**/**').and_return(['src', 'src/a', 'src/a/x.c'])

      expect(validate( "    - src/**\n" )).to be true
    end

    it 'warns about and skips a path naming a file' do
      existing('src/main.c'); directories

      expect(validate( "    - src/main.c\n" )).to be true
      expect(@loginator).to have_received(:log).with(/'src\/main.c' is a file, so Ceedling ignores it/, Verbosity::COMPLAIN)
    end

    it 'accepts a subdirectory glob of a directory that has no subdirectories' do
      existing; directories
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      expect(validate( "    - src/*\n" )).to be true
    end

    it 'logs a path that yields no directories' do
      existing; directories
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      expect(validate( "    - +:src/missing\n" )).to be false
      expect(@loginator).to have_received(:log).with(/'src\/missing' yielded no directories/, Verbosity::ERRORS)
    end

    # The path handling audit around GH #1370: a `-:` entry names what a build leaves out
    it 'accepts a `-:` path that names nothing, warning of it' do
      existing; directories
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      expect(validate( "    - -:src/missing\n" )).to be true
      expect(@loginator).to have_received(:log).with(/'-:src\/missing' leaves out nothing. No directory matches it/, Verbosity::COMPLAIN)
    end

    it 'warns of a `-:` subdirectories glob whose directory does not exist' do
      existing; directories
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      expect(validate( "    - -:src/typo/**\n" )).to be true
      expect(@loginator).to have_received(:log).with(/'-:src\/typo\/\*\*' leaves out nothing. No directory matches it/, Verbosity::COMPLAIN)
    end

    it 'warns of a `-:` glob that matches nothing below a directory that exists' do
      existing( 'src' ); directories( 'src' )
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      expect(validate( "    - -:src/nomatch*\n" )).to be true
      expect(@loginator).to have_received(:log).with(/'-:src\/nomatch\*' leaves out nothing/, Verbosity::COMPLAIN)
    end

    it 'accepts a `-:` subdirectories glob of an existing directory without a word' do
      existing( 'src/legacy' ); directories( 'src/legacy' )
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      expect(validate( "    - -:src/legacy/**\n" )).to be true
      expect(@loginator).to_not have_received(:log)
    end

    it 'accepts a `-:` path below the build root that names nothing, without a word' do
      existing; directories
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      config = config_from_yaml( ":project:\n  :build_root: build\n:paths:\n  :source:\n    - -:build/gen\n" )
      expect(@validator.validate_paths_entries( config, :source )).to be true
      expect(@loginator).to_not have_received(:log)
    end

    it 'warns of a `-:` path that names nothing beside the build root' do
      existing; directories
      allow(@file_wrapper).to receive(:directory_listing).and_return([])

      config = config_from_yaml( ":project:\n  :build_root: build\n:paths:\n  :source:\n    - -:build2/gen\n" )
      expect(@validator.validate_paths_entries( config, :source )).to be true
      expect(@loginator).to have_received(:log).with(/'-:build2\/gen' leaves out nothing/, Verbosity::COMPLAIN)
    end

    it 'escapes literal brackets before globbing' do
      existing; directories('src/[legacy]')
      allow(@file_wrapper).to receive(:directory_listing).with('src/\[legacy\]').and_return(['src/[legacy]'])

      expect(validate( "    - 'src/[legacy]'\n" )).to be true
    end

    it 'fails a missing entry' do
      expect(@validator.validate_paths_entries( { paths: {} }, :source )).to be false
    end

    it_behaves_like 'an entry that names no usable path', ':paths ↳ :source'
  end

  describe '#validate_files_entries' do
    def validate(yaml_list)
      @validator.validate_files_entries( config_from_yaml( ":files:\n  :source:\n#{yaml_list}" ), :source )
    end

    it 'accepts a glob that yields files' do
      existing; directories
      allow(@file_wrapper).to receive(:path_list).with('src/*.c').and_return(['src/a.c'])

      expect(validate( "    - +:src/*.c\n" )).to be true
    end

    it 'warns about and skips a path naming a directory' do
      existing('src'); directories('src')

      expect(validate( "    - src\n" )).to be true
      expect(@loginator).to have_received(:log).with(/'src\/' is a directory, so Ceedling ignores it/, Verbosity::COMPLAIN)
    end

    it 'logs a glob of any kind that yields no files' do
      existing; directories
      allow(@file_wrapper).to receive(:path_list).and_return([])

      ['src/*.x', 'src/?.x', 'src/{a,b}.x'].each do |glob|
        expect(validate( "    - '#{glob}'\n" )).to be false
        expect(@loginator).to have_received(:log).with(a_string_including( "'#{glob}' yielded no files" ), Verbosity::ERRORS)
      end
    end

    it 'accepts a `-:` glob that names no files, warning of it' do
      existing; directories
      allow(@file_wrapper).to receive(:path_list).and_return([])

      expect(validate( "    - -:src/*.x\n" )).to be true
      expect(@loginator).to have_received(:log).with(/'-:src\/\*.x' leaves out nothing. No file matches it/, Verbosity::COMPLAIN)
    end

    # #validate_path_list reports it. A bracket is part of a name, and makes no glob.
    it 'fails a plain name that is no file, and logs nothing of its own' do
      existing; directories
      allow(@file_wrapper).to receive(:path_list).and_return([])

      ['src/gone.c', 'src/gone[1].c'].each { |name| expect(validate( "    - '#{name}'\n" )).to be false }
      expect(@loginator).to_not have_received(:log)
    end

    it 'escapes literal brackets before globbing' do
      existing; directories
      allow(@file_wrapper).to receive(:path_list).with('src/\[legacy\]/*.c').and_return(['src/[legacy]/a.c'])

      expect(validate( "    - 'src/[legacy]/*.c'\n" )).to be true
    end

    it 'fails a missing entry' do
      expect(@validator.validate_files_entries( { files: {} }, :source )).to be false
    end

    it_behaves_like 'an entry that names no usable path', ':files ↳ :source'
  end

  # The path handling audit around GH #1370: clobber empties the build root's test and
  # release trees
  describe '#validate_build_root' do
    def validate(build_root, paths: "  :source:\n    - src/**\n", files: '')
      yaml = ":project:\n  :build_root: '#{build_root}'\n:paths:\n#{paths}"
      yaml += ":files:\n#{files}" unless files.empty?
      @validator.validate_build_root( config_from_yaml( yaml ) )
    end

    it 'accepts a build root of its own' do
      expect(validate( 'build' )).to be true
    end

    {
      ''      => 'names no directory',
      '/'     => 'is the project directory or holds it'
    }.each do |root, problem|
      it "refuses a build root of '#{root}', which #{problem}" do
        expect(validate( root )).to be false
        expect(@loginator).to have_received(:log).with( ":project ↳ :build_root => '#{root}' #{problem}. Give the build its own directory, such as 'build'.", Verbosity::ERRORS )
      end
    end

    it 'accepts a build root holding :paths and :files entries that add to a build, warning of each' do
      expect(validate( 'gen', paths: "  :source:\n    - src/**\n    - gen/**\n", files: "  :source:\n    - gen/out/a.c\n" )).to be true
      expect(@loginator).to have_received(:log).with( ":paths ↳ :source => 'gen/**' lies in the build root 'gen'. Ceedling leaves out the directories it creates there.", Verbosity::COMPLAIN )
      expect(@loginator).to have_received(:log).with( ":files ↳ :source => 'gen/out/a.c' lies in the build root 'gen'. Ceedling leaves out the directories it creates there.", Verbosity::COMPLAIN )
    end

    it 'accepts a build root holding only what `-:` entries name' do
      expect(validate( 'build', paths: "  :source:\n    - src/**\n    - -:build/gen\n" )).to be true
    end
  end

  describe '#validate_filepath_simple' do
    it 'accepts an existing path' do
      existing('helper.h')
      expect(@validator.validate_filepath_simple( 'helper.h', :cmock, :unity_helper_path )).to be true
    end

    it 'logs a missing path with the configuration walk it came from' do
      existing
      expect(@validator.validate_filepath_simple( 'helper.h', :cmock, :unity_helper_path )).to be false
      expect(@loginator).to have_received(:log).with("Config path 'helper.h' associated with :cmock ↳ :unity_helper_path does not exist in the filesystem.", Verbosity::ERRORS)
    end
  end
end
