# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_system_helper'

##
## Header #include Path Validation
## =================================
##
## A #include's path -- however much or little it carries -- must resolve to
## exactly one real header in the project's header collection. A path that
## matches nothing is still a hard error (not silently resolved by basename
## alone, which would let a bogus leading path go completely unnoticed). A path
## that matches more than one real header, however, resolves to the first
## candidate by this test's own search-path order (mirroring the order the
## real compiler's own -I flags would search), logging an ℹ️ NOTICE naming what
## else matched rather than halting the build -- the same policy applied
## everywhere else a query is matched against a collection of real files. This
## applies to both mocks (find_header_input_for_mock) and ordinary, non-mock
## headers (validate_header_includes).
##
## A directory named via TEST_INCLUDE_PATH() ranks ahead of :paths -> :include
## in that search-path order, so an ambiguous #include resolves to the
## TEST_INCLUDE_PATH()-supplied header even when a same-named :include header
## would otherwise come first alphabetically.
##
## Contract rows RES-006, RES-007 and LINK-018 record the ambiguous cases, with the
## NOTICE each one logs.
##
## A mock's own generated location mirrors its real header's resolved path, not
## the #include's own path -- so a mock's location stays stable regardless of
## how much disambiguating path a given #include happens to carry, and no stale
## mock is ever left behind under a differently-shaped path when a #include's
## specificity changes between builds. Since C's own #include resolution has no
## notion of a recursive search path, the compiler can only find a mock via a
## search path pointing directly at wherever it actually lives, so that
## mirrored directory is folded into the test's own search paths alongside the
## flat per-test mock root. Contract row RES-012 records it.
##
## Test assets: assets/fixtures/header_include_path_validation/
##   - drivers/foo.h: declares foo_value(void), with no corresponding .c (mocked only)
##   - bar.h: defines BAR_VALUE, a plain (non-mocked) header
##   - test_bogus_mock_path.c: #include "totally/bogus/dir/mock_foo.h"
##   - test_bogus_vanilla_path.c: #include "totally/bogus/dir/bar.h"
##

ceedling_system_tests do
  include_context "a fresh ceedling gem project", "header_path_validation"

  describe "Deployed as a gem" do

    # =========================================================================
    describe "A bogus path ahead of a mocked header's filename" do
    # =========================================================================

      before do
        in_project do
          copy_fixture("header_include_path_validation/drivers/foo.h", 'src/drivers')
          copy_fixture("header_include_path_validation/test_bogus_mock_path.c", 'test')
        end
      end

      it "is rejected rather than silently resolved by basename alone" do
        in_project do
          output = @c.ceedling_build_exec("test:all")
          expect(@c.last_exit_status).not_to eq(0)
          expect(output).to_not match(/TESTED:\s+1/)
        end
      end

    end

    # =========================================================================
    describe "A bogus path ahead of a plain (non-mocked) header's filename" do
    # =========================================================================

      before do
        in_project do
          copy_fixture("header_include_path_validation/bar.h", 'src')
          copy_fixture("header_include_path_validation/test_bogus_vanilla_path.c", 'test')
        end
      end

      it "is rejected rather than being silently ignored" do
        in_project do
          output = @c.ceedling_build_exec("test:all")
          expect(@c.last_exit_status).not_to eq(0)
          expect(output).to_not match(/TESTED:\s+1/)
        end
      end

    end

  end

end
