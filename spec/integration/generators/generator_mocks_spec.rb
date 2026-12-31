# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# A real CMock, which looks on disk for the Unity vendored beside it as it is built. The
# unit spec covers GeneratorMocks with CMock doubled.

require 'spec_helper'
require 'ceedling/generators/generator_mocks'

describe 'GeneratorMocks (integration)' do
  it 'builds a CMock instance from the given configuration' do
    mocks = GeneratorMocks.new( { configurator: double( 'Configurator' ) } )

    expect( mocks.manufacture( { mock_path: 'out' } ) ).to be_a( CMock )
  end
end
