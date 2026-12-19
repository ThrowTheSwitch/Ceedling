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
    return described_class.build( probe: {}, output: '', status: 0, workspace: workspace, tree: {}, mock_prefix: 'mock_', **options )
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

end
