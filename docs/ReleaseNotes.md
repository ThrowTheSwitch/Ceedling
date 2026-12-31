# 🌱 Ceedling Release Notes

These release notes are complemented by three other documents:

1. 🪵 **[Changelog](Changelog.md)** for a structured list of additions, fixes, changes, and removals.
2. 💔 **[Breaking Changes](BreakingChanges.md)** for a list of impacts to existing Ceedling projects.
3. 🐛 **[Known Issues](KnownIssues.md)** for a list of presently known problems and limitations.

---

# 1.2.4 — Prerelease

## 🏗️ Fixes and the first phase of a refactoring

1. **1.2.4 holds a number of fixes and changes that have impacts in rare project layouts, breaking changes included.** See the [Changelog](Changelog.md) for the fixes, [Breaking Changes](BreakingChanges.md) for what a project may need to update, and [Known Issues](KnownIssues.md) for the problems that remain.
1. **1.2.4 contains the initial phase of a significant refactoring.** Its goal is a better internal architecture. The next minor release continues the work and addresses more functional gaps and bugs.

## 📣 Shout-outs and Special Thank-You’s

Thank you, basil-k-aji-dev, for your PR contribution.

---

# 1.2.2 — October 31, 2026

## ⚠️ Breaking changes in a patch release

1.2.2 is a patch release, yet [Breaking Changes](BreakingChanges.md) lists several entries for 1.2.2. Each entry is a bug fix that changes a behavior that a project might rely on and is, therefore, technically a breaking change. Despite this, we decided to maintain 1.2.2 as only a patch version for a few reasons:

1. **Core builds are unaffected.** A correctly configured project builds and tests as before. The first test build after upgrading rebuilds everything once via a full delta build because of changes to how ephemeral build directory output is organized.
1. **Plugin changes are limited to artifact paths.** Plugins that write per-test logs and reports, such as Valgrind, Sanitize, and Raw Output Log, write them to new paths because of build directory output fixes (see [1]). In a Ceedling build, every plugin is optional, and these changes do not impact test suites or release builds.
1. **The fixes resolve latent bugs.** Nobody reported these bugs and some persisted across several versions: complete diambiguation of same-named tests, `TEST_SOURCE_FILE()` checking, [Which Ceedling](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/which-ceedling/), CLI `--local` vendoring, `ceedling upgrade`, and `ceedling version`. With the fixes, these features now do what they were meant to do.
1. **Path configuration changes reach only unusual layouts.** A `-:` `:paths` entry now also removes the directories below the one it names. A build root that is the project directory or a directory above it is now refused, because `clobber` could delete the project’s own files. A `:paths` or `:files` entry within the build root now logs a warning, and no entry collects from the directories Ceedling creates there. See [Breaking Changes](BreakingChanges.md).

---

# 1.2.0 — October 21, 2026

## 👀 Highlights

1.2.0 restores delta builds, adds full handling of paths and same-named files, is faster than 1.1.0, and incorporates a large number of fixes and other improvements. See [Changelog](Changelog.md) for a full list of new features, bug fixes, and improvements.

The incomplete list of goodies:

* **Delta builds** are back. A build only regenerates, compiles, links, or reruns what changed files require. Delta builds are automatic and complement parallel builds for build time speedups.
* Full support for **relative paths and same-named files**. `#include` directives, `TEST_SOURCE_FILE()`, test task names (e.g. `ceedling test:foo/file` vs. `ceedling test:bar/file`), and [Partials][partials-directory-docs-1.2.0] can all distinguish files and modules of the same name by path.
* **Multiple file extensions per file type**, so `.c` and `.cc` sources, for instance, can be collected into one build.
* **Shuffled test order** through Unity’s randomized test case ordering. When test shuffling is enabled, delta builds always rerun test executables so each run is shuffled.
* `TEST_SOURCE_FILE()` can now **remove** a source file from a test executable, overriding Ceedling’s source file conventions where a project’s structure differs from the convention’s assumptions.
* Plugins:
   * The [Gcov plugin][gcov-plugin-1.2.0] adds raw `gcovr` arguments and `ReportGenerator` coverage thresholds.
   * The [Valgrind][valgrind-plugin-1.2.0] and [Cppcheck][cppcheck-plugin-1.2.0] plugins have expanded features including failing a build on analysis findings.
   * The new [Sanitize plugin][sanitize-plugin-1.2.0] builds and runs tests with ASan, UBSan, and LeakSanitizer, naming each finding where a test fails and writing text, JSON, and SARIF reports.
   * The [Bullseye code coverage plugin][bullseye-plugin-1.2.0] is re-enabled and modernized (disabled since 1.0.0), adding branch coverage detail, XML reports, and a coverage threshold.
* Performance improvements yield a 5–10% faster build even before delta builds speed up successive runs.
* `ceedling.yml` is accepted as an alternate default project filename alongside `project.yml`.
* `ceedling dumpconfig --stdout` writes the fully resolved project configuration to the console (useful for scripting and agentic tools).
* Some 40+ fixes and refinements for robustness across test preprocessing, Partials, mocking, backtraces, mixins, filepath handling, and plugin reports.

[partials-directory-docs-1.2.0]: https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/directives/#naming-a-module-by-directory
[bullseye-plugin-1.2.0]: https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/bullseye/
[sanitize-plugin-1.2.0]: https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/sanitize/
[gcov-plugin-1.2.0]: https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/gcov/
[valgrind-plugin-1.2.0]: https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/valgrind/
[cppcheck-plugin-1.2.0]: https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/cppcheck/

