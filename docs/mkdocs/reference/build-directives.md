# Test Build Directive Macros Reference

For detailed usage guidance, purpose explanations, and examples for these
macros, see [Test Build Directive Macros](../testing-guide/build-directives.md).

Both macros are defined in `unity.h` and evaluate to empty strings at compile
time — they serve only as text markers for Ceedling's scanner. `#include "unity.h"`
must appear above their use in a test file.

!!! warning "Conditional preprocessor blocks"
    An enclosing `#ifdef` or other conditional affects these macros in ways you may
    not expect. See [preprocessing gotchas](../testing-guide/conventions.md#preprocessing-gotchas).

## `TEST_SOURCE_FILE("filepath")`

Inject a specific source file into a test executable's build. Use this when
a source file has no corresponding header file that Ceedling can discover by
convention, or when you need to explicitly include an assembly file (`.s`) in
a test build that has assembly support enabled.

- Argument: a filepath string using forward slashes
- The path starts at one of your `:paths` ↳ `:source` directories, and the file
  must exist within Ceedling's source file collection. See
  [`TEST_SOURCE_FILE()` Usage](../testing-guide/build-directives.md#test_source_file-usage)
  for the other ways to write the path and for ties between files.
- Multiple uses per test file are allowed, one per line

A `-:` ahead of the filepath
[removes the file](../testing-guide/build-directives.md#test_source_file-subtractive-notation)
from the test executable's build.

## `TEST_INCLUDE_PATH("path")`

Add a header search path to an individual test executable's build. The path
supplements the `:paths` ↳ `:include` entries from your project file and
[comes ahead of them](../testing-guide/conventions.md#test-build-search-paths).

- Argument: a path string using forward slashes
- Paths are relative to the working directory from which `ceedling` is executed
- Multiple uses per test file are allowed, one per line

<br/><br/>
