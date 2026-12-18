# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/report/event'
require 'migration/verify/config_checker'
require 'migration/verify/confidence'

describe Migration::Confidence do
  def event(label, decision: nil, action: nil)
    return Migration::Event.new( label: label, decision: decision, action: action, dropped: [], relocated: [] )
  end

  let( :passed ) { Migration::CheckResult.new( status: :passed, problems: [] ) }
  let( :problems ) { Migration::CheckResult.new( status: :problems, problems: [['ERROR', 'x']] ) }

  it 'is green with nothing left to do' do
    expect( described_class.tier( events: [event( 'RENAMED' ), event( 'NOTICE' )], check: passed ) ).to eq( :green )
  end

  it 'is yellow for cautious defaults and actionable notices' do
    expect( described_class.tier( events: [event( 'UNMIGRATED', decision: :defaulted, action: 'x' )], check: passed ) ).to eq( :yellow )
    expect( described_class.tier( events: [event( 'NOTICE', action: 'x' )], check: passed ) ).to eq( :yellow )
  end

  it 'is orange when a decision leaves what Ceedling is likely to refuse' do
    expect( described_class.tier( events: [event( 'WARNING', decision: :defaulted, action: 'x' )], check: passed ) ).to eq( :orange )
  end

  it 'is orange for unfinished configuration or a failed check' do
    %w[UNMIGRATED WARNING SKIPPED].each do |label|
      expect( described_class.tier( events: [event( label, action: 'x' )], check: passed ) ).to eq( :orange )
    end
    expect( described_class.tier( events: [], check: problems ) ).to eq( :orange )
  end

  it 'is red for any error or failure' do
    expect( described_class.tier( events: [event( 'ERROR' )], check: nil ) ).to eq( :red )
    expect( described_class.tier( events: [], check: passed, failure: 'stopped' ) ).to eq( :red )
  end

  it 'speaks of likelihood about the file at the path given, and counts what is left' do
    expect( described_class.statement( :green, path: 'p.yml', actions: 0 ) ).to eq(
      '🟢 p.yml is very likely ready to use as is. All changes were automatic or answered, and Ceedling accepted the result.' )
    expect( described_class.statement( :yellow, path: 'p.yml', actions: 2 ) ).to start_with( '🟡 p.yml is likely ready to use; review 2 items.' )
    expect( described_class.statement( :yellow, path: 'p.yml', actions: 1 ) ).to include( 'review 1 item.' )
    expect( described_class.statement( :orange, path: 'p.yml', actions: 1 ) ).to start_with( '🟠 p.yml probably needs manual work before use.' )
    expect( described_class.statement( :orange, path: 'p.yml', actions: 1 ) ).to include( 'the item above is yours to finish' )
    expect( described_class.statement( :orange, path: 'p.yml', actions: 3 ) ).to include( 'the 3 items above are yours to finish' )
  end

  it 'never mentions tool executables' do
    expect( described_class.statement( :green, path: 'p.yml', actions: 0 ) ).not_to include( 'executables' )
  end

  it 'puts a dry run in the conditional, and says nothing was written' do
    expect( described_class.statement( :green, path: 'p.yml', actions: 0, dry_run: true ) ).to start_with( '🟢 p.yml would very likely be ready to use as is.' )
    expect( described_class.statement( :yellow, path: 'p.yml', actions: 1, dry_run: true ) ).to start_with( '🟡 p.yml would likely be ready to use;' )
    expect( described_class.statement( :orange, path: 'p.yml', actions: 1, dry_run: true ) ).to start_with( '🟠 p.yml would probably need manual work' )
    expect( described_class.statement( :green, path: 'p.yml', actions: 0, dry_run: true ) ).to end_with( '(dry run: nothing written)' )
  end

  it 'says a failed result was not written, or the input could not be migrated when no result was planned' do
    expect( described_class.statement( :red, path: 'p.yml', actions: 0, failure: 'Bad YAML.' ) ).to eq( '🔴 p.yml was not written. Bad YAML.' )
    expect( described_class.statement( :red, path: 'in.yml', actions: 0, failure: 'Gone.', planned: false ) ).to eq( '🔴 in.yml could not be migrated. Gone.' )
    expect( described_class.statement( :red, path: 'p.yml', actions: 0, dry_run: true ) ).to eq( '🔴 p.yml was not written.' )
  end
end
