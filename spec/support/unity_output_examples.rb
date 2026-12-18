# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# What a Unity test executable prints, in the forms GeneratorTestResults parses: plain, with
# timing, with failures and ignores, mangled by interleaved output, and colored.

NORMAL_OUTPUT =
  "Verbose output one\n" +
  "Verbous output two\n" +
  "test_example.c:257:test_one:PASS\n" +
  "test_example.c:269:test_two:PASS\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 0 Ignored \n" +
  "OK\n".freeze

IGNORE_OUTPUT =
  "Verbose output one\n" +
  "Verbous output two\n" +
  "test_example.c:257:test_one:IGNORE\n" +
  "test_example.c:269:test_two:IGNORE\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 2 Ignored \n" +
  "OK\n".freeze


FAIL_OUTPUT =
  "Verbose output one\n" +
  "Verbous output two\n" +
  "test_example.c:257:test_one:FAIL\n" +
  "test_example.c:269:test_two:FAIL\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 2 Failures 0 Ignored \n" +
  "OK\n".freeze


MANGLED_OUTPUT =
  "Verbose output one\n" +
  "test_example.c:257:test_one:PASS\n" +
  "test_example.c:269:test_tVerbous output two\n" +
  "wo:PASS\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 0 Ignored \n" +
  "OK\n".freeze

TIMED_OUTPUT =
  "test_example.c:257:test_one:PASS (1.5 ms)\n" +
  "test_example.c:269:test_two:PASS (0.3 ms)\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 0 Ignored \n" +
  "OK\n".freeze

MIXED_OUTPUT =
  "test_example.c:257:test_one:PASS\n" +
  "test_example.c:269:test_two:FAIL: Expected 2 Was 3\n" +
  "test_example.c:281:test_three:IGNORE\n" +
  "test_example.c:293:test_four:PASS\n" +
  "\n" +
  "-----------------------\n" +
  "4 Tests 1 Failures 1 Ignored \n" +
  "FAIL\n".freeze

# Simulates Unity built with UNITY_OUTPUT_COLOR.
# ANSI escape codes wrap individual status tokens and the summary result token.
COLOR_NORMAL_OUTPUT =
  "Verbose output one\n" +
  "Verbous output two\n" +
  "test_example.c:257:test_one:\e[0;32mPASS\e[0m\n" +
  "test_example.c:269:test_two:\e[0;32mPASS\e[0m\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 0 Ignored \n" +
  "\e[0;32mOK\e[0m\n".freeze

COLOR_IGNORE_OUTPUT =
  "Verbose output one\n" +
  "Verbous output two\n" +
  "test_example.c:257:test_one:\e[0;33mIGNORE\e[0m\n" +
  "test_example.c:269:test_two:\e[0;33mIGNORE\e[0m\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 2 Ignored \n" +
  "\e[0;32mOK\e[0m\n".freeze

COLOR_FAIL_OUTPUT =
  "Verbose output one\n" +
  "Verbous output two\n" +
  "test_example.c:257:test_one:\e[0;31mFAIL\e[0m\n" +
  "test_example.c:269:test_two:\e[0;31mFAIL\e[0m\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 2 Failures 0 Ignored \n" +
  "\e[0;31mFAIL\e[0m\n".freeze

# UNITY_OUTPUT_COLOR + UNITY_INCLUDE_EXEC_TIME together
COLOR_TIMED_OUTPUT =
  "test_example.c:257:test_one:\e[0;32mPASS\e[0m (1.5 ms)\n" +
  "test_example.c:269:test_two:\e[0;32mPASS\e[0m (0.3 ms)\n" +
  "\n" +
  "-----------------------\n" +
  "2 Tests 0 Failures 0 Ignored \n" +
  "\e[0;32mOK\e[0m\n".freeze
