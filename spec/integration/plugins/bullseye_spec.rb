# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The Bullseye plugin's defaults as it ships them. Its unit spec covers the plugin's own logic.

require 'spec_helper'
require 'yaml'

describe 'Bullseye plugin defaults (integration)' do
  # Core validation learns from plugin defaults which contexts are peers of :test
  it 'declares :bullseye a test build context in its defaults' do
    defaults = YAML.safe_load( File.read( File.expand_path( '../../../plugins/bullseye/config/defaults.yml', __dir__ ) ), permitted_classes: [Symbol] )

    expect(defaults[:plugins][:test_build_contexts]).to eq( [:bullseye] )
  end
end
