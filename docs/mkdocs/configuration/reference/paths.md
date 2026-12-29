# `:paths`

**Paths for build tools and building file collections**

Ceedling relies on various path and file collections to do its work. File
collections are automagically assembled from paths, matching globs / wildcards,
and file extensions. See [project configuration `:extension`](extension.md).

Entries in `:paths` help create directory-based bulk file collections. The
`:files` configuration section is available for filepath-oriented tailoring of
these bulk file collections.

Entries in `:paths` ↳ `:include` also specify compilation search paths for 
header files.

!!! tip
    Files in different directories can share a filename. Ceedling
    [tells them apart by their paths](../../testing-guide/conventions.md#distinguishing-same-named-files).

All of the configuration subsections that follow default to empty lists. In
YAML, list items can be comma separated within brackets or organized per line
with a dash. An empty list can only be denoted as `[]`. Typically, you will see
Ceedling project files use lists broken up per line.

```yaml
:paths:
  :support: []    # Empty list (internal default)
  :source:
    - files/code  # Typical list format

```

!!! warning "Mixin order controls path list order"
    If you use Mixins to build up path lists in your project configuration,
    the merge order of those Mixins dictates the order of your path lists.
    The order of [`:paths` ↳ `:include`](#paths-include) decides which header a
    build finds. The order of [`:paths` ↳ `:source`](#paths-source) decides
    between same-named source files in a test build.

## Example `:paths` YAML

!!! note "Path standardization"
    Ceedling standardizes paths for you. Internally, all paths use forward
    slash `/` path separators (including on Windows) and trailing path 
    separators are cleaned up. This should have no impact on your project
    regardless of platform, but you will see the effects in logging.

### Simple entries

```yaml
:paths:
  # All <dirs>/*.<source extension> => test/release compilation input
  :source:
    - project/src/            # Resulting source list has just two relative directory paths
    - project/aux             # (Traversal goes no deeper than these simple paths)

  # All <dirs> => compilation search paths + mock search paths
  :include:                   # All <dirs> => compilation input
    - project/src/inc         # Include paths are subdirectory of src/
    - /usr/local/include/foo  # Header files for a prebuilt library at fully qualified path

  # All <dirs>/<test prefix>*.<source extension> => test compilation input + test suite executables
  :test:                
    - ../tests                # Tests have parent directory above working directory
```

### Common globs with subtractive entries

```yaml
:paths:
  :source:              
    - +:project/src/**    # Recursive glob yields all subdirectories of any depth plus src/
    - -:project/src/exp   # Exclude experimental code in exp/ from release or test builds
                          # `+:` is decoration for pretty alignment; only `-:` changes a list

  :include:
    - +:project/src/**/inc   # Include every subdirectory inc/ beneath src/
    - -:project/src/exp/inc  # Remove header files subdirectory for experimental code
```

### Advanced entries with globs and string expansion

```yaml
:paths:
  :test:                             
    - test/**/f???             # Every 4 character "f-series" subdirectory beneath test/

  :my_things:                  # Custom path list
    - "#{PROJECT_ROOT}/other"  # Inline Ruby string expansion using Ceedling global constant
```

```yaml
:paths:
  :test:                             
    - test/{foo,b*,xyz}  # Path list will include test/foo/, test/xyz/, and any subdirectories 
                         # beneath test/ beginning with 'b', including just test/b/
```

Globs and inline Ruby string expansion can require trial and error to arrive at
your intended results. Ceedling provides as much validation of paths as is
practical.

!!! tip "Troubleshooting paths"
    * Use the `ceedling paths:*` and `ceedling files:*` command line tasks to 
      verify your settings. (Here `*` is shorthand for `test`, `source`, `include`,
      etc. Confusing? Sorry.)
    * `ceedling dumpconfig` can also help your troubleshoot your configuration. 
      This application command causes Ceedling to fully process your configuration
      (e.g. Mixins, any string expansion, etc.) and write the result to another 
      YAML file for your inspection.

## `:paths` ↳ `:test`

All C files containing unit test code.

!!! note "Test suite configuration requirement"
    `:paths` ↳ `:test` is one of the handful of configuration values that must 
    be set for a test suite.

**Default**: `[]` (empty)

## `:paths` ↳ `:source`

All C files containing release code (code to be tested).

The order of this list matters in a test build. Where a
[`TEST_SOURCE_FILE()`](../../testing-guide/build-directives.md#test_source_file-usage)
path or an `#include`d header matches several source files, the file whose
directory comes first wins, and Ceedling logs a notice that names the others.

!!! note "Build configuration requirement"
    `:paths` ↳ `:source` must be set for any build — release build or test suite —
    to run.

**Default**: `[]` (empty)

## `:paths` ↳ `:support`

C files that extend or customize Unity and CMock, such as a
[Unity helper](cmock.md#unity_helper_path) with assertions for your own types.

Every test executable links each source file in these directories, so keep
only files here that every test can use. These directories also
[come ahead of `:paths` ↳ `:include`](../../testing-guide/conventions.md#test-build-search-paths)
among a test’s search paths, so a header here is found before one of the same
name in your code. For example, a header with only the few signatures you need
from a large library API keeps the mock generated from it small.

**Default**: `[]` (empty)

## `:paths` ↳ `:include`

The locations of your header files. If your header files are intermixed with
source files, you must duplicate some or all of your `:paths` ↳ `:source`
entries here.

A search path reaches the headers in directories below it through the path an
`#include` names, as your compiler does. With `src/` listed,
`#include "drivers/uart.h"` and `#include "drivers/mock_uart.h"` both find
`src/drivers/uart.h`. A glob such as `src/**` is needed only for an `#include`
that names a header below `src/` by its filename alone.

In its simplest use, this list holds every directory with your project’s header
files. If that makes compiler command lines too long, keep a common, base list
here and extend it for individual tests with the
[`TEST_INCLUDE_PATH(...)` build directive macro][test-include-path-macro].

See [Test build search paths][header-file-search-paths] for these options and
for the order in which a test build searches this list and others.

[header-file-search-paths]: ../../testing-guide/conventions.md#test-build-search-paths
[test-include-path-macro]: ../../testing-guide/build-directives.md#test_include_path

**Default**: `[]` (empty)

## `:paths` ↳ `:test_toolchain_include`

System header files needed by the test toolchain — should your compiler be
unable to find them, finds the wrong system include search path, or you need a
creative solution to a tricky technical problem.

Note that if you configure your own toolchain in the `:tools` section, this
search path is largely meaningless to you. However, this is a convenient way
to control the system include path should you rely on the default [GCC][GCC]
tools.

**Default**: `[]` (empty)

## `:paths` ↳ `:release_toolchain_include`

Same as preceding albeit related to the release toolchain.

**Default**: `[]` (empty)

## `:paths` ↳ `:libraries`

Library search paths. [See `:libraries` section][libraries].

[libraries]: libraries.md

**Default**: `[]` (empty)

## `:paths` ↳ `:<custom>`

Any paths you specify for custom list. List is available to tool configurations
and/or plugins. Note a distinction — the preceding names are recognized
internally to Ceedling and the path lists are used to build collections of
files contained in those paths. A custom list is just that — a custom list of
paths.

## `:paths` configuration options & notes

1. A path can be absolute (fully qualified) or relative. A relative path is relative to
   the working directory, where you run `ceedling`, not to your project file’s
   directory. For a project file named with `--project` from another directory, write
   its paths relative to that other directory.
1. `~` at the start of a path names your home directory. `~user` is a directory named
   `~user`.
1. A path reached through a symlink names the place the symlink leads to, so two
   entries reaching one directory collect it once. Directories found below an entry
   keep the spelling they are found by, as an `#include` reaches them.
1. An entry based above the build root, such as `./**` or `../**`, collects nothing
   from it. An entry within the build root collects from it with a warning, but no entry
   collects from the directories Ceedling and its plugins create, such as `test/`,
   `release/`, `vendor/`, and `artifacts/` below the build root, or the mocks directory.
1. A path can include a glob matcher (more on this below).
1. A path can use [inline Ruby string expansion][inline-ruby-string-expansion].
1. Subtractive paths are possible and useful. See the documentation below.
1. Path order beneath a subsection (e.g. `:paths` ↳ `:include`) is preserved
   when the list is iterated internally or passed to a tool.

## `:paths` Globs

Globs are effectively fancy wildcards. They are not as capable as full regular
expressions but are easier to use. Various OSs and programming languages
implement them differently.

For a quick overview, see this [tutorial][globs-tutotrial].

Ceedling supports globs so you can specify patterns of directories without the
need to list each and every required path.

Ceedling `:paths` globs operate similarly to [Ruby globs][ruby-globs] except
that they are limited to matching directories within `:paths` entries and not
also files. In addition, Ceedling adds a useful convention with certain uses of
the `*` and `**` operators.

Glob operators include the following: `*`, `**`, `?`, `[-]`, `{,}`.

* `*`
    * When used within a character string, `*` is simply a standard wildcard.
    * When used after a path separator, `/*` matches all subdirectories of depth
      1 below the parent path, not including the parent path.
* `**`: All subdirectories recursively discovered below the parent path, not
  including the parent path. This pattern only makes sense after a path
  separator `/**`.
* `?`: Single alphanumeric character wildcard.
* `[x-y]`: Single alphanumeric character as found in the specified range.
* `{x, y, ...}`: Matching any of the comma-separated patterns. Two or more
  patterns may be listed within the brackets. Patterns may be specific
  character sequences or other glob operators.

Special conventions:

* If a globified path ends with `/*` or `/**`, the resulting list of
  directories also includes the parent directory.

[globs-tutotrial]: http://ruby.about.com/od/beginningruby/a/dir2.htm
[ruby-globs]: https://ruby-doc.org/core-3.0.0/Dir.html#method-c-glob

## Subtractive entries

Globs are super duper helpful when you have many paths to list. But, what if a
single glob gets you 20 nested paths, but you actually want to exclude 2 of
those paths?

Must you revert to listing all 18 paths individually? No, my friend, we've got
you. Behold, subtractive paths.

Put simply, with an optional preceding decorator `-:`, you can instruct Ceedling
to remove certain directory paths from a collection after it builds that
collection.

By default, paths are additive. For pretty alignment in your YAML, you may also
use `+:`, but strictly speaking, it’s not necessary.

Subtractive paths may be simple paths or globs just like any other path entry.

A subtractive entry removes the directories it names and every directory below them.
An additive entry naming one of those directories more closely keeps it:

```yaml
:paths:
  :source:
    - src/**
    - -:src/legacy       # Removes src/legacy/ and every directory below it...
    - src/legacy/keep    # ...except src/legacy/keep/, which this entry names
```

A subtractive entry that names nothing logs a warning, so a mistyped entry does 
not pass unnoticed. Below the build root, where nothing exists before a first
build, it passes without a word.

!!! warning "Quote the whole entry, decoration included"
    YAML keeps quote marks that begin partway through a value as part of the
    value. Quoting only the path leaves quote marks in the path, and
    Ceedling rejects the entry. Quote an entry whenever it holds `#{…}`
    [inline Ruby string expansion][inline-ruby-string-expansion], because YAML
    otherwise reads the `#` as the start of a comment.

    ```yaml
    # Correct
    - "-:#{ENV['SRC_ROOT']}/vendor/legacy"

    # Incorrect -- the quote marks become part of the path
    - -:"#{ENV['SRC_ROOT']}/vendor/legacy"
    ```

!!! note "Subtractive paths resolve after all mixins merge"
    The resolution of subtractive paths happens after your full paths lists are
    assembled. So, if you use `:paths` entries in Mixins to build up your
    project configuration, subtractive paths will only be processed after the
    final mixin is merged. That is, you can merge in additive and subtractive
    paths with Mixins to your heart’s content. The subtractive paths are not
    removed until all Mixins have been merged.

!!! tip "The same `+:` / `-:` convention is available in test files"
    The [`TEST_SOURCE_FILE()` build directive macro][test-source-file-subtractive]
    supports this identical notation for removing a specific source file from
    a test executable’s own compile/link list.

[GCC]: https://gcc.gnu.org
[inline-ruby-string-expansion]: ../project-file.md#inline-ruby-string-expansion
[test-source-file-subtractive]: ../../testing-guide/build-directives.md#test_source_file-subtractive-notation


<br/><br/>
