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
- An enclosing `#ifdef` or other conditional affects these macros in ways you may
  not expect. See [preprocessing gotchas](conventions.md#preprocessing-gotchas).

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

Name one source file per `TEST_SOURCE_FILE()`, by its path below one of your
[`:paths` ↳ `:source`](../configuration/reference/paths.md#paths-source)
directories. Enclose the path in quotation marks and use forward slashes. Use
the macro as many times as you need, one per line.

With `src/**` in `:paths` ↳ `:source`, each of these lines compiles and links
`src/drivers/uart.c`:

```c
TEST_SOURCE_FILE("drivers/uart.c")  // Below src/
TEST_SOURCE_FILE("uart.c")          // Below src/drivers/, which src/** also lists
```

The file must be in Ceedling’s source file collection. A path that leads to no
file there stops the build with an error. To see the collection, run
`ceedling files:source`. It lists each file by its path from the project root.
Leave the `:source` directory off the front to get the path to write.

**The first directory wins a tie.** If two `:source` directories hold a file at
the path, Ceedling compiles the one whose directory comes first in the list. It
logs a notice that names both files. To use the other, write more of its path or
list its directory first.

#### Other ways to write the path

Ceedling also reads a path in these other ways:

- **From the test file.** A path that climbs with `..`, such as
  `TEST_SOURCE_FILE("../src/drivers/uart.c")`, starts at the test file’s own 
  directory. Ceedling compiles exactly the file it names, as it does for an 
  absolute path.
- **From the project root.** `TEST_SOURCE_FILE("src/drivers/uart.c")` compiles 
  that file. Ceedling logs a notice that says how to write the path from a 
  `:source` directory, because a future release will stop the build at this path.
  To keep such paths as they are, add `.` to the end of `:paths` ↳ `:source`, so
  that other directories still come first. That also adds any source files in the
  project root itself.
- **By its end.** If no file is at the path, Ceedling looks for a source file
  whose own path ends the same way. With only `src/hal/drivers` in `:source`,
  `"drivers/uart.c"` compiles `src/hal/drivers/uart.c`. A path that starts at one
  of your header directories can match by the rest of the path, as
  `"inc/drv/uart.c"` matches `src/drv/uart.c`. Either way, Ceedling logs a notice
  that names the file it compiles and says that a future release will stop the
  build at this path.

#### Assembly and support files of the same name

If a C file and an assembly file in different directories share a name, the
extension you write decides between them. Ceedling logs a notice that names both
when it compiles the C file.

A support file needs no `TEST_SOURCE_FILE()`. Every test links each file in your
[`:paths` ↳ `:support`](../configuration/reference/paths.md#paths-support)
directories. If a support file has the same name as the source file you name,
Ceedling can compile the support file in its place. It logs a notice that names
both. A future release will compile the source file you name.

Support files are for extending Unity and CMock, not for replacing a source file.
To replace a source file in one test, mock its header, drop the
`TEST_SOURCE_FILE()` that names the source, and take any support file of that
name out of `:support`.

### `TEST_SOURCE_FILE()` & the Header/Source Convention

`TEST_SOURCE_FILE()` takes precedence over Ceedling’s usual
[convention](conventions.md#source-mock-files-to-compile-and-link) of compiling
and linking the C file that corresponds by name to an `#include`d header. If your
test file both `#include`s `uart.h` and names a `uart.c`, Ceedling compiles the
`uart.c` you name and no other. This holds even when the `#include` alone matches
just one source file. The header itself is found as usual.

Ceedling logs a notice that names the file you chose, by its path from the project
root, and the header whose usual source it replaces.

### `TEST_SOURCE_FILE()` Subtractive Notation

A `-:` ahead of the path removes a file from a test executable’s build rather
than adding one. Use it when the header/source convention links a `.c` file that
does not belong in a particular test, such as one that duplicates symbols.

```c
TEST_SOURCE_FILE("-:drivers/uart.c")
```

The removal applies after every other source file is in the list, however it got
there. Ceedling logs a notice that names the removed file.

The path starts where any other `TEST_SOURCE_FILE()` path does. If the test 
does not link the file you name, Ceedling can remove a file of the same name 
that the test does link.

A `+:` ahead of the path is allowed and changes nothing. The two decorators are
those of [`:paths` list entries](../configuration/reference/paths.md#subtractive-entries).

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

Nearly every test executable needs at least one search path. That path can come
from a `:paths` ↳ `:include` entry in your project configuration or from
`TEST_INCLUDE_PATH()` in a test file.

See [Test build search paths](conventions.md#test-build-search-paths) for
Ceedling’s options and conventions, including the order of the search paths.

### `TEST_INCLUDE_PATH()` Usage

`TEST_INCLUDE_PATH()` only adds search paths. Its paths come ahead of the common
list in `:paths` ↳ `:include` of your project configuration, and they take its
place if you configure no list.

The argument for the `TEST_INCLUDE_PATH()` build directive macro is a single 
filepath as a string enclosed in quotation marks. Use forward slashes for 
path separators.

**_Note_**: The path is relative to the working directory from which you run
`ceedling`. If you change your working directory, you may need to update every
`TEST_INCLUDE_PATH()`.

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
