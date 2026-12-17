# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/edit/effects'

describe Migration::Effect do
  let(:data) { { project: { a: 1, b: [1, 2, 3] }, c: 'x' } }

  it 'sets values, creating missing Hashes' do
    result = described_class.apply( data, [described_class::Set.new( [:project, :a], 2 ), described_class::Set.new( [:new, :deep], [1] )] )
    expect( result ).to eq( { project: { a: 2, b: [1, 2, 3] }, c: 'x', new: { deep: [1] } } )
  end

  it 'replaces a scalar in the way of a nested Set' do
    result = described_class.apply( data, [described_class::Set.new( [:c, :d], 1 )] )
    expect( result[:c] ).to eq( { d: 1 } )
  end

  it 'replaces a null sequence item in the way of a nested Set' do
    pending( 'framework bug: Effect.container creates missing Hashes only under Hashes, so this raises NoMethodError' )
    result = described_class.apply( { a: ['x', nil] }, [described_class::Set.new( [:a, 1, :k], 1 )] )
    expect( result ).to eq( { a: ['x', { k: 1 }] } )
  end

  it 'deletes Hash keys and Array items' do
    result = described_class.apply( data, [described_class::Delete.new( [:project, :b, 1] ), described_class::Delete.new( [:c] )] )
    expect( result ).to eq( { project: { a: 1, b: [1, 3] } } )
  end

  it 'renames a key in place among its siblings' do
    result = described_class.apply( data, [described_class::Rename.new( [:project, :a], :z )] )
    expect( result[:project].keys ).to eq( [:z, :b] )
    expect( result[:project][:z] ).to eq( 1 )
  end

  it 'leaves the original data untouched' do
    value = [9]
    result = described_class.apply( data, [described_class::Set.new( [:project, :b], value )] )
    value << 10
    result[:project][:a] = 99
    expect( data ).to eq( { project: { a: 1, b: [1, 2, 3] }, c: 'x' } )
    expect( result[:project][:b] ).to eq( [9] )
  end

  it 'applies effects in order' do
    effects = [described_class::Delete.new( [:project, :b, 0] ), described_class::Delete.new( [:project, :b, 0] )]
    expect( described_class.apply( data, effects )[:project][:b] ).to eq( [3] )
  end

  it 'deep copies' do
    copy = described_class.deep_copy( data )
    expect( copy ).to eq( data )
    expect( copy[:project][:b] ).not_to be( data[:project][:b] )
  end
end
