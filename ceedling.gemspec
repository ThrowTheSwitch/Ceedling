# -*- encoding: utf-8 -*-
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-24 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

$LOAD_PATH << File.expand_path(File.join(File.dirname(__FILE__), 'lib'))
require "version" # lib/version.rb
require 'date'

Gem::Specification.new do |s|
  s.name        = "ceedling"
  s.version     = Ceedling::Version::GEM
  s.platform    = Gem::Platform::RUBY
  s.authors     = ["Mark VanderVoord", "Michael Karlesky", "Greg Williams"]
  s.email       = ["mark@vandervoord.net", "michael@karlesky.net", "barney.williams@gmail.com"]
  s.homepage    = "https://throwtheswitch.org/ceedling"
  s.summary     = "Ceedling is a build automation tool for C unit tests and releases. It is a member of the ThrowTheSwitch.org family of tools, built upon Unity, CMock, and CException."
  s.description = <<-DESC
Ceedling is a build automation tool for C projects. It is especially adept at building and executing unit test suites — even for tricky embedded systems.

Ceedling provides three core functions:
  [1] It packages up several tools including the C unit test framework Unity, the mock generation tool CMock, and other complementary frameworks and libraries.
  [2] It simplifies configuration for C toolchains.
  [3] It automates the running and reporting of test suites as well as release builds.

