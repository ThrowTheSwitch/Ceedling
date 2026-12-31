# Command Line Reference

See [_Getting started: The command line_](../getting-started/command-line.md)
for:

- A conceptual overview of how application commands and build & plugin 
  tasks work together.
- Quick-start command line examples.
- In-depth details for each of the reference entries below (each heading
  links back to richer documentation).

!!! note "Documentation convention"
    The `*` used in this reference is a stand-in for:

    * One of several available options
    * A matching string (e.g. test filename)
    * A regex

## Application commands

!!! tip "Detailed command line help at the, well, command line"
    Ceedling provides robust help for application commands.
    Execute `ceedling help` for a summary view of all application commands.
    Execute `ceedling help <command>` for detailed help.

    Because the built-in command line help is thorough, the following 
    reference includes brief entries.

---

### [`ceedling [no arguments]`](../getting-started/command-line.md#ceedling-no-arguments)

Runs the default build tasks. Unless set in the project file, Ceedling 
uses a default task of `test:all`. To override this behavior, set your 
own default tasks in the project file (see later section). 

---

### [`ceedling <tasks...>`](../getting-started/command-line.md#ceedling-tasks)

Runs the named build tasks (i.e. `ceedling test:all`). Various option flags
exist to control project configuration loading, verbosity levels, 
logging, test task filters, etc.

