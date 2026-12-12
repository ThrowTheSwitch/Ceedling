# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for recognizing an SPDX license expression by its grammar.

require_relative '../license'

describe Sbom::License do

  [
    'MIT',
    'MIT AND Apache-2.0',
    'Ruby OR BSD-2-Clause',
    'MIT OR Artistic-1.0-Perl OR GPL-2.0-or-later',
    'GPL-2.0+ WITH Classpath-exception-2.0',
    '(MIT OR Apache-2.0) AND BSD-3-Clause',
    '((MIT))',
    'LicenseRef-Outer-Commercial',
    'DocumentRef-spdx-tool-1.2:LicenseRef-MIT-Style-2'
  ].each do |text|
    it "accepts #{text}" do
      expect( described_class.expression?( text ) ).to be(true)
    end
  end

  # Whether an identifier is on SPDX's list is not this check's to say
  it 'accepts an identifier it cannot know is not on the list' do
    expect( described_class.expression?( 'Not-A-License' ) ).to be(true)
  end

  [
    '', ' ', 'MIT AND', 'AND MIT', 'MIT OR OR BSD-2-Clause', 'MIT Apache-2.0', 'MIT and Apache-2.0',
    '(MIT', 'MIT)', ')MIT(', '()', 'MIT WITH', 'MIT WITH (Classpath-exception-2.0)', 'MIT WITH AND',
    'WITH', 'MIT WITH WITH', 'GPL+2.0', 'MIT;', 'MIT/Apache', "MIT\nOR BSD-2-Clause", 'DocumentRef-x:MIT', 'MIT:LicenseRef-x'
  ].each do |text|
    it "refuses #{text.inspect}" do
      expect( described_class.expression?( text ) ).to be(false)
    end
  end

  it 'refuses what is not text' do
    expect( described_class.expression?( nil ) ).to be(false)
    expect( described_class.expression?( 1 ) ).to be(false)
  end

end