## 🔢 Ruby version support

Ceedling 1.2.0 is known to work well across all versions of Ruby 3.0 – 3.4 on Linux, Windows, and macOS. Ruby 2.x support was removed with 1.0.0.

Ceedling 1.2.0 also passes all internal tests for Ruby 3.5, but it has not yet been thoroughly exercised with Ruby 3.5 in the real world.

Ceedling 1.2.0 has had no Ruby 4.0 compatibility work, but users have reported success running Ceedling with Ruby 4.0.

## 📖 Configuration Cheatsheet for 1.2.0 Changes

The following is not a complete project configuration. But, for those already familiar with Ceedling, this cheatsheet illustrates some of the important changes in this latest release of Ceedling through the lens of a project configuration. To be clear, more has changed than what is referenced in this YAML blurb (see the Changelog).

```yaml
:extension:
  # Each file type now accepts a single extension or a list of extensions.
  # Ceedling collects files under any extension in a list.
  :source:
    - .c
    - .C
    - .cc
  :header: .h

:unity:
  # When TRUE, Unity's test runner shuffles the order of test cases within each test executable.
  # Useful for surfacing tests that depend on execution order or on state left by an earlier test.
  # Delta builds always rerun test executables when shuffling is enabled so each run is shuffled.
  :shuffle_tests: FALSE

:test_runner:
  # Seed for :shuffle_tests. The default of 0 seeds from the current time for a new order
  # on every run. A fixed, nonzero value repeats one shuffled order (e.g. for debugging).
  :rng_seed: 0

:plugins:
  :enabled:
    # (See config blurbs below)
    - gcov
    - bullseye
    - valgrind
    - sanitize
    - cppcheck
    - module_generator
    - dependencies
    - report_build_warnings_log
    - report_tests_log_factory

    # Enable only one console test report plugin
    - report_tests_ide_stdout
    # - report_tests_gtestlike_stdout

:gcov:
  # gcovr now also generates JaCoCo XML and LCOV reports (requires gcovr 7.0+).
  # ReportGenerator continues to generate lcov as well.
  :reports:
    - JaCoCo
    - lcov

  :gcovr:
    # Optional list of raw command line arguments passed to gcovr as-is (e.g. limiting
    # its search paths). These are passed even when :config_file is set.
    :custom_args: []

    # Optional JaCoCo and LCOV report settings
    :jacoco_pretty: FALSE
    :jacoco_artifact_filename: GcovCoverageJaCoCo.xml
    :lcov_comment: "Q-36 Space Modulator"
    :lcov_test_name: unit_tests
    :lcov_artifact_filename: GcovCoverage.lcov

  :report_generator:
    # Optional coverage thresholds (1–100) that break the build, mirroring the gcovr
    # :fail_under_* options already available.
    :fail_under_line: 80
    :fail_under_branch: 70
    :fail_under_method: 90
    :fail_under_full_method: 75

# The Bullseye code coverage plugin is enabled again (disabled since 1.0.0) and modernized.
:bullseye:
  # Coverage totals and per-source function coverage printed to the console after tests
  :summaries: TRUE

  # Untested sources are logged by default.
  # - :list (default) logs sources missing from coverage results.
  # - :ignore entirely omits any handling of untested sources.
  # - :compile compiles all untested sources for 0% coverage entries.
  :untested_sources: :list

  # Optional annotated listing of branches: :none (default), :uncovered, or :all
  :branch_detail: :none

  # Optional machine-readable coverage report: :none (default), :native, or :cobertura
  :xml_report: :none

  # Optional coverage thresholds that break the build. 0 (default) disables each check.
  :fail_under:
    :functions: 0
    :branches: 0

  # Path to a floating-license manager file. Not needed for node-locked licenses.
  :license_manager_file: ~

:valgrind:
  # When TRUE, writes a machine-readable XML report per test binary alongside the text log.
  # With XML enabled, memory errors that are reported by the plugin or optionally cause
  # a test build to break are counted from the XML rather than the text log (more reliable).
  :xml_report: FALSE

  # Valgrind suppression files, each passed as one --suppressions= argument ahead of
  # any entries in :arguments.
  :suppressions: []

# New plugin: builds and runs tests with sanitizers in sanitize: builds of their own.
# Its flags never reach another plugin's build, such as gcov: or valgrind:.
:sanitize:
  # Any of :address, :undefined, and :leak. ASan's runtime checks leaks too.
  :sanitizers:
    - :address
    - :undefined

  # Halt each test at its first finding (default), or keep running after each
  :recover: FALSE

  # Check for leaks at exit (Linux only; left off on macOS)
  :detect_leaks: TRUE

  # Also instrument ordinary test: builds
  :test_builds: FALSE

  # Fail the build on any finding
  :fail_build: TRUE

  # Any of :text, :json, and :sarif. None listed is the text report alone.
  :reports:
    - :sarif

  # Optional extra runtime options for each sanitizer
  :runtime_options:
    :asan:
      - strict_string_checks=1

:cppcheck:
  # When TRUE, findings matching :fail_build_severities fail the build.
  # Enabling this implies the XML report, since findings are counted from its output.
  :fail_build: FALSE

  # Finding severities that fail the build when :fail_build is enabled.
  # Valid values: error, warning, style, performance, portability, information.
  :fail_build_severities:
    - error

  # The default XML report schema version is now 2, which every Cppcheck release accepts.
  # Older Cppcheck releases reject version 3 and fail the build.
  :xml_report_version: 2

:module_generator:
  # :naming now takes effect (bug fix). Without it, generated file names keep the case
  # typed at the command line (it no longer defaults to :snake).
  # Options: :bumpy, :camel, :snake, or :caps.
  :naming: :snake

  # Wrap each generated test file in #if rather than the default #ifdef.
  # Options: :ifdef (default) or :if.
  :test_guard: :if

:dependencies:
  :deps:
    - :name: Packer
      :paths:
        :fetch: third_party/packer
        :build: third_party/packer/build

        # New optional folder where `dependencies:deploy` copies executables and
        # dynamic libraries. Defaults to beside the release executable.
        :deploy: tools/bin
      :fetch:
        :method: :git
        :source: https://github.com/example/firmware-packer.git
        :tag: v1.3.0
      :build:
        - make all BUILD=build
      :artifacts:
        # New list of programs a dependency builds as tools rather than libraries.
        # They are built for a release, never linked, and copied by `dependencies:deploy`.
        :executables:
          - packer

:report_build_warnings_log:
  # Now a base name. Each report adds its own extension (e.g. warnings.log, warnings.sarif).
  :filename: warnings

  # Any of :text, :sarif, and :json. No listing is the original text log alone (default).
  :reports:
    - :text
    - :sarif

  # Optional regular expressions replacing the default match of any line mentioning "warning"
  :patterns: []

  # Optional regular expressions dropping matched warnings, along with their context
  :excludes:
    - 'third_party/'

:report_tests_log_factory:
  :reports:
    - junit
  :junit:
    # Each JUnit <testcase> now carries classname, file, and line attributes.
    # When TRUE, the file attribute is written as path#line for tools that follow that form.
    :file_line_anchor: FALSE

:report_tests_ide_stdout:
  # Failed and ignored tests now print as GCC diagnostics by default, which IDEs read as problems.
  # - :gcc (default) works with any tool that reads GCC output.
  # - :legacy restores the lines printed before 1.2.0.
  # - :vscode, :eclipse, and :clion are shortcuts for the :gcc settings each IDE needs.
  :format: :gcc

  # Optional full paths in place of project-relative paths. Unset, each format's own
  # path form applies. :clion requires TRUE and automatically sets this value.
  :absolute_paths: FALSE

:report_tests_gtestlike_stdout:
  # Unity ignored tests are now reported as GoogleTest skipped tests.
  # Set FALSE to leave ignored tests out of the report.
  :ignored_as_skipped: TRUE

```

