# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/interview/interview'

describe Interview::Aborted do
  it 'carries its reason, the question it stopped at, and a message for each reason' do
    Interview::Aborted::REASONS.each do |reason|
      error = Interview::Aborted.new( reason, question_id: 'q1' )

      expect( error.reason ).to eq( reason )
      expect( error.question_id ).to eq( 'q1' )
      expect( error.message ).to eq( Interview::Aborted::MESSAGES[reason] )
    end
  end

  it 'needs no question id' do
    expect( Interview::Aborted.new( :quit ).question_id ).to be_nil
  end

  it 'is a StandardError, so a consumer rescuing broadly still sees it' do
    expect( Interview::Aborted.new( :eof ) ).to be_a( StandardError )
  end

  it 'refuses an unknown reason' do
    expect { Interview::Aborted.new( :bored ) }.to raise_error( ArgumentError, /bored/ )
  end
end
