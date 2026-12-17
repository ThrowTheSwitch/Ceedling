# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/edit/reindent'

describe Migration::Reindent do
  it 'shifts lines right, keeping relative indentation' do
    expect( described_class.shift( [':a:', '  :b: 1'], 2 ) ).to eq( ['  :a:', '    :b: 1'] )
  end

  it 'shifts lines left, never past their own indentation' do
    expect( described_class.shift( ['    :a:', '      :b: 1', '  :c:'], -4 ) ).to eq( [':a:', '  :b: 1', ':c:'] )
  end

  it 'leaves blank lines empty and a zero shift unchanged' do
    expect( described_class.shift( ['  :a: 1', '   ', ''], 2 ) ).to eq( ['    :a: 1', '', ''] )
    expect( described_class.shift( ['  :a: 1'], 0 ) ).to eq( ['  :a: 1'] )
  end
end
