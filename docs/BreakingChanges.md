# 🌱 Ceedling Breaking Changes

These breaking changes are complemented by three other documents:

1. 🔊 **[Release Notes](ReleaseNotes.md)** for announcements, education, and acknowledgements.
1. 🪵 **[Changelog](Changelog.md)** for a structured list of additions, fixes, changes, and removals.
1. 🐛 **[Known Issues](KnownIssues.md)** for a list of presently known problems and limitations.

A release has a section only if it breaks something. Each section lists what changed in that release alone, so upgrading across several releases means reading each section between them.

---

# [1.3.0] — Prerelease

Most projects need no change. The first entry concerns a project with C files in directories such as `CVS`. The second concerns a custom test linker, and the third concerns custom plugins.

## Files once left out for their names are now collected

Ceedling silently left out any file in a directory named `CVS` or `.svn`, a file named `core`, and a name ending `.bak` or `~`. It now collects them like any other ([PR #1525](https://github.com/ThrowTheSwitch/Ceedling/pull/1525)).

CVS can keep a copy of a C file in `CVS/Base/`. A build can now see that copy as a second file:

1. A copied test runs as a second test. `ceedling test:test_a` stops with `Ambiguous file reference`.
1. A copied support file or release source stops the link with `multiple definition`.
1. A copied source appears in a gcov report as an untested file.

Leave the copies out with one entry in each list under [`:paths`](https://docs.throwtheswitch.org/Ceedling/1.3.0/configuration/reference/paths/) that holds one:

```yaml
:paths:
  :source:
    - src/**
    - -:**/CVS
  :test:
    - test/**
    - -:**/CVS
  :include:
    - inc/**
    - -:**/CVS
  :support:
    - test/support/**
    - -:**/CVS
```

Add the entry only where there is a copy. In any other list, Ceedling logs a warning that the entry leaves out nothing. Under [`:files`](https://docs.throwtheswitch.org/Ceedling/1.3.0/configuration/reference/files/), `-:**/CVS` has no effect, since `:files` entries name files and not directories.

## Text beside `${1}` in a test linker repeats for each object file

An argument of [`:test_linker`](https://docs.throwtheswitch.org/Ceedling/1.3.0/configuration/reference/tools/#test_linker) that holds `${1}` is now written once for each object file, as `:release_linker` already did. The same goes for `:gcov_linker` and `:bullseye_linker` ([PR #1525](https://github.com/ThrowTheSwitch/Ceedling/pull/1525)).

This matters only if you wrote one of these linkers yourself, with text beside `${1}` in the same argument. If your linker needs that text with every object file, keep it there. If the text belongs on the link line once, move it. Here is a linker that needs the edit:

```yaml
:tools:
  :test_linker:
    :executable: gcc
    :arguments:
      - -Wl,--start-group ${1} -Wl,--end-group
      - -o ${2}
```

The link line was `-Wl,--start-group "test_a.o" "a.o" -Wl,--end-group`. It is now `-Wl,--start-group "test_a.o" -Wl,--end-group -Wl,--start-group "a.o" -Wl,--end-group`. Here each flag belongs there once, so give each an argument of its own. The flags then surround all the object files again:

```yaml
:tools:
  :test_linker:
    :executable: gcc
    :arguments:
      - -Wl,--start-group
      - ${1}
      - -Wl,--end-group
      - -o ${2}
```

The tools reference has [examples of both](https://docs.throwtheswitch.org/Ceedling/1.3.0/configuration/reference/tools/#tool-element-runtime-substitution-arguments-that-repeat).

## Custom plugins read `PathList`s

The [collections](https://docs.throwtheswitch.org/Ceedling/1.3.0/reference/global-collections/) of files, and the lists of object files that a plugin’s hooks receive, are no longer Rake `FileList`s. Collections are `PathList`s, which have the common methods that read an Array. The object files of a test’s link are an Array. `CLEAN` and `CLOBBER` still take patterns, but they have fewer methods ([PR #1525](https://github.com/ThrowTheSwitch/Ceedling/pull/1525)).

Most plugins need no change. Find what yours does in the first column. Each replacement also works with Ceedling 1.2.x, except those that name `path_list()` or `PathList`, which need 1.3.0.

| In a plugin | Write |
| --- | --- |
| `COLLECTION_ALL_SOURCE.pathmap( '%n' )`, `.sub`, and `.gsub` | `COLLECTION_ALL_SOURCE.map { \|path\| path.pathmap( '%n' ) }`, and so on |
| `COLLECTION_ALL_SOURCE.existing` or `.resolve` | `COLLECTION_ALL_SOURCE.select { \|path\| File.exist?( path ) }`, or nothing for `resolve` |
| `COLLECTION_ALL_SOURCE.index( … )`, `.reverse`, `&`, and other Array methods that `PathList` lacks | `COLLECTION_ALL_SOURCE.to_a.index( … )`, and so on |
| `COLLECTION_ALL_TESTS.exclude( /x/ )`, `.delete_if { … }`, `.to_a.delete_if { … }`, and other edits in place, to change what the build uses | In `setup`: `@ceedling[:configurator].redefine_element( :collection_all_tests, COLLECTION_ALL_TESTS.reject { \|path\| path.match?( /x/ ) } )` |
| The same, for a list of your own | `COLLECTION_ALL_TESTS.reject { \|path\| path.match?( /x/ ) }` |
| `COLLECTION_ALL_SOURCE.each { \|path\| path.sub!( … ) }` | In `setup`: `@ceedling[:configurator].redefine_element( :collection_all_source, PathList.new( COLLECTION_ALL_SOURCE.map { \|path\| path.sub( … ) } ) )`. Use `sub` and not `sub!`, which gives `nil` where nothing matches |
| `COLLECTION_ALL_SOURCE.is_a?( Array )` | `COLLECTION_ALL_SOURCE.respond_to?( :to_ary )` |
| `"#{COLLECTION_ALL_SOURCE.map { … }}"`, or the result of `map` as a tool’s `${1}` | `COLLECTION_ALL_SOURCE.map { … }.join( ' ' )`. The same goes for `grep`, `find_all`, `compact`, and each list that `partition` gives. Ruby 3.0 needs `.to_a` before `compact` |
| `COLLECTION_ALL_SOURCE + more`, or `.ext( '.o' )` | No edit, unless you count on repeats. The result holds each file once |
| `COLLECTION_ALL_SOURCE - [nil]`, or `+` with a `nil` in the other list | `COLLECTION_ALL_SOURCE - list.compact`, and so on. A `PathList` refuses what isn’t a path |
| `COLLECTION_ALL_SOURCE.include?( path )`, or `-` | No edit. Both now match a file by any spelling of its path |
| `"#{arg_hash[:objects]}"` in a `pre_link_execute` hook of a test build, the text of its `map`, or the list as the `${1}` of a tool of your own | `arg_hash[:objects].join( ' ' )`, or `.map { … }.join( ' ' )` |
| `arg_hash[:objects] = [arg_hash[:objects], 'x.o']` in the same hook | `arg_hash[:objects] = [*arg_hash[:objects], 'x.o']`. Without the `*`, the linker stops, since it can’t find a file named `["…",` |
| `arg_hash[:objects].include( 'x.o' )` in the same hook | `arg_hash[:objects] << 'x.o'` |
| `arg_hash[:objects].exclude( /x/ )`, `.pathmap( … )`, and other Rake methods in the same hook | `arg_hash[:objects] = arg_hash[:objects].reject { \|object\| object.match?( /x/ ) }`, or `.map { … }` |
| `test.sub!( … )` in `pre_test`, `arg_hash[:test_file].sub!( … )` in `pre_runner_generate`, and any other edit in place of a path that a hook receives | `arg_hash[:test_file] = arg_hash[:test_file].sub( … )`, and `test = test.sub( … )` for your own use. The paths are frozen |
| `arg_hash[:object].sub!( … )` in `pre_compile_execute`, to rename an object file | `arg_hash[:object] = arg_hash[:object].sub( … )` there, and `arg_hash[:objects] = arg_hash[:objects].map { \|object\| object.sub( … ) }` in `pre_link_execute`. In a test build each object file there is in quotes, so a pattern ending in `$` must allow for one |
| `instantiate_file_list( 'gen/*.c' )` on `@ceedling[:file_wrapper]`, then `.include( 'more/*.c' )` | `path_list( 'gen/*.c', 'more/*.c' )`, inside the task, since it reads the disk at once |
| `instantiate_file_list_literal( paths )` on `@ceedling[:file_wrapper]` | `PathList.new( paths )` |
| `CLEAN.delete_if { … }` or `CLEAN.to_a.delete_if { … }`, and the same on `CLOBBER`, to keep files | `CLEAN.exclude { \|path\| … }` |
| `CLEAN.clear` or `CLEAN.replace( … )`, to keep what was listed | `CLEAN.exclude { true }` keeps every file. Remove your own in a task of yours |
| `CLEAN << 'a.tmp'` after a `CLEAN.exclude` that matches it, or `CLOBBER << 'a.bak'`, to remove the file | `task( :clean ) { rm_f 'a.tmp' }`, or the same for `:clobber`. An exclusion now holds whenever a path is added. `CLOBBER` keeps files in `CVS` and `.svn`, files named `core`, and names ending `.bak` or `~` |
| `CLEAN == []` | `CLEAN.empty?` |
| `CLEAN.include( ENV['OUT'] )` where the variable may not be set, and the same with `exclude` or on `CLOBBER` | `CLEAN.include( ENV['OUT'] ) if ENV['OUT']`. Both lists refuse what isn’t a path or a pattern |
| `CLEAN.existing`, `.join`, `.last`, `+`, and others that only read | `CLEAN.to_a`, then Ruby’s own methods |

---

# [1.2.4] — Prerelease

These are rare cases, and most projects will experience none of these impacts. Each is the result of a fixed bug or of a change to something never promised as stable. [Changelog](Changelog.md) lists the fixes themselves.

## The gcov plugin’s `:report_root` must hold every source directory

`gcovr` reports only files beneath its root. [`:gcov` ↳ `:gcovr` ↳ `:report_root`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/gcov/gcovr/#report_root) now defaults to `:auto`, the nearest directory that holds the project and every source directory. A project whose sources all lie within its own directory sees no change ([#1476](https://github.com/ThrowTheSwitch/Ceedling/issues/1476)).

1. A project with sources beside it, such as `../shared/src/**`, now gets those sources in its reports. File names in a report begin with the directory `gcovr` reports from, as in `app/src/main.c` and `shared/src/calc.c`. Update anything that reads those names.
1. An explicit `:report_root` that leaves a source directory outside it, such as `"."`, now stops the build. The message names a root that holds every source directory. Set that root, or remove the setting to let Ceedling choose.

## A test links the source it names, not a same-named one

A test could link a [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) source from another directory in place of the one it named, or beside it. It now links the one it names. A test that relied on the other source can fail to compile or link, with errors such as `undefined reference` ([#1464](https://github.com/ThrowTheSwitch/Ceedling/issues/1464), [PR #1514](https://github.com/ThrowTheSwitch/Ceedling/pull/1514), [PR #1515](https://github.com/ThrowTheSwitch/Ceedling/pull/1515)).

1. **By `#include`.** A test that opens `test/config.h` now links `test/config.c`, where it could link `src/cfg/config.c`. If the test needs that source too, name both files with [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file). `TEST_SOURCE_FILE("cfg/config.c")` alone takes the place of `test/config.c`. To leave a source out, use a [`-:` entry](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file-subtractive-notation).
1. **By `TEST_SOURCE_FILE()` with a path.** `TEST_SOURCE_FILE("src/foo.c")` now compiles `src/foo.c`, where it could compile `lib/foo.c`. A `-:` entry with a path likewise removes the file it names if the test links that file. Name the other file if the test needs it.
1. **By a Partial named with a directory.** `TEST_PARTIAL_PUBLIC_MODULE_AT(src/drivers, uart)` no longer also links `lib/drivers/uart.c`. If the test needs that source too, name it with `TEST_SOURCE_FILE()`.

`TEST_SOURCE_FILE()` now compiles exactly the file named by a path that climbs, such as `TEST_SOURCE_FILE("../src/foo.c")`, or by an absolute path, such as `TEST_SOURCE_FILE("/work/project/src/foo.c")`. If a support file has the same name and the same functions, the link stops with `multiple definition`, since every test links every support file. Remove the directive, or take that file out of `:paths` ↳ `:support`.

## Paths with `//` in build directives now count

Ceedling took a `//` inside a string for a comment. It silently ignored a directive such as `TEST_SOURCE_FILE("src//helper.c")` or `TEST_INCLUDE_PATH("inc//hal")`, and it now reads them ([PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)). A test that built without the directive can stop, with an error that names a missing path, or with `multiple definition` or `duplicate symbol` where the test defines the same function. Correct the path, or remove the directive.

## Generated files include the correct one of two same-named headers

A generated runner, mock, or [Partial](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/) could `#include` the wrong one of two [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) headers. It now includes the one that your own file opens. If that header needs a `#define` or a type that your file supplies above the `#include`, the generated file can now fail to compile, since it holds the `#include` alone. Move the `#define` into the header or into [`:defines`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/defines/), or have the header `#include` what it needs ([#1464](https://github.com/ThrowTheSwitch/Ceedling/issues/1464)).

## A mocked header’s inline functions are mocked in more layouts

With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include`, a header beside a mocked one could bring in the real header, and with it the real inline functions. The test now gets the mock in more such layouts, as with a [`:paths` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/#paths-include) entry of `.` ([PR #1516](https://github.com/ThrowTheSwitch/Ceedling/pull/1516)).

1. **A test that relied on a real inline function can now fail.** The test calls the mock, which fails without an expectation. Set the mock’s expectations, or include the real header in place of the mock.
1. **A mocked header can keep its own default for a macro.** With [`:use_test_preprocessor`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/project/#use_test_preprocessor) set to `:mocks` or `:all`, a default such as `#ifndef SIZE` in the mocked header can win over the value that another header set before it. Set the value in `:defines` ↳ `:test`, and in `:defines` ↳ `:preprocess` if your project has it. Where Ceedling can see the other value, it logs a warning with the entry to add.

[Known Issues](KnownIssues.md) lists the few layouts where a test can stop and Ceedling can’t name the cause.

## `:mock_prefix` and `:mock_suffix` can’t both be empty

With `:project` ↳ `:use_mocks` on, Ceedling now stops when [`:cmock` ↳ `:mock_prefix`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#mock_prefix) and `:mock_suffix` are both empty. Nothing would then tell a mock from any other header, and nearly every test build already failed. The check runs in every command that loads the project, so a release build of such a project stops too. Set one of the two, or turn `:use_mocks` off ([PR #1509](https://github.com/ThrowTheSwitch/Ceedling/pull/1509)).

## Compile hooks can see a second compile and no last object file

This concerns [`pre_compile_execute` and `post_compile_execute`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/command-hooks/#pre_compile_execute) hooks and custom plugins ([PR #1515](https://github.com/ThrowTheSwitch/Ceedling/pull/1515), [PR #1516](https://github.com/ThrowTheSwitch/Ceedling/pull/1516)).

1. **One file can compile more than once.** Ceedling tries another way to compile a file when the first fails, in a test with a [Partial](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/) or with header copies for `:treat_inlines` ⇒ `:include`. The hooks run for each compile.
1. **The last object file is gone before a compile.** Ceedling removes a C file’s object file and `.d` file before it compiles that file again, in test and release builds. A hook that compares or copies the last object file no longer finds it, and a failed compile leaves none. A `post_compile_execute` hook should check that the object file exists.

## `compile_commands.json` can lack a Partial’s original source

A plain test build no longer compiles the original source of a [Partial’s](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/) module. The [compilation database plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/compile-commands-json-db/) then has no entry for a source that tests reach only through a Partial, and an editor that reads the file can lose its flags. Run a `gcov:` or release build, which adds the entry ([#1429](https://github.com/ThrowTheSwitch/Ceedling/issues/1429)).

## A file that the Dependencies plugin collects again is listed once

A file that both `:paths` and the [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) collect now has only the path that `:paths` gives it. A test that names the file by a directory above the project no longer finds it, as with `TEST_PARTIAL_ALL_MODULE_AT(app/src, x)` in a project directory named `app`. Name it from the project directory, as in `TEST_PARTIAL_ALL_MODULE_AT(src, x)` ([PR #1513](https://github.com/ThrowTheSwitch/Ceedling/pull/1513)).

## Builds compile the C files under a dependency’s `:source`

The [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) now adds the C files under a dependency’s `:artifacts` ↳ [`:source`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#source) to test and release builds, as its documentation says. A release compiles every one of them. If your release must leave one out, such as a file with its own `main()`, remove it with a `-:` entry in [`:files` ↳ `:source`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/files/) ([PR #1517](https://github.com/ThrowTheSwitch/Ceedling/pull/1517)).

## Console output that a script may read has changed

The text of Ceedling’s console output is not a stable interface. Update a script that reads any of these lines:

1. `ceedling version` for a Ceedling release ends with a license section ([PR #1475](https://github.com/ThrowTheSwitch/Ceedling/pull/1475)).
1. `ceedling help` ends with a different, corrected documentation link and can also add a line of output regarding local documentation ([PR #1478](https://github.com/ThrowTheSwitch/Ceedling/pull/1478)).
1. The module generator’s lines, such as `File src/widget.c created`, no longer print below the NORMAL verbosity level ([PR #1503](https://github.com/ThrowTheSwitch/Ceedling/pull/1503)).
1. CMock’s warnings print with Ceedling’s own label ([PR #1503](https://github.com/ThrowTheSwitch/Ceedling/pull/1503)).
1. Many of Ceedling’s notices, warnings, and advice on failed builds have new wording with paths set off in single quotes ([PR #1517](https://github.com/ThrowTheSwitch/Ceedling/pull/1517)).

---

# [1.2.3] — 2026-11-20

## Each tool argument closes its own quotes

Tool validation now fails a tool whose `:executable` or argument leaves a quote open ([tool definitions](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/tools/#tool-definition-configurable-elements)). A tool that opens a quote in one `:arguments` entry and closes it in a later one worked before and now fails. Join such entries into one, as in `- -DMSG="a b"` in place of `- -DMSG="a` and `- b"`.

## Each test’s build output sits below its own `_t_` directory

A test’s build directory could lie inside another test’s, and the two tests’ files then mixed. Ceedling names each test by its path, so `test/test_calc.c` and `test/test_calc/test_io.c` built into `build/test/out/test/test_calc/` and a folder within it. Each test’s directory now ends in `_t_`, as in `build/test/out/test/test_calc/_t_/`. No test’s directory can hold another’s.

A test’s objects, executable, linker map, mocks, Partials, and preprocessed files move into this directory. Runners, results, and logs stay where they were, and release builds are unchanged. Update anything that reads a test’s executable or mocks by path, such as a debugger launch configuration. A glob such as `build/test/out/**/*.out` still finds every executable.

The first test build after upgrading rebuilds every test once. Run `ceedling clobber` after upgrading to remove the old layout’s files, which coverage reports and some `#include`s could otherwise still reach.

---

# [1.2.2] — 2026-10-31

## Test build output is organized by each test’s path from the project root

A test’s build output, results, and logs are organized by its name, and a test is now named by its path from the project root without its extension. Before 1.2.2, the name was its path below its test root, so two tests could mistakenly share one. `test/unit/test_calc.c` was named `unit/test_calc` and is now `test/unit/test_calc`. A test directly in its root gains a directory: `test/test_calc.c` logs to `build/artifacts/valgrind/test/test_calc.log`, not `build/artifacts/valgrind/test_calc.log`.

Update anything that reads per-test output by path:

1. Scripts that collect Valgrind, sanitizer, raw output, or gdb backtrace logs. A glob such as `build/artifacts/valgrind/*.log` no longer reaches them; use `build/artifacts/valgrind/**/*.log`.
1. Tools that read results, runners, or objects from `build/test/` directly.
1. TeamCity suite names, which now carry the same path (e.g. `test/TestUsartModel`).

The first build after upgrading rebuilds everything once. Run `ceedling clobber` to remove the output left in the old layout. Until then, any coverage reports also read the old coverage data.

## Build files are placed by each source’s path from the project root

An object, preprocessed file, or dependencies file now sits below its build directory at its source’s path from the project root. Before 1.2.2, it sat at the source’s path below its `:paths` root, or flat. In a test, `src/drivers/uart.c` builds to `build/test/out/<test name>/src/drivers/uart.o`, not `build/test/out/<test name>/drivers/uart.o`. A release builds it to `build/release/out/src/drivers/uart.o`. Each `..` in a path outside the project becomes `_up_`, and a file of the running Ceedling installation outside the project sits below `_ceedling_`. Mocks, runners, and vendored framework objects keep their places.

The first build after upgrading recompiles each moved object once. Run `ceedling clobber` to remove objects left in the old layout. Until then, coverage reports also include the old coverage data.

## A `-:` `:paths` entry removes the directories below it

A `-:` entry in `:paths` used to remove only the directory it named. It now also removes every directory below that directory. An additive entry naming one of those directories more closely keeps it, as `+:src/legacy/keep` does beside `-:src/legacy`. A project that relied on subdirectories surviving a `-:` entry must name them in entries of their own.

## A build root holding the project is refused

`:project` ↳ `:build_root` can no longer be empty, the project directory, or a directory above it. `clobber` empties the build root’s test and release trees, so with `:build_root` ⇒ `.` it deleted the project’s own `test/` directory. Configuration now stops with an error naming the problem.

A `:paths` or `:files` entry within the build root, such as one naming generated code in `build/gen`, still collects from it, with a warning. No entry collects from the directories Ceedling and its plugins create, such as `test/`, `release/`, `vendor/`, and `artifacts/` below the build root, or the mocks directory. A project that named one of them in `:paths` or `:files` loses those files from its collections.

## `-L` arguments name the directories `:paths` ↳ `:libraries` collects

Linker `-L` arguments used to repeat `:paths` ↳ `:libraries` entries exactly as written. They now name the directories those entries collect, as any `:paths` entry does. A glob names each directory it matches, a `-:` entry removes directories, and an entry that collects no existing directory adds no argument.

## `TEST_SOURCE_FILE()` entries are checked without test preprocessing

With `:project` ↳ `:use_test_preprocessor` set to `:none` or `:mocks`, a `TEST_SOURCE_FILE()` entry naming a file that doesn’t exist, or that isn’t a source file, was previously silently dropped. A build now stops with an error naming the entry and its test file, as it already did with test preprocessing.

Without test preprocessing, Ceedling reads these entries as text and does not evaluate `#if`. An entry inside an `#if` branch that is off is checked too, so it must name a real file.

## A project that selects another installation runs entirely in it

A project can select another Ceedling installation through `:project` ↳ `:which_ceedling`, the `WHICH_CEEDLING` environment variable, or a `vendor/ceedling/` copy. Before 1.2.2, the `ceedling` command you ran parsed the command line and loaded that installation’s application into its own process. Now that installation’s own launcher runs the command, in a new process.

1. The selected installation parses the command line itself. An older one rejects commands and options added after its release.
1. `new`, `example`, `examples`, `docs`, and `help` run in the installation `WHICH_CEEDLING` or a `vendor/ceedling/` copy selects, not in the `ceedling` command you ran. A `--local` copy carries no documentation bundle, so `docs` exports the documentation of the `ceedling` command you ran instead, with a notice.
1. Both sides of a hand-off log a notice at warning verbosity. It names both installations and their versions.
1. A project vendored by Ceedling 1.1.0 through 1.2.1 lacks Unity’s built-in mixins, so its copy cannot run on its own. The `ceedling` command you run stops with advice to re-vendor it with `ceedling upgrade`.

## `upgrade` no longer finds its source in `vendor/ceedling/`

`ceedling upgrade PATH` copies the Ceedling you run or the installation `WHICH_CEEDLING` names into the project at `PATH`. It no longer selects a `vendor/ceedling/` directory it finds in the working directory, which inside a `--local` project was the very copy it was replacing.

## `version` reads your project file

`ceedling version` reads your project file when one is available, as `build` does, and reports the installation the project selects. For a project that selects another installation, it lists `Ceedling Launcher =>` and `Ceedling App =>` instead of a single `Ceedling =>` line. A tool that parses `version` for the project’s Ceedling should read `Ceedling App =>` when present.

## Impacts on third-party plugins by file and path code moved to `lib/ceedling/filesystem/`

Ceedling plugin development currently makes no guarantees about the location and interface of internal Ceedling resources. And, it is unlikely that custom plugins would rely on the reorganized filesystem handling code to begin with.

Ceedling’s file and path code now sits in `lib/ceedling/filesystem/`. A plugin that requires one of these files directly must name its new path, such as `require 'ceedling/filesystem/file_path_utils'` in place of `require 'ceedling/file_path_utils'`. A require of an old path fails with a `LoadError`. Where an older Ceedling gem is installed, Ruby can instead load that gem’s copy of the file, and the build fails with an unrelated error such as `wrong number of arguments`. Plugins that reach these objects through `@ceedling[:file_wrapper]` and the like need no change. A plugin that names the new paths no longer loads in Ceedling 1.2.1 or earlier.

The moved files are `project_paths`, `build_subpath`, `path_spellings`, `path_exclusions`, `path_mirror`, `path_matcher`, `destination_collision`, `file_path_utils`, `file_path_collection_utils`, `file_finder`, `file_finder_helper`, `file_wrapper`, and `file_system_wrapper`.

---

# [1.2.0] — 2026-10-21

## Mocks included through a folder are named by that folder

`:cmock` ↳ `:mock_name_include_folder` is on by default. A mock included through a folder, such as `#include "drivers/uart/mock_config.h"`, now gets an include guard and `Init()`, `Verify()`, and `Destroy()` functions named by that folder (e.g. `drivers_uart_mock_config_Init()`). This lets one test file mock two same-named headers. The runner Ceedling generates calls the new names, so most projects need no change. A test or support file that calls a mock’s lifecycle functions directly, or references its include guard, must use the new names or set `:mock_name_include_folder` to `FALSE`.

## `-P` and `--no-line-commands` rejected with test preprocessing

Ceedling now refuses these preprocessor options at startup whenever test preprocessing is enabled. That is the case when `:project` ↳ `:use_test_preprocessor` is `:mocks`, `:tests`, or `:all`, or when Partials are enabled.

Both options strip the line markers Ceedling reads in preprocessor output to find `#include`s, mockable functions, and test cases. A project that used either one with test preprocessing already lost some of these, often without a clear error.

Remove the options from these places:

1. `:flags` ↳ `:test` ↳ `:preprocess` and `:compile`, and the same operations in plugin build contexts such as `:gcov`. Preprocessing uses `:compile` flags wherever no `:preprocess` flags apply.
1. The arguments of the `:test_file_full_preprocessor` and `:test_file_directives_only_preprocessor` tools.

If you need an option in `:compile` flags only, give `:preprocess` flags of their own without it.

## IDE console report lines are GCC diagnostics by default

`report_tests_ide_stdout` now lists each failed and ignored test the way GCC reports a problem. IDEs read these lines as errors and warnings without extra configuration.

```
test/TestModel.c:21:1: error: testInit: Expected 5 Was 4
```

The earlier lines looked like this:

```
test/TestModel.c:21:testInit: "Expected 5 Was 4"
```

A multi-line message no longer repeats the file, line, and test on every line. Its first line stays with the test’s location, and the rest follow indented. The Gcov, Bullseye, and Valgrind plugins print their test results through this plugin when it is enabled, so their lines change too.

A script, tool, or IDE configuration that matches the earlier lines must be updated. To keep the earlier lines, set the format to `:legacy`:

```YAML
:report_tests_ide_stdout:
  :format: :legacy
```

---

# [1.1.0] — 2026-07-16

## `--ruby-replacement` CLI flag to enable inline Ruby string expansion

As a security precaution, [inline Ruby string expansion][inline-ruby-string-expansion] within project configuration strings is now disabled by default. The feature still exists and functions, but it must be specifically enabled by the user at the command line each time Ceedling executes.

[inline-ruby-string-expansion]: https://docs.throwtheswitch.org/Ceedling/1.1.0/configuration/project-file/#inline-ruby-string-expansion

---

# [1.0.0] — 2025-01-01

## Explicit `:paths` ↳ `:include` entries in the project file

The `:paths` ↳ `:include` entries in the project file must now be explicit and complete.

Eaerlier versions of Ceedling were rather accomodating when assembling the search paths for header files. The full list of directories was pulled from multiple `:paths` entries with de-duplication. If you had header files in your `:source` directories but did not explicitly list those directories in your `:include` paths, Ceedling would helpfully figure it out and use all the paths.

This behavior is no more. Why? For two interrelated reasons.

1. For large or complex projects, expansive header file search path lists can exceed command line maximum lengths on some platforms. An enforced, tailored set of search paths helps prevent this problem.
1. In order to support the desired behavior of `TEST_INCLUDE_PATH()` a concice set of “base” header file search paths is necessary. `:paths` ↳ `:include` is that base list.

Using 1.0+ Ceedling with older project files can lead to errors when generating mocks or compiler errors on finding header files. Add all relevant header file search paths to the `:paths` ↳ `:include` project file entry to fix this problem.

## Format change for `:defines` in the project file

To better support per-test-executable configurations, the format of `:defines` has changed. See the [official documentation](CeedlingPacket.md) for specifics.

In brief:

1. A more logically named hierarchy differentiates `#define`s for test preprocessing, test compilation, and release compilation.
1. Previously, compilation symbols could be specified for a specific C file by name, but these symbols were only defined when compiling that specific file. Further, this matching was only against a file’s full name. Now, pattern matching is also an option.
1. Filename matching for test compilation symbols happens against _only test file names_. More importantly, the configured symbols are applied in compilation of each C file that comprises a test executable. Each test executable is treated as a mini-project.

Symbols specified for release builds are applied to all files in the release build.

## Format change for `:flags` in the project file

To better support per-test-executable configurations, the format and function of `:flags` has changed somewhat. See the [official documentation](CeedlingPacket.md) for specifics.

In brief:

1. The format of the `:flags` configuration section is largely the same as in previous versions of Ceedling. However, the behavior of the matching rules is slightly different with more matching options.
1. Within the `:flags` ↳ `:test` context, all matching of file names is now limited to *_test files_*. For any test file name that matches, the specified flags are added to the named build step for _all files that comprise that test executable_. Previously, matching was against individual files (source, test, whatever), and flags were applied to only operations on that single file. Now, all files part of a test executable build get the same treatment as a mini-project.

Flags specified for release builds are applied to all files in the release build.

## New `:project` ↳ `:use_test_preprocessor` configuration settings

Ceedling’s preprocessing features have been greatly improved. Preprocessing is now no longer all-or-nothing with a simple boolean value.

In place of `true` or `false`, `:use_test_preprocessor` now accepts:

* `:none` disables preprocessing (equivalent to previous `false` setting).
* `:all` enables preprpocessing for all mockable header files and test C files (equivalent to previous `true` setting).
* `:mocks` enables only preprocessing of header files that are to be mocked.
* `:tests` enables only preprocessing of your test files.

## `TEST_FILE()` ➡️ `TEST_SOURCE_FILE()`

The previously undocumented `TEST_FILE()` build directive macro (#796) available within test files has been renamed and is now officially documented.

## Preprocessing is unable to handle Unity’s `TEST_CASE()` and `TEST_RANGE()` and has limits for `TEST_INCLUDE_PATH()`

Ceedling’s preprocessing abilities have been nearly entirely rewritten. The one case Ceedling cannot yet handle is preprocessing test files that contain Unity’s parameterized test case macros.

`TEST_CASE()` and `TEST_RANGE()` are Unity macros that are positional in a file in relation to the test case functions they modify. While Ceedling's test preprocessing can preserve these macro calls, their position cannot be preserved.

You may want to wrap `TEST_INCLUDE_PATH()` in conditional compilation preprocessor statements (e.g. `#ifdef`). This will not work as you expect. This macro “marker” must be discovered at the beginning of a test build by Ceedling parsing a test file as plain text. Cyclical dependencies related to preprocessing prevent anything more sophisticated.

Note: `:project` ↳ `:use_test_preprocessor` is no longer a binary setting (`true`/`false`). Mockable header file preprocessing can now be enabled with a `:mocks` setting while test files are left untouched by preprocessing. This can allow test preprocessing in the common cases of sophtisticate mockable headers while Unity’s `TEST_CASE()` and `TEST_RANGE()` are utilized in a test file untouched by preprocessing.

## Quoted executables in tool definitions

While unusual, some executables have names with spaces. This is more common on Windows than Unix derivatives, particularly with proprietary compiler toolchains.

Originally, Ceedling would automatically add quotes around an executable containing a space when it built a full command line before passing it to a command shell.

This automagical help can break tools in certain contexts. For example, script-based executables in many Linux shells do not work (e.g. `"python path/script.py" --arg`).

Automatic quoting has been removed. If you need a quoted executable, simply explicitly include quotes in the appropriate string for your executable (this can occur in multiple locations throughout a Ceedling project). An example of a YAML tool defition follows:

```yaml
:tools:
  :funky_compiler:
    # YAML explicitly requires the outer quotation marks.
    # The command line requires the inner escaped quotation marks.
    :executable: "\"Code Cranker\""
```

## Build output directory structure changes

### Test builds

Each test is now treated as its own mini-project. Differentiating components of the same name that are a part of multiple test executables required further subdirectories in the build directory structure. Generated mocks, compiled object files, linked executables, and preprocessed output all end up one directory deeper than in previous versions of Ceedling. In each case, these files are found inside a subdirectory named for their containing test.

### Release builds

Release build object files were previously segregated by their source. The release build output directory had subdirectories `c/` and `asm/`. These subdirectories are no longer in use.

## Configuration defaults and configuration set up order

Ceedling’s previous handling of defaults and configuration processing order certainly worked, but it was not as proper as it could be. To oversimplify, default values were applied in an ordering that caused complications for advanced plugins and advanced users. This has been rectified. Default settings are now processed after all user configurations and plugins.

For some users and some custom plugins, the new ordering may cause unexpected results. The changes had no known impact on existing plugins and typical project configurations.

## Changes to global constants & accessors

Some global constant “collections” that were previously key elements of Ceedling have changed or gone away as the build pipeline is now able to process a configuration for each individual test executable in favor of for the entire suite.

Similarly, various global constant project file accessors have changed, specifically the values within the configuration file they point to as various configuration sections have changed format (examples above).

See the [official documentation](CeedlingPacket.md) on global constants & accessors for updated lists and information.

## `raw_output_report` plugin

This plugin (renamed -- see next section) no longer generates empty log files and no longer generates log files with _test_ and _pass_ in their filenames. Log files are now simply named `<test file>.raw.log`.

## Consolidation of test report generation plugins ➡️ `report_tests_log_factory`

The individual `json_tests_report`, `xml_tests_report`, and `junit_tests_report` plugins are superseded by a single plugin `report_tests_log_factory` able to generate each or all of the previous test reports as well as an HTML report and user-defined tests reports. The new plugin requires a small amount of extra configuration the previous individual plugins did not. See the [`report_tests_log_factory` documentation](../plugins/report_tests_log_factory).

In addition, all references and naming connected to the previous `xml_tests_report` plugin have been updated to refer to _CppUnit_ rather than generic _XML_ as this is the actual format of the report that is processed.

## Built-in Plugin Name Changes

The following plugin names must be updated in the `:plugins` ↳ `:enabled` list of your Ceedling project file.

This renaming was primarily enacted to more clearly organize and relate reporting-oriented plugins. Secondarily, some names were changed simply for greater clarity.

Some test report generation plugins were not simply renamed but superseded by a new plugin (see preceding section).

- `fake_function_framework` ➡️ `fff`
- `compile_commands_json` ➡️ `compile_commands_json_db`
- `json_tests_report`, `xml_tests_report`, and `junit_tests_report` ➡️ `report_tests_log_factory`
- `raw_output_report` ➡️ `report_tests_raw_output_log`
- `stdout_gtestlike_tests_report` ➡️ `report_tests_gtestlike_stdout`
- `stdout_ide_tests_report` ➡️ `report_tests_ide_stdout`
- `stdout_pretty_tests_report` ➡️ `report_tests_pretty_stdout`   
- `stdout_teamcity_tests_report` ➡️ `report_tests_teamcity_stdout` 
- `warnings_report` ➡️ `report_build_warnings_log`
- `test_suite_reporter` ➡️ `report_tests_log_factory`

## `gcov` plugin coverage report generation name and behavior changes

The `gcov` plugin and its [documentation](../plugins/gcov) has been significantly revised. See [release notes](ReleaseNotes.md) for all the details.

The report generation task `utils:gcov` has been renamed and its behavior has been altered.

Coverage reports are now generated automatically unless the manual report generation task is enabled with a configuration option (the manual report generation option disables the automatc option). See below. If automatic report generation is disabled, the task `report:gcov` becomes available to trigger report generation (a `gcov:` task must be executed before `report:gcov` just as was the case with `utils:gcov`).

```yaml
:gcov:
  :report_task: TRUE
```

## Exit code handling (a.k.a. `:graceful_fail`)

Be default Ceedling terminates with an exit code of `1` when a build succeeds but unit tests fail.

A previously undocumented project configuration option `:graceful_fail` could force a Ceedling exit code of `0` upon test failures.

This configuration option has moved (and is now [documented](CeedlingPacket.md)).

Previously:
```yaml
:graceful_fail: TRUE
```

Now:
```yaml
:test_build:
  :graceful_fail: TRUE
```

## Project file environment variable name change `CEEDLING_MAIN_PROJECT_FILE` ➡️ `CEEDLING_PROJECT_FILE`

Options and support for loading a project configuration have expanded significantly, mostly notably with the addition of Mixins.

The environment variable option for pointing Ceedling to a project file other than _project.yml_ in your working directory has been renamed `CEEDLING_MAIN_PROJECT_FILE` ➡️ `CEEDLING_PROJECT_FILE`.

In addition, a previously undocumented feature for merging a second configuration via environment variable `CEEDLING_USER_PROJECT_FILE` has been removed. This feature has been superseded by the new Mixins functionality.

Thorough documentation on Mixins and the new options for loading a project configuration can be found in _[CeedlingPacket](CeedlingPacket.md))_.

## Replaced `options:` files, environment project specifications, and nested project files with comprehensive `mixins` feature

The following features have all been removed from Ceedling's functionality. No need to worry, though. The new `mixins` feature can handle all the situations these features previously supported, and much more. Check out the [documentation](CeedlingPacket.md) for more detail.

 - `options:blah.yml` command-line options (see `--mixin` command line option)
 - The corresponding `options_paths:` key in the project.yml file no longer has any effect. (see `:mixins` ↳ `:load_paths` project.yml specification)
 - The `:import:` section of the `project.yml` has been replaced (see `:mixins` ↳ `:enabled` section)
 - `CEEDLING_PROJECT_FILE` environment variable (see `CEEDLING_MIXIN_#` specification)
 - `CEEDLING_SER_FILE` environment variable (see `CEEDLING_MIXIN_#` specification)

## Tool definition inline Ruby evaluation replacement removed (inline Ruby string expansion remains)

Reaching back to the earliest days of Ceedling, tool definitions supported two slightly different string replacement options that executed at different points in a build’s lifetime. Yeah. It was maybe not great.

Support for `{...}` Ruby evaluation in tool definitions has been removed.

Support for `#{...}` Ruby string expansion in tool definitions remains and is now evaluated each time a tool is executed during a build.

## Command Hooks plugin configuration change

In previous versions of Ceedling, the Command Hooks plugin associated tools and hooks by a naming convention within the top-level `:tools` section of your project configuration. This required some semi-ugly tool names and could lead to a rather unwieldy `:tools` list. Further, this convention also limited a hook to an association with only a single tool.

Hooks are now enabled within a top-level `:command_hooks` section in your project configuration. Each hook key in this configuration block can now support one or more tools organized beneath it. As such, each hook can execute one or more tools.

## Subprojects plugin replaced

The `subprojects` plugin has been completely replaced by the more-powerful `dependencies` plugin. To retain your previous functionality, you need to do a little reorganizing in your `project.yml` file. Obviously the `:subprojects` section is now called `:dependencies`. The collection of `:paths` is now `:deps`. We'll have a little more organizing to do once we're inside that section as well. Your `:source` is now organized in `:paths` ↳ `:source` and, since you're not fetching it form another project, the `:fetch` ↳ `:method` should be set to `:none`. The `:build_root` now becomes `:paths` ↳ `:build`. You'll also need to specify the name of the library produced under `:artifacts` ↳ `:static_libraries`.

For example:

```
:subprojects:  
  :paths:
   - :name: libprojectA
     :source:
       - ./subprojectA/
     :include:
       - ./subprojectA/inc
     :build_root: ./subprojectA/build/dir
     :defines: 
       - DEFINE_JUST_FOR_THIS_FILE
       - AND_ANOTHER
```

The above subproject definition will now look like the following:

```
:dependencies:
  :deps:
    - :name: Project A
      :paths:
        :fetch:    ./subprojectA/
        :source:   ./subprojectA/
        :build:    ./subprojectA/build/dir
        :artifact: ./subprojectA/build/dir
      :fetch:
        :method: :none
      :environment: []
      :build:
        - :build_lib
      :artifacts:
        :static_libraries:
          - libprojectA.a
        :dynamic_libraries: []
        :includes: 
          - ../subprojectA/subprojectA.h
      :defines: 
        - DEFINE_JUST_FOR_THIS_FILE
        - AND_ANOTHER
```

## Undocumented `:project` ↳ `:debug` has been removed

This project setting existed from Ceedling’s earliest days and was a crude stand-in for command line debug verbosity handling.

It has been removed as it was rarely if ever utilized and needlessly complicated internal mechanisms for verbosity handling and project validation.

