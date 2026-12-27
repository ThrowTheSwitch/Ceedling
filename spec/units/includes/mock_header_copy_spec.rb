# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/includes/mock_header_copy'

describe MockHeaderCopy do
  def guarded(body, name = 'FOO_H') = "#ifndef #{name}\n#define #{name}\n#{body}#endif\n"

  describe '.leaves_bodies_out?' do
    it 'is true where CMock turned an inline function into a declaration' do
      expect( described_class.leaves_bodies_out?( "static inline int f(void) { return 1; }\n", "int f(void);\n" ) ).to be true
    end

    # A project can name a macro of its own for `static inline`
    it 'is true for a function declared in any words' do
      expect( described_class.leaves_bodies_out?( "FORCE_INLINE int f(void) { return 1; }\n", "int f(void);\n" ) ).to be true
    end

    it 'is false where the copy has all but the comments' do
      header = "/* { */\ntypedef struct { int a; } a_t; // {\n#define OPEN \"{\"\nint f(void);\n"
      copy   = "\ntypedef struct { int a; } a_t; \n#define OPEN \"{\"\nint f(void);\n"
      expect( described_class.leaves_bodies_out?( header, copy ) ).to be false
    end

    it 'reads text in any encoding' do
      expect( described_class.leaves_bodies_out?( "// caf\xE9\nint x;\n", "int x;\n".encode( 'UTF-16LE' ).b ) ).to be false
    end
  end

  describe '.shares_guard?' do
    it 'is true for one guard in both' do
      expect( described_class.shares_guard?( "// why\n#{guarded( "int f(void);\n" )}", guarded( "int f(void);\n" ) ) ).to be true
    end

    it 'is false for two guards, one alone, or none' do
      expect( described_class.shares_guard?( guarded( '' ), guarded( '', 'OTHER_H' ) ) ).to be false
      expect( described_class.shares_guard?( "#pragma once\n", guarded( '' ) ) ).to be false
      expect( described_class.shares_guard?( "#pragma once\n", "#pragma once\n" ) ).to be false
    end
  end
end
