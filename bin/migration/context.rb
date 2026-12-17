# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


module Migration

  # What the installation running the migration is, for rules, output names and the
  # provenance header:
  #  - target_version:  the Ceedling version migrated to, such as '1.2.3'
  #  - release_version: the build record's version, or nil for a checkout or dev build
  App = Struct.new( :ceedling_root, :target_version, :release_version, :date, keyword_init: true )

  # What rules may know about the run (Plan#context): the source era ('0.31', '1.0',
  # '1.1', '1.2' or nil), the App's versions, the input's file name, today's date, and
  # whether --follow migrates the files the configuration references
  Context = Struct.new( :era, :target_version, :release_version, :input_name, :date, :follow, keyword_init: true )
end