See [next section](#build-plugin-tasks) to understand the build & plugin 
tasks this application command is able to execute. Run `ceedling help build` 
to understand all the command line flags that work with build & plugin tasks.

---

### [`ceedling build <tasks...>`](../getting-started/command-line.md#ceedling-build-tasks)

`ceedling build` is a verbose alias for the preceding. `build` is optional 
(i.e. `ceedling test:all` is equivalent to `ceedling build test:all`).

---

### [`ceedling check`](../getting-started/command-line.md#ceedling-check)

Process project configuration for validity and to check for any warnings
or automated overrides. No builds occur. Various option flags exist to 
control project configuration loading and configuration manipulation.

---

### [`ceedling dumpconfig`](../getting-started/command-line.md#ceedling-dumpconfig-filepath-sections)

Process project configuration and write final result to a YAML file. 
Various option flags exist to control project configuration loading,
configuration manipulation, and configuration sub-section extraction.

---

### [`ceedling environment`](../getting-started/command-line.md#ceedling-environment)

Lists project related environment variables:

* All environment variable names and string values added to your 
  environment from within Ceedling and through the `environment`
  section of your configuration. This is especially helpful in 
  verifying the evaluation of any string replacement expressions in
  your `environment` config entries.
* All existing Ceedling-related environment variables set before you
  ran Ceedling from the command line.

---

### [`ceedling example`](../getting-started/command-line.md#ceedling-example-name-dest)

Extracts an example project from within Ceedling to your local 
filesystem. The available examples are listed with 
`ceedling examples`. Various option flags control whether the example
contains vendored Ceedling and/or a documentation bundle.

---

### [`ceedling examples`](../getting-started/command-line.md#ceedling-examples)

Lists the available examples within Ceedling. To extract an example,
use `ceedling example`.

---

### [`ceedling help`](../getting-started/command-line.md#ceedling-help-command)

  Displays summary help for all application commands and detailed help 
  for each command. `ceedling help` also loads your project 
  configuration (if available) and lists all build tasks from it. 
  Various option flags control what project configuration is loaded.

---

### [`ceedling new`](../getting-started/command-line.md#ceedling-new-dest)

  Creates a new project structure. Various option flags control whether 
  the new project contains vendored Ceedling, a documentation bundle,
  and/or a starter project configuration file.

---

### [`ceedling upgrade`](../getting-started/command-line.md#ceedling-upgrade-path)

  Upgrade vendored installation of Ceedling for an existing project, from
  the version of Ceedling you run, along with any documentation `--docs` 
  exported.

---

### [`ceedling version`](../getting-started/command-line.md#ceedling-version)

Displays version information for Ceedling and its components. Version 
output for Ceedling includes the Git Commit short SHA in Ceedling’s 
build identifier and Ceedling’s path of origin.

```
🌱 Welcome to Ceedling!

  Ceedling => #.#.#-<Short SHA>
  ----------------------
  <Ceedling install path>

  Build Frameworks
  ----------------------
       CMock => #.#.#
       Unity => #.#.#
  CException => #.#.#

  Licenses
  ----------------------
  Ceedling => MIT License

  The SBOM for this release is the definitive license record.
```

The license section appears only for a released Ceedling.

!!! note
    For a project configuration that selects another Ceedling installation
    different from the installation that launched Ceedling, `version` reports 
    the launcher and the selected application versions separately.

If the short SHA information is unavailable such as in local 
development, the SHA is omitted. The source for this string is 
generated and captured in the Ruby Gem at the time of Ceedling’s 
automated build in CI.

## Build & plugin tasks

Build task are loaded from your project configuration. Unlike 
application commands that are fixed, build tasks vary depending on your
project configuration and the files within your project structure.

Ultimately, build & plugin tasks are executed by the
[`build` application command](#ceedling-build-tasks)
(but the `build` keyword can be omitted — see above).

!!! warning "Quotes in shell command line parsing"
    Quotes may be necessary around any tasks using bracket notation or that
    can make use of wildcards or regexes. Your shell will likely need quotes
    to distinguish the parameter’s characters from shell command line
    operators.

---

### [`ceedling paths:*`](../getting-started/command-line.md#ceedling-paths)

* `ceedling paths:header`
* `ceedling paths:source`
* `ceedling paths:support`
* `ceedling paths:test`

List all paths collected from `paths` entries in your YAML config
file where `*` is the name of any section contained in `paths`. This
task is helpful in verifying the expansion of path wildcards / globs
specified in the `paths` section of your config file.

---

### [`ceedling files:*`](../getting-started/command-line.md#ceedling-files)

* `ceedling files:header`
* `ceedling files:source`
* `ceedling files:support`
* `ceedling files:test`
* `ceedling files:assembly`

List all files and file counts collected from the relevant search
paths specified by the `paths` entries of your YAML config file.

The `files:assembly` task will only be available if assembly support 
is enabled in the [`:release_build`](../configuration/reference/release-build.md) 
or [`:test_build`](../configuration/reference/test-build.md)
sections of your configuration file.

---

### [`ceedling test:all`](../getting-started/command-line.md#ceedling-testall)

Run all unit tests.

---

### [`ceedling test:build_only`](../getting-started/command-line.md#ceedling-testbuild_only)

Build the entire test suite but do not execute it. This is a simple 
validation of code and configuration via your toolchain.

---

### [`ceedling test:*`](../getting-started/command-line.md#ceedling-test)

Execute the named test file or the named source file that has an
accompanying test. Examples: `ceedling test:foo`, `ceedling test:foo.c`
or `ceedling test:test_foo.c`

!!! tip
    See the full documentation linked in this reference section title for
    details on how to reference test files having the same filename within
    different paths.

#### [`ceedling test:* --test-case=<test_case_name>`](../getting-started/command-line.md#ceedling-test-test-casetest_case_name)
Execute individual test cases which match `test_case_name`.

For instance, if you have a test file _test_gpio.c_ containing the following 
test cases (test cases are simply `void test_name(void)`).

- `test_gpio_start`
- `test_gpio_configure_proper`
- `test_gpio_configure_fail_pin_not_allowed`

… and you want to run only _configure_ tests, you can call:

`ceedling test:gpio --test-case=configure`

!!! note
    Test case matching is on sub-strings. `--test_case=configure` matches on
    the test cases including the word _configure_, naturally. 
    `--test-case=gpio` would match all three test cases.

#### [`ceedling test:* --exclude_test_case=<test_case_name>`](../getting-started/command-line.md#ceedling-test-exclude_test_casetest_case_name)
Execute test cases which do not match `test_case_name`.

For instance, if you have file test_gpio.c with defined 3 tests:

- `test_gpio_start`
- `test_gpio_configure_proper`
- `test_gpio_configure_fail_pin_not_allowed`

… and you want to run only start tests, you can call:

`ceedling test:gpio --exclude_test_case=configure`

!!! note
    Exclude matching follows the same sub-string logic as discussed in the
    preceding section.

!!! note "Test case filters enable test runner command line arguments"
    Both filters select test cases through command line arguments to the test
    executable. Ceedling enables [`:test_runner` ↳ `:cmdline_args`][cmdline-args]
    for a build using either filter.

[cmdline-args]: ../configuration/reference/test-runner.md#test_runner-cmdline_args

---

### [`ceedling test:pattern[*]`](../getting-started/command-line.md#ceedling-testpattern)

Execute any tests whose name and/or path match the regular expression
pattern (case sensitive). Example: `ceedling "test:pattern[(I|i)nit]"` 
will execute all tests named for initialization testing.

---

### [`ceedling test:path[*]`](../getting-started/command-line.md#ceedling-testpath)

Execute any tests whose path contains the given string (case
sensitive). Example: `ceedling test:path[foo/bar]` will execute all tests
whose path contains foo/bar.

Both directory separator characters `/` and `\` are valid.

---

### [`ceedling gen:mocks:all`](../getting-started/command-line.md#ceedling-genmocksall)

Generate the mock files in the project build directory for all tests. The
test build pipeline terminates after the mock generation stage.

---

### [`ceedling gen:mocks:*`](../getting-started/command-line.md#ceedling-genmocks)

Generate the mock files in the project build directory for only the given 
test or the named source file that has an accompanying test. The test 
build pipeline terminates after the mock generation stage.
Examples: `ceedling gen:mocks:foo`, `ceedling gen:mocks:foo.c` or 
`ceedling gen:mocks:test_foo.c`

---

### [`ceedling gen:test_runner:all`](../getting-started/command-line.md#ceedling-gentest_runnerall)

Generate up through test runners in the project build directory for all 
tests. The test build pipeline terminates after the test runner generation 
stage.

---

### [`ceedling gen:test_runner:*`](../getting-started/command-line.md#ceedling-gentest_runner)

Generate the test runner files in the project build directory for only 
the given test or the named source file that has an accompanying test. 
The test build pipeline terminates after the test runner generation stage.
Examples: `ceedling gen:test_runner:foo`, `ceedling gen:test_runner:foo.c`
or `ceedling gen:test_runner:test_foo.c`

---

### [`ceedling release`](../getting-started/command-line.md#ceedling-release)

Build all source into a release artifact (if the release build option
is configured).

---

### [`ceedling release:compile:*`](../getting-started/command-line.md#ceedling-releasecompile)

Sometimes you just need to compile a single file dagnabit.

Example: `ceedling release:compile:foo.c`

---

### [`ceedling release:assemble:*`](../getting-started/command-line.md#ceedling-releaseassemble)

Sometimes you just need to assemble a single file doggonit. Example:
`ceedling release:assemble:foo.s`

---

### [`ceedling summary`](../getting-started/command-line.md#ceedling-summary)

If plugins are enabled, this task will execute the summary method of
any plugins supporting it. This task is intended to provide a quick
roundup of build artifact metrics without re-running any part of the
build.

---

### [`ceedling clean`](../getting-started/command-line.md#ceedling-clean)

Deletes all toolchain binary artifacts (object files, executables),
test results, and any temporary files. Clean produces no output at the
command line unless verbosity has been set to an appreciable level.

---

### [`ceedling clobber`](../getting-started/command-line.md#ceedling-clobber)

Extends clean task’s behavior to also remove generated files: test
runners, mocks, preprocessor output. Clobber produces no output at the
command line unless verbosity has been set to an appreciable level.

<br/><br/>
