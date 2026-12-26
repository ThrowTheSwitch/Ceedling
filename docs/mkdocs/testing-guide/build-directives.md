# Build Directive Macros

## Overview of Build Directive Macros

Ceedling supports a small number of build directive macros. At present,
these macros are only for use in test files.

By placing these macros in your test files, you may control aspects of an 
individual test executable’s build from within the test file itself.

These macros are actually defined in Unity, but they evaluate to empty 
strings. That is, the macros do nothing and only serve as text markers for 
Ceedling to parse. But, by placing them in your test files they 
communicate instructions to Ceedling when scanned at the beginning of a 
test build.

**_Notes:_**

- Since these macros are defined in _unity.h_, it’s essential to 
  `#include "unity.h"` before making use of them in your test file. 
  Typically, _unity.h_ is referenced at or near the top of a test file
  anyhow, but this is an important detail to call out.
- **`TEST_SOURCE_FILE()` and `TEST_INCLUDE_PATH()`, new in Ceedling 
  1.0.0, are incompatible with enclosing conditional compilation C 
  preprocessing statements.** See
  [Ceedling’s preprocessing documentation](conventions.md#preprocessing-gotchas) 
  for more details.

## `TEST_SOURCE_FILE()`

### `TEST_SOURCE_FILE()` Purpose

The `TEST_SOURCE_FILE()` build directive allows the simple injection of 
a specific source file into a test executable’s build.

The Ceedling [convention](conventions.md) of compiling and linking 
any C file that corresponds in name to an `#include`d header file does 
not always work. A given source file may not have a header file that 
corresponds directly to its name. In some specialized cases, a source 
file may not rely on a header file at all.

Attempting to `#include` a needed C source file directly is both ugly and
can cause various build problems with duplicated symbols, etc.

`TEST_SOURCE_FILE()` is the way to cleanly and simply add a given C file
to the executable built from a test file. `TEST_SOURCE_FILE()` is also one 
of the best methods for adding an assembly file to the build of a given 
test executable—if assembly support is enabled for test builds.

### `TEST_SOURCE_FILE()` Usage

The argument for the `TEST_SOURCE_FILE()` build directive macro is a 
single filename or filepath as a string enclosed in quotation marks. Use
forward slashes for path separators. The filename or filepath must be 
present within Ceedling’s source file collection.

Start the path at one of your [`:paths` ↳ `:source`](../configuration/reference/paths.md#paths-source)
directories. With `src/**` in that list, each of these lines compiles and links
`src/drivers/uart.c`:

```c
TEST_SOURCE_FILE("drivers/uart.c")  // Below src/
TEST_SOURCE_FILE("uart.c")          // Below src/drivers/, which src/** also lists
```

If two of the directories hold a file at the path, Ceedling compiles the one
whose directory comes first in the list. It logs a notice that names both files.
To use the other, list its directory first or write more of its path.

Ceedling also reads a path in these other ways:

- **From the project root.** `TEST_SOURCE_FILE("src/drivers/uart.c")` compiles 
  that file. Ceedling logs a notice that says how to write the path from a 
  `:source` directory. To keep such paths as they are, add `.` to the end of 
  `:paths` ↳ `:source`, so that other directories still come first. That also 
  adds any source files in the project root itself.
- **From the test file.** A path that climbs with `..`, such as
  `TEST_SOURCE_FILE("../src/drivers/uart.c")`, starts at the test file’s own 
  directory. Ceedling compiles exactly the file it names, as it does for an 
  absolute path.
- **By its end.** If no file is at the path, Ceedling looks for a file whose path
  ends the same way. Failing that, it can take a file that shares only the
  filename. Either way it logs a notice that names the file it compiles.

If a C file and an assembly file in different directories share a name, the
extension you write decides between them. Ceedling logs a notice that names both
when it compiles the C file.

Every test links each file in your `:paths` ↳ `:support` directories, so a support
file needs no `TEST_SOURCE_FILE()`. Support files are for extending Unity and CMock,
not for replacing a source file. If one has the same name as the source file you
name, Ceedling can compile the support file in its place and log a notice that names
both. To replace a source file in one test, take the support file out of `:support`,
drop the `TEST_SOURCE_FILE()` that names the source, and mock the source’s header.

To understand your source file collection:

- See the documentation for project file configuration section 
  [`:paths`](../configuration/reference/paths.md).
- Dump a listing your project’s source files with the command line task
  `ceedling files:source`. It lists each file by its path from the project root.
  Leave the `:source` directory off the front to get the path to write.

Multiple uses of `TEST_SOURCE_FILE()` are perfectly fine. You'll likely
want one per line within your test file.

### `TEST_SOURCE_FILE()` & the Header/Source Convention

`TEST_SOURCE_FILE()` takes precedence over Ceedling’s usual convention of
compiling and linking whatever C file corresponds by name to an `#include`d
header. If your test file both `#include`s a header and separately names a
same-named source with `TEST_SOURCE_FILE()`, the directive’s own file is the
one compiled. Ceedling does not also compile whatever the header/source
convention would have found on its own.

Ceedling logs an informational notice naming the winning `TEST_SOURCE_FILE()`
entry and the `#include` it overrode, so the substitution is never silent.

See [Distinguishing same-named files](conventions.md#header-source-files)
for the full discussion of this and Ceedling’s other file-disambiguation
conventions.

### `TEST_SOURCE_FILE()` Subtractive Notation

A `TEST_SOURCE_FILE()` entry can also be prefixed with `-:` to remove a
named file from a test executable’s compile/link list outright, rather
than add one. This uses the same `+:` / `-:` convention available for
[`:paths` list entries](../configuration/reference/paths.md#subtractive-entries).

Unlike the override behavior above that only modifies the header/source 
convention for same-named files, a `-:` decorated entry applies to the fully 
assembled list for a test. It removes the named file regardless of how 
that file was added to the list and acts only after every other source 
has already been added to the list.

The path starts where any other `TEST_SOURCE_FILE()` path does. If the test 
does not link the file you name, Ceedling can remove a file of the same name 
that the test does link.

This is useful whenever Ceedling’s convention of compiling and linking any
`.c` file matching an `#include`d header’s name pulls in a file that
should not be part of a particular test executable. Certain splits of 
headers, source, and arranging of symbols can lead to duplicate symbols
if Ceedling’s convention operates without intervention.

As with the override behavior, Ceedling logs an informational notice
naming the removed file, so a `-:` entry is never silent.

Like in `:paths` entries, a `+:` decorator is assumed. That is omitting any
decorator yields an additive file path. The `+:` decorator is available
solely for formatting or self-documentation purposes.

### `TEST_SOURCE_FILE()` Example

```c
/*
 * Test file test_mycode.c to exercise functions in mycode.c.
 */
 
#include "unity.h"    // Contains TEST_SOURCE_FILE() definition
#include "support.h"  // Needed symbols and macros
//#include "mycode.h" // Header file corresponding to mycode.c by convention does not exist

// Tell Ceedling to compile and link mycode.c as part of the test_mycode executable
// With src/** in :paths ↳ :source, this names src/foo/bar/mycode.c
TEST_SOURCE_FILE("foo/bar/mycode.c")

// --- Unit test framework calls ---

void setUp(void) {
  ...
}

void test_MyCode_FooBar(void) {
  ...
}
```

## `TEST_INCLUDE_PATH()`

### `TEST_INCLUDE_PATH()` Purpose

The `TEST_INCLUDE_PATH()` build directive allows a header search path to
be injected into the build of an individual test executable.

Unless you have a pretty funky C project, generally at least one search path entry
is necessary for every test executable build. That path can come from a `:paths`  
↳ `:include` entry in your project configuration or by using `TEST_INCLUDE_PATH()` 
in a test file.

Please see [Configuring Your Header File Search Paths](conventions.md#test-build-search-paths)
for an overview of Ceedling’s options and conventions for header file search paths.

### `TEST_INCLUDE_PATH()` Usage

`TEST_INCLUDE_PATH()` entries in your test file are only an additive customization.
The path will be added to the base / common path list specified by 
`:paths`  ↳ `:include` in the project file. If no list is specified in your project 
configuration, `TEST_INCLUDE_PATH()` entries will comprise the entire header search 
path list.

The argument for the `TEST_INCLUDE_PATH()` build directive macro is a single 
filepath as a string enclosed in quotation marks. Use forward slashes for 
path separators.

**_Note_**: At present, a limitation of the `TEST_INCLUDE_PATH()` build directive 
macro is that paths are relative to the working directory from which you are 
executing `ceedling`. A change to your working directory could require updates to 
the path arguments of dall instances of `TEST_INCLUDE_PATH()`.

Multiple uses of `TEST_INCLUDE_PATH()` are perfectly fine. You'll likely want one 
per line within your test file.

### `TEST_INCLUDE_PATH()` Example

```c
/*
 * Test file test_mycode.c to exercise functions in mycode.c.
 */

#include "unity.h"    // Contains TEST_INCLUDE_PATH() definition
#include "somefile.h" // Needed symbols and macros

// Add the following to the compiler’s -I search paths used to
// compile all components comprising the test_mycode executable.
TEST_INCLUDE_PATH("foo/bar/")
TEST_INCLUDE_PATH("/usr/local/include/baz/")

// --- Unit test framework calls ---

void setUp(void) {
  ...
}

void test_MyCode_FooBar(void) {
  ...
}
```

<br/><br/>
