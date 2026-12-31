# What Is a Partial?

## Slicing and dicing your C code

A Partial is a set of C files Ceedling generates from your real source and header
files, so that a test can reach what they keep to themselves. There are two kinds:

1. A **_Test Partial_** for exposing otherwise inaccessible functions and 
   variables to your test case assertions.
1. A **_Mock Partial_** for mocking otherwise inaccessible functions in your
   source code.

!!! warning "A function cannot be both tested and mocked in the same test file"
    A core restriction of the C language remains. A partialized function cannot
    be both tested and mocked in the same test. Attempting to do so would duplicate
    the function and cause a doubly-defined symbol failure during linking.
    
    Create two peer test files instead, one for each use.

## What becomes of the original source

A Partial takes the place of its module’s original source file in the test
executable. The original’s object file never links.

A plain test build never compiles the original at all. A coverage build compiles
the original of each Test Partial, to report the Partial’s coverage against your
own source file. The Partial’s `#line` directives map its coverage onto the
original’s lines. The [gcov](../../plugins/gcov/troubleshooting.md#partials-and-the-original-source)
and [Bullseye](../../plugins/bullseye/index.md#partials-and-the-original-source)
pages tell what each reads from the original.

## Partials creation step-by-step

When creating a Partial, Ceedling:

1. Runs your source code under test through the preprocessor to:
    1. Handle `#ifdef` blocks and strip comments.
    1. Collect the `#include` directives.
    1. Expand decorator macros (e.g. `STATICINLINE`) in function and variable declarations.
1. Lexes the code under test to collect its individual C language elements
   (e.g. `typedef`s, macros, functions, variables, etc.).
1. Generates a new set of C files in a _partials/_ build directory. The 
   contents of these new files are:
    1. Reconstructed with the `#include` directives from (1) and elements 
       from (2).
    1. Reorganized and slightly altered so the C elements can be accessed by 
       assertions and mocks in your test cases. Selected functions are stripped
       of `static`, `extern` and `inline`. Variables are stripped of `static`
       and `extern`ed.
    1. In the implementation source, accompanied by what the selected functions
       rely on. That includes prototypes of functions defined elsewhere or left
       out, and the header helpers the functions use
       ([details](conventions.md#what-a-partial-carries-from-your-module)).
1. Links the Partial in place of the [original source](#what-becomes-of-the-original-source).
1. Maps the functions and carried items in generated Partials back to their
   original filepaths and line numbers (using C’s `#line` directive) for
   correct compiler messages and test coverage reporting ([details](conventions.md#what-is-carried)).

!!! note "Purpose-specific C language handling"
    Ceedling includes its own custom, purpose-specific lexing for recognizing
    C language elements. This was the best way to handle all cases across
    platforms. This custom lexer even handles many compiler extensions 
    (e.g. Microsoft’s `__declspec` and GCC’s `__attribute__()`).
    
    On the upside, this approach provides everything Partials need. On the 
    downside, until exercised by a great deal of real world code, this custom 
    C handling will likely have failings and gaps.

!!! tip "Walk-through example"
    See [Partials Walk-Through Example](example.md) for a complete end-to-end
    demonstration of Test Partials and Mock Partials.

## Generated files

| Partial | Purpose | Generated filename pattern |
|---|---|---|
| Testable header | <ul><li>Declares functions</li><li>`extern`s variables</li></ul> | `ceedling_partial_<module>_impl.h` |
| Testable source | <ul><li>Defines functions</li><li>Defines `static`-less variables</li><li>Carries what the functions rely on</li></ul> | `ceedling_partial_<module>_impl.c` |
| Mockable header | <ul><li>Declares function signatures</li></ul> | `ceedling_partial_<module>_interface.h` |
| Shared types | <ul><li>Defines your module’s types for the testable and mockable headers</li></ul> | `ceedling_partial_<module>_types.h` |
| Mockable header extras | <ul><li>Keeps the rest of your header for the code that includes it</li></ul> | `ceedling_partial_<module>_extras.h` |

Ceedling uses CMock to generate mocks from Partials interface header files
just as it does for any other mockable header files. An interface header holds
only declarations Ceedling has already resolved, with no inline bodies, so CMock
reads it as generated, without the preprocessing other mocked headers get.

A module that defines types also gets a types header, which the testable and
mockable headers include.

A module your test mocks but doesn't test can also get an extras header. It
keeps your header’s helpers, `static` variables, and other declarations the
mock leaves out
([details](conventions.md#what-a-mock-partial-keeps-from-your-header)), and
exists only when it keeps something. The interface header includes it, and
CMock never reads it.

!!! danger "Do not directly access generated Partials files"
    Reach generated Partials files only through the
    [Partials macros](directives.md). Do not modify them or `#include` them by name.

<br/><br/>