## 📣 Shout-outs and Special Thank-You’s

### Sponsors

  - [ThingamaByte, LLC](https://thingamabyte.com) - For continuing to nurture these projects and community with so much of their time.

### Major Code/Doc Contributors

These individuals contributed significant features, bugfixes, and improvements.

  - Michael Karlesky
  - Mark VanderVoord

### Also, thanks for your contributions!

James Raphael Tiovalen, Kamil Sroka

# 1.1.0 — July 16, 2026

## 👀 Highlights

1.1.0 adds several significant new features plus incorporates a number of bug fixes and other improvements. See [Changelog](Changelog.md) for a full list of new features, bug fixes, and improvements.

The incomplete list of goodies:

* A [Partial][partials-docs] allows a test to mix mocked and real functions from the same source module in a single test file and enables testing of `static` and `inline` functions without modifying source code.
* Ceedling is now complemented by a full, searchable [documentation site][ceedling-docs-site] available both online and as a local bundle exported from Ceedling’s command line.
* More and expanded [example projects][example-projects].
* New stock plugins for [Valgrind memory checking][valgrind-plugin] and [Cppcheck static analysis][cppcheck-plugin].
* The [GCov plugin][gcov-plugin]:
   * _Finally_ supports coverage reports for all sources.
   * Adds support for Modified Condition / Decision Coverage.
* Mixins improvements including an option for [inline YAML at the command line][mixins-inline-yaml].
* Test preprocessing has undergone significant improvements (again) and is both more robust and handles more testing needs.
* Ceedling’s test preprocessing is once again compatible with Unity’s parameterized test cases (support was temporarily removed with 1.0.0).
* Helpful logging at start up flagging automatic configuration changes or problematic combinations of settings.
* Integrates latest [Unity](https://github.com/ThrowTheSwitch/Unity) ([2.7.0](https://github.com/ThrowTheSwitch/Unity/blob/master/docs/UnityChangeLog.md)).
* Integrates latest [CMock](https://github.com/ThrowTheSwitch/CMock) ([2.7.0](https://github.com/ThrowTheSwitch/CMock/blob/master/docs/CMockChangeLog.md)).

[partials-docs]: https://docs.throwtheswitch.org/Ceedling/1.1.0/testing-guide/partials/
[example-projects]: https://docs.throwtheswitch.org/Ceedling/latest/getting-started/example-projects/
[ceedling-docs-site]: https://docs.throwtheswitch.org/Ceedling/
[valgrind-plugin]: https://docs.throwtheswitch.org/Ceedling/1.1.0/plugins/valgrind/
[cppcheck-plugin]: https://docs.throwtheswitch.org/Ceedling/1.1.0/plugins/cppcheck/
[gcov-plugin]: https://docs.throwtheswitch.org/Ceedling/1.1.0/plugins/gcov/
[mixins-inline-yaml]: https://docs.throwtheswitch.org/Ceedling/latest/configuration/mixins/?h=mixins#-mixin-command-line-flags

## 🔢 Ruby version support

Ceedling 1.1.0 is known to work well across all versions of Ruby 3.0 – 3.4 on Linux, Windows, and macOS. Ruby 2.x support was removed with 1.0.0.

Ceedling 1.1.0 also passes all internal tests for Ruby 3.5, but it has not yet been thoroughly exercised with Ruby 3.5 in the real world.

To avoid Ruby version and installation environment complications, consider using [the readymade MadScienceLab Docker images](https://docs.throwtheswitch.org/Ceedling/1.1.0/getting-started/installation/#madsciencelab-docker-images).

## 📖 Configuration Cheatsheet for 1.1.0 Changes

The following is not a complete project configuration. But, for those already familiar with Ceedling, this cheatsheet illustrates some of the important changes in this latest release of Ceedling through the lens of a project configuration. To be clear, more has changed than what is referenced in this YAML blurb (see the Changelog).

```yaml
:project:
  # Optional field that when set with a non-blank string adds a banner with project name
  # to build logging and to plugin report fields that make use of it.
  :name: "Q-36 Space Modulator"

  # When TRUE enables a significant new set of testing abilities (see Partials documentation).
  # Because this feature depends on test preprocessing and uses mocking, it automatically
  # enables those settings, overriding any user settings disabling them.
  :use_partials: FALSE

:test_build:
  # This configuration option is primarily to enable internal prepocessing fallback handling
  # measures when certain toolchain preprocessing features are unavailable.
  # This option is unlikely to be needed in real-world use but in rare edge cases it could 
  # ovverride a false positive when toolchain preprocessing features are probed.
  :preprocess_force_fallback: FALSE

:plugins:
  :enabled:
    # (See config blurb below)
    - gcov

    # New Valgrind plugin to run test suites with memory checking and reporting
    - valgrind
    
    # New Cppcheck static analysis reporting plugin
    - cppcheck

:gcov:
  # The Gcov plugin now supports Modified Condition / Decision Coverage reporting.
  # These abilities require GCC 14+ and optionally GCovr 8.6+.
  :mcdc: FALSE

  # The Gcov plugin now offers options for processing coverage for all sources in the project.
  # Untested sources can be optionally compiled with coverage for 0% coverage entries in the final report.
  # - :list (default) logs all untested sources that are not in a coverage report.
  # - :ignore entirely omits any handling of untested sources.
  # - :compile attempts to compile all untested sources for coverage tracking.
  #   Note: Compilation may require additional defines, flags, and stand-in headers/symbols.
  :untested_sources: :list

```

## 📣 Shout-outs and Special Thank-You’s

### Sponsors

- [ThingamaByte, LLC](https://thingamabyte.com) — For continuing to nurture these projects and community with so much of their time.
- [Infineon Technologies AG](https://www.infineon.com/) — For sponsoring the long-awaited [Partials][partials-docs] features.

### Major Code/Doc Contributors

These individuals contributed significant features, bugfixes, and improvements.

- Michael Karlesky
- Mark VanderVoord
- Roland Stahn
- Alejandro Rosso
- Ross Smyth
- burakutkuc
- ml-physec
- Cory Todd
- Gavin Dunlap
- Dariqq
- James Browning
- David Beitey
- savashn
- bal-stan
- aditya
- Marquez, Humberto

### Also, thanks for your contributions!

Artem Sharipov, Christer Fletcher, Costas Akrivoulis, Crt Mori, Dominik Loidolt, Ivan Kravets, Jacques Boivin, 
James Raphael Tiovalen, Joshua Stone, Kiran Phalak, Lucas Saavedra Vaz, Matt Sullivan, Matthew Biddlestone, 
Michael Dwan, Peter Backeman, Roland Marchand, pikammmmm, yahyayozo

---

# 1.0.1 - January 30, 2025

This is a collection of bugfixes found after the 1.0.0 release. If you are upgrading from a pre-1.0 release of Ceedling, we highly recommend reading the `1.0.0` release notes as well!

See [Changelog](Changelog.md) for a full list of bug fixes and improvements.

The most significant issues addressed with this release are problems with preprocessor handling, particularly when discovering which header files are required for each test. If you were running into similar problems with `1.0.0`, we highly recommend this upgrade.

---

# 1.0.0 — January 01, 2025

**This Ceedling release is probably the most significant since the project was first [posted to SourceForge in 2009][sourceforge].**

Ceedling now runs in Ruby 3. Builds can now run much faster than previous versions because of parallelized tasks. In test suites, header file search paths, code defines, and tool run flags are now customizable per test executable. Ceedling now also offers integrated debugging options to find the cause of crashing tests.

* See all the [Highlights](#-highlights) below for an overview of everything in this big release.
* See the [Changelog](Changelog.md) for a detailed list of new features, fixes, and changes in this release.
* We’ve included below a [project configuration cheatsheet](#-configuration-cheatsheet-for-100-changes) for those already familiar with Ceedling that want to understand the various configuration changes.

## 🏴‍☠️ Avast, Breaking Changes, Ye Scallywags!

**_Ahoy!_** There be plenty o’ **[breaking changes](BreakingChanges.md)** ahead too, mateys! Arrr…

## 📣 Shout-outs and Special Thank-You’s

A **HUGE** Thanks to the ThrowTheSwitch.org community, for continuing to use, critique, and contribute to these tools. We're making the C world a better place and we appreciate all of you!

We'd like to make some quick shout-outs to some especially helpful contributions. THANK YOU!

  -- Mark VanderVoord & Machael Karlesky, ThrowTheSwitch.org Project Maintainers

### Sponsors of Ceedling 1.0.0

 - [ThingamaByte, LLC](https://thingamabyte.com) - For continuing to nurture these projects and community with so much of their time.
 - [Kamstrup, A/S](https://kamstrup.com) - For sponsoring and testing Ceedling’s new parallel build/test support
 - [Fraunhofer Institute for Integrated Systems and Device Technology IISB](https://iisb.fraunhofer.de) - For also sponsoring and testing Ceedling’s new parallel build/test support
 - [Peter Membrey](https://github.com/pmembrey) - For sponsoring, helping to plan, and validating Ceedling’s new dependencies plugin

### Major Code/Doc Contributors 

These individuals contributed significant features, bugfixes, and improvements. This list was generated by git, so if you feel you should be here, you're probably right. Please let us know and we're very sorry to have missed you!

 - Dom Postorivo
 - Cezary Gapinski
 - Aaron Schlicht
 - Tim Bates
 - Patrick Junger
 - Austin Glaser
 - Łukasz Żegliński
 - Anthony Male
 - Peter Membrey
 - Laurens Miers
 - Alejandro Rosso
 - Tony Webb
 - Greg Williams
 - John Van Enk
 - Job Vranish

### Major Forum Contributors

These individuals have been a huge help in answering questions and guiding newcomers on our forums. Thanks for making this a welcoming community!

 - @Letme
 - @dpostorivo
 - @swaldhoer
 - @CezaryGapinski
 - @aschlicht

### Also, thanks for your contributions!

Hiroaki Yamazoe, Lucas Becker, Rafael Campos Las Heras, Scott Vokes, Zane D. Purvis, Данила Вальковец, Aaron Schlicht,
Carl-Oskar Larsson, Javier Tiá, Jesper L. Nielsen, MrRedKite, Nik Krause, Rasmus Melchior Jacobsen, serjche, 
Andrei Korigodskii, Eder Clayton, Felipe Balbi, Hannes Bachl, Mike D. Lowis, Peter Horn, Rasmus Uth Pedersen, 
Simon Grossenbacher, AlexandreMarkus, André Draszik, Aurelien CHAPPUIS, Austin Yates, Ben Wainwright, 
Christopher Cichiwskyj, Crt Mori, Horacio Mijail Antón Quiles, John Hutchinson, Joseph Gaudet, Julien Peyregne, KGons,
Kalle Møller, Peter Kempter, Luca Cavalli, Maksim Chichikalov, Marcelo Jo, Matt Chernosky, Niall Cooling, 
Olivier C. Larocque, Patrick Little, Richard Eklycke, Serjche, Spencer Russell, Stavros Vagionitis, Steven Huang,
Toby Mole, Tom Hotston, Yuanqing Liu, afacotti, ccarrizosa, diachini, Steven Willard

## 📖 Configuration Cheatsheet for 1.0.0 Changes

The following is not a complete project configuration. But, for those already familiar with Ceedling, this cheatsheet illustrates some of the important changes in this latest release of Ceedling through the lens of a project configuration.

To be clear, more has changed than what is referenced in this YAML blurb. Most notably:

* Ceedling’s command line is more robust and conforms to common CLI conventions.
* Various plugins have grown in functionality and changed in name and configuration convention.
* Build directive macros are available that provide build customization abilities through their use in your test files.

```yaml
# Mixins are an all new feature that allow you to easily merge alternate project configurations.
# Mixins replace a variety of other features, namely the :import project file section and option: command line task.
# A frequent need is a base project configuration complemented by variants of projects for different flavors of the same codebase. Mixins provide the features to support these kinds of needs.
# Mixins have few limitations as compared to the features Mixins replace.
# Mixins can be merged from within your project configuration file (shown here), from paths in environment variables, and from command line --mixin path switches.
# ---------------------------
:mixins:
  :enabled:             # :enabled list supports names and filepaths
    - enabled           # Look for enabled.yml in load paths and merge if found
    - my/mixin/cfg.yml  # A full path to a configuration file to merge
  :load_paths:          # Load paths to search for mixins specified by name only in :enabled
    - support/mixins

# Importing project configuration files with :import is superseded by the more capable Mixins (above).
# ---------------------------
# :import:
#  - path/to/config.yml

:project:
  # Ceedling is now multi-threaded for speedy builds.
  # The default is a single thread (setting of 1). :auto tells Ceedling to query your system and make an educated guess on a number of threads to use.
  # Threading is broken into two categories to provide for controlling threading where build tooling and test executable tooling have different restrictions.
  # ---------------------------
  :compile_threads: :auto
  :test_threads: :auto

  # Ceedling's preprocessing abilities have been totally revamped to fix bugs, eliminate complexity, and improve results.
  # Preprocessing can now be selectively applied to test files and to mockable headers using options :none, :mocks, :tests, or :all.
  # ---------------------------
  :use_test_preprocessor: :all

  # The following configuration options have been deprecated.
  # These are no longer available as the underlying functionality has been reimplemented with no need to configure it.
  # If these settings remain in your configuration file, they are harmless but do zilch for you.
  # ---------------------------
  # :use_deep_dependencies
  # :generate_deep_dependencies
  # :auto_link_deep_dependencies

  # Backtrace is an all new feature in Ceedling.
  # When enabled (default is :simple), backtrace figures out which test case in a crashed test executable is exercising the bug causing you grief.
  # If the :gdb option is enabled (and the GNU debugger is installed), Ceedling will provide you the trace to the line of code causing a test case to crash.
  # ---------------------------
  :use_backtrace: :simple

# Complemeneting its existing abilities to build assembly code as part of a release artifact, Ceedling can now also incorporate assembly code into test builds.
# See CeedlingPacket for full details on how to make use of this feature after enabling it.
# In short, your assembly code will need to be findable in your project paths, and you will need to use the new test directive macro TEST_SOURCE_FILE() inside your test files to tell Ceedling which assembly file to include in the respective test executable build.
:test_build:
  :use_assembly: TRUE

# Ceedling executables are now built as self-contained mini-projects.
# You can now define symbols for a release build and each test executable build.
# Symbols defined for a test executable are applied during compilation for each component of the executable.
# The :defines section supports several syntaxes. 
#  - Sophisticated matchers are available for test executable builds (shown here).
#  - Simple lists to apply flags to all files in a build step are supported for release builds (only option) and test builds. 
# See Ceedling Packet for details.
# ---------------------------
:defines:
  :test:
    :*:                 #  Wildcard: Add '-DA' for compilation of all files for all tests
      - A               
    :Model:             # Substring: Add '-DCHOO' for compilation of all files of any test with 'Model' in its name
      - CHOO            
    :/M(ain|odel)/:     #     Regex: Add '-DBLESS_YOU' for all files of any test with 'Main' or 'Model' in its name
      - BLESS_YOU       
    :Comms*Model:       #  Wildcard: Add '-DTHANKS' for all files of any test that have zero or more characters
      - THANKS          #            between 'Comms' and 'Model'

  :release:
    - FEATURE_X=ON      # Add these two symbols to compilation of all release C files (:test supports this syntax too)
    - PRODUCT_CONFIG_C

# Ceedling executables are now built as self-contained mini-projects.
# Flags can be specified for each build step and for each component of a build step.
# The :flags section supports several syntaxes. 
#  - Sophisticated matchers are available for test executable builds (shown here).
#  - Simple lists to apply flags to all files in a build step are supported for release builds (only option) and test builds. 
# See Ceedling Packet for details.
# ---------------------------
:flags:
  :test:
    :compile:
      :*:               #  Wildcard: Add '-foo' for all files for all tests
        - -foo          
      :Model:           # Substring: Add '-Wall' for all files of any test with 'Model' in its name
        - -Wall 
      :/M(ain|odel)/:   #     Regex: Add 🏴‍☠️ flag for all files of any test with 'Main' or 'Model' in its name
        - -🏴‍☠️ 
      :Comms*Model: 
        - --freak       #  Wildcard: Add your `--freak` flag for all files of any test name with zero or more
                        #            characters between 'Comms' and 'Model'
  :release: 
    :compile: 
      - -std=c99        # Add `-std=c99` to compilation of all release build C files (:test supports this syntax too)

# Ceedling’s Unity configuration now properly supports test executable builds for Unity's parameterized test cases.
# Previously a handful of settings were required throughout a project configuration to successfully use these abilities.
# ---------------------------
:unity:
  :use_param_tests: TRUE

```

## 👀 Highlights

### Big Deal Highlights 🏅

#### Ruby3

Ceedling now runs in Ruby3. This latest version of Ceedling is _not_ backwards compatible with earlier versions of Ruby.

#### Way faster execution with parallel build steps

Previously, Ceedling builds were depth-first and limited to a single line of execution. This limitation was an artifact of how Ceedling was architected and relying on general purpose Rake for the build pipeline. Rake does, in fact, support multi-threaded builds, but, Ceedling was unable to take advantage of this. As such, builds were limited to a single line of execution no matter how many CPU resources were available.

Ceedling 1.0.0 introduces a new build pipeline that batches build steps breadth-first. This means all test preprocessor steps, all compilation steps, all linking steps, etc. can benefit from concurrent and parallel execution. This speedup applies to both test suite and release builds.

#### Per-test-executable configurations

In previous versions of Ceedling each test executable was built with essentially the same global configuration. In the case of `#define`s and tool command line flags, individual files could be handled differently, but configuring Ceedling for doing so for all the files in any one test executable was tedious and error prone.

Now Ceedling builds each test executable as a mini project where header file search paths, compilation `#define` symbols, and tool flags can be specified per test executable. That is, each file that ultimately comprises a test executable is handled with the same configuration as the other files that make up that test executable.

Now you can have tests with quite different configurations and behaviors. Two tests need different mocks of the same header file? No problem. You want to test the same source file two different ways? We got you.

The following new features (discussed in later sections) contribute to this new ability:

- `TEST_INCLUDE_PATH(...)`. This build directive macro can be used within a test file to tell Ceedling which header search paths should be used during compilation. These paths are only used for compiling the files that comprise that test executable.
- `:defines` handling. `#define`s are now specified for the compilation of all modules comprising a test executable. Matching is only against test file names but now includes wildcard and regular expression options.
- `:flags` handling. Flags (e.g. `-std=c99`) are now specified for the build steps — preprocessing, compilation, and linking — of all modules comprising a test executable. Matching is only against test file names and now includes more sensible and robust wildcard and regular expression options.

#### Mixins for configuration variations

Ever wanted to smoosh in some extra configuration selectively? Let’s say you have different build scenarios and you'd like to run different variations of your project for them. Maybe you have core configuration that is common to all those scenarios. Previous versions of Ceedling included a handful of features that partially met these sorts of needs.

All such features have been superseded by _Mixins_. Mixins are simply additional YAML that gets merged into you base project configuration. However, Mixins provide several key improvements over previous features:

1. Mixins can be as little or as much configuration as you want. You could push all your configuration into mixins with a base project file including nothing but a `:mixins` section.
2. Mixins can be specified in your project configuration, via environment variables, and from the command line. A clear order of precedence controls the order of merging. Any conflicts or duplicates are automatically resolved.
3. Logging makes clear what proejct file and mixins are loaded and merged at startup.
4. Like built-in plugins, Ceedling will soon come with built-in mixins available for common build scenarios.

#### A proper command line

Until this release, Ceedling depended on Rake for most of its command line handling. Rake’s task conventions provide poor command line handling abilities. The core problems with Rake command line handling include:

1. Only brief, limited help statements.
2. No optional flags to modify a task — verbosity, logging, etc. were their own tasks.
3. Complex/limited parameterization (e.g. `verbosity[3]` instead of `--verbosity normal`).
4. Tasks are order-dependent. So, for example, `test:all verbosity[5]` changes verbosity after the tests are run.

Ceedling now offers a full command line interface with rich help, useful order-independent option flags, and more.

The existing `new`, `upgrade`, `example`, and `exampples` commands remain but have been improved. For those commands that support it, you may now specify the project file to load (see new, related mixins feature discussed elsewhere), log file to write to, exit code handling behavior, and more from the command line.

Try `ceedling help` and then `ceedling help <command>` to get started.

**_Important Notes on the New Command Line:_**

* The new and improved features for running build tasks — loading a project file, merging mixins, verbosity handling, etc. — are documented within the application command `build` keyword. A build command line such as the following is now possible: `ceedling test:all --verbosity obnoxious --logfile my/path/build.log`. Run `ceedling help build` to learn more and definitely see the next bullet point as well.
* The `build` keyword is assumed by Ceedling. That is, it’s optional. `ceedling test:all` is the same as `ceedling build test:all`. The `build` keyword handling tells the Ceedling application to execute the named build task dynamically generated from your project configuration. 
* In the transition to remove Rake from Ceedling, two categories of command line interactions now exist. Note this distinction in the `help` headings.
   1. **Application Commands** — `help`, `build`, `new`, `upgrade`, `environment`, `examples`, `example`, `dumpconfig`, and `version`. These have full help via `ceedling help <command>` and a variety of useful command line switches that conform to typical command line conventions.
   2. **Build & Plugin Tasks** — Operations dynamically generated from your project configuration. These have only summary help (listed in `ceedling help`) and work just as they previously did. Common command line tasks including `ceedling test:all` and `ceedling release` are in this category.

### Medium Deal Highlights 🥈

#### `TEST_SOURCE_FILE(...)`

In previous versions of Ceedling, a new, undocumented build directive feature was introduced. Adding a call to the macro `TEST_FILE(...)` with a C file’s name added that C file to the compilation and linking list for a test executable.

This approach was helpful when relying on a Ceedling convention was problematic. Specifically, `#include`ing a header file would cause any correspondingly named source file to be added to the build list for a test executable. This convention could cause problems if, for example, the header file defined symbols that complicated test compilation or behavior. Similarly, if a source file did not have a corresponding header file of the same name, sometimes the only option was to `#include` it directly; this was ugly and problematic in its own way.

The previously undocumented build directive macro `TEST_FILE(...)` has been renamed to `TEST_SOURCE_FILE(...)` and is now [documented](CeedlingPacket.md).

#### Preprocessing improvements

Ceedling has been around for a number of years and has had the benefit of many contributors over that time. Preprocessing (e.g. expanding macros in test files and header files to be mocked) is quite tricky to get right but is essential for big, complicated test suites. Over Ceedling’s long life various patches and incremental improvements have evolved in such a way that preprocessing had become quite complicated and often did the wrong thing. Much of this has been fixed and improved in this release. Considerable memory and performance improvements have been made as well.

#### Test Suite Crash Handling

Previously, if a test executable ran into a segmentation fault (usually caused by memory issues in the code), the entire test executable would report nothing but a simple error. This behavior has been expanded to handle any crash condition and further improved.

By default, a crashed test executable is automatically rerun for each test case individually to narrow down which test case(s) caused the problem. If `gdb` is properly installed and configured the specific line that caused the crash can be reported.

The `:simple` and `:gdb` options for this feature fully and correctly report each test case’s status for a crashed test executable. Crashed test cases are counted as failures. The `:none` option does not run each test case individually. Instead, in the case of crashed test executable, it marks each test case as a failure reporting that the entire test executable crashed.

See _[CeedlingPacket](CeedlingPacket.md))_ for the new `:project` ↳ `:use_backtrace` feature to control how much detail is extracted from a crashed test executable to help you find the cause.

#### Test builds can now incorporate assembly code

See the documentation for `:test_build` ↳ `:use_assembly` to understand how to incorporate assembly code into a given test executable’s build. This complementes Ceedling’s existing ability to incorporate assembly code in a release artifact build.

#### Configuration defaults and configuration set up order

Ceedling’s previous handling of defaults and configuration processing order certainly worked, but it was not as proper as it could be. To oversimplify, default values were applied in an ordering that caused complications for advanced plugins and advanced users. This has been rectified. Default settings are now processed after all user configurations and plugins.

#### Documentation

The Ceedling user guide, _[CeedlingPacket](CeedlingPacket.md)_, has been significantly revised and expanded. We will expand it further in future releases and eventually break it up into multiple documents or migrate it to a full documentation management system.

Many of the plugins have received documentation updates as well.

There’s more to be done, but Ceedling’s documentation is more complete and accurate than it’s ever been.

### Small Deal Highlights 🥉

- Effort has been invested across the project to improve error messages, exception handling, and exit code processing. Noisy backtraces have been relegated to the verbosity level of DEBUG as <insert higher power> intended.
- Logical ambiguity and functional bugs within `:paths` and `:files` configuration handling have been resolved along with updated documentation.
- A variety of small improvements and fixes have been made throughout the plugin system and to many plugins.
- The historically unwieldy `verbosity` command line task now comes in two flavors. The original recipe numeric parameterized version (e.g. `[4]`) exist as is. The new extra crispy recipe includes — funny enough — verbose task names `verbosity:silent`, `verbosity:errors`, `verbosity:complain`, `verbosity:normal`, `verbosity:obnoxious`, `verbosity:debug`. 
- This release marks the beginning of the end for Rake as a backbone of Ceedling. Over many years it has become clear that Rake’s design assumptions hamper building the sorts of features Ceedling’s users want, Rake’s command line structure creates a messy user experience for a full application built around it, and Rake’s quirks cause maintenance challenges. Particularly for test suites, much of Ceedling’s (invisible) dependence on Rake has been removed in this release. Much more remains to be done, including replicating some of the abilities Rake offers.
- This is the first ever release of Ceedling with proper release notes. Hello, there! Release notes will be a regular part of future Ceedling updates. If you haven't noticed already, this edition of the notes are detailed and quite lengthy. This is entirely due to how extensive the changes are in the 1.0.0 release. Future releases will have far shorter notes.
- Optional Unicode and emoji decorators have been added for your output stream enjoyment. See the documentation for logging decorators in _[CeedlingPacket](CeedlingPacket.md)_.

## 🚨 Important Changes in Behavior to Be Aware Of

- **Test suite build order 🔢.** Ceedling no longer builds each test executable one at a time. From the tasks you provide at the command line, Ceedling now collects up and batches all preprocessing steps, all mock generation, all test runner generation, all compilation, etc. Previously you would see each of these done for a single test executable and then repeated for the next executable and so on. Now, each build step happens to completion for all specified tests before moving on to the next build step. 
- **Logging output order 🔢.** When multi-threaded builds are enabled, logging output may not be what you expect. Progress statements may be all batched together or interleaved in ways that are misleading. The steps are happening in the correct order. How you are informed of them may be somewhat out of order.
- **Files generated multiple times 🔀.** Now that each test is essentially a self-contained mini-project, some output may be generated multiple times. For instance, if the same mock is required by multiple tests, it will be generated multiple times. The same holds for compilation of source files into object files. A coming version of Ceedling will concentrate on optimizations to reuse any output that is truly identical across tests.
- **Test suite plugin runs 🏃🏻.** Because build steps are run to completion across all the tests you specify at the command line (e.g. all the mocks for your tests are generated at one time) you may need to adjust how you depend on build steps.

Together, these changes may cause you to think that Ceedling is running steps out of order or duplicating work. While bugs are always possible, more than likely, the output you see and the build ordering is expected.

## 📚 Background Knowledge

### Parallel execution of build steps

You may have heard that Ruby is actually only single-threaded or may know of its Global Interpreter Lock (GIL) that prevents parallel execution. To oversimplify a complicated subject, the Ruby implementations most commonly used to run Ceedling afford concurrency and true parallelism speedups but only in certain circumstances. It so happens that these circumstances are precisely the workload that Ceedling manages.

“Mainstream” Ruby implementations — not JRuby, for example — offer the following that Ceedling takes advantage of:

#### Native thread context switching on I/O operations

Since version 1.9, Ruby supports native threads and not only green threads. However, native threads are limited by the GIL to executing one at a time regardless of the number of cores in your processor. But, the GIL is “relaxed” for I/O operations.

When a native thread blocks for I/O, Ruby allows the OS scheduler to context switch to a thread ready to execute. This is the original benefit of threads when they were first developed back when CPUs contained a single core and multi-processor systems were rare and special. Ceedling does a fair amount of file and standard stream I/O in its pure Ruby code. Thus, when multiple threads are enabled in the proejct configuration file, execution can speed up for these operations.

#### Process spawning

Ruby’s process spawning abilities have always mapped directly to OS capabilities. When a processor has multiple cores available, the OS tends to spread multiple child processes across those cores in true parallel execution.

Much of Ceedling’s workload is executing a tool — such as a compiler — in a child process. With multiple threads enabled, each thread can spawn a child process for a build tool used by a build step. These child processes can be spread across multiple cores in true parallel execution.


[sourceforge]: https://sourceforge.net/projects/ceedling/ "Ceedling’s public debut"