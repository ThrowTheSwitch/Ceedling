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

  it 'speaks of likelihood and counts what is left' do
    expect( described_class.statement( :green, actions: 0 ) ).to start_with( '🟢 Very likely ready to use as is.' )
    expect( described_class.statement( :yellow, actions: 2 ) ).to include( 'review 2 items' )
    expect( described_class.statement( :orange, actions: 1 ) ).to include( 'the item above is yours to finish' )
    expect( described_class.statement( :orange, actions: 3 ) ).to include( 'the 3 items above are yours to finish' )
    expect( described_class.statement( :red, actions: 0, failure: 'Bad YAML.' ) ).to eq( '🔴 Not ready to use. Nothing was written. Bad YAML.' )
    expect( described_class.statement( :green, actions: 0, dry_run: true ) ).to end_with( '(dry run: nothing written)' )
  end
end
