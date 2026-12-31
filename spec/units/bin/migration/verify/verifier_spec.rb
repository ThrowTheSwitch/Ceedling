# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/verify/verifier'

describe Migration::Verifier do
  let(:before) { { project: { a: 1, list: [1, 2] }, b: 'x' } }

  it 'passes when the effects explain the new data' do
    after = { project: { a: 2, list: [1, 2] }, b: 'x' }
    expect { described_class.check!( before: before, effects: [Migration::Effect::Set.new( [:project, :a], 2 )], after: after, rule: 'R' ) }.not_to raise_error
  end

  it 'compares Hashes regardless of key order' do
    after = { b: 'x', project: { list: [1, 2], a: 1 } }
    expect { described_class.check!( before: before, effects: [], after: after, rule: 'R' ) }.not_to raise_error
  end

  it 'fails naming the rule and the first differing key path' do
    after = { project: { a: 1, list: [1, 3] }, b: 'x' }
    expect { described_class.check!( before: before, effects: [], after: after, rule: 'P1' ) }.to raise_error( Migration::VerificationError ) do |error|
      expect( error.message ).to include( 'rule P1' )
      expect( error.message ).to include( ':project ↳ :list ↳ [1]' )
    end
  end

  describe '.difference' do
    it 'finds the first differing path, or nil' do
      expect( described_class.difference( before, before, [] ) ).to be_nil
      expect( described_class.difference( before, { project: { a: 1, list: [1, 2] } }, [] ) ).to eq( [] )
      expect( described_class.difference( before, { project: { a: 1, list: [1] }, b: 'x' }, [] ) ).to eq( [:project, :list] )
      expect( described_class.difference( before, { project: { a: '1', list: [1, 2] }, b: 'x' }, [] ) ).to eq( [:project, :a] )
      expect( described_class.difference( { a: nil }, { a: [] }, [] ) ).to eq( [:a] )
      expect( described_class.difference( { a: { b: 1 } }, { a: 'x' }, [] ) ).to eq( [:a] )
      expect( described_class.difference( { a: 'x' }, { a: { b: 1 } }, [] ) ).to eq( [:a] )
    end
  end
end
