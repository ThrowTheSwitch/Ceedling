# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# A generic command-line interview: questions, who answers them, and how they look.
#
# Requiring this one file brings in the whole library. It depends on nothing in Ceedling,
# so any command can ask a person questions through it. See README.md beside this file.

require 'ceedling/interview/errors'
require 'ceedling/interview/answer'
require 'ceedling/interview/question'
require 'ceedling/interview/confirm'
require 'ceedling/interview/choice'
require 'ceedling/interview/text_input'
require 'ceedling/interview/answer_sources'
require 'ceedling/interview/renderer'
require 'ceedling/interview/session'
