# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'rubygems'

# A fixed stand-in for Sources, behind the golden documents beside this file.
#
# Every value is written out rather than read from the repository or the curated license
# list. A dependency update, a submodule bump, or a new license entry then leaves the
# golden documents alone, and only a change to the generator itself can move them.
module SbomGoldenFixture

  TIMESTAMP = '2026-01-01T00:00:00Z'
  SERIAL_NUMBER = 'urn:uuid:00000000-0000-4000-8000-000000000000'

  # The runtime half matches the shape of Ceedling's own list. The self-test half matches
  # the gemspec's development dependencies.
  LICENSES = {
    'runtime' => {
      'benchmark' => { license: 'Ruby OR BSD-2-Clause', verified_for: '0.5.0', source: 'fixture' },
      'constructor' => { license: 'MIT', verified_for: '2.0.0', source: 'fixture' },
      'deep_merge' => { license: 'MIT', verified_for: '1.2.2', source: 'fixture' },
      'parallel' => { license: 'MIT', verified_for: '1.28.0', source: 'fixture' },
      'rake' => { license: 'MIT', verified_for: '13.2.1', source: 'fixture' },
      'thor' => { license: 'MIT', verified_for: '1.5.0', source: 'fixture' },
      'unicode-display_width' => { license: 'MIT', verified_for: '3.2.0', source: 'fixture' },
      'unicode-emoji' => { license: 'MIT', verified_for: '4.2.0', source: 'fixture' }
    },
    'selftest' => {
      'diff-lcs' => { license: 'MIT OR Artistic-1.0-Perl OR GPL-2.0-or-later', verified_for: '1.6.2', source: 'fixture' },
      'minitest' => { license: 'MIT', verified_for: '5.26.1', source: 'fixture' },
      'ostruct' => { license: 'Ruby OR BSD-2-Clause', verified_for: '0.6.3', source: 'fixture' },
      'require_all' => { license: 'MIT', verified_for: '3.0.0', source: 'fixture' },
      'rexml' => { license: 'BSD-2-Clause', verified_for: '3.4.4', source: 'fixture' },
      'rspec' => { license: 'MIT', verified_for: '3.13.2', source: 'fixture' },
      'rspec-core' => { license: 'MIT', verified_for: '3.13.6', source: 'fixture' },
      'rspec-expectations' => { license: 'MIT', verified_for: '3.13.5', source: 'fixture' },
      'rspec-mocks' => { license: 'MIT', verified_for: '3.13.7', source: 'fixture' },
      'rspec-support' => { license: 'MIT', verified_for: '3.13.7', source: 'fixture' }
    }
  }.freeze

  LOCKFILE = <<~LOCK
    GEM
      remote: http://rubygems.org/
      specs:
        benchmark (0.5.0)
        constructor (2.0.0)
        deep_merge (1.2.2)
        diff-lcs (1.6.2)
        minitest (5.26.1)
        ostruct (0.6.3)
        parallel (1.28.0)
        rake (13.2.1)
        require_all (3.0.0)
        rexml (3.4.4)
        rspec (3.13.2)
          rspec-core (~> 3.13.0)
          rspec-expectations (~> 3.13.0)
          rspec-mocks (~> 3.13.0)
        rspec-core (3.13.6)
          rspec-support (~> 3.13.0)
        rspec-expectations (3.13.5)
          diff-lcs (>= 1.2.0, < 2.0)
          rspec-support (~> 3.13.0)
        rspec-mocks (3.13.7)
          diff-lcs (>= 1.2.0, < 2.0)
          rspec-support (~> 3.13.0)
        rspec-support (3.13.7)
        simplecov (1.1.1)
        thor (1.5.0)
        unicode-display_width (3.2.0)
          unicode-emoji (~> 4.1)
        unicode-emoji (4.2.0)

    PLATFORMS
      ruby

    DEPENDENCIES
      benchmark (>= 0.3)
      constructor (~> 2)
      deep_merge (~> 1.2)
      diff-lcs (~> 1.5)
      minitest (~> 5.0)
      ostruct (>= 0.5)
      parallel (~> 1.26)
      rake (>= 12, < 14)
      require_all
      rexml (>= 3.2)
      rspec (~> 3.8)
      simplecov (~> 1.1)
      thor (~> 1.3)
      unicode-display_width (~> 3.1)

    BUNDLED WITH
       2.5.23
  LOCK

  SUBMODULE_STATUS = <<~STATUS
     923835236bd235b62f56bd5fe1b4c185c80325da vendor/c_exception (heads/master)
     34c26e540301bd434602aad5b6680ef51855bba1 vendor/cmock (v2.7.0-8-g34c26e5)
     923835236bd235b62f56bd5fe1b4c185c80325da vendor/cmock/vendor/c_exception (heads/master)
     cb620ee70d3a3750828d44a90cbfa4a997046b69 vendor/cmock/vendor/unity (v2.7.0-24-gcb620ee)
     cb620ee70d3a3750828d44a90cbfa4a997046b69 vendor/unity (v2.7.0-24-gcb620ee)
  STATUS

  MIT_TEXT = <<~TEXT
    The MIT License (MIT)

    Copyright (c) 2007-2026 Someone

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in
    all copies or substantial portions of the Software.
  TEXT

  # A repackaging build's record: the installed product first, then the Ceedling it packages.
  # The installed product's license is on no list, so it is a LicenseRef-.
  BUILD_RECORD = [
    {
      'name' => 'Outer Product', 'version' => '1.2.0', 'repository' => '', 'ref' => 'outer/v1.2.0',
      'commit' => '0123456789abcdef0123456789abcdef01234567',
      'license' => { 'id' => 'LicenseRef-Outer-Commercial', 'summary' => 'Commercial license from Outer' },
      'supported' => { 'ruby' => ['3.3'], 'platforms' => ['linux-x64'] },
      'plugins' => [{ 'name' => 'example_plugin', 'version' => '2.0.0', 'source' => 'release', 'commit' => 'abc' }]
    },
    {
      'name' => 'Ceedling', 'version' => '1.2.0', 'repository' => 'https://github.com/ThrowTheSwitch/Ceedling',
      'ref' => 'v1.2.0', 'commit' => 'fedcba9876543210fedcba9876543210fedcba98',
      'license' => { 'id' => 'MIT', 'summary' => 'MIT License' },
      'supported' => { 'ruby' => ['3.3', '3.4'], 'platforms' => ['linux'] },
      'plugins' => []
    }
  ].freeze

  # A plugin with a compiled helper, shaped as a plugin build would describe it
  PLUGIN = {
    'name' => 'example_plugin', 'kind' => 'plugin', 'path' => 'plugins/example_plugin', 'version' => '2.0.0',
    'purl' => 'pkg:generic/example/example_plugin@2.0.0', 'license' => nil,
    'children' => [
      {
        'name' => 'example_plugin helper', 'kind' => 'helper', 'path' => 'plugins/example_plugin/bin',
        'version' => '2.0.0', 'purl' => nil, 'license' => nil,
        'binaries' => {
          'windows-x64' => { 'file' => 'example_plugin_windows_x64.exe', 'sha256' => 'b' * 64 },
          'linux-x64' => { 'file' => 'example_plugin_linux_x64', 'sha256' => 'a' * 64 }
        },
        'children' => [
          { 'name' => 'stdlib', 'kind' => 'module', 'path' => 'plugins/example_plugin/bin#stdlib',
            'version' => '1.26.3', 'purl' => 'pkg:golang/stdlib@1.26.3', 'license' => 'BSD-3-Clause' },
          { 'name' => 'gopkg.in/yaml.v3', 'kind' => 'module', 'path' => 'plugins/example_plugin/bin#gopkg.in/yaml.v3',
            'version' => 'v3.0.1', 'purl' => 'pkg:golang/gopkg.in/yaml.v3@v3.0.1', 'license' => 'MIT AND Apache-2.0' }
        ]
      }
    ]
  }.freeze

  # Duck-typed rather than an instance_double, so the same object can stand in for
  # Sources whatever arguments a version of the generator passes it.
  class Sources
    # Ceedling's own, or for any other path the gemspec of a gem that packages Ceedling
    # and installs the self-test gems as its own runtime dependencies
    def gemspec(relative = 'ceedling.gemspec')
      relative == 'ceedling.gemspec' ? ceedling_gemspec : outer_gemspec
    end

    def outer_gemspec
      ceedling = ceedling_gemspec
      Gem::Specification.new do |s|
        s.name = 'outer-product'
        s.version = ceedling.version
        ceedling.dependencies.each { |d| s.add_dependency d.name, *d.requirement.as_list }
      end
    end

    def ceedling_gemspec
      Gem::Specification.new do |s|
        s.name = 'ceedling'
        s.version = '1.2.0'
        s.add_dependency 'rake', '>= 12', '< 14'
        s.add_dependency 'constructor', '~> 2'
        s.add_dependency 'thor', '~> 1.3'
        s.add_dependency 'deep_merge', '~> 1.2'
        s.add_dependency 'benchmark', '>= 0.3'
        s.add_dependency 'unicode-display_width', '~> 3.1'
        s.add_dependency 'parallel', '~> 1.26'
        s.add_development_dependency 'rspec', '~> 3.8'
        s.add_development_dependency 'require_all'
        s.add_development_dependency 'rexml', '>= 3.2'
        s.add_development_dependency 'diff-lcs', '~> 1.5'
        s.add_development_dependency 'minitest', '~> 5.0'
        s.add_development_dependency 'ostruct', '>= 0.5'
      end
    end

    def lockfile_content = LOCKFILE
    def submodule_status = SUBMODULE_STATUS
    def header_versions = { ceedling: '1.2.0', unity: '2.7.2', cmock: '2.7.2', cexception: '1.3.5' }
    def diy_version = '1.1.2'
    def build_record(*) = BUILD_RECORD

    # fff's plugin layer has no license file of its own, as in the repository
    def license_text(directory)
      directory == 'plugins/fff' ? nil : MIT_TEXT
    end
  end

end
