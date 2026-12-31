# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_flags'

describe Migration::V1_0_0::Flags do
  include MigrationHelper

  let(:rules) { described_class::RULES }

  it 'turns wildcard-only release and test flags into plain lists' do
    yaml = ":flags:\n  :release:\n    :compile:\n      :*:\n        - -O2\n  :test:\n    :link:\n      :'.*':\n        - -lm\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":flags:\n  :release:\n    :compile:\n      - -O2\n  :test:\n    :link:\n      - -lm\n" )
    expect( outcome.events.map( &:rule ) ).to eq( ['F1', 'F3'] )
  end

  it 'warns of per-file release flags, which Ceedling rejects' do
    yaml = ":flags:\n  :release:\n    :compile:\n      :main:\n        - -Wall\n      :*:\n        - -O2\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( yaml )
    expect( event_summary( outcome ) ).to eq( [['WARNING', 3, 'Per-file flags :flags ↳ :release ↳ :compile left as is']] )
  end

  context 'per-test flags' do
    let(:yaml) { ":flags:\n  :test:\n    :compile:\n      :*:\n        - -Wall\n      :test_comms:\n        - -DSERIAL\n      :'test_.+_model':\n        - -DMODEL\n" }

    it 'become matchers that keep the wildcard away from tests with their own flags' do
      outcome = migrate_yaml( yaml, rules, answers: { 'flags.per_test' => 'convert' } )
      expect( migrated_text( outcome ) ).to eq(
        ":flags:\n  :test:\n    :compile:\n      :/^(?!(.*\\/)?(?:test_comms|test_.+_model)\\.c$)/:\n        - -Wall\n" \
        "      :/(^|\\/)test_comms\\.c$/:\n        - -DSERIAL\n      :/(^|\\/)test_.+_model\\.c$/:\n        - -DMODEL\n"
      )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DECIDED'] )
    end

    it 'are warnings when left' do
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 3, 'Per-test flags :flags ↳ :test ↳ :compile left as is']] )
    end

    it 'keyed by other files cannot be converted' do
      yaml = ":flags:\n  :test:\n    :compile:\n      :main:\n        - -Wall\n"
      outcome = migrate_yaml( yaml, rules, answers: { 'flags.per_test' => 'convert' } )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['WARNING', 3, 'Per-file flags :flags ↳ :test ↳ :compile left as is']] )
    end
  end

  it 'leaves current flags alone' do
    yaml = ":flags:\n  :release:\n    :compile:\n      - -O2\n  :test:\n    :compile:\n      - -g\n"
    expect( migrate_yaml( yaml, rules ).events ).to be_empty
  end

  it 'migrates the :flags of a 0.31 project' do
    yaml = <<~YAML
      :flags:
        :release:
          :compile:
            :*:
              - -O2   # optimize
        :test:
          :compile:
            :*:
              - -g
          :link:
            :test_main:
              - -lm
    YAML
    outcome = migrate_yaml( yaml, rules, answers: { 'flags.per_test' => 'convert' } )
    expect( migrated_text( outcome ) ).to eq( <<~YAML )
      :flags:
        :release:
          # [migrated from line 5] optimize
          :compile:
            - -O2
        :test:
          :compile:
            - -g
          :link:
            :/(^|\\/)test_main\\.c$/:
              - -lm
    YAML
  end
end
