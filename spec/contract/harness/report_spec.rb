# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fileutils'
require 'yaml'
require 'contract/report'
require 'contract/tree_writer'

describe Contract::Report do

  # A report of a build the probe saw nothing of, so only what is on disk shows
  def report( workspace, **options )
    defaults = { probe: {}, output: '', status: 0, workspace: workspace, tree: {}, mock_prefix: 'mock_' }
    return described_class.build( **defaults.merge( options ) )
  end

  # Writes the listing of shortened roots, marker to root, as Ceedling writes it
  def list_roots( workspace, build_root, roots )
    dir = File.join( workspace.app, build_root )
    FileUtils.mkdir_p( dir )
    File.write( File.join( dir, 'build_roots.yml' ), YAML.dump( roots ) )
  end

  context 'the shortened roots in placements' do
    it "lists the markers from the listing in the configured build root" do
      Contract::Workspace.create do |workspace|
        list_roots( workspace, 'out/build', { '_inc_1234ABCD' => File.join( workspace.far, 'inc' ) } )

        placements = report( workspace, build_root: 'out/build' )['placements']
        expect( placements['build_roots'] ).to eq( '_inc_<hash>' => '%{far}/inc' )
      end
    end

    it 'leaves the key out when the build root holds no listing' do
      Contract::Workspace.create do |workspace|
        expect( report( workspace )['placements'] ).not_to have_key( 'build_roots' )
      end
    end

    # A marker's digits are masked, so two roots whose names match share one key
    it 'fails on two roots whose markers normalize alike, naming both, rather than keep one' do
      Contract::Workspace.create do |workspace|
        list_roots( workspace, 'build', {
          '_inc_1234ABCD' => File.join( workspace.far, 'a', 'inc' ),
          '_inc_89ABCDEF' => File.join( workspace.far, 'b', 'inc' )
        } )

        expect { report( workspace ) }.to raise_error( %r{_inc_<hash>.*'%\{far\}/a/inc'.*'%\{far\}/b/inc'}m )
      end
    end
  end

  # Ceedling's threads may print a WARNING or NOTICE between a heading and the blank line
  # around it, so a heading that stands alone does so apart from those lines
  context 'the stages of a build' do
    def stages_of( workspace, lines )
      text = ['Ceedling set up completed in 1 milliseconds', '', *lines].join( "\n" )
      return report( workspace, output: text )['outcome']['stages']
    end

    let( :ingesting ) { ['Ingesting Test Configurations', '-----------------------------', 'Collecting search paths for test_a.c...', ''] }

    it 'keeps a heading a WARNING follows before its blank line' do
      Contract::Workspace.create do |workspace|
        stages = stages_of( workspace, [*ingesting, 'Determining Files to Be Generated...', 'WARNING: No function prototypes found by CMock in board', '', 'Mocking', '-------', 'Generating mock for a.h...'] )

        expect( stages ).to eq(
          'Ingesting Test Configurations'        => ['Collecting search paths for test_a.c...'],
          'Determining Files to Be Generated...' => [],
          'Mocking'                              => ['Generating mock for a.h...']
        )
      end
    end

    it 'keeps a heading a NOTICE precedes after its blank line' do
      Contract::Workspace.create do |workspace|
        stages = stages_of( workspace, [*ingesting, 'NOTICE: Isolated a.h', 'Determining Files to Be Generated...', '', 'Mocking', '-------', 'Generating mock for a.h...'] )

        expect( stages.keys ).to eq( ['Ingesting Test Configurations', 'Determining Files to Be Generated...', 'Mocking'] )
      end
    end

    it 'takes no progress line for a heading, though a blank line and a WARNING surround it' do
      Contract::Workspace.create do |workspace|
        stages = stages_of( workspace, ['Building Objects', '----------------', 'Compiling a.c...', 'WARNING: a', 'Compiling b.c...', ''] )

        expect( stages ).to eq( 'Building Objects' => ['Compiling a.c...', 'Compiling b.c...'] )
      end
    end
  end

  context 'the listing of a listing task' do
    let( :lines ) do
      [' > Working directory: <app>', '', 'Header files:', ' * src/a.h', ' * src/b.h', 'File count: 2', '', 'This list sourced only from your project file.', '']
    end

    def listed( workspace, text, **options )
      return report( workspace, output: text, **options )
    end

    it 'holds the lines after the start-up lines, without blank ones' do
      Contract::Workspace.create do |workspace|
        text = ['Loaded project configuration from working directory.', " > Using: #{File.join( workspace.app, 'project.yml' )}", *lines].join( "\n" )

        expect( listed( workspace, text, listing: true )['listing'] ).to eq(
          ['Header files:', '* src/a.h', '* src/b.h', 'File count: 2', 'This list sourced only from your project file.']
        )
      end
    end

    it 'normalizes a path in a line as every other path is' do
      Contract::Workspace.create do |workspace|
        text = [' > Working directory: x', 'Include paths:', " * #{File.join( workspace.app, 'src' )}", " * #{File.join( workspace.far, 'inc' )}"].join( "\n" )

        expect( listed( workspace, text, listing: true )['listing'] ).to eq( ['Include paths:', '* src', '* %{far}/inc'] )
      end
    end

    it 'keeps every line after the setup line of a build, and all of them where there is none' do
      Contract::Workspace.create do |workspace|
        expect( listed( workspace, "OVERALL TEST SUMMARY\nTESTED:  2\n", listing: true )['listing'] ).to eq( ['OVERALL TEST SUMMARY', 'TESTED:  2'] )
      end
    end

    it 'is no section of a report that did not ask for it' do
      Contract::Workspace.create do |workspace|
        expect( listed( workspace, lines.join( "\n" ) ).keys ).to eq( Contract::Report::SECTIONS )
      end
    end
  end

  # A step run from another directory gets its relative paths from there
  context 'a build run from another directory' do
    it 'reads the build root from that directory, and lists the shortened roots there' do
      Contract::Workspace.create do |workspace|
        FileUtils.mkdir_p( File.join( workspace.app, 'out', 'build' ) )
        File.write( File.join( workspace.app, 'out', 'build', 'build_roots.yml' ), YAML.dump( '_inc_1234ABCD' => File.join( workspace.far, 'inc' ) ) )

        placements = report( workspace, build_root: 'app/out/build', work: workspace.root )['placements']
        expect( placements['build_roots'] ).to eq( '_inc_<hash>' => '%{far}/inc' )
      end
    end
  end

end