Ceedling projects start with a YAML configuration file. A variety of conventions simplify assembling suites of unit test functions and producing release builds.
  DESC
  s.licenses    = ['MIT']

  s.metadata = {
    "homepage_uri"      => s.homepage,
    "bug_tracker_uri"   => "https://github.com/ThrowTheSwitch/Ceedling/issues",
    "documentation_uri" => "https://docs.throwtheswitch.org/Ceedling/",
    "mailing_list_uri"  => "https://throwtheswitch.discourse.group",
    "source_code_uri"   => "https://github.com/ThrowTheSwitch/Ceedling",
    "funding_uri"       => "https://github.com/sponsors/ThrowTheSwitch",
    "changelog_uri"     => "https://github.com/ThrowTheSwitch/Ceedling/blob/master/docs/Changelog.md",
    # Machine-discoverable pointer to this gem's own Software Bill of Materials, which is
    # published as a release asset rather than carried inside the gem.
    #
    # Pinned to this version's release rather than `releases/latest/download`. The
    # filename carries a version, so a `latest` URL would stop resolving the moment a
    # newer release existed, and it never resolves to a pre-release at all.
    #
    # The tag is reconstructed by inverting what stamp_gem_version.sh does: it turns the
    # tag's first hyphen into a dot, so the dot preceding a pre-release word becomes a
    # hyphen again. v1.2.0-pre.7 ⏩️ 1.2.0.pre.7 ⏩️ v1.2.0-pre.7
    "sbom_uri"          => "https://github.com/ThrowTheSwitch/Ceedling/releases/download/" \
                           "v#{s.version.to_s.sub( /\.(?=[a-z])/, '-' )}/ceedling-#{s.version}.cdx.json"
  }
  
  s.required_ruby_version = ">= 3.0.0"
  
  # Used for both development and runtime
  s.add_dependency "rake", ">= 12", "< 14"

  s.add_dependency "constructor", "~> 2"
  s.add_dependency "thor", "~> 1.3"
  s.add_dependency "deep_merge", "~> 1.2"

  # `benchmark` is no longer a default gem as of Ruby 3.5, so it must be declared
  # explicitly for plain `gem install` (non-Bundler) users. The floor is kept loose
  # so Ruby's own built-in copy satisfies it on any version that still bundles one,
  # rather than forcing an unnecessary fetch.
  s.add_dependency "benchmark", ">= 0.3"

  s.add_dependency "unicode-display_width", "~> 3.1"
  s.add_dependency "parallel", "~> 1.26"

  # Self-test gems: what the Ceedling, CMock, and Unity suites that ship in this gem
  # need to run. `gem install ceedling` never installs a development dependency, so an
  # ordinary user gets only the runtime gems above.
  #
  # This list is the category's one machine-readable definition. Tooling that runs the
  # packaged suites reads it here and takes exact versions from Gemfile.lock.
  #
  #   - Only self-test gems belong here. A gem used solely for development, such as
  #     simplecov, goes in the Gemfile alone.
  #   - Never add a gem the Gemfile gates with `install_if:`. A development dependency
  #     has no equivalent gate.
  #   - Each entry is mirrored in the Gemfile with the same constraint, which
  #     spec/integration/gem_dependencies_spec.rb enforces. The Gemfile says what needs each.
  s.add_development_dependency "rspec", "~> 3.8"
  s.add_development_dependency "require_all"
  s.add_development_dependency "rexml", ">= 3.2"
  s.add_development_dependency "diff-lcs", "~> 1.5"
  s.add_development_dependency "minitest", "~> 5.0"
  s.add_development_dependency "ostruct", ">= 0.5"

  # Files needed from submodules
  s.files         = []
  s.files        += Dir['vendor/**/docs/**/*.pdf', 'docs/**/*.pdf', 'vendor/**/docs/**/*.md', 'docs/**/*.md']
  s.files        += Dir['vendor/cmock/lib/**/*.rb']
  s.files        += Dir['vendor/cmock/config/**/*.rb']
  s.files        += Dir['vendor/cmock/src/**/*.[ch]']
  s.files        += Dir['vendor/c_exception/lib/**/*.[ch]']
  s.files        += Dir['vendor/unity/auto/**/*.rb']
  s.files        += Dir['vendor/unity/src/**/*.[ch]']

  # The working tree, less the top-level directories never packaged. The walk never
  # descends into them: Bundler evaluates this file on every `bundle exec`, and a
  # retained system test project below specout/ can nest past Windows' path limit,
  # which makes the glob itself raise. A retained project also nests a vendored Ceedling
  # deep enough to exceed the tar name limit (Gem::Package::TooLongFileName).
  #
  #   build     Local build output
  #   site-web  Hosted/versioned docs site -- not needed offline
  #   specout   Retained system test artifacts and run logs
  #   tools     Dev tooling the Rakefile above shells out to
  #   tmp       Results of spec and profiling runs
  #
  # The walk is also what packages the two files a release build generates in the root,
  # GIT_COMMIT_SHA and build_info.yml. `ceedling version` reads both at runtime.
  unpackaged = %w[build site-web specout tools tmp]
  s.files += Dir['*'].reject { |entry| unpackaged.include?( entry ) }.flat_map { |entry| [entry, *Dir["#{entry}/**/*"]] }

  # The walk above still sweeps the rest of the working tree, so anything a local run
  # leaves behind there would otherwise be packaged into a release.
  #
  # Build output matters most. Running the examples or the plugin example projects
  # locally fills their build/ directories with object files and executables, and
  # shipping compiled binaries in a release gem is exactly what trips the security
  # scanners described in docs/SECURITY.md. `build` is matched as a whole path segment
  # on purpose: each vendored submodule ships a `meson.build` file, and a substring test
  # would silently drop all three.
  s.files.reject! do |f|
    f == 'docs/mkdocs' || f.start_with?('docs/mkdocs/') ||  # Raw docs source -- site-local/ is the built artifact the gem actually serves
    f.include?('/build/') ||                              # Local build output
    f.match?(/\.(cdx|spdx)\.json\z/) ||                   # Generated SBOMs -- release assets, not gem contents
    # Upstream fff's own test apparatus. Ceedling needs fff.h from this tree and
    # nothing else, and these three directories are 1.2 MB that no Ceedling code path
    # references. gtest/ additionally holds BSD-3-Clause Google Test source, so leaving
    # it out keeps the gem MIT throughout. All three stay in the repository, where
    # plugins/fff/Rakefile can still reach them.
    # Both halves per directory: the prefix catches the contents, the equality catches
    # the directory entry itself, which the file sweep lists separately
    f == 'plugins/fff/vendor/fff/gtest' || f.start_with?('plugins/fff/vendor/fff/gtest/') ||
    f == 'plugins/fff/vendor/fff/test' || f.start_with?('plugins/fff/vendor/fff/test/') ||
    f == 'plugins/fff/vendor/fff/examples' || f.start_with?('plugins/fff/vendor/fff/examples/') ||
    # Upstream's drivers for those same tests, which build nothing once the
    # directories above are gone
    f == 'plugins/fff/vendor/fff/Makefile' ||
    f == 'plugins/fff/vendor/fff/buildandtest'
  end

  # The walk above cannot see dotfiles, and a few are required for the spec suites that
  # ship with this gem to run at all. Those suites exist to support certification
  # self-testing, driven by separate tooling against the versioned gem, which is also
  # why spec/, Gemfile, and Gemfile.lock are packaged rather than trimmed out.
  #
  # .rspec carries the `-I spec/support` load paths that every spec's
  # `require 'spec_helper'` depends on. Without it rspec cannot load a single spec file,
  # failing with `cannot load such file -- spec_helper`.
  #
  # .simplecov is the shared coverage configuration that both spec/support/spec_helper.rb
  # and spec/support/system/simplecov_boot.rb load by name.
  #
  # The fff plugin ships its own separate spec suite with its own .rspec.
  #
  # Added after the rejections above deliberately. None of these match a rejection
  # pattern, and listing them explicitly keeps git-only dotfiles (.gitignore,
  # .gitattributes, .gitmodules) and build output out.
  s.files += [
    '.rspec',
    '.simplecov',
    'plugins/fff/.rspec',
  ].select { |f| File.exist?( f ) }

  s.test_files = Dir['test/**/*', 'spec/**/*', 'features/**/*']
  s.executables = ['ceedling'] # bin/ceedling

  # CMock and DIY ship inside the gem rather than arriving as gem dependencies, so
  # their lib directories belong on the load path. DIY's upstream gem has been
  # unmaintained since 2009. bin/ceedling also unshifts the vendored DIY path before
  # requiring it, which is what makes the vendored copy win wherever both exist.
  s.require_paths = ["lib", "vendor/cmock/lib", "vendor/diy/lib"]
end
