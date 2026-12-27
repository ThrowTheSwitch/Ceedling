# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/includes/whole_file_include_guard'

# What the guard means for a header that arrives twice, and most shapes of one, are in
# spec/units/diagnostics/header_collision_specialist_spec.rb
describe WholeFileIncludeGuard do
  {
    'empty comments above it'      => "/**/\n//\n#ifndef GPIO_H\n#define GPIO_H\n#endif\n",
    'a comment in place of blanks' => "#ifndef/**/GPIO_H\n#define/**/GPIO_H\n#endif\n",
    'two blanks where one will do' => "#ifndef  GPIO_H\n#define  GPIO_H\n#endif\n",
    'a spaced #pragma above it'    => "# pragma once\n#ifndef GPIO_H\n#define GPIO_H\n#endif\n"
  }.each do |shape, text|
    it("names the macro of a guard with #{shape}") { expect( described_class.macro( text ) ).to eq( 'GPIO_H' ) }
  end

  it "names none for an #ifndef with nothing below it" do
    expect( described_class.macro( "#ifndef GPIO_H\n" ) ).to be_nil
  end
end
