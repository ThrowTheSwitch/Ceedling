# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/interview/interview'

describe Interview::Answer do
  it 'exposes the question, value, defaulted flag, and source' do
    answer = Interview::Answer.new( question_id: 'q', value: :keep, defaulted: true, source: :default )

    expect( answer.question_id ).to eq( 'q' )
    expect( answer.value ).to eq( :keep )
    expect( answer.defaulted ).to be( true )
    expect( answer ).to be_defaulted
    expect( answer.source ).to eq( :default )
  end

  it 'normalizes defaulted to a boolean' do
    expect( Interview::Answer.new( question_id: 'q', value: 1, defaulted: nil, source: :user ).defaulted ).to be( false )
  end

  it 'is frozen' do
    expect( Interview::Answer.new( question_id: 'q', value: 1, defaulted: false, source: :scripted ) ).to be_frozen
  end

  it 'refuses an unknown source' do
    expect {
      Interview::Answer.new( question_id: 'q', value: 1, defaulted: false, source: :oracle )
    }.to raise_error( ArgumentError, /oracle/ )
  end
end
