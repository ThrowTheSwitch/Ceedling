# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


module Migration

  # The migrate command's one entry point from Ceedling's object graph (bin/objects.yml).
  # It is built at every startup, so it holds only references; the migration itself is
  # loaded when a migration is run.
  class Migrator
    constructor :loginator, :yaml_wrapper, :file_wrapper

    # Migrates `filepath` as `options` (the command's Thor options) ask. `installation` holds
    # :ceedling_root, :target_version and :release_version. Returns the exit code.
    def migrate(options, filepath, installation)
      require 'date'
      require 'migration/run'
      app = App.new( **installation, date: Date.today.iso8601 )
      return Run.new( app: app, loginator: @loginator, yaml_wrapper: @yaml_wrapper, file_wrapper: @file_wrapper ).call( options, filepath )
    end
  end
end
