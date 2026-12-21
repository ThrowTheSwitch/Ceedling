# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The command `rake mutation:run` gives mutant.
#
# mutant puts each include on the load path and requires each file before it loads any
# spec, so the subject's file must load from these alone. The unit specs' own helper
# loads the constructor gem and puts bin/, lib/ and the vendored tools on the load path,
# so it loads first, as it does for every unit spec. It configures RSpec, so RSpec loads
# before it. Code in bin/ requires lib/ceedling's files by bare name, as the launcher puts
# that directory on the load path, so it is included too.
module MutationRunCommand

  INCLUDES = %w[lib bin lib/ceedling spec/support].freeze
  REQUIRES = %w[rspec/core spec_helper].freeze

  # The subject is a mutant expression, the file is what loads it, and the specs are the
  # files or directory mutant's RSpec integration runs
  def self.build(subject:, file:, specs:)
    # --usage opensource is mutant's free license for public open-source repositories
    return [
      'bundle exec mutant run --usage opensource',
      *INCLUDES.map { |dir| "--include #{dir}" },
      *(REQUIRES + [file]).map { |path| "--require #{path}" },
      "--integration rspec --integration-argument #{specs}",
      "-- '#{subject}'"
    ].join( ' ' )
  end

end
