# `:cmock`

**Configure CMock’s code generation & compilation**

Ceedling sets values for a subset of CMock settings. All CMock options are
available to be set, but only those options set by Ceedling in an automated
fashion are documented below. See [CMock documentation][cmock-docs].

## Example `:cmock` YAML

```yaml
:cmock:
  :when_no_prototypes: :warn
  :enforce_strict_ordering: TRUE
  :defines:
    # Memory alignment (packing) on 16 bit boundaries
    - CMOCK_MEM_ALIGN=1
```

## `:enforce_strict_ordering`

Tests fail if expected call order is not same as source order

**Default**: TRUE

## `:mock_prefix`

The text a mock’s filename begins with. A mock is named by this prefix, the name
of the header it mocks, and [`:mock_suffix`](#mock_suffix), in that order. An
`#include` with both in a test file tells Ceedling to generate the mock.

```yaml
:cmock:
  :mock_prefix: mock_
  :mock_suffix: _sim
```

With these settings, `#include "mock_foo_sim.h"` mocks `foo.h`, and
`#include "mock_foo.h"` is an ordinary header.

The prefix or the suffix can be empty, but not both. Ceedling could not tell a
mock from any other header, so it stops with an error wherever
[`:project` ↳ `:use_mocks`](project.md#use_mocks) is on. Write an empty prefix as
`""`. A blank value means the default, `Mock`.

**Default**: `Mock`

## `:mock_suffix`

The text a mock’s filename ends with, ahead of its extension. See
[`:mock_prefix`](#mock_prefix) for how the two name a mock.

Put quotation marks around a suffix that looks like a number or a YAML word, as in
`:mock_suffix: "01"`. Without them, YAML reads `01` as `1` and `on` as `true`.

**Default**: `""` (empty)

### Choosing a mock prefix and suffix

- **Avoid values an ordinary header’s name fits.** Ceedling takes any `#include`
  that fits both for a mock, `unity.h` and `cmock.h` included. With an empty
  prefix and the suffix `mock`, for example, `cmock.h` counts as the mock of `c.h`.
- **If you mock [Partials](../../testing-guide/partials/index.md), avoid a C
  macro’s name as a whole word,** such as the suffix `-unix`. The compiler
  replaces that word, and the build looks for a mock that doesn’t exist.

## `:mock_name_include_folder`

Names each mock’s functions and include guard by the folder its `#include`
names. This lets one test file mock two headers sharing a filename.

NOTE: This setting is automatically managed by Ceedling and does not generally
require user attention.

Include each
mock through its own folder:

```c
#include "drivers/uart/mock_config.h"  // Mocks src/drivers/uart/config.h
#include "drivers/spi/mock_config.h"   // Mocks src/drivers/spi/config.h
```

The folder starts at one of the test’s search paths, here `src/`. The first mock
gets functions such as `drivers_uart_mock_config_Init()`, and its `Verify()` and
`Destroy()` are named alike. A mock included without a folder keeps its plain
name. Ceedling copies this setting into the test runner configuration, so runners
always call the names the mocks define.

**Default**: TRUE

## `:treat_inlines`

Mocks a header’s inline functions along with its other functions when set to
`:include`. With `:exclude`, a mock leaves them out, and a test calls the real
ones.

```yaml
:cmock:
  :treat_inlines: :include
```

A mocked inline function must not meet its real definition in the same test.
Another header beside the mocked one, such as `helper.h` with `#include "foo.h"`,
would bring it in. Ceedling compiles the test with copies of such headers that
reach the mock instead, and it logs a notice that names each copied header.

- **Give your headers an include guard.** `#pragma once` does not match a copy
  with its original, so the compiler can read both. Use `#ifndef`, `#define` on
  the next line, and `#endif` at the end of the file. A Partial needs
  [the same guard](../../testing-guide/partials/conventions.md#a-module-header-without-an-include-guard).
- **Heed a warning that a test may call real inline functions.** Some files
  compile only without the copies. Ceedling then builds them that way, and the
  warning says what to change.
- **Set macros with a default under [`:defines`](defines.md).** With mock
  preprocessing, a mocked header can keep its own default, as in `#ifndef SIZE`,
  where another header set the value before it. Where Ceedling can see the other
  value, it logs a warning with the entry to add.

[Partials](../../testing-guide/partials/index.md) handle the inline functions of
the modules they mock without this setting.

**Default**: `:exclude`

## `:verbosity`

If not set, defaults to Ceedling’s verbosity level

## `:defines`

Adds list of symbols used to configure CMock’s C code features in its source
and header files at compile time.

See [Using Unity & CMock](../../testing-guide/frameworks.md) for
much more on configuring and making use of these frameworks in your build.

To manage overall command line length, these symbols are only added to
compilation when a CMock C source file is compiled.

No symbols must be set unless CMock’s defaults are inappropriate for your
environment and needs.

**Default**: `[]` (empty)

## `:plugins`

To enable CMock’s optional and advanced features available via CMock plugin,
simply add `:cmock` ↳ `:plugins` to your configuration and specify your desired
additional CMock plugins as a simple list of the plugin names.

See [CMock’s documentation][cmock-docs] to understand plugin options.

**Default**: `[]` (empty)

## `:unity_helper_path`

A Unity helper is a simple header file used by convention to support your
specialized test case needs. For example, perhaps you want a Unity assertion
macro for the contents of a struct used throughout your project. Write the macro
you need in a Unity helper header file and `#include` that header file in your
test file.

When a Unity helper is provided to CMock, it takes on more significance, and
more magic happens. CMock parses Unity helper header files and uses macros of a
certain naming convention to extend CMock’s handling of mocked parameters.

See the [Unity and CMock documentation](../../testing-guide/frameworks.md) 
for more details.

`:unity_helper_path` may be a single string or a list. Each value must be a
relative path from your Ceedling working directory to a Unity helper header file
(these are typically organized within containing Ceedling `:paths` ↳ `:support`
directories). A test build compiles the source file beside each helper header,
of the same name, when one exists.

**Default**: `[]` (empty)

## `:includes`

In certain advanced testing scenarios, you may need to inject additional header
files into generated mocks. The filenames in this list will be transformed into
`#include` directives created at the top of every generated mock.

If `:unity_helper_path` is in use (see preceding), the filenames at the end of
any Unity helper file paths will be automatically injected into this list
provided to CMock.

**Default**: `[]` (empty)

## Notes on Ceedling’s nudges for CMock strict ordering

The preceding settings are tied to other Ceedling settings; hence, why they are
documented here.

The first setting above, `:enforce_strict_ordering`, defaults to `FALSE` within
CMock. However, it is set to `TRUE` by default in Ceedling as our way of
encouraging you to use strict ordering.

Strict ordering is teeny bit more expensive in terms of code generated, test
execution time, and complication in deciphering test failures. However, it’s
good practice. And, of course, you can always disable it by overriding the
value in the Ceedling project configuration file.

[cmock-docs]: https://github.com/ThrowTheSwitch/CMock/blob/master/docs/CMock_Summary.md

<br/><br/>
