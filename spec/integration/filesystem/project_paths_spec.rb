# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'file_tree_helper'
require 'ceedling/filesystem/project_paths'

# `.canonical` resolves symlinks along the existing part of a path, so it reads the disk.
# ProjectPaths' pure functions are in spec/units/filesystem/project_paths_spec.rb.
describe 'ProjectPaths on disk (integration)' do
  include FileTreeHelper

  POSIX_ONLY_PATHS = { unless: Gem.win_platform? }.freeze

  around(:each) do |example|
    with_tree_root do |dir|
      @ws = dir
      FileUtils.mkdir_p( File.join( @ws, 'app' ) )
      Dir.chdir( File.join( @ws, 'app' ) ) { example.run }
    end
  end

  describe '.canonical' do
    it 'spells every form of one place alike' do
      FileUtils.mkdir_p( 'src/drv' )
      spellings = ['src/drv', './src/drv', 'src/drv/', 'src\\drv', File.join( @ws, 'app/src/drv' ), 'src/../src/drv']

      expect(spellings.map { |spelling| ProjectPaths.canonical( spelling ) }.uniq).to eq( ['src/drv'] )
    end

    it 'resolves a symlink along the existing part of a path', **POSIX_ONLY_PATHS do
      FileUtils.mkdir_p( 'src' )
      File.symlink( File.join( @ws, 'app' ), File.join( @ws, 'link' ) )

      expect(ProjectPaths.canonical( File.join( @ws, 'link/src/not_yet' ) )).to eq( 'src/not_yet' )
    end

    it 'climbs to a place outside the project' do
      expect(ProjectPaths.canonical( File.join( @ws, 'shared/src' ) )).to eq( '../shared/src' )
    end
  end
end
