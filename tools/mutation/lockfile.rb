# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'fileutils'

# Seeds mutant's lockfile, tools/mutation/Gemfile.lock, from Ceedling's own Gemfile.lock
# before `rake mutation:setup` installs.
#
# Why: tools/mutation/Gemfile evaluates Ceedling's Gemfile, so it inherits Ceedling's
# `bundler ~> 2.5`. For Ceedling's Gemfile, the committed lockfile's BUNDLED WITH line makes
# a newer Bundler, such as Bundler 4, install and switch to that locked version. mutant's
# lockfile is not committed, as .gitignore says, so on a fresh checkout it has no such line,
# and Bundler 4 stops: "Your bundle requires a different version of Bundler".
#
# How: a copy of Ceedling's lockfile gives mutant's Gemfile that BUNDLED WITH line, so
# Bundler switches as it does for Ceedling's Gemfile. Bundler then adds mutant's own gems
# and keeps every other gem at the version Ceedling's lockfile pins, where mutant's own
# requirements allow, so mutant runs the unit specs against the gems the specs run with.
# The copy replaces mutant's lockfile whenever Ceedling's is newer, so mutant follows
# Ceedling's lockfile as it changes. Git writes a changed file with the current time, so a
# checkout or pull that changes Ceedling's lockfile makes it newer.
module MutationLockfile

  # Copies `main` over `mutation` when `mutation` is missing or older. Returns whether it
  # copied. With no `main`, as in a checkout whose Gemfile.lock was deleted, it does nothing.
  def self.seed(main:, mutation:)
    return false unless File.exist?( main )
    return false if File.exist?( mutation ) && File.mtime( mutation ) >= File.mtime( main )

    FileUtils.cp( main, mutation )
    return true
  end

end
