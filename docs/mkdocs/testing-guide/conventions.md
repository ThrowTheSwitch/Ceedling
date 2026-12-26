# Conventions & Behaviors

**How to get things done and understand what’s happening during builds**

## Directory structure & filenames

Much of Ceedling’s functionality is driven by collecting files
matching certain patterns inside the paths it’s configured
to search. See the documentation for the `:extension` section
of your configuration file (found in the [configuration reference](../configuration/index.md)) to
configure the file extensions Ceedling uses to match and collect
files. Test file naming is covered later in this section.

Test files and source files must be segregated by directories.
Any directory structure will do. Tests can be held in subdirectories
within source directories, or tests and source directories
can be wholly separated at the top of your project’s directory
tree.

!!! warning "Windows path lengths"
    Ceedling mirrors your source paths in its build paths. In some cases build 
    paths can exceed Windows’ classic 260-character limit. Without special 
    handling, a path that long can cause build failure with mysterious “No 
    such file or directory” or other errors rather than a clear length error.
    Ceedling intervenes by reporting each build path that nears or passes the 
    limit to aid troublehsooting.
    
    If your Windows host has long paths enabled or you can enable it, see
    [`:project` ↳ `:win_path_limit`](../configuration/reference/project.md#win_path_limit)
    for more options.

## Distinguishing same-named files

### Header / source files

Ceedling distinguishes files by their full relative path, not just their
filename. A project may have, for example, both `src/drivers/uart.c` and
`src/sensors/uart.c` without one hiding or colliding with the other.

Distinguishing files is mostly an issue in test builds. Ceedling finds a
header named by an `#include` the way your compiler does. It joins each of the
test’s search paths, in order, with the path the `#include` names, and the
first file that exists wins. A search path therefore reaches headers in the
directories below it, as in `#include "drivers/uart.h"` with `src/` as a search
path. Search paths are ordered per your project configuration (`:paths`) plus
any use of [`TEST_INCLUDE_PATH()`](build-directives.md#test_include_path)
directives in a test file. When more than one search path holds the header,
Ceedling uses the first but logs an informational notice naming the others, so
the choice is not silent.

The source file for an `#include`d header resolves by its trailing path against
the file collection, which is ordered by the same `:paths` configuration.

A [`TEST_SOURCE_FILE()`](build-directives.md#test_source_file) path starts at one of
your [`:paths` ↳ `:source`](../configuration/reference/paths.md#paths-source)
directories. With `src/**` in that list, `TEST_SOURCE_FILE("drivers/uart.c")` compiles
`src/drivers/uart.c`. If two of the directories hold a file at the path, Ceedling
uses the first and logs a notice naming both.

If Ceedling uses the wrong match for lack of path information, your test build 
fails downstream with an ordinary compilation error indirectly revealing the
issue. Add enough path at the point of reference to select the file you actually 
meant.

* Use paths in `#include` directives in your test files to distinguish header 
  files of the same name. A mock is distinguished by the same path as the
  header it is generated from, below one of your search paths. Examples:
  `#include "foo/bar/file.h"` and/or `#include "foo/bar/mock_file.h"`.
* Use the [`TEST_SOURCE_FILE()` build directive macro][build-directive-macros]
  to provide a path to distinguish source files of the same name to be 
  compiled and linked with a test executable. Example:
  `TEST_SOURCE_FILE("drivers/uart.c")` for `src/drivers/uart.c`.

!!! tip "Mocking two same-named headers in one test file"
    Include each mock through its folder, as in `#include "drivers/uart/mock_config.h"`
    and `#include "drivers/spi/mock_config.h"`. With
    [`:cmock` ↳ `:mock_name_include_folder`](../configuration/reference/cmock.md#mock_name_include_folder),
    enabled by default, each mock is named by that folder, and the two do not collide.

`TEST_SOURCE_FILE()` also takes precedence over the header/source correspondence
convention above. If a test both `#include`s a header and separately names a
same-named source via `TEST_SOURCE_FILE()`, the directive’s own path wins outright
— its source is the one compiled, and the header/source convention does not also
compile whatever it would otherwise have found on its own for that same name. This
holds even when the header’s own `#include` was already unambiguous; a
`TEST_SOURCE_FILE()` entry sharing that basename is always authoritative. (The
header itself is still validated/resolved as usual — only which *source* file gets
compiled for a shared basename is affected.) Like the search-path resolution
above, this override is logged with an informational notice naming the winning
`TEST_SOURCE_FILE()` entry and the `#include` it overrode, so the substitution
is not silent either.

### Test files (CLI test tasks)

Execute [`ceedling test:` tasks][ceedling-test] at the command line with an
optional partial path to distinguish test executables (e.g. `test:foo/bar.c`),
recalling that multiple conventions exist for finding/executing a test
executable via `test:` task.

Unlike the cases above, a same-named test file given at the command line is 
**not** auto-resolved. You must supply enough path yourself in the task
name. Ceedling will complain about colliding task names and provide a list
of matching candidates to help you provide path to disambiguate test files.

[build-directive-macros]: build-directives.md
[ceedling-test]: ../getting-started/command-line.md
[test-source-file-subtractive]: build-directives.md#test_source_file-subtractive-notation

## Test build search paths

Test builds in C are fairly complex. Each test file becomes a test
executable. Each test executable needs generated runner code and 
optionally generated mocks. Slicing and dicing what files are 
compiled and linked and how search paths are assembled is tricky
business. That’s why Ceedling exists in the first place. Because
of these issues, search paths, in particular, require quite a bit
of special handling.

Unless your project is relying exclusively on `extern` statements and
uses no mocks for testing, Ceedling _**must**_ be told where to find 
header files. Without search path knowledge, mocks cannot be generated, 
and test file compilation will fail for lack of symbol definitions
and function declarations.

Ceedling provides two mechanisms for configuring search paths:

1. The [`:paths` ↳ `:include`](../configuration/reference/paths.md) section within your 
   project file (or mixin files).
1. The [`TEST_INCLUDE_PATH(...)`](build-directives.md#test_include_path) build directive 
   macro. This is only available within test files.

A header whose own directory no search path lists needs no search path of its
own, as is usual for one that
[`:files` ↳ `:include`](../configuration/reference/files.md#files-include) adds.
When a test’s `#include` names such a header, Ceedling adds the directory that
`#include` implies to the test’s search paths. A bare name for a header outside
the working directory is the exception, as
[`:files` ↳ `:include`](../configuration/reference/files.md#files-include)
explains.

In testing contexts, you have three options for assembling the core of 
the search path list used by Ceedling for test builds:

1. List all search paths within the `:paths` ↳ `:include` subsection 
   of your project file. This is the simplest and most common approach.
1. Create the search paths for each test file using calls to the 
  `TEST_INCLUDE_PATH(...)` build directive macro within each test file.
1. Blending the preceding options. In this approach the subsection
   within your project file acts as a common, base list of search 
   paths while the build directive macro allows the list to be 
   expanded upon for each test file. This method is especially helpful 
   for large and/or complex projects in trimming down 
   problematically long compiler command lines.

As for the complete search path list for test builds created by Ceedling,
it is assembled from a variety of sources. In order:

1. Mock generation build path (if mocking is enabled)
1. Paths provided via `TEST_INCLUDE_PATH(...)` build directive macro
1. Any paths within `:paths` ↳ `:test` list containing header files
1. `:paths` ↳ `:support` list from your project configuration
1. `:paths` ↳ `:include` list from your project configuration
1. `:paths` ↳ `:libraries` list from your project configuration
1. Internal path for Unity’s unit test framework C code
1. Internal paths for CMock’s C code (if respective feature enabled)
1. `:paths` ↳ `:test_toolchain_include` list from your project 
   configuration
1. Directories the test’s `#include`s imply for headers whose own directories
   no search path lists, such as headers `:files` ↳ `:include` adds

The paths lists above are documented in detail in the discussion of 
project configuration.

_**Notes:**_

* The order of your `:paths` entries directly translates to the ordering
  of search paths.
* The logic of the ordering above is essentially that:
    * Everything above (5) should have precedence to allow test-specific 
     symbols, function signatures, etc. to be found before that of your 
     source code under test. This is the necessary pattern for effective 
     testing and test builds.
    * Everything below (5) is supporting symbols and function signatures
     for your source code. Your source code should be processed before
     these for effective builds generally.
* (3) is a balancing act. It is entirely possible that test developers
  will choose to create common files of symbols and supporting code 
  necessary for unit tests and choose to organize it alongside their 
  test files. A test build must be able to find these references. At the
  same time it is highly unlikely every test directory path in a project
  is necessary for a test build — particularly in large and sophisticated
  projects. To reduce overall search path length and problematic command
  lines, this convention tailors the search path. This is low risk
  tailoring but could cause gotchas in edge cases or when Ceedling is 
  combined with other tools. Any other such tailoring is avoided as it
  could too easily cause maddening build problems.
* Remember that the ordering of search paths is impacted by the merge 
  order of any Mixins. Paths specified with Mixins will be added to 
  path lists in your project configuration in the order of merging.

## Release build search paths

Unlike test builds, release builds are relatively straightforward. Each
source file is compiled into an object file. All object files are linked.
A Ceedling release build may optionally compile and link in CException
and can handle linking in libraries as well.

Search paths for release builds are configured with `:paths` ↳ `:include` 
in your project configuration. That’s about all there is to it.

## Source files & release artifacts

Your binary release artifact results from the compilation and
linking of all source files Ceedling finds in the specified source
directories. At present only source files with a single (configurable)
extension are recognized. That is, `*.c` and `*.cc` files will not
both be recognized - only one or the other. See the configuration
options and defaults in the documentation for the `:extension`
sections of your configuration file (found in the [configuration reference](../configuration/index.md)).

## Test files & fixtures

Ceedling builds each individual test file with its accompanying
source file(s) into a single, monolithic test fixture executable.

### Test file naming

Ceedling recognizes test files by a naming convention — a (configurable)
prefix such as "`test_`" at the beginning of the file name with the same 
file extension as used by your C source files. See the configuration options
and defaults in the documentation for the `:project` and `:extension`
sections of your configuration file (found in the [configuration reference](../configuration/index.md)).

Depending on your configuration options, Ceedling can recognize
a variety of test file naming patterns in your test search paths.
For example, `test_some_super_functionality.c`, `TestYourSourceFile.cc`,
or `testing_MyAwesomeCode.C` could each be valid test file
names. Note, however, that Ceedling can recognize only one test
file naming convention per project.

#### Installer-like test filenames on Windows

On Windows, Ceedling writes a manifest beside each test executable. It lets a
test executable run whatever its name.

A test executable is named after its test file. Windows treats an executable
whose name contains _install_, _setup_, _update_, or _patch_ as an installer.
The Installer Detection feature of User Account Control (UAC) then demands
administrator privileges to run it. A test file such as `test_setup_parser.c`
would otherwise build a test executable Windows will not run.

The manifest, `<test executable>.manifest`, asks Windows to run the executable
with your own privileges. That turns Installer Detection off for it. When a
test filename contains one of these words, Ceedling logs a warning noting that
it generated the manifest.

Windows ignores a manifest file when the executable already embeds a manifest
of its own. Whether yours does depends on your toolchain.

- **MinGW-w64 GCC from [MSYS2]** links a default manifest into every executable
  when its `windows-default-manifest` package is installed. That manifest
  already asks Windows to run the executable with your own privileges, so
  these names cause no trouble, and the manifest file is unused. This GCC is
  also the one RubyInstaller’s DevKit provides.
- **Other MinGW-w64 distributions** may or may not include that default
  manifest. GCC links it only when it finds `default-manifest.o` among its
  libraries. Without it, the manifest file Ceedling writes is what lets these
  test executables run.
- **The original MinGW** (mingw.org) is believed to embed no manifest, so it
  relies on the manifest file.

To see whether an executable embeds a manifest, search it for the text
`requestedExecutionLevel`. A match means Windows uses the embedded manifest.

Before 1.2.0, Ceedling wrote no manifest. With a toolchain that embeds none,
test files with these words in their names could not be run on Windows without
administrator privileges.

### Test names & build output

Ceedling names each test by its path from your project’s root, without its
file extension. `test/unit/test_calc.c` is named `test/unit/test_calc`. Every
test gets its own build output, even when test files share a filename.

A test’s name is its path, so one test’s build directory could lie inside another’s.
`test/test_calc.c` and `test/test_calc/test_io.c` would build into
`build/test/out/test/test_calc/` and a folder within it, and the two tests’ objects
and mocks would mix. Each build directory that holds files of every test, such as
`build/test/out/` or `build/test/mocks/`, therefore gives each test a directory of
its own: the test’s name followed by `_t_`. The marker closes every test’s name, so
no test’s directory can hold another’s. Ceedling renames a folder of your own called
`_t_` in these paths, as the last paragraph below explains, so the marker always ends
a name. `test/test_calc` builds to `build/test/out/test/test_calc/_t_/`.

The name places a test’s output beneath each build directory:

* Executable: `build/test/out/test/unit/test_calc/_t_/`
* Mocks: `build/test/mocks/test/unit/test_calc/_t_/`
* Results: `build/test/results/test/unit/test_calc.pass`
* Logs from plugins and backtraces, such as
  `build/artifacts/valgrind/test/unit/test_calc.log` or
  `build/logs/test/test/unit/test_calc/<test case>.gdb.log`

Within a test’s directory, each object sits at its source’s own path from your
project’s root, so same-named sources never share a path. `src/drivers/uart.c`
compiles to `build/test/out/test/unit/test_calc/_t_/src/drivers/uart.o`. Preprocessed
files and dependency files follow the same layout, and a release build places its
objects the same way below `build/release/out/`. Mocks sit below their test’s own
mock directory, and runners and Unity, CMock, and CException objects sit directly in
the test’s directory.

A long `:paths` root gives way to a short name in build paths. A root far outside
your project, such as a vendor’s include directory, or one nested deep inside it,
is written as its own directory name and 8 hexadecimal digits, and everything below
the root keeps its path. With `../../../Keil_v5/ARM/CMSIS/Include` among your
`:paths`, a preprocessed copy of `Include/cmsis_os2.h` lands at
`build/test/preprocess/files/<test>/_t_/directives_only/raw/_Include_3F2A91C0/cmsis_os2.h`.
A root is shortened only when its short name is shorter than its own path, so roots
such as `src/` and `test/` are unchanged. `build/build_roots.yml` lists each shortened
root and its short name, and `--verbosity=debug` logs them. Test names never change.

A test or source outside your project, and outside every shortened root, keeps its
whole path. Each `..` becomes `_up_`, so `../shared/test/test_io.c` is named
`_up_/shared/test/test_io`. A path
with no relative form, such as one on another Windows drive, sits beneath `_abs_`,
and a file of the running Ceedling installation outside your project, such as a
plugin’s source, beneath `_ceedling_`. None of these reaches outside the build
directory. A directory of your project that is itself named like one of these, or like a
shortened root, gains a leading `_` (e.g. `__up_/`), so it never shares a name with
a path outside your project. In a test build, a directory named `_t_` gains one too,
so it never ends a test’s name. A release build places it as it is.

Two tests share a name only if their paths differ in extension alone (e.g.
`test_a.c` and `test_a.cpp`). A build that includes either test stops with an
error naming both files. Two sources that would build to one file stop a build the
same way.

### Source & mock files to compile and link

Ceedling knows what files to compile and link into each individual
test executable by way of the `#include` list contained in each
test file and optional test directive macros.

The `#include` list directs Ceedling in two ways:

1. Any C source files in the configured project directories
   corresponding to `#include`d header files will be compiled and 
   linked into the resulting test fixture executable.
1. If you are using mocks, header files with your project’s mock
   [prefix](../configuration/reference/cmock.md#mock_prefix) and
   [suffix](../configuration/reference/cmock.md#mock_suffix)
   (e.g. `mock_foo.h`, with no suffix) direct Ceedling to find the
   source header file (e.g. `foo.h`), generate a mock from it, and
   compile & link that generated code into into the test executable 
   as well.

A mock is generated into the directory mirroring the header it came from, so two
same-named headers in different directories produce two mocks in different
directories. A single test file can mock both when it includes each mock through
its folder (e.g. `#include "folder/mock_foo.h"`), since each mock is then named 
by that folder.

Sometimes the source file you need to add to your test executable has
no corresponding header file — e.g. `file_abc.h` contains symbols 
present in `file_xyz.c`. In these cases, you can use the test 
directive macro `TEST_SOURCE_FILE(...)` to tell Ceedling to compile 
and link the desired source file into the test executable (see 
[macro documentation](build-directives.md)).

Conversely, sometimes you may need to remove from a test executable 
build a source file that corresponds to an `#include` directive in your
test file. A `TEST_SOURCE_FILE()` entry prefixed with a `-:` decorator 
removes a named file from a test‘s compile/link list. See 
[`TEST_SOURCE_FILE()` Subtractive Notation][test-source-file-subtractive]
for the full discussion.

That was a lot of information and many clauses in a very few 
sentences; the commented example test file code that follows in a 
bit will make it clearer.

### Test case functions & runner generation

By naming your test functions according to convention, Ceedling
will extract and collect into a generated test runner C file the 
appropriate calls to all your test case functions. This runner 
file handles all the execution minutiae so that your test file 
can be quite simple. As a bonus, you'll never forget to wire up 
a test function to be executed.

In this generated runner lives the `main()` entry point for the 
resulting test executable. There are no configurable options for 
the naming convention of your test case functions.

A test case function signature must have these elements:

1. `void` return
1. `void` parameter list
1. A function name prepended with lowercase "`test`".

In other words, a test function signature should look like this: 
`void test<any_name_you_like>(void)`.

## Test preprocessing

### Background and overview

Ceedling and CMock are advanced tools that both perform fairly sophisticated
parsing.

However, neither of these tools fully understands the entire C language,
especially C’s preprocessing statements.

Ceedling’s preprocessing features rely on `gcc`’s preprocessing mode to strip 
down / expand test files and headers to their raw code content that can then 
be parsed as text by Ceedling and CMock. These tools must be in your search 
path if Ceedling’s preprocessing is enabled.

See the [`:project` ↳ `:use_test_preprocessor`][project-settings] project 
configuration setting.

!!! warning
    Ceedling’s test preprocessing abilities are directly tied to the features and 
    output of `gcc`. The default tool definitions for these should not be 
    redefined for other toolchains. Future Ceedling improvements will allow for a 
    plugin-style ability to use your own tools in this highly specialized capacity.

### Preprocessing for include directives

In order for Ceedling to do its job, it needs an accurate picture of `#include`
directives used by mockable headers and test files. For simple projects, this can
be done with simple text scanning.

For projects with conditional compilation (e.g. `#ifdef`) around include 
directives or include directives with macros as targets, preprocessing is required.
Ceedling uses various passes of preprocessor modes to successfully extract
`#include` directives.

A test file’s `#include` directives are extracted with the preprocessor only when
test files are preprocessed, with `:use_test_preprocessor` set to `:tests` or `:all`.
With `:mocks`, only mockable headers are preprocessed, and a test file’s
`#include` directives come from text scanning.

### Preprocessing for tests and mocks

If your test files rely on macros and `#ifdef` conditionals used in certain
ways (see examples below), there’s a chance that Ceedling will break on trying
to process your test files, or, alternatively, your test suite will build but 
not execute as expected.

Similarly, generating mocks of header files with macros and `#ifdef`
conditionals around or in function signatures can get weird. Of course, it’s 
often in sophisticated projects with complex header files that mocking is most 
desired in the first place.

Ceedling includes an optional ability to preprocess the following files before 
then extracting test cases and functions to be mocked with text parsing.

1. Your test files, or
1. Mockable header files, or
1. Both of the above 

### Preprocessing for Partials

When [Partials][partials] are enabled, Ceedling expands the use of preprocessing
beyond only include directives, mockable headers, and test files to partialized
source files as well. In order to extract and surgically alter your source code
to become a generated Partial, your source code must be run through various passes
of preprocessig to resolve conditional compilation, expand macros, etc.

!!! note
    The use of Partials automatically enables test preprocessing regardless of 
    your configuration setting and logs the setting update.

### Fallback test build preprocessing

Ceedling depends on the GNU Compiler Collection (`gcc`) for many of its advanced 
features (such as in the preceding sections).

Older versions of `gcc` or `clang` standins may not support certain preprocessing
features Ceedling requires. Ceedling probes for those features; if they are not 
found then Ceedling falls back to a simpler, best-effort
[fallback preprocessing][fallback-preprocessing].

Fallback preprocessing is a best effort with no guarantees. It is not as capable 
as full preprocessing, but it can usually handle the most common preprocessing 
needs (i.e. conditional compilation). Ceedling does what it can to find and log 
issues related to inadequate preprocessing before you get to mysterious 
compilation errors.

!!! tip "Fallback preprocessing for faster test builds"
    Ceedling’s internal [fallback preprocessing mode can be forced][fallback-preprocessing],
    and, for **_some_** projects this can be a shortcut to running advanced 
    Ceedling features such as Partials with faster builds.

    **_If using Partials, there’s a good chance your code is too complex for fallback preprocessing._**

[project-settings]: ../configuration/reference/project.md
[partials]: partials/index.md
[fallback-preprocessing]: ../configuration/reference/test-build.md#preprocess_force_fallback

### Limitations & gotchas

#### Preprocessing limitations cheatsheet

Ceedling’s preprocessing abilities are generally quite useful — especially in 
projects with multiple build configurations for different feature sets or 
multiple targets, legacy code that cannot be refactored, and complex header 
files provided by vendors.

However, best applying Ceedling’s preprocessing abilities requires understanding 
how the feature works, when to use it, and its limitations.

At a high level, Ceedling’s preprocessing is applicable for cases where macros 
or conditional compilation preprocessing statements (e.g. `#ifdef`):

* Generate or hide/reveal your test files' `#include` statements.
* Generate or hide/reveal your test files' test case function signatures 
  (e.g. `void test_foo()`).
* Generate or hide/reveal mockable header files' `#include` statements.
* Generate or hide/reveal header files' mockable function signatures.

!!! note
    You do not necessarily need to enable Ceedling’s preprocessing only
    because you have preprocessing statements in your test files or mockable
    header files. The feature is only truly needed if your project meets the 
    conditions above.

The sections that follow flesh out the details of the bulleted list above.

#### Preprocessing gotchas

##### `TEST_INCLUDE_PATH()` incompatibe with `#ifdef`

!!! note
    The build directive macro `TEST_INCLUDE_PATH()`, available as of Ceedling 
    1.0.0, is incompatible with enclosing conditional compilation C preprocessing 
    statements.

Wrapping `TEST_INCLUDE_PATH()` in conditional compilation statements 
(e.g. `#ifdef`) will not behave as you expect. This macro is used as a marker
for advanced abilities discovered by Ceedling parsing a test file as plain text.
Whether or not Ceedling preprocessing is enabled, Ceedling will always discover 
this marker macro in the plain text of a test file.

Why is `TEST_INCLUDE_PATH()` incompatible with `#ifdef`? Well, it’s because of
a cyclical dependency that cannot be resolved. In order to perform test 
preprocessing, we need a full complement of `#include` search paths. These 
could be provided, in part, by `TEST_INCLUDE_PATH()`. But, if we allow 
`TEST_INCLUDE_PATH()` to be placed within conditional compilation C 
preprocessing statements, our search paths may be different after test 
preprocessing! The only solution is to disallow this and scan a test file as
plain text looking for this macro at the beginning of a test build.

**_Notes:_**

* `TEST_SOURCE_FILE()` _can_ be placed within conditional compilation
  C preprocessing statements.
* `TEST_INCLUDE_PATH()` & `TEST_SOURCE_FILE()` can be “hidden” from Ceedling’s
  text scanning with traditional C comments.

### Test file preprocessing

When preprocessing is enabled for test files, Ceedling will expand preprocessor
statements in test files before extracting `#include` conventions and test case 
signatures. That is, preprocessing output is used to generate test runners 
and assemble the components of a test executable build.

!!! tip "Preprocessing not needed inside test functions"
    Conditional directives _inside_ test case functions generally do not require
    Ceedling’s test preprocessing ability. Assuming your code is correct, the C
    preprocessor within your toolchain will do the right thing for you in your
    test build. Read on for more details and the other cases of interest.

Test file preprocessing by Ceedling is applicable primarily when conditional
preprocessor directives generate the `#include` statements for your test file
and/or generate or enclose full test case functions. Ceedling will not be able 
to properly discover your `#include` statements or test case functions unless 
they are plainly available in an expanded, raw code version of your test file. 
Ceedling’s preprocessing abilities provide that expansion.

#### Examples of when Ceedling preprocessing **_is_** needed for test files

Generally, Ceedling preprocessing is needed when:

1. `#include` directives targets are macros
1. `#include` statements are conditionally present due to `#ifdef` statements
1. Test case function signatures are generated by macros
1. Test case function signatures are conditionaly present due to `#ifdef` statements

```c
// #include directive targeting a macor
#include INCLUDE_STATEMENT_MAGIC("header_file")
```
```c
// Test file scanning will always see this #include statement
#ifdef BUILD_VARIANT_A
#include "mock_FooBar.h"
#endif
```
```c
// Test runner generation scanning will see the test case function signature and think this test case exists in every build variation
#ifdef MY_SUITE_BUILD
void test_some_test_case(void) {
   TEST_ASSERT_EQUALS(...);
}
#endif
```
```c
// Test runner generation will not recognize this as a test case when scanning the file
void TEST_CASE_MAGIC("foo_bar_case") {
   TEST_ASSERT_EQUALS(...);
}
```

#### Where the macros deciding an `#include` come from

With test preprocessing, a conditional `#include` (item 2 above) is decided by the same
macros your compiler will see, wherever they are defined. A macro may come from your
project’s `:defines`, from the test file itself, or from a header the test file includes.
That header can even be one the test file mocks, since a mock includes its real header.

```c
// config.h
#define FEATURE_X_ENABLED
```
```c
// test_feature.c
#include "mock_config.h"     // The mock includes config.h, defining FEATURE_X_ENABLED

#ifdef FEATURE_X_ENABLED
#include "mock_feature_x.h"  // Ceedling finds and generates this mock
#endif
```

!!! warning
    One combination is out of reach. An `#include` whose target is a macro (item 1
    above) cannot name a mock when only a header defines that macro. Define the macro
    under `:defines` ↳ `:test` instead, so the test file sees it directly.

```c
// config.h
#define FEATURE_MOCK "mock_feature_x.h"
```
```c
// test_feature.c
#include "config.h"
#include FEATURE_MOCK  // Ceedling cannot find this mock
```

#### Examples of when test preprocessing is **_not_** needed for test files

```c
// Code inside a test case is simply code that your toolchain will expand and build as you desire
// You can manage your compile time symbols with the :defines section of your project configuration file
void test_some_test_case(void) {
#ifdef BUILD_VARIANT_A
   TEST_ASSERT_EQUALS(...);
#endif

#ifdef BUILD_VARIANT_B
   TEST_ASSERT_EQUALS(...);
#endif
}
```

### Header file preprocessing

When preprocessing is enabled for mocking, Ceedling will expand preprocessor 
statements in header files before generating mocks from them. CMock requires
a clear look at function definitions and types in order to do its work.

Header files with preprocessor directives and conditional macros can easily
obscure details from CMock’s limited C parser. Advanced C projects tend
to rely on preprocessing directives and macros to accomplish everything from
build variants to OS calls to register access to managing proprietary language
extensions.

Mocking is often most useful in complicated codebases. As such Ceedling’s 
preprocessing abilities tend to be quite necessary to properly expand header
files so CMock can parse them.

#### Examples of when Ceedling preprocessing **_is_** needed for mockable headers

Generally, Ceedling preprocessing is needed when:

1. Function signatures are formed by macros
1. Function signatures are conditionaly present due to surrounding `#ifdef` 
   statements
1. Macros expand to become function decorators, return types, or parameters 

**_Important Notes:_**

* Sometimes CMock’s parsing features can be configured to handle scenarios
  that fall within (3) above. CMock can match and remove most text strings,
  match and replace certain text strings, map custom types to mockable 
  alternatives, and be extended with a Unity helper to handle complex and 
  compound types. See [CMock]’s documentation for more.

* Test preprocessing causes any macros or symbols in a mockable header to 
  "disappear" in the generated mock. It’s quite common to have needed symbols
  or macros in a header file that do not directly impact the function 
  signatures to be mocked. This can break compilation of your test suite.

  Possible solutions to this problem include:

    1. Move symbols and macros in your header file that do not impact function 
      signatures to another source header file that will not be filtered
      by Ceedling’s header file preprocessing.
    1. If (1) is not possible, you may duplicate the needed symbols and macros
      in a header file that is only available in your test build search paths
      and include it in your test file.

```c
// Header file scanning will see this function signature but mistakenly mock the name of the macro
void FUNCTION_SIGNATURE_MAGIC(...);
```

```c
// Header file scanning will always see this function signature
#ifdef BUILD_VARIANT_A
unsigned int someFunction(void);
#endif
```

```c
// Header file scanning will either fail for this function signature or extract erroneous type names
INLINE_MAGIC RETURN_TYPE_MAGIC someFunction(PARAMETER_MAGIC);
```

## Duration reporting

### Logged run times

Ceedling logs two execution times for every project run.

It first logs the set up time necessary to process your project file, parse code
files, build an internal representation of your project, etc. This duration does
not capture the time necessary to load the Ruby runtime itself.

```
Ceedling set up completed in 223 milliseconds
```

Secondly, each Ceedling run also logs the time necessary to run all the tasks 
you specify at the command line.

```
Ceedling operations completed in 1.03 seconds
```

### Test suite & executable durations

A test suite comprises one or more Unity test executables (see 
[Anatomy of a Test Suite](test-suite-anatomy.md)). Ceedling times indvidual Unity 
test executable run durations. It also sums these into a total test suite 
execution time. These duration values are typically used in generating test 
reports via plugins.

Not all test report formats utilize duration values. For those that do, some
effort is usually required to map Ceedling duration values to a relevant test 
suite abstraction within a given test report format.

Because Ceedling can execute builds with multiple threads, care must be taken
to interpret test suite duration values — particularly in relation to 
Ceedling’s logged run times.

In a multi-threaded build it’s quite common for the logged Ceedling project run
time to be less than the total suite time in a test report. In multi-threaded 
builds on multi-core machines, test executables are run on different processors
simultaneously. As such, the total on-processor time in a test report can 
exceed the operation time Ceedling itself logs to the console. Further, because
multi-threading tends to introduce context switching and processor scheduling 
overhead, the run duration of a test executable may be reported as longer than
a in a comparable single-threaded build.

### Test case run times

Individual test case exection time tracking is specifically a [Unity] feature 
(see its documentation for more details). If enabled and if your platform 
supports the time mechanism Unity relies on, Ceedling will automatically 
collect test case time values — generally made use of by test report plugins.

To enable test case duration measurements, they must be enabled as a Unity
compilation option. Add `UNITY_INCLUDE_EXEC_TIME` to Unity’s compilation
symbols (`:unity` ↳ `:defines`) in your Ceedling project file (see example
below). Unity test case durations as reported by Ceedling default to 0 if the
compilation option is not set.

```yaml
:unity:
  :defines:
    - UNITY_INCLUDE_EXEC_TIME
```

_NOTE:_ Most test cases are quite short, and most computers are quite fast. As
 such, Unity test case execution time is often reported as 0 milliseconds as
 the CPU execution time for a test case typically remains in the microseconds
 range. Unity would require special rigging that is inconsistently available
 across platforms to measure test case durations at a finer resolution.

## Dependency tracking

Ceedling only regenerates, compiles, links, or runs an element of the build
pipeline if a change in the dependency tree requires it. This includes “deep
dependencies” wherein a change in a header file several nested layers deep in
`#include` statements correctly triggers a rebuild of every test executable
that depends on it, directly or indirectly.

This is called a delta build. Delta builds are automatic, need no
configuration, and complement Ceedling’s parallel build steps for further
build time speedups. See [Delta Builds](../getting-started/builds.md) for the
full picture, including how test result caching works and the
`--force-test-rerun` flag.

## Build output

Ceedling requires a top-level build directory for all the stuff
that it, the accompanying test tools, and your toolchain generate.
That build directory’s location is configured in the top-level 
`:project` section of your configuration file (discussed in the
[configuration reference](../configuration/index.md)). There
can be a ton of generated files. By and large, you can live a full
and meaningful life knowing absolutely nothing at all about
the files and directories generated below the root build directory.

As noted already, it’s good practice to add your top-level build
directory to source control but nothing generated beneath it.
you'll spare yourself headache if you let Ceedling delete and
regenerate files and directories in a non-versioned corner
of your project’s filesystem beneath the top-level build directory.

The `artifacts/` directory is the one and only directory you may
want to know about beneath the top-level build directory. The
subdirectories beneath `artifacts` will hold your binary release
target output (if your project is configured for release builds)
and will serve as the conventional location for plugin output.
This directory structure was chosen specifically because it
tends to work nicely with Continuous Integration setups that
recognize and list build artifacts for retrieval / download.

## Build errors, test failures

### Errors vs. Failures

Ceedling will run a specified build until an **_error_**. An error 
refers to a build step encountering an unrecoverable problem. Files 
not found, nonexistent paths, compilation errors, missing symbols, 
plugin exceptions, etc. are all errors that will cause Ceedling 
to immediately end a build.

A **_failure_** refers to a test failure. That is, an assertion of 
an expected versus actual value failed within a unit test case. 
A test failure will not stop a build. Instead, the suite will run 
to completion with test failures collected and reported along with 
all test case statistics.

### Ceedling Exit Codes

In its default configuration, Ceedling terminates with an exit code 
of `1`:

* On any build error and immediately terminates upon that build 
   error.
* On any test case failure but runs the build to completion and
   shuts down normally.

This behavior can be especially handy in Continuous Integration 
environments where you typically want an automated CI build to break 
upon either build errors or test failures.

If this exit code convention for test failures does not work for you, 
no problem-o. You may be of the mind that running a test suite to 
completion should yield a successful exit code (even if tests failed).
Add the following to your project file to force Ceedling to finish a 
build with an exit code of 0 even upon test case failures.

```yaml
# Ceedling terminates with happy `exit(0)` even if test cases fail
:test_build:
   :graceful_fail: true
```

If you use the option for graceful failures in CI, you'll want to
rig up some kind of logging monitor that scans Ceedling’s test
summary report sent to `$stdout` and/or a log file. Otherwise, you
could have a successful build but failing tests.

### Test executable exit codes

Ceedling works by collecting multiple Unity test executables together 
into a test suite (more here: [Anatomy of a Test Suite](test-suite-anatomy.md)).

A Unity test executable’s exit code is the number of failed tests. An
exit code of `0` means all tests passed while anything larger than zero
is the number of test failures.

Because of platform limitations on how big an exit code number can be
and because of the logical complexities of distinguishing test failure
counts from build errors or plugin problems, Ceedling conforms to a
much simpler exit code convention than Unity: `0` = 🙂 while `1` = ☹️.

[CMock]: http://github.com/ThrowTheSwitch/CMock
[Unity]: http://github.com/ThrowTheSwitch/Unity
[MSYS2]: https://www.msys2.org

<br/><br/>
