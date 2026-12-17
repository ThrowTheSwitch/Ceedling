# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/rules/registry'

describe Migration::Registry do
  before( :each ) do
    allow( described_class ).to receive( :rules_for ) { |version| ["rules for #{version}"] }
  end

  def versions(era)
    return described_class.steps_from( era ).map( &:version )
  end

  it 'runs every step for 0.31 or an unknown era' do
    all = ['1.0.0', '1.1.0', '1.2.0', '1.2.2', '1.2.3', 'final']
    expect( versions( '0.31' ) ).to eq( all )
    expect( versions( nil ) ).to eq( all )
  end

  it 'starts each later era at the first step it needs' do
    expect( versions( '1.0' ) ).to eq( ['1.1.0', '1.2.0', '1.2.2', '1.2.3', 'final'] )
    expect( versions( '1.1' ) ).to eq( ['1.2.0', '1.2.2', '1.2.3', 'final'] )
    expect( versions( '1.2' ) ).to eq( ['1.2.2', '1.2.3', 'final'] )
  end

  it 'pairs each step with its rules' do
    expect( described_class.steps_from( '1.2' ).first.rules ).to eq( ['rules for 1.2.2'] )
  end

  it 'knows every era that has a first step' do
    expect( described_class::ERAS ).to eq( ['0.31', '1.0', '1.1', '1.2'] )
  end
end

describe Migration::Rule do
  it 'requires each rule to implement #apply' do
    expect { described_class.new.apply( nil ) }.to raise_error( NotImplementedError, /Migration::Rule must implement #apply/ )
  end
end
