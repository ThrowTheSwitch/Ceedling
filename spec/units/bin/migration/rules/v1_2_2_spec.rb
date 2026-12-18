# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_2_2'

describe Migration::V1_2_2 do
  include MigrationHelper

  it 'judges a build root holding the project from its text' do
    refused = ['', '.', './', '..', '../..', '.\\', '/', nil]
    expect( refused.map { |root| described_class::S122_1.refused?( root ) } ).to all( be true )
    expect( ['build', './build', '../out', 'tmp/build'].map { |root| described_class::S122_1.refused?( root ) } ).to all( be false )
  end

  context 'a build root holding the project' do
    let(:rule) { described_class::S122_1 }
    let(:yaml) { ":project:\n  :build_root: .   # everything here\n" }

    it "becomes 'build' when chosen" do
      outcome = migrate_yaml( yaml, rule, answers: { 'project.build_root' => 'build' } )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build   # everything here\n" )
      expect( event_summary( outcome ) ).to eq( [['DECIDED', 2, ':project ↳ :build_root  . ➡️ build']] )
    end

    it 'becomes the directory entered' do
      outcome = migrate_yaml( yaml, rule, answers: { 'project.build_root' => 'other', 'project.build_root.path' => 'out/build' } )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: out/build   # everything here\n" )
    end

    it 'fills in an empty build root' do
      outcome = migrate_yaml( ":project:\n  :build_root:\n", rule, answers: { 'project.build_root' => 'build' } )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n" )
    end

    it 'is a warning when left, as by default' do
      outcome = migrate_yaml( yaml, rule )
      expect( outcome.events.map { |event| [event.display_label, event.label] } ).to eq( [['DEFAULTED', 'WARNING']] )
      expect( migrated_text( outcome ) ).to eq( yaml )
    end

    it 'is not asked about for a build root of its own' do
      expect( migrate_yaml( ":project:\n  :build_root: build\n", rule ).events ).to be_empty
    end
  end

  it 'notes path entries in the build root, subtractive entries, ~, and -L directories' do
    yaml = ":project:\n  :build_root: build\n:paths:\n  :source:\n    - src/**\n    - build/gen\n    - -:src/legacy\n" \
           "  :include:\n    - ~/sdk/include\n  :libraries:\n    - lib\n:defines:\n  :test:\n    - ~NOT_A_PATH\n"
    outcome = migrate_yaml( yaml, described_class::RULES )
    expect( outcome.events.map { |event| [event.rule, event.first_line] } ).to eq(
      [['S122-2.build_root', 6], ['S122-2.subtractive', 7], ['S122-2.home', 9], ['S122-2.libraries', 10]] )
    expect( outcome.events.map( &:label ).uniq ).to eq( ['NOTICE'] )
    expect( migrated_text( outcome ) ).to eq( yaml )
  end

  it 'notes an absolute release output' do
    outcome = migrate_yaml( ":release_build:\n  :output: /opt/app.elf\n", described_class::RULES )
    expect( event_summary( outcome ) ).to eq( [['NOTICE', 2, ':release_build ↳ :output /opt/app.elf is the release itself']] )
    expect( migrate_yaml( ":release_build:\n  :output: app.elf\n", described_class::RULES ).events ).to be_empty
  end
end
