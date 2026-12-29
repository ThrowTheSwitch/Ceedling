# 🌱 Ceedling Known Issues

Known issues are complemented by three other documents:

1. 🔊 **[Release Notes](ReleaseNotes.md)** for announcements, education, and acknowledgements.
1. 🪵 **[Changelog](Changelog.md)** for a structured list of additions, fixes, changes, and removals.
1. 💔 **[Breaking Changes](BreakingChanges.md)** for a list of impacts to existing Ceedling projects.

Each release has its own section, listing every issue known to affect it. An issue that persists appears again in each later release. A section for an earlier release closes by naming what a later release resolved. Before 1.2.0, a section covers a whole minor version.

---

## All versions

- Ceedling installation as a gem (variations of `gem install ceedling`) can fail if installation is allowed to run the default step of RDoc scanning. **Always use `--no-document` to opt out of the RDoc tool’s code scanning during Ceedling installation.** This documentation step is not needed by a Ceedling user, and, more importantly, RDoc can cause installation failures due to bugs or language incompatibilities in RDoc’s custom Ruby language parser. The prepackaged _MadScienceLab_ Docker images avoid this issue entirely.

---

## 1.2.4 — Prerelease

Ceedling 1.2.x requires Ruby 3+ but only unofficially supports Ruby 4.

1. Builds repeat some work. A header can be mocked, and a source compiled, once for each test that uses it. [Delta builds](https://docs.throwtheswitch.org/Ceedling/1.2.0/getting-started/builds/) and parallel builds make up for much of this.
1. An `#include` must resolve through your configured [search paths](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/), or name a header that [`:files` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/files/) adds. The build stops for a path that leads outside them, as one with too many `..` segments does.
1. With [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing), a mock named by a macro that another header defines, as in `#include MOCK_HEADER`, can’t be found. Define the macro in `:defines` ↳ `:test`.
1. A mock `#include` that climbs with `..` from the test file, such as `#include "../src/drivers/mock_foo.h"`, can fail to compile. Name the mock from a search path instead, as in `#include "drivers/mock_foo.h"`.
1. A header that only `:files` ↳ `:include` supplies isn’t found when a test reaches it through another header or a source file. List its directory in [`:paths` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/#paths-include).
1. A mock of a system header, such as `#include "sys/mock_socket.h"`, stops the build with ``Found no file … in search paths``. Ceedling doesn’t know the directories your toolchain searches on its own. List the one that holds `sys/`, such as `/usr/include/x86_64-linux-gnu/`, in `:paths` ↳ `:include`. Set `:cmock` ↳ `:treat_externs` ⇒ `:include` where the header declares its functions `extern`, as glibc’s do, and `:project` ↳ `:use_test_preprocessor` to `:mocks` or `:all`, since CMock can’t expand such a header’s macros.
1. A mock keeps the source of every [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) header out of the test. With `a/mock_foo.h` and `b/foo.h` in one test, `b/foo.c` isn’t linked, and the link fails with `undefined reference`. Rename one of the two modules.
1. With test preprocessing, an `#include` in a test can pair with a same-named header that another header brought in, where headers and sources lie in separate directories, such as `inc/` and `src/`. The test then links the wrong source. A notice names the header chosen. Put the test’s own `#include` first, or name the right source with [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file).
1. With test preprocessing, `#include "b/uart.h"` in a test can link the `uart.c` of another directory, where `:paths` ↳ `:include` lists `src/b` by itself. A notice names the file it chose. List `src/**` in place of the single directories, or add `TEST_SOURCE_FILE("b/uart.c")`.
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include`, a test can call a mocked header’s real inline function in place of its mock. In the header beside the mocked one, name it by a path from a search path, as in `#include "drivers/foo.h"` ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)). It happens where:
   - A test reaches the mocked header through two headers beside it, as `a.h` includes `b.h`, and `b.h` includes `foo.h`.
   - Only a source file reads the header that includes the mocked one, and the test file doesn’t.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, Ceedling compiles a test with copies of the headers that would bring in a mocked header’s real inline functions. A test that built with 1.2.3 can then fail, and Ceedling can’t always name the cause:
   - A `#pragma once` header is read twice, as a copy and as the original. A header that defines `LEVEL` as 1, or as 2 where it is already defined, then gives the wrong value. A source file that reads such a header by two paths can miss another header or get the wrong one. Use an `#ifndef` include guard in place of `#pragma once`.
   - A mocked header names a header by a macro, as in `#include NEXT`, or asks for one with `__has_include("turbo.h")`. It can find none, or another of that name. List the mocked header’s directory first in `:paths` ↳ `:include`. Start a path in such a macro at a search path, not with `..`.
   - Two headers of one name define the same constant or type. A test that reads both stops with `redeclaration` or `redefinition`, where an earlier release could read only one of them. Rename the constant or type in one header.
   - A mocked header keeps its own default for a macro set before it, as in `#ifndef PATH_MAX`, with [`:use_test_preprocessor`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/project/#use_test_preprocessor) set to `:mocks` or `:all`. Ceedling warns where it can see the other value. It can’t where only a system header or the test file’s own `#include` sets it, or where the default depends on a second macro. Set the macro in `:defines` ↳ `:test`, and in `:defines` ↳ `:preprocess` if your project has it.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes `"part.h"` from beside itself can get another directory’s `part.h`. The test then fails to compile or gets a wrong value. List the mocked header’s directory first in `:paths` ↳ `:include`.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include` and no mock preprocessing, a mocked header can’t find a header beside it whose directory isn’t a search path. It fails to compile, as `src/drivers/foo.h` does with `#include "types.h"` and only `src/` listed. List that directory, as `src/**` does, or set `:use_test_preprocessor` to `:mocks` or `:all`.
1. [Fallback preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#fallback-test-build-preprocessing) is best effort and promises nothing. It serves toolchains without a capable GCC-style preprocessor, and projects that set `:test_build` ↳ `:preprocess_force_fallback`. It expands no macros, and it can take other conditional branches than your compiler.
1. Delta builds miss some changes, and a test then builds or runs with old contents. Run `ceedling clobber` after you:
   - Move a mocked header to a deeper directory ([#1443](https://github.com/ThrowTheSwitch/Ceedling/issues/1443)).
   - Add a header that comes ahead of a same-named one on the search paths ([#1449](https://github.com/ThrowTheSwitch/Ceedling/issues/1449)).
   - Edit the file that [`:cmock` ↳ `:unity_helper_path`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#unity_helper_path) names.
   - Change a library that Ceedling can’t find in `:paths` ↳ `:libraries`, such as one that only a `-L` in `:flags` reaches. Libraries that the [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) builds are tracked.
1. The first build doesn’t compile a source that a [Command Hooks](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/command-hooks/) `:pre_build` hook writes, since Ceedling lists a project’s files before the hook runs. Every build from a clean tree, as in CI, fails this way. Build a second time, or generate the file before you run `ceedling` ([#959](https://github.com/ThrowTheSwitch/Ceedling/issues/959)).
1. [`:libraries`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/libraries/) can’t link a library named by a path, such as `lib/libfoo.a`, with the default `:flag`. Write `foo`, and list `lib` in `:paths` ↳ `:libraries`. To name an exact file, use quotes, as in `':libfoo.a'`. Without them the build stops with a Ruby error.
1. A `unity_config.h` whose directory is only in `:paths` ↳ `:include` reaches your tests but not Unity’s own source. The build stops with `unity_config.h: No such file or directory`. List the directory in `:paths` ↳ `:support`.
1. An escaped `\${1}` in a [tool argument](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/tools/) stays literal for the tool’s first command only. Later commands get a value in its place. There is no workaround ([PR #1511](https://github.com/ThrowTheSwitch/Ceedling/pull/1511)).
1. A [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file) path starts at a `:paths` ↳ `:source` directory, as in `TEST_SOURCE_FILE("drivers/uart.c")` for `src/drivers/uart.c`. Update these paths when you move source files.
1. On Linux and macOS, a test, source, or build path that holds `"`, `$`, a backtick, or `\` can break the commands Ceedling runs. So can any special character in a path that your own tool leaves unquoted. Quote paths in `:tools`.
1. A `ceedling` command older than 1.2.2, such as a 1.2.1 gem’s, still runs its own code for `new`, `example`, `examples`, `upgrade`, `docs`, and `help` without a project, even where a project selects 1.2.4. Upgrade the Ceedling whose `ceedling` command you run, typically the gem.
1. The `ceedling` command you run rejects a command line option that only the installation a project selects knows. Run that installation’s own launcher, such as a `--local` project’s `./ceedling` (`.\ceedling.cmd` on Windows).
1. On Windows, deep project layouts can still produce build paths near the 260-character limit. Ceedling shortens a long `:paths` root ([#1387](https://github.com/ThrowTheSwitch/Ceedling/issues/1387)), but not a project’s own location, long test names, or deep directories below a root. It warns as a path nears the limit. [`:project` ↳ `:win_path_limit`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/project/#win_path_limit) can lift the limit on a host with long paths enabled.
1. On Windows with long paths enabled, Ruby before 4.0 can’t list a directory past 260 characters. `clean` and `clobber` can leave such a build directory behind. Delete it by hand (`rmdir /s /q build`), or use Ruby 4.0.

### Partials

1. A module whose header has no include guard that Partials can use fails with `redefinition`, `redeclaration`, or `conflicting types`, where another header reaches it too. Open the header with `#ifndef SENSOR_H` and then `#define SENSOR_H` as its first code. Partials can’t rely on:
   - `#pragma once` or `#if !defined(SENSOR_H)`.
   - An `#ifndef` with another line ahead of its `#define`, such as an `#include`.
   - A guard that follows another `#ifndef` with a different name, or about 2,000 characters of code.
1. A test with a Partial [named by directory](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/directives/#naming-a-module-by-directory) that also includes the module’s real header, as in `#include "uart.h"`, can link a same-named source, such as `lib/drivers/uart.c`. The link fails with `multiple definition`. Remove that `#include`, since the Partial declares the module’s functions, or list the directory of the module you test first in `:paths` ↳ `:source`.
1. A directory or module named like a macro your compiler defines, such as `linux` or `unix`, breaks its Partial. `TEST_PARTIAL_MODULE_AT(src/linux, sensor)` becomes `src/1`. Rename the directory or the module ([#1460](https://github.com/ThrowTheSwitch/Ceedling/issues/1460)).
1. The order of `#include`s can leave a Partial with an `unknown type name` error:
   - A module header includes another header after its own types, and that header uses them. Include the other header from the module’s source instead.
   - A module source reaches its own header only through another header, and that header uses the module’s types. Include the module’s header directly in the source, ahead of the other.
1. A module that one test both tests and mocks keeps its header’s inline helpers and `static` variables to its own Partial. Another Partial in that test that uses them fails to compile or link. Test the module in a test file of its own.
1. Some C forms are misread, and the generated Partial fails to compile or link:
   - A type that a macro creates, as the list and queue macros of `sys/queue.h` do.
   - A function’s `static` variable with a macro after its name, as in `static int count UNUSED;`. Write `static UNUSED int count;`.
   - A function’s `static` variable of an unnamed enum, as in `static enum { IDLE, RUN } mode;`, where a value shares its name with another at file scope. Rename the value, or name the enum’s type at file scope.
   - A function that returns a struct and has a stray `;` after its body, as in `struct ops make(int n) { … };`. Remove the `;`.
   - A variable with an asm label and a macro whose argument is a name, as in `int MY_ALIGN(N) g asm("g_sym");`. Write the number in place of `N`.
   - A digit separator of C23, as in `1'000`. The functions after it are missing from the Partial. Write `1000`.
1. A macro that a module retires with `#undef` stays defined in a test file with its Partial. It can collide with another macro of that name.
1. Partials do not support an `#include` inside a function’s body. The `#include` stays out of the Partial’s function. Where the file holds only macros, coverage reports leave the function’s lines out, and Ceedling warns. Where it holds code, the Partial fails to compile. Move the macros’ `#include` to the top of the source file.
1. Two modules that each have a file-scope variable or function of one name fail to link as Partials in one test. A Partial makes those names public.
1. Under fallback preprocessing, a Partial can’t be generated for a module with an `#include` that names a macro, or with a type behind a condition that fallback preprocessing can’t evaluate. The build stops and names the file and line.

---

## 1.2.3 — 2026-11-20

Ceedling 1.2.x requires Ruby 3+ but only unofficially supports Ruby 4.

1. Builds repeat some work. A header can be mocked, and a source compiled, once for each test that uses it. [Delta builds](https://docs.throwtheswitch.org/Ceedling/1.2.0/getting-started/builds/) and parallel builds make up for much of this.
1. An `#include` must resolve through your configured [search paths](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/), or name a header that [`:files` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/files/) adds. The build stops for a path that leads outside them, as one with too many `..` segments does.
1. Ceedling misreads some comments and strings in C files. The build then fails with a missing header or an undefined symbol ([PR #1510](https://github.com/ThrowTheSwitch/Ceedling/pull/1510), [PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)). The `#include` cases happen only with [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing) off:
   - A `//` inside a block comment, as in `/* see http://e.com */`, hides an `#include "mock_foo.h"` on the next line. With test preprocessing on, it gives later test cases the wrong line number in results. Write that comment as a `//` comment.
   - A quoted word in a comment beside an `#include`, as in `#include "mock_foo.h" /* the "fake" one */`, spoils the name of the header. Move the comment to its own line.
   - An `#include` between the end of one block comment and a second comment, as in `*/ #include "mock_foo.h" /* now */`, is lost. Move the `#include` to its own line.
   - A `//` inside a string, as in `TEST_SOURCE_FILE("src//helper.c")`, hides the rest of the line. Write a single `/`.
   - An `#include` inside a string, as in `"#include <gen_api.h>\n"`, counts as a real one, and the generated test runner can fail to compile. Split the string, as in `"#" "include <gen_api.h>\n"`.
1. With [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing), a mock named by a macro that another header defines, as in `#include MOCK_HEADER`, can’t be found. Define the macro in `:defines` ↳ `:test`.
1. A mock `#include` that climbs with `..` from the test file, such as `#include "../src/drivers/mock_foo.h"`, can fail to compile. Name the mock from a search path instead, as in `#include "drivers/mock_foo.h"`.
1. A header that only `:files` ↳ `:include` supplies isn’t found when a test reaches it through another header or a source file. List its directory in [`:paths` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/#paths-include).
1. A mock of a system header, such as `#include "sys/mock_socket.h"`, stops the build with ``Found no file … in search paths``. Ceedling doesn’t know the directories your toolchain searches on its own. List the one that holds `sys/`, such as `/usr/include/x86_64-linux-gnu/`, in `:paths` ↳ `:include`. Set `:cmock` ↳ `:treat_externs` ⇒ `:include` where the header declares its functions `extern`, as glibc’s do, and `:project` ↳ `:use_test_preprocessor` to `:mocks` or `:all`, since CMock can’t expand such a header’s macros.
1. An `#include` in a test can pair with a [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) header that another header brought in. `#include "config.h"` can link `src/sub/config.c` in place of `src/config.c`. Name the right source with [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file) ([#1464](https://github.com/ThrowTheSwitch/Ceedling/issues/1464)).
1. A mock keeps the source of every same-named header out of the test. With `a/mock_foo.h` and `b/foo.h` in one test, `b/foo.c` isn’t linked, and the link fails with `undefined reference`. Rename one of the two modules.
1. With test preprocessing, `#include "b/uart.h"` in a test can link the `uart.c` of another directory, where `:paths` ↳ `:include` lists `src/b` by itself. A notice names the file it chose. List `src/**` in place of the single directories, or add `TEST_SOURCE_FILE("b/uart.c")`.
1. `TEST_SOURCE_FILE()` with a path can compile a same-named file from another directory. With `lib/` listed ahead of `src/`, `TEST_SOURCE_FILE("src/foo.c")` compiles `lib/foo.c`. List the directory of the file you want first in `:paths` ↳ `:source`.
1. A mock suffix, set with [`:cmock` ↳ `:mock_suffix`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#mock_suffix), stops every test build that includes a mock. Use only a prefix ([#1446](https://github.com/ThrowTheSwitch/Ceedling/issues/1446)).
1. A test file named like `test_x_runner.c` stops the build with ``Found no file `test_x_runner.c` in search paths``. Rename it ([#1444](https://github.com/ThrowTheSwitch/Ceedling/issues/1444)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include`, a test can call a mocked header’s real inline function in place of its mock. In the header beside the mocked one, name it by a path from a search path, as in `#include "drivers/foo.h"` ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)). It happens where:
   - A test reaches the mocked header through two headers beside it, as `a.h` includes `b.h`, and `b.h` includes `foo.h`.
   - Only a source file reads the header that includes the mocked one, and the test file doesn’t.
   - A test mocks two headers of one name.
   - `:paths` ↳ `:include` reaches the headers only through an entry such as `.`.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, Ceedling can compile a test with a copy of a header that sits beside a mocked one. Two faults follow:
   - The copy can miss another header beside its original, or find one of that name elsewhere, and the test fails to compile. List the original’s directory first in `:paths` ↳ `:include`.
   - After the copy repairs a failed compile, the build ends with an error exit code though every test passed.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes `"part.h"` from beside itself can get another directory’s `part.h`. The test then fails to compile or gets a wrong value. List the mocked header’s directory first in `:paths` ↳ `:include`.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include` and no mock preprocessing, a mocked header can’t find a header beside it whose directory isn’t a search path. It fails to compile, as `src/drivers/foo.h` does with `#include "types.h"` and only `src/` listed. List that directory, as `src/**` does, or set `:use_test_preprocessor` to `:mocks` or `:all`.
1. With Clang and `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes its own `"./stat.h"` ahead of `<sys/stat.h>`, or any such pair, fails to compile with errors about an incomplete type. Write `"stat.h"` in place of `"./stat.h"`.
1. [Fallback preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#fallback-test-build-preprocessing) is best effort and promises nothing. It serves toolchains without a capable GCC-style preprocessor, and projects that set `:test_build` ↳ `:preprocess_force_fallback`. It expands no macros, and it can take other conditional branches than your compiler.
1. Delta builds miss some changes, and a test then builds or runs with old contents. Run `ceedling clobber` after you:
   - Move a mocked header to a deeper directory ([#1443](https://github.com/ThrowTheSwitch/Ceedling/issues/1443)).
   - Add a header that comes ahead of a same-named one on the search paths ([#1449](https://github.com/ThrowTheSwitch/Ceedling/issues/1449)).
   - Edit the file that [`:cmock` ↳ `:unity_helper_path`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#unity_helper_path) names.
   - Change a library that Ceedling can’t find in `:paths` ↳ `:libraries`, such as one that only a `-L` in `:flags` reaches. Libraries that the [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) builds are tracked.
   - Edit a macro that switches a test case on, in a header that the test mocks with `:treat_inlines` ⇒ `:include`.
   - Repair a build that failed for a missing `#include`, and then edit the header it names. Release builds miss this change too.
1. The first build doesn’t compile a source that a [Command Hooks](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/command-hooks/) `:pre_build` hook writes, since Ceedling lists a project’s files before the hook runs. Every build from a clean tree, as in CI, fails this way. Build a second time, or generate the file before you run `ceedling` ([#959](https://github.com/ThrowTheSwitch/Ceedling/issues/959)).
1. [`:libraries`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/libraries/) can’t link a library named by a path, such as `lib/libfoo.a`, with the default `:flag`. Write `foo`, and list `lib` in `:paths` ↳ `:libraries`. To name an exact file, use quotes, as in `':libfoo.a'`. Without them the build stops with a Ruby error.
1. Test and release builds leave out the C files that a dependency lists under `:artifacts` ↳ [`:source`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#source), and the link fails with `undefined reference`. List their directory in `:paths` ↳ `:source`.
1. The [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) stops every command with `uninitialized constant PROJECT_RELEASE_BUILD_TARGET` in a project without a release build. Set `:project` ↳ `:release_build` to `true`.
1. The first build of a clean checkout fails with `file not found` when a dependency’s `:artifacts` ↳ [`:includes`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#includes) hold a glob, such as `include/**`. Every later build builds the dependency again. Name the directories in place of the glob.
1. A mixin that replaces a single value with one of another type, such as `true` with `false` or `4` with `:auto`, logs a false warning: `Incompatible merge at key path …`. Ceedling uses the mixin’s value, so ignore the warning.
1. A `unity_config.h` whose directory is only in `:paths` ↳ `:include` reaches your tests but not Unity’s own source. The build stops with `unity_config.h: No such file or directory`. List the directory in `:paths` ↳ `:support`.
1. An escaped `\${1}` in a [tool argument](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/tools/) stays literal for the tool’s first command only. Later commands get a value in its place. There is no workaround ([PR #1511](https://github.com/ThrowTheSwitch/Ceedling/pull/1511)).
1. The [module generator’s](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/module-generator/) `module:stub` task stops with an error about `setup_skeletons` when the [FFF plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/fff/) is enabled. Disable FFF while you run it.
1. [gcov](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/gcov/) reports from `gcovr` leave out sources outside the project’s directory, such as `../shared/src/**`, and `gcovr` 8.9 can stop with `is not in the subpath of`. Set `:gcov` ↳ `:gcovr` ↳ `:report_root` to a directory that holds them all ([#1476](https://github.com/ThrowTheSwitch/Ceedling/issues/1476)).
1. `--log` prints every message to the console, whatever `--verbosity` says.
1. A duration can print as `1 minute 60.0 seconds` in place of `2 minutes`.
1. A `TEST_SOURCE_FILE()` path starts at a `:paths` ↳ `:source` directory, as in `TEST_SOURCE_FILE("drivers/uart.c")` for `src/drivers/uart.c`. Update these paths when you move source files.
1. On Linux and macOS, a test, source, or build path that holds `"`, `$`, a backtick, or `\` can break the commands Ceedling runs. So can any special character in a path that your own tool leaves unquoted. Quote paths in `:tools`.
1. A `ceedling` command older than 1.2.2, such as a 1.2.1 gem’s, still runs its own code for `new`, `example`, `examples`, `upgrade`, `docs`, and `help` without a project, even where a project selects 1.2.3. Upgrade the Ceedling whose `ceedling` command you run, typically the gem.
1. The `ceedling` command you run rejects a command line option that only the installation a project selects knows. Run that installation’s own launcher, such as a `--local` project’s `./ceedling` (`.\ceedling.cmd` on Windows).
1. On Windows, deep project layouts can still produce build paths near the 260-character limit. Ceedling shortens a long `:paths` root ([#1387](https://github.com/ThrowTheSwitch/Ceedling/issues/1387)), but not a project’s own location, long test names, or deep directories below a root. It warns as a path nears the limit. [`:project` ↳ `:win_path_limit`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/project/#win_path_limit) can lift the limit on a host with long paths enabled.
1. On Windows with long paths enabled, Ruby before 4.0 can’t list a directory past 260 characters. `clean` and `clobber` can leave such a build directory behind. Delete it by hand (`rmdir /s /q build`), or use Ruby 4.0.

### Partials

1. A module whose header has no include guard that Partials can use fails with `redefinition`, `redeclaration`, or `conflicting types`, where another header reaches it too. Open the header with `#ifndef SENSOR_H` and then `#define SENSOR_H` as its first code. Partials can’t rely on:
   - `#pragma once` or `#if !defined(SENSOR_H)`.
   - An `#ifndef` with another line ahead of its `#define`, such as an `#include`.
   - A guard that follows another `#ifndef` with a different name, or about 2,000 characters of code.
1. A module’s types can be defined twice, where another header brings in the module’s real header ahead of its Partial. The compiler reports errors such as `redeclaration of enumerator` ([#1463](https://github.com/ThrowTheSwitch/Ceedling/issues/1463), [#1466](https://github.com/ThrowTheSwitch/Ceedling/issues/1466)).
1. A Partial leaves out the header of another module the test builds as a Partial. The compiler reports errors such as `unknown type name` ([#1465](https://github.com/ThrowTheSwitch/Ceedling/issues/1465)).
1. A module source’s `#include "sensor.h"` can pair with a same-named header that another header brought in, and the Partial fails with `unknown type name` ([#1464](https://github.com/ThrowTheSwitch/Ceedling/issues/1464)).
1. A Mock Partial of the public functions of a module with no header stops the build or fails to compile. Give the module a header ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
1. A Partial [named by directory](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/directives/#naming-a-module-by-directory), as in `TEST_PARTIAL_MODULE_AT(src/drivers, sensor)`, has these faults:
   - It stops with `matches no files` where only an entry such as `.` in `:paths` ↳ `:include` reaches the module’s header. List the header’s directory ([#1459](https://github.com/ThrowTheSwitch/Ceedling/issues/1459)).
   - It stops with `matches no files` for a module with no header. Name the module without its directory ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
   - It can also link a same-named source, such as `lib/drivers/sensor.c`, and fail with `multiple definition`. List the directory of the module you test first in `:paths` ↳ `:source`.
   - A gcov build fails with `multiple definition` where the module lies below a long or deep source root.
1. A directory or module named like a macro your compiler defines, such as `linux` or `unix`, breaks its Partial. `TEST_PARTIAL_MODULE_AT(src/linux, sensor)` becomes `src/1`. Rename the directory or the module ([#1460](https://github.com/ThrowTheSwitch/Ceedling/issues/1460)).
1. The order of `#include`s can leave a Partial with an `unknown type name` error:
   - A module header includes another header after its own types, and that header uses them. Include the other header from the module’s source instead.
   - A module source reaches its own header only through another header, and that header uses the module’s types. Include the module’s header directly in the source, ahead of the other.
1. A module that one test both tests and mocks keeps its header’s inline helpers and `static` variables to its own Partial. Another Partial in that test that uses them fails to compile or link. Test the module in a test file of its own.
1. Some C forms are misread, and the generated Partial fails to compile or link:
   - A type that a macro creates, as the list and queue macros of `sys/queue.h` do.
   - A function’s `static` variable with a macro after its name, as in `static int count UNUSED;`. Write `static UNUSED int count;`.
   - A function’s `static` variable of an unnamed enum, as in `static enum { IDLE, RUN } mode;`, where a value shares its name with another at file scope. Rename the value, or name the enum’s type at file scope.
   - A function that returns a struct and has a stray `;` after its body, as in `struct ops make(int n) { … };`. Remove the `;`.
   - A variable with an asm label and a macro whose argument is a name, as in `int MY_ALIGN(N) g asm("g_sym");`. Write the number in place of `N`.
   - A digit separator of C23, as in `1'000`. The functions after it are missing from the Partial. Write `1000`.
1. A macro that a module retires with `#undef` stays defined in a test file with its Partial. It can collide with another macro of that name.
1. Partials do not support an `#include` inside a function’s body. The `#include` stays out of the Partial’s function. Where the file holds only macros, coverage reports leave the function’s lines out, and Ceedling warns. Where it holds code, the Partial fails to compile. Move the macros’ `#include` to the top of the source file.
1. Two modules that each have a file-scope variable or function of one name fail to link as Partials in one test. A Partial makes those names public.
1. Under fallback preprocessing, a Partial can’t be generated for a module with an `#include` that names a macro, or with a type behind a condition that fallback preprocessing can’t evaluate. The build stops and names the file and line.
1. Under fallback preprocessing, an `#if 0` or another directive inside a module’s block comment counts as a real one. A Partial can then lose all of the module’s code after it. Take the directive out of the comment ([PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)).
1. `gcov` reports can show a Partial’s function as not covered, or mark the wrong lines, where the function holds a long `#ifdef` block that is off. With Clang, a long comment or a run of blank lines does the same ([#1472](https://github.com/ThrowTheSwitch/Ceedling/issues/1472)).
1. A test build also compiles the original source of a module it tests as a Partial. That compile can warn `'f' used but never defined`, and `-Werror` then fails the build ([#1429](https://github.com/ThrowTheSwitch/Ceedling/issues/1429)).
1. `TEST_PARTIAL_CONFIG()` and its companions warn under `-std=c99 -pedantic` when they name a single function. Add an empty last argument, as in `TEST_PARTIAL_CONFIG(calc, twice, )` ([#1458](https://github.com/ThrowTheSwitch/Ceedling/issues/1458)).

### Resolved in 1.2.4

- A mock suffix stopping every build with a mock.
- A test named like `test_x_runner.c` not building.
- `TEST_SOURCE_FILE()` compiling a same-named file from another directory.
- An `#include` in a test linking the source of a same-named header where headers lie beside their sources.
- A real inline function running in place of its mock where two mocked headers share a name.
- A real inline function running in place of its mock where only an entry such as `.` reaches the headers.
- A header copy missing another header beside its original.
- An error exit code after every test passed.
- A mocked header that includes `"./stat.h"` ahead of `<sys/stat.h>` failing with Clang.
- Delta builds missing a test case that a mocked header switches on.
- Builds missing a header’s changes after a failed build.
- Some comments and strings in C files being misread, and the code beside them lost.
- A Partial defining a module’s types twice.
- A Partial leaving out the header of another Partial’s module.
- A Partial’s source pairing an `#include` with a same-named header.
- A Mock Partial of a module with no header failing.
- Most faults of a Partial named by directory.
- A Partial losing code after a directive in a comment, under fallback preprocessing.
- `gcov` reports marking the wrong lines of a Partial.
- Warnings from the original source of a Partial’s module.
- A pedantic warning for `TEST_PARTIAL_CONFIG()` with one function.
- `gcovr` reports leaving out sources outside the project.
- `module:stub` failing with FFF.
- `--log` ignoring `--verbosity`.
- The Dependencies plugin failing in a project without a release build.
- Builds leaving out the C files of a dependency’s `:source`.
- A dependency’s globbed `:includes` failing the first build of a clean checkout.
- A false warning when a mixin replaces a single value with one of another type, such as `true` with `false`.
- Durations that print `60.0 seconds`.

---

## 1.2.2 — 2026-10-31

Ceedling 1.2.x requires Ruby 3+ but only unofficially supports Ruby 4.

1. Builds repeat some work. A header can be mocked, and a source compiled, once for each test that uses it. [Delta builds](https://docs.throwtheswitch.org/Ceedling/1.2.0/getting-started/builds/) and parallel builds make up for much of this.
1. An `#include` must resolve to a file in your configured [`:paths`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/). The build stops for a path that leads outside them, as one with too many `..` segments does.
1. Ceedling misreads some comments and strings in C files. The build then fails with a missing header or an undefined symbol ([PR #1510](https://github.com/ThrowTheSwitch/Ceedling/pull/1510), [PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)). The `#include` cases happen only with [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing) off:
   - A `//` inside a block comment, as in `/* see http://e.com */`, hides an `#include "mock_foo.h"` on the next line. With test preprocessing on, it gives later test cases the wrong line number in results. Write that comment as a `//` comment.
   - A quoted word in a comment beside an `#include`, as in `#include "mock_foo.h" /* the "fake" one */`, spoils the name of the header. Move the comment to its own line.
   - An `#include` between the end of one block comment and a second comment, as in `*/ #include "mock_foo.h" /* now */`, is lost. Move the `#include` to its own line.
   - A `//` inside a string, as in `TEST_SOURCE_FILE("src//helper.c")`, hides the rest of the line. Write a single `/`.
   - An `#include` inside a string, as in `"#include <gen_api.h>\n"`, counts as a real one, and the generated test runner can fail to compile. Split the string, as in `"#" "include <gen_api.h>\n"`.
1. With [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing), a mock named by a macro that another header defines, as in `#include MOCK_HEADER`, can’t be found. Define the macro in `:defines` ↳ `:test`.
1. A mock `#include` that climbs with `..` from the test file, such as `#include "../src/drivers/mock_foo.h"`, can fail to compile. Name the mock from a search path instead, as in `#include "drivers/mock_foo.h"`.
1. A header or mock named by a directory below a search path, as in `#include "drivers/mock_foo.h"` with only `src/` listed, stops the build with ``Found no file … in search paths``. List each directory, as the glob `src/**` does ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include` and mock preprocessing, a mocked header that includes both its own `"stat.h"` and `<sys/stat.h>`, or any such pair, loses its own. The mock fails to compile with `unknown type name`. Name your header by a path from a search path, as in `#include "drivers/stat.h"`.
1. A header that only `:files` ↳ `:include` supplies can’t be mocked. List its directory in `:paths` ↳ `:include` ([#1415](https://github.com/ThrowTheSwitch/Ceedling/issues/1415)).
1. A header that only [`:files` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/files/) supplies isn’t found when a test reaches it through another header or a source file. List its directory in [`:paths` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/#paths-include).
1. A mock of a system header, such as `sys/socket.h`, stops the build with ``Found no file … in search paths``. Ceedling doesn’t know the directories your toolchain searches on its own. List the header’s own directory, such as `/usr/include/x86_64-linux-gnu/sys/`, in `:paths` ↳ `:include`, and include the mock by its filename. Set `:cmock` ↳ `:treat_externs` ⇒ `:include` where the header declares its functions `extern`, as glibc’s do, and `:project` ↳ `:use_test_preprocessor` to `:mocks` or `:all`, since CMock can’t expand such a header’s macros.
1. A mock keeps the source of every [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) header out of the test. With `a/mock_foo.h` and `b/foo.h` in one test, `b/foo.c` isn’t linked, and the link fails with `undefined reference`. Rename one of the two modules.
1. With test preprocessing, `#include "b/uart.h"` in a test can link the `uart.c` of another directory, where `:paths` ↳ `:include` lists `src/b` by itself. A notice names the file it chose. List `src/**` in place of the single directories, or add `TEST_SOURCE_FILE("b/uart.c")`.
1. [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file) with a path can compile a same-named file from another directory. With `lib/` listed ahead of `src/`, `TEST_SOURCE_FILE("src/foo.c")` compiles `lib/foo.c`. List the directory of the file you want first in `:paths` ↳ `:source`.
1. A mock suffix, set with [`:cmock` ↳ `:mock_suffix`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#mock_suffix), stops every test build that includes a mock. Use only a prefix ([#1446](https://github.com/ThrowTheSwitch/Ceedling/issues/1446)).
1. A test file named like `test_x_runner.c` stops the build with ``Found no file `test_x_runner.c` in search paths``. Rename it ([#1444](https://github.com/ThrowTheSwitch/Ceedling/issues/1444)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include`, a test can call a mocked header’s real inline function in place of its mock. For a chain of headers, include the mock ahead of the others in the test file ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)). It happens where:
   - A test reaches the mocked header through two headers beside it, as `a.h` includes `b.h`, and `b.h` includes `foo.h`.
   - Only a source file reads the header that includes the mocked one, and the test file doesn’t.
   - A test mocks two headers of one name.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, Ceedling can compile a test with a copy of a header that sits beside a mocked one. Two faults follow:
   - The copy can miss another header beside its original, or find one of that name elsewhere, and the test fails to compile. List the original’s directory first in `:paths` ↳ `:include`.
   - After the copy repairs a failed compile, the build ends with an error exit code though every test passed.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes `"part.h"` from beside itself can get another directory’s `part.h`. The test then fails to compile or gets a wrong value. List the mocked header’s directory first in `:paths` ↳ `:include`.
1. [Fallback preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#fallback-test-build-preprocessing) is best effort and promises nothing. It serves toolchains without a capable GCC-style preprocessor, and projects that set `:test_build` ↳ `:preprocess_force_fallback`. It expands no macros, and it can take other conditional branches than your compiler.
1. Delta builds miss some changes, and a test then builds or runs with old contents. Run `ceedling clobber` after you:
   - Move a mocked header to a deeper directory ([#1443](https://github.com/ThrowTheSwitch/Ceedling/issues/1443)).
   - Add a header that comes ahead of a same-named one on the search paths ([#1449](https://github.com/ThrowTheSwitch/Ceedling/issues/1449)).
   - Edit the file that [`:cmock` ↳ `:unity_helper_path`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#unity_helper_path) names.
   - Change a library that Ceedling can’t find in `:paths` ↳ `:libraries`, such as one that only a `-L` in `:flags` reaches. Libraries that the [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) builds are tracked.
   - Edit a macro that switches a test case on, in a header that the test mocks with `:treat_inlines` ⇒ `:include`.
   - Repair a build that failed for a missing `#include`, and then edit the header it names. Release builds miss this change too.
1. The first build doesn’t compile a source that a [Command Hooks](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/command-hooks/) `:pre_build` hook writes, since Ceedling lists a project’s files before the hook runs. Every build from a clean tree, as in CI, fails this way. Build a second time, or generate the file before you run `ceedling` ([#959](https://github.com/ThrowTheSwitch/Ceedling/issues/959)).
1. [`:libraries`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/libraries/) can’t link a library named by a path, such as `lib/libfoo.a`, with the default `:flag`. Write `foo`, and list `lib` in `:paths` ↳ `:libraries`. To name an exact file, use quotes, as in `':libfoo.a'`. Without them the build stops with a Ruby error.
1. Test and release builds leave out the C files that a dependency lists under `:artifacts` ↳ [`:source`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#source), and the link fails with `undefined reference`. List their directory in `:paths` ↳ `:source`.
1. The [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) stops every command with `uninitialized constant PROJECT_RELEASE_BUILD_TARGET` in a project without a release build. Set `:project` ↳ `:release_build` to `true`.
1. The first build of a clean checkout fails with `file not found` when a dependency’s `:artifacts` ↳ [`:includes`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#includes) hold a glob, such as `include/**`. Every later build builds the dependency again. Name the directories in place of the glob.
1. A mixin that replaces a single value with one of another type, such as `true` with `false` or `4` with `:auto`, logs a false warning: `Incompatible merge at key path …`. Ceedling uses the mixin’s value, so ignore the warning.
1. A `unity_config.h` whose directory is only in `:paths` ↳ `:include` reaches your tests but not Unity’s own source. The build stops with `unity_config.h: No such file or directory`. List the directory in `:paths` ↳ `:support`.
1. An escaped `\${1}` in a [tool argument](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/tools/) stays literal for the tool’s first command only. Later commands get a value in its place. There is no workaround ([PR #1511](https://github.com/ThrowTheSwitch/Ceedling/pull/1511)).
1. The [module generator’s](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/module-generator/) `module:stub` task stops with an error about `setup_skeletons` when the [FFF plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/fff/) is enabled. Disable FFF while you run it.
1. [gcov](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/gcov/) reports from `gcovr` leave out sources outside the project’s directory, such as `../shared/src/**`, and `gcovr` 8.9 can stop with `is not in the subpath of`. Set `:gcov` ↳ `:gcovr` ↳ `:report_root` to a directory that holds them all ([#1476](https://github.com/ThrowTheSwitch/Ceedling/issues/1476)).
1. `report:bullseye` on the same command line as a fresh `bullseye:` build writes reports that include Unity, test runners, and test files. Run it again, or as its own command after the build ([#1385](https://github.com/ThrowTheSwitch/Ceedling/issues/1385)).
1. A test whose build logs “Isolated ‘…’ into its own directory” compiles some files again on every build, though nothing changed. The build stays correct ([#1408](https://github.com/ThrowTheSwitch/Ceedling/issues/1408)).
1. `--log` prints every message to the console, whatever `--verbosity` says.
1. A duration can print as `1 minute 60.0 seconds` in place of `2 minutes`.
1. A `TEST_SOURCE_FILE()` path is relative to the project root. Update these paths when you move source files.
1. On Linux and macOS, a test, source, or build path that holds `"`, `$`, a backtick, or `\` can break the commands Ceedling runs. So can any special character in a path that your own tool leaves unquoted. Quote paths in `:tools`.
1. A `ceedling` command older than 1.2.2, such as a 1.2.1 gem’s, still runs its own code for `new`, `example`, `examples`, `upgrade`, `docs`, and `help` without a project, even where a project selects 1.2.2. Upgrade the Ceedling whose `ceedling` command you run, typically the gem.
1. The `ceedling` command you run rejects a command line option that only the installation a project selects knows. Run that installation’s own launcher, such as a `--local` project’s `./ceedling` (`.\ceedling.cmd` on Windows).
1. On Windows, a source far outside the project lengthens its build paths, since each `..` in its path adds `_up_/`. Ceedling warns as a path nears the 260-character limit.

### Partials

1. A module whose header has no include guard that Partials can use fails with `redefinition`, `redeclaration`, or `conflicting types`, where another header reaches it too. Open the header with `#ifndef SENSOR_H` and then `#define SENSOR_H` as its first code. Partials can’t rely on:
   - `#pragma once` or `#if !defined(SENSOR_H)`.
   - An `#ifndef` with another line ahead of its `#define`, such as an `#include`.
1. A module’s types can be defined twice, where another header brings in the module’s real header ahead of its Partial. The compiler reports errors such as `redeclaration of enumerator` ([#1463](https://github.com/ThrowTheSwitch/Ceedling/issues/1463), [#1466](https://github.com/ThrowTheSwitch/Ceedling/issues/1466)).
1. A Partial leaves out the header of another module the test builds as a Partial. The compiler reports errors such as `unknown type name` ([#1465](https://github.com/ThrowTheSwitch/Ceedling/issues/1465)).
1. A Mock Partial of the public functions of a module with no header stops the build or fails to compile. Give the module a header ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
1. A Partial [named by directory](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/directives/#naming-a-module-by-directory), as in `TEST_PARTIAL_MODULE_AT(src/drivers, sensor)`, has these faults:
   - It stops with `matches no files` where only an entry such as `.` in `:paths` ↳ `:include` reaches the module’s header. List the header’s directory ([#1459](https://github.com/ThrowTheSwitch/Ceedling/issues/1459)).
   - It stops with `matches no files` for a module with no header. Name the module without its directory ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
   - It can also link a same-named source, such as `lib/drivers/sensor.c`, and fail with `multiple definition`. List the directory of the module you test first in `:paths` ↳ `:source`.
1. A directory or module named like a macro your compiler defines, such as `linux` or `unix`, breaks its Partial. `TEST_PARTIAL_MODULE_AT(src/linux, sensor)` becomes `src/1`. Rename the directory or the module ([#1460](https://github.com/ThrowTheSwitch/Ceedling/issues/1460)).
1. A module source that includes its own header, and then a header that uses that header’s types or macros, fails in a Partial with `unknown type name` or `undeclared`. Move those types and macros into a header of their own, which each header that uses them includes.
1. The order of `#include`s can leave a Partial with an `unknown type name` error:
   - A module header includes another header after its own types, and that header uses them. Include the other header from the module’s source instead.
   - A module source reaches its own header only through another header, and that header uses the module’s types. Include the module’s header directly in the source, ahead of the other.
1. A module that one test both tests and mocks keeps its header’s inline helpers and `static` variables to its own Partial. Another Partial in that test that uses them fails to compile or link. Test the module in a test file of its own.
1. Some C forms are misread, and the generated Partial fails to compile or link:
   - A type that a macro creates, as the list and queue macros of `sys/queue.h` do.
   - A function’s `static` variable with a macro after its name, as in `static int count UNUSED;`. Write `static UNUSED int count;`.
   - A function’s `static` variable of an unnamed enum, as in `static enum { IDLE, RUN } mode;`, where a value shares its name with another at file scope. Rename the value, or name the enum’s type at file scope.
   - A function that returns a struct and has a stray `;` after its body, as in `struct ops make(int n) { … };`. Remove the `;`.
   - A variable with an asm label and a macro that takes an argument, as in `int MY_ALIGN(N) g asm("g_sym");`.
   - A digit separator of C23, as in `1'000`. The functions after it are missing from the Partial. Write `1000`.
   - A type written on a variable, as in `static struct { int depth; } slot;`. Define the type on its own.
   - A type named but not defined, as in `struct node;`, where warnings are errors.
   - A declaration that starts with a C23 attribute, as in `[[maybe_unused]] static int count;`. Write `static int count __attribute__((unused));`.
   - A type with a macro after its closing brace, as in `struct pk { … } PACKED;`. Write `struct PACKED pk { … };`.
1. A macro that a module retires with `#undef` stays defined in a test file with its Partial. It can collide with another macro of that name.
1. Partials do not support an `#include` inside a function’s body. The `#include` stays out of the Partial’s function. Where the file holds only macros, coverage reports leave the function’s lines out, and Ceedling warns. Where it holds code, the Partial fails to compile. Move the macros’ `#include` to the top of the source file.
1. Two modules that each have a file-scope variable or function of one name fail to link as Partials in one test. A Partial makes those names public.
1. Under fallback preprocessing, a Partial can’t be generated for a module with an `#include` that names a macro, or with a type behind a condition that fallback preprocessing can’t evaluate. The build stops and names the file and line.
1. Under fallback preprocessing, an `#if 0` or another directive inside a module’s block comment counts as a real one. A Partial can then lose all of the module’s code after it. Take the directive out of the comment ([PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)).
1. `gcov` reports can show a Partial’s function as not covered, or mark the wrong lines, where the function holds a long `#ifdef` block that is off. With Clang, a long comment or a run of blank lines does the same ([#1472](https://github.com/ThrowTheSwitch/Ceedling/issues/1472)).
1. A test build also compiles the original source of a module it tests as a Partial. That compile can warn `'f' used but never defined`, and `-Werror` then fails the build ([#1429](https://github.com/ThrowTheSwitch/Ceedling/issues/1429)).
1. `TEST_PARTIAL_CONFIG()` and its companions warn under `-std=c99 -pedantic` when they name a single function. Add an empty last argument, as in `TEST_PARTIAL_CONFIG(calc, twice, )` ([#1458](https://github.com/ThrowTheSwitch/Ceedling/issues/1458)).

### Resolved in 1.2.3

- `report:bullseye` reports including framework and test sources when run beside a fresh `bullseye:` build.
- A Partial misreading a declaration that a C23 attribute leads.
- A Partial failing for a module whose source includes its own header before a header that uses its types.
- An isolated header recompiling a test’s objects on every build.
- A Partial failing for a variable declared together with its type.
- A Partial reproducing a forward declaration such as `struct node;` as an invalid declaration.
- A Partial losing an attribute a macro writes after a type’s closing brace.
- A header named by a directory below a search path not being found.
- A mocked header that includes both `"stat.h"` and `<sys/stat.h>` losing its own.
- A header only `:files` ↳ `:include` supplies not being mockable.

### Resolved in 1.2.4

- A mock suffix stopping every build with a mock.
- A test named like `test_x_runner.c` not building.
- `TEST_SOURCE_FILE()` compiling a same-named file from another directory.
- A real inline function running in place of its mock where two mocked headers share a name.
- A header copy missing another header beside its original.
- An error exit code after every test passed.
- Delta builds missing a test case that a mocked header switches on.
- Builds missing a header’s changes after a failed build.
- Some comments and strings in C files being misread, and the code beside them lost.
- A Partial defining a module’s types twice.
- A Partial leaving out the header of another Partial’s module.
- A Mock Partial of a module with no header failing.
- Most faults of a Partial named by directory.
- A Partial losing code after a directive in a comment, under fallback preprocessing.
- `gcov` reports marking the wrong lines of a Partial.
- Warnings from the original source of a Partial’s module.
- A pedantic warning for `TEST_PARTIAL_CONFIG()` with one function.
- `gcovr` reports leaving out sources outside the project.
- `module:stub` failing with FFF.
- `--log` ignoring `--verbosity`.
- The Dependencies plugin failing in a project without a release build.
- Builds leaving out the C files of a dependency’s `:source`.
- A dependency’s globbed `:includes` failing the first build of a clean checkout.
- A false warning when a mixin replaces a single value with one of another type, such as `true` with `false`.
- Durations that print `60.0 seconds`.

---

## 1.2.1 — 2026-10-24

Ceedling 1.2.x requires Ruby 3+ but only unofficially supports Ruby 4.

1. Builds repeat some work. A header can be mocked, and a source compiled, once for each test that uses it. [Delta builds](https://docs.throwtheswitch.org/Ceedling/1.2.0/getting-started/builds/) and parallel builds make up for much of this.
1. An `#include` must resolve to a file in your configured [`:paths`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/). The build stops for a path that leads outside them, as one with too many `..` segments does.
1. Ceedling misreads some comments and strings in C files. The build then fails with a missing header or an undefined symbol ([PR #1510](https://github.com/ThrowTheSwitch/Ceedling/pull/1510), [PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)). The `#include` cases happen only with [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing) off:
   - A `//` inside a block comment, as in `/* see http://e.com */`, hides an `#include "mock_foo.h"` on the next line. With test preprocessing on, it gives later test cases the wrong line number in results. Write that comment as a `//` comment.
   - A quoted word in a comment beside an `#include`, as in `#include "mock_foo.h" /* the "fake" one */`, spoils the name of the header. Move the comment to its own line.
   - An `#include` between the end of one block comment and a second comment, as in `*/ #include "mock_foo.h" /* now */`, is lost. Move the `#include` to its own line.
   - A `//` inside a string, as in `TEST_SOURCE_FILE("src//helper.c")`, hides the rest of the line. Write a single `/`.
   - An `#include` inside a string, as in `"#include <gen_api.h>\n"`, counts as a real one, and the generated test runner can fail to compile. Split the string, as in `"#" "include <gen_api.h>\n"`.
1. With [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing), a mock named by a macro that another header defines, as in `#include MOCK_HEADER`, can’t be found. Define the macro in `:defines` ↳ `:test`.
1. A mock `#include` that climbs with `..` from the test file, such as `#include "../src/drivers/mock_foo.h"`, can fail to compile. Name the mock from a search path instead, as in `#include "drivers/mock_foo.h"`.
1. A header or mock named by a directory below a search path, as in `#include "drivers/mock_foo.h"` with only `src/` listed, stops the build with ``Found no file … in search paths``. List each directory, as the glob `src/**` does ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include` and mock preprocessing, a mocked header that includes both its own `"stat.h"` and `<sys/stat.h>`, or any such pair, loses its own. The mock fails to compile with `unknown type name`. Name your header by a path from a search path, as in `#include "drivers/stat.h"`.
1. A header that only `:files` ↳ `:include` supplies can’t be mocked. List its directory in `:paths` ↳ `:include` ([#1415](https://github.com/ThrowTheSwitch/Ceedling/issues/1415)).
1. A header that only [`:files` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/files/) supplies isn’t found when a test reaches it through another header or a source file. List its directory in [`:paths` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/#paths-include).
1. A mock of a system header, such as `sys/socket.h`, stops the build with ``Found no file … in search paths``. Ceedling doesn’t know the directories your toolchain searches on its own. List the header’s own directory, such as `/usr/include/x86_64-linux-gnu/sys/`, in `:paths` ↳ `:include`, and include the mock by its filename. Set `:cmock` ↳ `:treat_externs` ⇒ `:include` where the header declares its functions `extern`, as glibc’s do, and `:project` ↳ `:use_test_preprocessor` to `:mocks` or `:all`, since CMock can’t expand such a header’s macros.
1. A mock keeps the source of every [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) header out of the test. With `a/mock_foo.h` and `b/foo.h` in one test, `b/foo.c` isn’t linked, and the link fails with `undefined reference`. Rename one of the two modules.
1. With test preprocessing, `#include "b/uart.h"` in a test can link the `uart.c` of another directory, where `:paths` ↳ `:include` lists `src/b` by itself. A notice names the file it chose. List `src/**` in place of the single directories.
1. [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file) with a path can compile a same-named file from another directory. With `lib/` listed ahead of `src/`, `TEST_SOURCE_FILE("src/foo.c")` compiles `lib/foo.c`. List the directory of the file you want first in `:paths` ↳ `:source`.
1. A mock suffix, set with [`:cmock` ↳ `:mock_suffix`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#mock_suffix), stops every test build that includes a mock. Use only a prefix ([#1446](https://github.com/ThrowTheSwitch/Ceedling/issues/1446)).
1. A test file named like `test_x_runner.c` stops the build with ``Found no file `test_x_runner.c` in search paths``. Rename it ([#1444](https://github.com/ThrowTheSwitch/Ceedling/issues/1444)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include`, a test can call a mocked header’s real inline function in place of its mock. For a chain of headers, include the mock ahead of the others in the test file ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)). It happens where:
   - A test reaches the mocked header through two headers beside it, as `a.h` includes `b.h`, and `b.h` includes `foo.h`.
   - Only a source file reads the header that includes the mocked one, and the test file doesn’t.
   - A test mocks two headers of one name.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, Ceedling can compile a test with a copy of a header that sits beside a mocked one. Two faults follow:
   - The copy can miss another header beside its original, or find one of that name elsewhere, and the test fails to compile. List the original’s directory first in `:paths` ↳ `:include`.
   - After the copy repairs a failed compile, the build ends with an error exit code though every test passed.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes `"part.h"` from beside itself can get another directory’s `part.h`. The test then fails to compile or gets a wrong value. List the mocked header’s directory first in `:paths` ↳ `:include`.
1. [Fallback preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#fallback-test-build-preprocessing) is best effort and promises nothing. It serves toolchains without a capable GCC-style preprocessor, and projects that set `:test_build` ↳ `:preprocess_force_fallback`. It expands no macros, and it can take other conditional branches than your compiler.
1. Delta builds miss some changes, and a test then builds or runs with old contents. Run `ceedling clobber` after you:
   - Move a mocked header to a deeper directory ([#1443](https://github.com/ThrowTheSwitch/Ceedling/issues/1443)).
   - Add a header that comes ahead of a same-named one on the search paths ([#1449](https://github.com/ThrowTheSwitch/Ceedling/issues/1449)).
   - Edit the file that [`:cmock` ↳ `:unity_helper_path`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#unity_helper_path) names.
   - Change any library, even one that the [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) builds ([#1368](https://github.com/ThrowTheSwitch/Ceedling/issues/1368)).
   - Edit a macro that switches a test case on, in a header that the test mocks with `:treat_inlines` ⇒ `:include`.
   - Repair a build that failed for a missing `#include`, and then edit the header it names. Release builds miss this change too.
1. The first build doesn’t compile a source that a [Command Hooks](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/command-hooks/) `:pre_build` hook writes, since Ceedling lists a project’s files before the hook runs. Every build from a clean tree, as in CI, fails this way. Build a second time, or generate the file before you run `ceedling` ([#959](https://github.com/ThrowTheSwitch/Ceedling/issues/959)).
1. [`:libraries`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/libraries/) can’t link a library named by a path, such as `lib/libfoo.a`, with the default `:flag`. Write `foo`, and list `lib` in `:paths` ↳ `:libraries`. To name an exact file, use quotes, as in `':libfoo.a'`. Without them the build stops with a Ruby error.
1. Test and release builds leave out the C files that a dependency lists under `:artifacts` ↳ [`:source`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#source), and the link fails with `undefined reference`. List their directory in `:paths` ↳ `:source`.
1. The [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) stops every command with `uninitialized constant PROJECT_RELEASE_BUILD_TARGET` in a project without a release build. Set `:project` ↳ `:release_build` to `true`.
1. The first build of a clean checkout fails with `file not found` when a dependency’s `:artifacts` ↳ [`:includes`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#includes) hold a glob, such as `include/**`. Every later build builds the dependency again. Name the directories in place of the glob.
1. A mixin that replaces a single value with one of another type, such as `true` with `false` or `4` with `:auto`, logs a false warning: `Incompatible merge at key path …`. Ceedling uses the mixin’s value, so ignore the warning.
1. A `unity_config.h` whose directory is only in `:paths` ↳ `:include` reaches your tests but not Unity’s own source. The build stops with `unity_config.h: No such file or directory`. List the directory in `:paths` ↳ `:support`.
1. An escaped `\${1}` in a [tool argument](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/tools/) stays literal for the tool’s first command only. Later commands get a value in its place. There is no workaround ([PR #1511](https://github.com/ThrowTheSwitch/Ceedling/pull/1511)).
1. The [module generator’s](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/module-generator/) `module:stub` task stops with an error about `setup_skeletons` when the [FFF plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/fff/) is enabled. Disable FFF while you run it.
1. [gcov](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/gcov/) reports from `gcovr` leave out sources outside the project’s directory, such as `../shared/src/**`, and `gcovr` 8.9 can stop with `is not in the subpath of`. Set `:gcov` ↳ `:gcovr` ↳ `:report_root` to a directory that holds them all ([#1476](https://github.com/ThrowTheSwitch/Ceedling/issues/1476)).
1. `report:bullseye` on the same command line as a fresh `bullseye:` build writes reports that include Unity, test runners, and test files. Run it again, or as its own command after the build ([#1385](https://github.com/ThrowTheSwitch/Ceedling/issues/1385)).
1. A test whose build logs “Isolated ‘…’ into its own directory” compiles some files again on every build, though nothing changed. The build stays correct ([#1408](https://github.com/ThrowTheSwitch/Ceedling/issues/1408)).
1. `--log` prints every message to the console, whatever `--verbosity` says.
1. A duration can print as `1 minute 60.0 seconds` in place of `2 minutes`.
1. A `TEST_SOURCE_FILE()` path is relative to the project root. Update these paths when you move source files.
1. A test can’t run when its file name, its directory below its test root, or the build root holds a space, an apostrophe, or another character the shell reads, such as `&`, `;`, `(`, or `|`. Every case reports a crash, or the build stops. Paths in the cppcheck, Dependencies, and Valgrind tools break the same way. Rename the file, or quote the test fixture’s executable, with `:tools` ↳ `:test_fixture` ↳ `:executable` ⇒ `'"${1}"'` ([#1373](https://github.com/ThrowTheSwitch/Ceedling/issues/1373)).
1. The `ceedling` command loads the installation a project selects into its own process, where the code of the two mixes. The 1.2.1 gem’s command fails in a project that vendors 1.2.0, for example. Upgrade the Ceedling whose `ceedling` command you run, typically the gem, to 1.2.2 ([#1365](https://github.com/ThrowTheSwitch/Ceedling/issues/1365)).
1. A `--local` project’s `./ceedling` fails with “`vendor/ceedling/vendor/unity/test/targets` does not exist”. Run the project with the gem’s `ceedling` command.
1. With a `:paths` root such as `../**`, beside headers far outside the project, a mock can be written outside the build directory. The build stops with “Found no file … in search paths”. Give those headers’ own directories as roots ([#1370](https://github.com/ThrowTheSwitch/Ceedling/issues/1370)).
1. Same-named sources in one build can share one object, so that one replaces the other. This happens with release sources below two roots, sources below nested roots, and sources named by `:files`. Rename one of them.
1. `:project` ↳ `:build_root` ⇒ `.` lets `clobber` delete the project’s own `test/` directory. Give the build a directory of its own, such as `build`.
1. A `-:` `:paths` entry removes only the directory it names, not the directories below it. Add a `-:` entry for each, or use a glob such as `-:src/legacy/**`.
1. `~` in a configured path names a directory called `~`, not your home directory. Write the full path instead.
1. A `:files` glob such as `+:**/*.c` collects the build directory’s own mocks, runners, and vendored Unity and CMock sources, and test files, and a release build then stops compiling them. Write the glob below your own source directories, such as `+:src/**/*.c`. A source root holding the test root also collects test files into a release build; add a `-:` `:files` entry for them.
1. On Windows, a build can fail with a directory in `build/vendor/` where a Unity, CMock, or CException file belongs, such as `unity.h`. Windows Data Deduplication on the drive that holds your Ruby installation can cause it. Delete `build/vendor/` and rebuild ([#1376](https://github.com/ThrowTheSwitch/Ceedling/issues/1376)).

### Partials

1. A module whose header has no include guard that Partials can use fails with `redefinition`, `redeclaration`, or `conflicting types`, where another header reaches it too. Open the header with `#ifndef SENSOR_H` and then `#define SENSOR_H` as its first code. Partials can’t rely on:
   - `#pragma once` or `#if !defined(SENSOR_H)`.
   - An `#ifndef` with another line ahead of its `#define`, such as an `#include`.
1. A module’s types can be defined twice, where another header brings in the module’s real header ahead of its Partial. The compiler reports errors such as `redeclaration of enumerator` ([#1463](https://github.com/ThrowTheSwitch/Ceedling/issues/1463), [#1466](https://github.com/ThrowTheSwitch/Ceedling/issues/1466)).
1. A Partial leaves out the header of another module the test builds as a Partial. The compiler reports errors such as `unknown type name` ([#1465](https://github.com/ThrowTheSwitch/Ceedling/issues/1465)).
1. A Mock Partial of the public functions of a module with no header stops the build or fails to compile. Give the module a header ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
1. A Partial [named by directory](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/directives/#naming-a-module-by-directory), as in `TEST_PARTIAL_MODULE_AT(src/drivers, sensor)`, has these faults:
   - It stops with `matches no files` where only an entry such as `.` in `:paths` ↳ `:include` reaches the module’s header. List the header’s directory, and name the module without its own ([#1459](https://github.com/ThrowTheSwitch/Ceedling/issues/1459)).
   - It stops with `matches no files` for a module with no header. Name the module without its directory ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
   - It can also link a same-named source, such as `lib/drivers/sensor.c`, and fail with `multiple definition`. Rename one of the two.
   - A gcov build fails with `multiple definition` where the module lies below a long or deep source root.
1. A directory or module named like a macro your compiler defines, such as `linux` or `unix`, breaks its Partial. `TEST_PARTIAL_MODULE_AT(src/linux, sensor)` becomes `src/1`. Rename the directory or the module ([#1460](https://github.com/ThrowTheSwitch/Ceedling/issues/1460)).
1. A module source that includes its own header, and then a header that uses that header’s types or macros, fails in a Partial with `unknown type name` or `undeclared`. Move those types and macros into a header of their own, which each header that uses them includes.
1. The order of `#include`s can leave a Partial with an `unknown type name` error:
   - A module header includes another header after its own types, and that header uses them. Include the other header from the module’s source instead.
   - A module source reaches its own header only through another header, and that header uses the module’s types. Include the module’s header directly in the source, ahead of the other.
1. A module that one test both tests and mocks keeps its header’s inline helpers and `static` variables to its own Partial. Another Partial in that test that uses them fails to compile or link. Test the module in a test file of its own.
1. Some C forms are misread, and the generated Partial fails to compile or link:
   - A type that a macro creates, as the list and queue macros of `sys/queue.h` do.
   - A function’s `static` variable with a macro after its name, as in `static int count UNUSED;`. Write `static UNUSED int count;`.
   - A function’s `static` variable of an unnamed enum, as in `static enum { IDLE, RUN } mode;`, where a value shares its name with another at file scope. Rename the value, or name the enum’s type at file scope.
   - A function that returns a struct and has a stray `;` after its body, as in `struct ops make(int n) { … };`. Remove the `;`.
   - A variable with an asm label and a macro that takes an argument, as in `int MY_ALIGN(N) g asm("g_sym");`.
   - A digit separator of C23, as in `1'000`. The functions after it are missing from the Partial. Write `1000`.
   - A type written on a variable, as in `static struct { int depth; } slot;`. Define the type on its own.
   - A type named but not defined, as in `struct node;`, where warnings are errors.
   - A declaration that starts with a C23 attribute, as in `[[maybe_unused]] static int count;`. Write `static int count __attribute__((unused));`.
   - A type with a macro after its closing brace, as in `struct pk { … } PACKED;`. Write `struct PACKED pk { … };`.
1. A macro that a module retires with `#undef` stays defined in a test file with its Partial. It can collide with another macro of that name.
1. Partials do not support an `#include` inside a function’s body. The `#include` stays out of the Partial’s function. Where the file holds only macros, coverage reports leave the function’s lines out, and Ceedling warns. Where it holds code, the Partial fails to compile. Move the macros’ `#include` to the top of the source file.
1. Two modules that each have a file-scope variable or function of one name fail to link as Partials in one test. A Partial makes those names public.
1. Under fallback preprocessing, a Partial can’t be generated for a module with an `#include` that names a macro, or with a type behind a condition that fallback preprocessing can’t evaluate. The build stops and names the file and line.
1. Under fallback preprocessing, an `#if 0` or another directive inside a module’s block comment counts as a real one. A Partial can then lose all of the module’s code after it. Take the directive out of the comment ([PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)).
1. `gcov` reports can show a Partial’s function as not covered, or mark the wrong lines, where the function holds a long `#ifdef` block that is off. With Clang, a long comment or a run of blank lines does the same ([#1472](https://github.com/ThrowTheSwitch/Ceedling/issues/1472)).
1. A test build also compiles the original source of a module it tests as a Partial. That compile can warn `'f' used but never defined`, and `-Werror` then fails the build ([#1429](https://github.com/ThrowTheSwitch/Ceedling/issues/1429)).
1. `TEST_PARTIAL_CONFIG()` and its companions warn under `-std=c99 -pedantic` when they name a single function. Add an empty last argument, as in `TEST_PARTIAL_CONFIG(calc, twice, )` ([#1458](https://github.com/ThrowTheSwitch/Ceedling/issues/1458)).

### Resolved in 1.2.2

- The mixing of two installations’ code.
- `./ceedling` failing in a `--local` project.
- Delta builds not relinking a changed library.
- Most shell characters in a path stopping a test from running.
- Mocks written outside the build directory.
- Same-named sources sharing an object.
- `clobber` emptying a project under a `.` build root.
- `-:` entries keeping the directories below them.
- `~` in a configured path naming a directory called `~`, not your home directory.
- A directory left in `build/vendor/` for a file `lstat` misreported failing every build.

The [Changelog](Changelog.md) lists every other fix since this release.

### Resolved in 1.2.3

- `report:bullseye` reports including framework and test sources when run beside a fresh `bullseye:` build.
- A Partial misreading a declaration that a C23 attribute leads.
- A Partial failing for a module whose source includes its own header before a header that uses its types.
- An isolated header recompiling a test’s objects on every build.
- A Partial failing for a variable declared together with its type.
- A Partial reproducing a forward declaration such as `struct node;` as an invalid declaration.
- A Partial losing an attribute a macro writes after a type’s closing brace.
- A header named by a directory below a search path not being found.
- A mocked header that includes both `"stat.h"` and `<sys/stat.h>` losing its own.
- A header only `:files` ↳ `:include` supplies not being mockable.

### Resolved in 1.2.4

- A mock suffix stopping every build with a mock.
- A test named like `test_x_runner.c` not building.
- `TEST_SOURCE_FILE()` compiling a same-named file from another directory.
- A real inline function running in place of its mock where two mocked headers share a name.
- A header copy missing another header beside its original.
- An error exit code after every test passed.
- Delta builds missing a test case that a mocked header switches on.
- Builds missing a header’s changes after a failed build.
- Some comments and strings in C files being misread, and the code beside them lost.
- A Partial defining a module’s types twice.
- A Partial leaving out the header of another Partial’s module.
- A Mock Partial of a module with no header failing.
- Most faults of a Partial named by directory.
- A Partial losing code after a directive in a comment, under fallback preprocessing.
- `gcov` reports marking the wrong lines of a Partial.
- Warnings from the original source of a Partial’s module.
- A pedantic warning for `TEST_PARTIAL_CONFIG()` with one function.
- `gcovr` reports leaving out sources outside the project.
- `module:stub` failing with FFF.
- `--log` ignoring `--verbosity`.
- The Dependencies plugin failing in a project without a release build.
- Builds leaving out the C files of a dependency’s `:source`.
- A dependency’s globbed `:includes` failing the first build of a clean checkout.
- A false warning when a mixin replaces a single value with one of another type, such as `true` with `false`.
- Durations that print `60.0 seconds`.

---

## 1.2.0 — 2026-10-21

Ceedling 1.2.x requires Ruby 3+ but only unofficially supports Ruby 4.

1. Builds repeat some work. A header can be mocked, and a source compiled, once for each test that uses it. [Delta builds](https://docs.throwtheswitch.org/Ceedling/1.2.0/getting-started/builds/) and parallel builds make up for much of this.
1. An `#include` must resolve to a file in your configured [`:paths`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/). The build stops for a path that leads outside them, as one with too many `..` segments does.
1. Ceedling misreads some comments and strings in C files. The build then fails with a missing header or an undefined symbol ([PR #1510](https://github.com/ThrowTheSwitch/Ceedling/pull/1510), [PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)). The `#include` cases happen only with [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing) off:
   - A `//` inside a block comment, as in `/* see http://e.com */`, hides an `#include "mock_foo.h"` on the next line. With test preprocessing on, it gives later test cases the wrong line number in results. Write that comment as a `//` comment.
   - A quoted word in a comment beside an `#include`, as in `#include "mock_foo.h" /* the "fake" one */`, spoils the name of the header. Move the comment to its own line.
   - An `#include` between the end of one block comment and a second comment, as in `*/ #include "mock_foo.h" /* now */`, is lost. Move the `#include` to its own line.
   - A `//` inside a string, as in `TEST_SOURCE_FILE("src//helper.c")`, hides the rest of the line. Write a single `/`.
   - An `#include` inside a string, as in `"#include <gen_api.h>\n"`, counts as a real one, and the generated test runner can fail to compile. Split the string, as in `"#" "include <gen_api.h>\n"`.
1. With [test preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#test-preprocessing), a mock named by a macro that another header defines, as in `#include MOCK_HEADER`, can’t be found. Define the macro in `:defines` ↳ `:test`.
1. A mock `#include` that climbs with `..` from the test file, such as `#include "../src/drivers/mock_foo.h"`, can fail to compile. Name the mock from a search path instead, as in `#include "drivers/mock_foo.h"`.
1. A header or mock named by a directory below a search path, as in `#include "drivers/mock_foo.h"` with only `src/` listed, stops the build with ``Found no file … in search paths``. List each directory, as the glob `src/**` does ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include` and mock preprocessing, a mocked header that includes both its own `"stat.h"` and `<sys/stat.h>`, or any such pair, loses its own. The mock fails to compile with `unknown type name`. Name your header by a path from a search path, as in `#include "drivers/stat.h"`.
1. A header that only `:files` ↳ `:include` supplies can’t be mocked. List its directory in `:paths` ↳ `:include` ([#1415](https://github.com/ThrowTheSwitch/Ceedling/issues/1415)).
1. A header that only [`:files` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/files/) supplies isn’t found when a test reaches it through another header or a source file. List its directory in [`:paths` ↳ `:include`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/paths/#paths-include).
1. A mock of a system header, such as `sys/socket.h`, stops the build with ``Found no file … in search paths``. Ceedling doesn’t know the directories your toolchain searches on its own. List the header’s own directory, such as `/usr/include/x86_64-linux-gnu/sys/`, in `:paths` ↳ `:include`, and include the mock by its filename. Set `:cmock` ↳ `:treat_externs` ⇒ `:include` where the header declares its functions `extern`, as glibc’s do, and `:project` ↳ `:use_test_preprocessor` to `:mocks` or `:all`, since CMock can’t expand such a header’s macros.
1. A mock keeps the source of every [same-named](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#distinguishing-same-named-files) header out of the test. With `a/mock_foo.h` and `b/foo.h` in one test, `b/foo.c` isn’t linked, and the link fails with `undefined reference`. Rename one of the two modules.
1. With test preprocessing, `#include "b/uart.h"` in a test can link the `uart.c` of another directory, where `:paths` ↳ `:include` lists `src/b` by itself. A notice names the file it chose. List `src/**` in place of the single directories.
1. [`TEST_SOURCE_FILE()`](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/build-directives/#test_source_file) with a path can compile a same-named file from another directory. With `lib/` listed ahead of `src/`, `TEST_SOURCE_FILE("src/foo.c")` compiles `lib/foo.c`. List the directory of the file you want first in `:paths` ↳ `:source`.
1. A mock suffix, set with [`:cmock` ↳ `:mock_suffix`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#mock_suffix), stops every test build that includes a mock. Use only a prefix ([#1446](https://github.com/ThrowTheSwitch/Ceedling/issues/1446)).
1. A test file named like `test_x_runner.c` stops the build with ``Found no file `test_x_runner.c` in search paths``. Rename it ([#1444](https://github.com/ThrowTheSwitch/Ceedling/issues/1444)).
1. With [`:cmock`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/) ↳ `:treat_inlines` ⇒ `:include`, a test can call a mocked header’s real inline function in place of its mock. For a chain of headers, include the mock ahead of the others in the test file ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)). It happens where:
   - A test reaches the mocked header through two headers beside it, as `a.h` includes `b.h`, and `b.h` includes `foo.h`.
   - Only a source file reads the header that includes the mocked one, and the test file doesn’t.
   - A test mocks two headers of one name.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, Ceedling can compile a test with a copy of a header that sits beside a mocked one. Two faults follow:
   - The copy can miss another header beside its original, or find one of that name elsewhere, and the test fails to compile. List the original’s directory first in `:paths` ↳ `:include`.
   - After the copy repairs a failed compile, the build ends with an error exit code though every test passed.
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes `"part.h"` from beside itself can get another directory’s `part.h`. The test then fails to compile or gets a wrong value. List the mocked header’s directory first in `:paths` ↳ `:include`.
1. [Fallback preprocessing](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/conventions/#fallback-test-build-preprocessing) is best effort and promises nothing. It serves toolchains without a capable GCC-style preprocessor, and projects that set `:test_build` ↳ `:preprocess_force_fallback`. It expands no macros, and it can take other conditional branches than your compiler.
1. Delta builds miss some changes, and a test then builds or runs with old contents. Run `ceedling clobber` after you:
   - Move a mocked header to a deeper directory ([#1443](https://github.com/ThrowTheSwitch/Ceedling/issues/1443)).
   - Add a header that comes ahead of a same-named one on the search paths ([#1449](https://github.com/ThrowTheSwitch/Ceedling/issues/1449)).
   - Edit the file that [`:cmock` ↳ `:unity_helper_path`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/cmock/#unity_helper_path) names.
   - Change any library, even one that the [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) builds ([#1368](https://github.com/ThrowTheSwitch/Ceedling/issues/1368)).
   - Edit a macro that switches a test case on, in a header that the test mocks with `:treat_inlines` ⇒ `:include`.
   - Repair a build that failed for a missing `#include`, and then edit the header it names. Release builds miss this change too.
1. The first build doesn’t compile a source that a [Command Hooks](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/command-hooks/) `:pre_build` hook writes, since Ceedling lists a project’s files before the hook runs. Every build from a clean tree, as in CI, fails this way. Build a second time, or generate the file before you run `ceedling` ([#959](https://github.com/ThrowTheSwitch/Ceedling/issues/959)).
1. [`:libraries`](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/libraries/) can’t link a library named by a path, such as `lib/libfoo.a`, with the default `:flag`. Write `foo`, and list `lib` in `:paths` ↳ `:libraries`. To name an exact file, use quotes, as in `':libfoo.a'`. Without them the build stops with a Ruby error.
1. Test and release builds leave out the C files that a dependency lists under `:artifacts` ↳ [`:source`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#source), and the link fails with `undefined reference`. List their directory in `:paths` ↳ `:source`.
1. The [Dependencies plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/) stops every command with `uninitialized constant PROJECT_RELEASE_BUILD_TARGET` in a project without a release build. Set `:project` ↳ `:release_build` to `true`.
1. The first build of a clean checkout fails with `file not found` when a dependency’s `:artifacts` ↳ [`:includes`](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/dependencies/#includes) hold a glob, such as `include/**`. Every later build builds the dependency again. Name the directories in place of the glob.
1. A mixin that replaces a single value with one of another type, such as `true` with `false` or `4` with `:auto`, logs a false warning: `Incompatible merge at key path …`. Ceedling uses the mixin’s value, so ignore the warning.
1. A `unity_config.h` whose directory is only in `:paths` ↳ `:include` reaches your tests but not Unity’s own source. The build stops with `unity_config.h: No such file or directory`. List the directory in `:paths` ↳ `:support`.
1. An escaped `\${1}` in a [tool argument](https://docs.throwtheswitch.org/Ceedling/1.2.0/configuration/reference/tools/) stays literal for the tool’s first command only. Later commands get a value in its place. There is no workaround ([PR #1511](https://github.com/ThrowTheSwitch/Ceedling/pull/1511)).
1. The [module generator’s](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/module-generator/) `module:stub` task stops with an error about `setup_skeletons` when the [FFF plugin](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/fff/) is enabled. Disable FFF while you run it.
1. [gcov](https://docs.throwtheswitch.org/Ceedling/1.2.0/plugins/gcov/) reports from `gcovr` leave out sources outside the project’s directory, such as `../shared/src/**`, and `gcovr` 8.9 can stop with `is not in the subpath of`. Set `:gcov` ↳ `:gcovr` ↳ `:report_root` to a directory that holds them all ([#1476](https://github.com/ThrowTheSwitch/Ceedling/issues/1476)).
1. `report:bullseye` on the same command line as a fresh `bullseye:` build writes reports that include Unity, test runners, and test files. Run it again, or as its own command after the build ([#1385](https://github.com/ThrowTheSwitch/Ceedling/issues/1385)).
1. A test whose build logs “Isolated ‘…’ into its own directory” compiles some files again on every build, though nothing changed. The build stays correct ([#1408](https://github.com/ThrowTheSwitch/Ceedling/issues/1408)).
1. `--log` prints every message to the console, whatever `--verbosity` says.
1. A duration can print as `1 minute 60.0 seconds` in place of `2 minutes`.
1. A `TEST_SOURCE_FILE()` path is relative to the project root. Update these paths when you move source files.
1. A test can’t run when its file name, its directory below its test root, or the build root holds a space, an apostrophe, or another character the shell reads, such as `&`, `;`, `(`, or `|`. Every case reports a crash, or the build stops. Paths in the cppcheck, Dependencies, and Valgrind tools break the same way. Rename the file, or quote the test fixture’s executable, with `:tools` ↳ `:test_fixture` ↳ `:executable` ⇒ `'"${1}"'` ([#1373](https://github.com/ThrowTheSwitch/Ceedling/issues/1373)).
1. The `ceedling` command loads the installation a project selects into its own process, where the code of the two mixes. The 1.2.1 gem’s command fails in a project that vendors 1.2.0, for example. Upgrade the Ceedling whose `ceedling` command you run, typically the gem, to 1.2.2 ([#1365](https://github.com/ThrowTheSwitch/Ceedling/issues/1365)).
1. A `--local` project’s `./ceedling` fails with “`vendor/ceedling/vendor/unity/test/targets` does not exist”. Run the project with the gem’s `ceedling` command.
1. With a `:paths` root such as `../**`, beside headers far outside the project, a mock can be written outside the build directory. The build stops with “Found no file … in search paths”. Give those headers’ own directories as roots ([#1370](https://github.com/ThrowTheSwitch/Ceedling/issues/1370)).
1. Same-named sources in one build can share one object, so that one replaces the other. This happens with release sources below two roots, sources below nested roots, and sources named by `:files`. Rename one of them.
1. `:project` ↳ `:build_root` ⇒ `.` lets `clobber` delete the project’s own `test/` directory. Give the build a directory of its own, such as `build`.
1. A `-:` `:paths` entry removes only the directory it names, not the directories below it. Add a `-:` entry for each, or use a glob such as `-:src/legacy/**`.
1. `~` in a configured path names a directory called `~`, not your home directory. Write the full path instead.
1. A `:files` glob such as `+:**/*.c` collects the build directory’s own mocks, runners, and vendored Unity and CMock sources, and test files, and a release build then stops compiling them. Write the glob below your own source directories, such as `+:src/**/*.c`. A source root holding the test root also collects test files into a release build; add a `-:` `:files` entry for them.
1. On Windows, a build can fail because a file of Unity, CMock, or CException is copied into `build/vendor/` as a directory, and every later build then fails too. Windows Data Deduplication on the drive that holds your Ruby installation can cause it. Install Ruby and the gem on a local drive, or exclude them from deduplication ([#1376](https://github.com/ThrowTheSwitch/Ceedling/issues/1376)).

### Partials

1. A module whose header has no include guard that Partials can use fails with `redefinition`, `redeclaration`, or `conflicting types`, where another header reaches it too. Open the header with `#ifndef SENSOR_H` and then `#define SENSOR_H` as its first code. Partials can’t rely on:
   - `#pragma once` or `#if !defined(SENSOR_H)`.
   - An `#ifndef` with another line ahead of its `#define`, such as an `#include`.
1. A module’s types can be defined twice, where another header brings in the module’s real header ahead of its Partial. The compiler reports errors such as `redeclaration of enumerator` ([#1463](https://github.com/ThrowTheSwitch/Ceedling/issues/1463), [#1466](https://github.com/ThrowTheSwitch/Ceedling/issues/1466)).
1. A Partial leaves out the header of another module the test builds as a Partial. The compiler reports errors such as `unknown type name` ([#1465](https://github.com/ThrowTheSwitch/Ceedling/issues/1465)).
1. A Mock Partial of the public functions of a module with no header stops the build or fails to compile. Give the module a header ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
1. A Partial [named by directory](https://docs.throwtheswitch.org/Ceedling/1.2.0/testing-guide/partials/directives/#naming-a-module-by-directory), as in `TEST_PARTIAL_MODULE_AT(src/drivers, sensor)`, has these faults:
   - It stops with `matches no files` where only an entry such as `.` in `:paths` ↳ `:include` reaches the module’s header. List the header’s directory, and name the module without its own ([#1459](https://github.com/ThrowTheSwitch/Ceedling/issues/1459)).
   - It stops with `matches no files` for a module with no header. Name the module without its directory ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
   - It can also link a same-named source, such as `lib/drivers/sensor.c`, and fail with `multiple definition`. Rename one of the two.
   - A gcov build fails with `multiple definition` where the module lies below a long or deep source root.
1. A directory or module named like a macro your compiler defines, such as `linux` or `unix`, breaks its Partial. `TEST_PARTIAL_MODULE_AT(src/linux, sensor)` becomes `src/1`. Rename the directory or the module ([#1460](https://github.com/ThrowTheSwitch/Ceedling/issues/1460)).
1. A module source that includes its own header, and then a header that uses that header’s types or macros, fails in a Partial with `unknown type name` or `undeclared`. Move those types and macros into a header of their own, which each header that uses them includes.
1. The order of `#include`s can leave a Partial with an `unknown type name` error:
   - A module header includes another header after its own types, and that header uses them. Include the other header from the module’s source instead.
   - A module source reaches its own header only through another header, and that header uses the module’s types. Include the module’s header directly in the source, ahead of the other.
1. A module that one test both tests and mocks keeps its header’s inline helpers and `static` variables to its own Partial. Another Partial in that test that uses them fails to compile or link. Test the module in a test file of its own.
1. Some C forms are misread, and the generated Partial fails to compile or link:
   - A type that a macro creates, as the list and queue macros of `sys/queue.h` do.
   - A function’s `static` variable with a macro after its name, as in `static int count UNUSED;`. Write `static UNUSED int count;`.
   - A function’s `static` variable of an unnamed enum, as in `static enum { IDLE, RUN } mode;`, where a value shares its name with another at file scope. Rename the value, or name the enum’s type at file scope.
   - A function that returns a struct and has a stray `;` after its body, as in `struct ops make(int n) { … };`. Remove the `;`.
   - A variable with an asm label and a macro that takes an argument, as in `int MY_ALIGN(N) g asm("g_sym");`.
   - A digit separator of C23, as in `1'000`. The functions after it are missing from the Partial. Write `1000`.
   - A type written on a variable, as in `static struct { int depth; } slot;`. Define the type on its own.
   - A type named but not defined, as in `struct node;`, where warnings are errors.
   - A declaration that starts with a C23 attribute, as in `[[maybe_unused]] static int count;`. Write `static int count __attribute__((unused));`.
   - A type with a macro after its closing brace, as in `struct pk { … } PACKED;`. Write `struct PACKED pk { … };`.
1. A macro that a module retires with `#undef` stays defined in a test file with its Partial. It can collide with another macro of that name.
1. Partials do not support an `#include` inside a function’s body. The `#include` stays out of the Partial’s function. Where the file holds only macros, coverage reports leave the function’s lines out, and Ceedling warns. Where it holds code, the Partial fails to compile. Move the macros’ `#include` to the top of the source file.
1. Two modules that each have a file-scope variable or function of one name fail to link as Partials in one test. A Partial makes those names public.
1. Under fallback preprocessing, a Partial can’t be generated for a module with an `#include` that names a macro, or with a type behind a condition that fallback preprocessing can’t evaluate. The build stops and names the file and line.
1. Under fallback preprocessing, an `#if 0` or another directive inside a module’s block comment counts as a real one. A Partial can then lose all of the module’s code after it. Take the directive out of the comment ([PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)).
1. `gcov` reports can show a Partial’s function as not covered, or mark the wrong lines, where the function holds a long `#ifdef` block that is off. With Clang, a long comment or a run of blank lines does the same ([#1472](https://github.com/ThrowTheSwitch/Ceedling/issues/1472)).
1. A test build also compiles the original source of a module it tests as a Partial. That compile can warn `'f' used but never defined`, and `-Werror` then fails the build ([#1429](https://github.com/ThrowTheSwitch/Ceedling/issues/1429)).
1. `TEST_PARTIAL_CONFIG()` and its companions warn under `-std=c99 -pedantic` when they name a single function. Add an empty last argument, as in `TEST_PARTIAL_CONFIG(calc, twice, )` ([#1458](https://github.com/ThrowTheSwitch/Ceedling/issues/1458)).

### Resolved in 1.2.2

- The mixing of two installations’ code.
- `./ceedling` failing in a `--local` project.
- Delta builds not relinking a changed library.
- Most shell characters in a path stopping a test from running.
- Mocks written outside the build directory.
- Same-named sources sharing an object.
- `clobber` emptying a project under a `.` build root.
- `-:` entries keeping the directories below them.
- `~` in a configured path naming a directory called `~`, not your home directory.
- Frameworks vendor copying failing on files `lstat` misreports as directories.

The [Changelog](Changelog.md) lists every other fix since this release.

### Resolved in 1.2.3

- `report:bullseye` reports including framework and test sources when run beside a fresh `bullseye:` build.
- A Partial misreading a declaration that a C23 attribute leads.
- A Partial failing for a module whose source includes its own header before a header that uses its types.
- An isolated header recompiling a test’s objects on every build.
- A Partial failing for a variable declared together with its type.
- A Partial reproducing a forward declaration such as `struct node;` as an invalid declaration.
- A Partial losing an attribute a macro writes after a type’s closing brace.
- A header named by a directory below a search path not being found.
- A mocked header that includes both `"stat.h"` and `<sys/stat.h>` losing its own.
- A header only `:files` ↳ `:include` supplies not being mockable.

### Resolved in 1.2.4

- A mock suffix stopping every build with a mock.
- A test named like `test_x_runner.c` not building.
- `TEST_SOURCE_FILE()` compiling a same-named file from another directory.
- A real inline function running in place of its mock where two mocked headers share a name.
- A header copy missing another header beside its original.
- An error exit code after every test passed.
- Delta builds missing a test case that a mocked header switches on.
- Builds missing a header’s changes after a failed build.
- Some comments and strings in C files being misread, and the code beside them lost.
- A Partial defining a module’s types twice.
- A Partial leaving out the header of another Partial’s module.
- A Mock Partial of a module with no header failing.
- Most faults of a Partial named by directory.
- A Partial losing code after a directive in a comment, under fallback preprocessing.
- `gcov` reports marking the wrong lines of a Partial.
- Warnings from the original source of a Partial’s module.
- A pedantic warning for `TEST_PARTIAL_CONFIG()` with one function.
- `gcovr` reports leaving out sources outside the project.
- `module:stub` failing with FFF.
- `--log` ignoring `--verbosity`.
- The Dependencies plugin failing in a project without a release build.
- Builds leaving out the C files of a dependency’s `:source`.
- A dependency’s globbed `:includes` failing the first build of a clean checkout.
- A false warning when a mixin replaces a single value with one of another type, such as `true` with `false`.
- Durations that print `60.0 seconds`.

---

## 1.1.x — 2026-07-16

Covers 1.1.0 through 1.1.10 as known by 1.1.10. An item may not apply to every patch release.

1. Builds repeat some work. A header can be mocked, and a source compiled, once for each test that uses it. Parallel builds make up for some of this.
1. Two headers, or two test files, of one name in different directories can be mistaken for each other. Mocks, runners, and linked sources go by the filename.
1. Every header a test needs must be in your `:paths` ↳ `:include` directories. A relative path in an `#include` that leads outside them breaks the build.
1. Ceedling misreads some comments and strings in C files. The build then fails with a missing header or an undefined symbol ([PR #1510](https://github.com/ThrowTheSwitch/Ceedling/pull/1510), [PR #1520](https://github.com/ThrowTheSwitch/Ceedling/pull/1520)). The `#include` cases happen only with test preprocessing off:
   - A `//` inside a block comment, as in `/* see http://e.com */`, hides an `#include "mock_foo.h"` on the next line. With test preprocessing on, it gives later test cases the wrong line number in results. Write that comment as a `//` comment.
   - A quoted word in a comment beside an `#include`, as in `#include "mock_foo.h" /* the "fake" one */`, spoils the name of the header. Move the comment to its own line.
   - An `#include` between the end of one block comment and a second comment, as in `*/ #include "mock_foo.h" /* now */`, is lost. Move the `#include` to its own line.
   - A `//` inside a string, as in `TEST_SOURCE_FILE("src//helper.c")`, hides the rest of the line. Write a single `/`.
   - An `#include` inside a string, as in `"#include <gen_api.h>\n"`, counts as a real one, and the generated test runner can fail to compile. Split the string, as in `"#" "include <gen_api.h>\n"`.
1. With test preprocessing, a mock named by a macro that another header defines, as in `#include MOCK_HEADER`, can’t be found. Define the macro in `:defines` ↳ `:test`.
1. With some conditional blocks that depend on symbols from another file, Ceedling can miss an `#include` named by a macro, as in `#include SOME_MACRO()`, without a message.
1. A mock named by a directory below a search path, as in `#include "drivers/mock_foo.h"` with only `src/` listed, stops the build with ``Found no file … in search paths``. List each directory, as the glob `src/**` does ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)).
1. A header that only `:files` ↳ `:include` supplies can’t be mocked. List its directory in `:paths` ↳ `:include` ([#1415](https://github.com/ThrowTheSwitch/Ceedling/issues/1415)).
1. A header that only `:files` ↳ `:include` supplies isn’t found when a test reaches it through another header or a source file. List its directory in `:paths` ↳ `:include`.
1. A mock of a system header, such as `sys/socket.h`, stops the build with ``Found no file … in search paths``. Ceedling doesn’t know the directories your toolchain searches on its own. List the header’s own directory, such as `/usr/include/x86_64-linux-gnu/sys/`, in `:paths` ↳ `:include`, and include the mock by its filename. Set `:cmock` ↳ `:treat_externs` ⇒ `:include` where the header declares its functions `extern`, as glibc’s do, and `:project` ↳ `:use_test_preprocessor` to `:mocks` or `:all`, since CMock can’t expand such a header’s macros.
1. `TEST_SOURCE_FILE()` with a path can compile a same-named file from another directory. With `lib/` listed ahead of `src/`, `TEST_SOURCE_FILE("src/foo.c")` compiles `lib/foo.c`. List the directory of the file you want first in `:paths` ↳ `:source`.
1. A mock suffix, set with `:cmock` ↳ `:mock_suffix`, stops every test build that includes a mock. Use only a prefix ([#1446](https://github.com/ThrowTheSwitch/Ceedling/issues/1446)).
1. A test file named like `test_x_runner.c` stops the build with ``Found no file `test_x_runner.c` in search paths``. Rename it ([#1444](https://github.com/ThrowTheSwitch/Ceedling/issues/1444)).
1. With `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a test can call a mocked header’s real inline function in place of its mock. It happens where another header beside the mocked one includes it. Including the mock ahead of other headers in the test file can help ([#1414](https://github.com/ThrowTheSwitch/Ceedling/issues/1414)).
1. With Clang and `:cmock` ↳ `:treat_inlines` ⇒ `:include`, a mocked header that includes its own `"stat.h"` ahead of `<sys/stat.h>`, or any such pair, fails to compile with errors about an incomplete type.
1. A release build misses some changes. Run `ceedling clobber` after you:
   - Change only a library that the release links ([#1368](https://github.com/ThrowTheSwitch/Ceedling/issues/1368)).
   - Repair a build that failed for a missing `#include`, and then edit the header it names.
1. The first build doesn’t compile a source that a Command Hooks `:pre_build` hook writes, since Ceedling lists a project’s files before the hook runs. Every build from a clean tree, as in CI, fails this way. Build a second time, or generate the file before you run `ceedling` ([#959](https://github.com/ThrowTheSwitch/Ceedling/issues/959)).
1. `:libraries` can’t link a library named by a path, such as `lib/libfoo.a`, with the default `:flag`. Write `foo`, and list `lib` in `:paths` ↳ `:libraries`. To name an exact file, use quotes, as in `':libfoo.a'`. Without them the build stops with a Ruby error.
1. The Dependencies plugin stops every command with `uninitialized constant PROJECT_RELEASE_BUILD_TARGET` in a project without a release build. Set `:project` ↳ `:release_build` to `true`.
1. Test and release builds leave out the C files that a dependency lists under `:artifacts` ↳ `:source`, and the link fails with `undefined reference`. List their directory in `:paths` ↳ `:source`.
1. A build stops with `Could not find dependency` when a dependency’s `:artifacts` ↳ `:includes` hold a glob, such as `include/**`. Name the directories in place of the glob. For a dependency without libraries, run `ceedling dependencies:fetch` before the first build.
1. A mixin that replaces a single value with one of another type, such as `true` with `false` or `4` with `:auto`, logs a false warning: `Incompatible merge at key path …`. Ceedling uses the mixin’s value, so ignore the warning.
1. A `unity_config.h` whose directory is only in `:paths` ↳ `:include` reaches your tests but not Unity’s own source. The build stops with `unity_config.h: No such file or directory`. List the directory in `:paths` ↳ `:support`.
1. An escaped `\${1}` in a tool argument stays literal for the tool’s first command only. Later commands get a value in its place. There is no workaround ([PR #1511](https://github.com/ThrowTheSwitch/Ceedling/pull/1511)).
1. The module generator’s `module:stub` task stops with an error about `setup_skeletons` when the FFF plugin is enabled. Disable FFF while you run it.
1. gcov reports from `gcovr` leave out sources outside the project’s directory, such as `../shared/src/**`, and `gcovr` 8.9 can stop with `is not in the subpath of`. Set `:gcov` ↳ `:gcovr` ↳ `:report_root` to a directory that holds them all ([#1476](https://github.com/ThrowTheSwitch/Ceedling/issues/1476)).
1. `--log` prints every message to the console, whatever `--verbosity` says.
1. A duration can print as `1 minute 60.0 seconds` in place of `2 minutes`.
1. Bullseye coverage isn’t available. The plugin returns in 1.2.0.
1. A `TEST_SOURCE_FILE()` path is relative to the project root. Update these paths when you move source files.
1. A test can’t run when its file name or the build root holds a space, an apostrophe, or another character the shell reads, such as `&`, `;`, `(`, or `|`. Every case reports a crash, or the build stops. Paths in the cppcheck, Dependencies, and Valgrind tools break the same way. Rename the file, or quote the test fixture’s executable, with `:tools` ↳ `:test_fixture` ↳ `:executable` ⇒ `'"${1}"'` ([#1373](https://github.com/ThrowTheSwitch/Ceedling/issues/1373)).
1. A `--local` project’s `./ceedling` fails with “`vendor/ceedling/vendor/unity/test/targets` does not exist”. Run the project with the gem’s `ceedling` command.
1. Copying Unity, CMock, and CException into the build directory can fail now and then with a file or directory error. Antivirus file locking, cloud sync, or two Ceedling runs at once can cause it. Delete `build/` and rebuild.
1. On Windows, a test file whose name contains _install_, _setup_, _update_, or _patch_ can build a test executable that the Installer Detection feature of User Account Control (UAC) will not run without administrator privileges. Toolchains that embed a manifest requesting the invoker’s privileges, such as MSYS2’s MinGW-w64 GCC with its default manifest installed, avoid this. Otherwise, avoid these words in test filenames.
1. Security scanners can flag the `erb` gem Ceedling depends on, for CVE-2026-41316. Ceedling doesn’t use the affected feature. Ceedling 1.2.0 drops the gem.

### Partials

1. Enabling Partials overrides your `:cmock` ↳ `:treat_inlines` setting, so other mocks in the project can’t use it.
1. Partials stop every build of a project with no `:defines`, with ``undefined method `[]' for nil``. Add an entry under `:defines` ↳ `:test`.
1. Partial macros accept only a bare module name. Where two modules share a name, Ceedling takes the first on the search paths.
1. A Partial or its mock can include the wrong one of two same-named headers, since each `#include` loses its directory.
1. A module whose header has no include guard that Partials can use fails with `redefinition`, `redeclaration`, or `conflicting types`, where another header reaches it too. Open the header with `#ifndef SENSOR_H` and then `#define SENSOR_H` as its first code. Partials can’t rely on:
   - `#pragma once` or `#if !defined(SENSOR_H)`.
   - An `#ifndef` with another line ahead of its `#define`, such as an `#include`.
1. A module’s types can be defined twice, where another header brings in the module’s real header ahead of its Partial. The compiler reports errors such as `redeclaration of enumerator` ([#1463](https://github.com/ThrowTheSwitch/Ceedling/issues/1463), [#1466](https://github.com/ThrowTheSwitch/Ceedling/issues/1466)).
1. A Partial leaves out the header of another module the test builds as a Partial. The compiler reports errors such as `unknown type name` ([#1465](https://github.com/ThrowTheSwitch/Ceedling/issues/1465)).
1. A Mock Partial of the public functions of a module with no header stops the build or fails to compile. Give the module a header ([#1457](https://github.com/ThrowTheSwitch/Ceedling/issues/1457)).
1. A module named like a macro your compiler defines, such as `unix`, breaks its Partial. Rename the module ([#1460](https://github.com/ThrowTheSwitch/Ceedling/issues/1460)).
1. A module source that includes its own header, and then a header that uses that header’s types or macros, fails in a Partial with `unknown type name` or `undeclared`. Move those types and macros into a header of their own, which each header that uses them includes.
1. The order of `#include`s can leave a Partial with an `unknown type name` error:
   - A module header includes another header after its own types, and that header uses them. Include the other header from the module’s source instead.
   - A module source reaches its own header only through another header, and that header uses the module’s types. Include the module’s header directly in the source, ahead of the other.
1. A module that one test both tests and mocks keeps its header’s inline helpers and `static` variables to its own Partial. Another Partial in that test that uses them fails to compile or link. Test the module in a test file of its own.
1. Some C forms are misread, and the generated Partial fails to compile or link:
   - A type that a macro creates, as the list and queue macros of `sys/queue.h` do.
   - A function’s `static` variable with a macro after its name, as in `static int count UNUSED;`. Write `static UNUSED int count;`.
   - A function’s `static` variable of an unnamed enum, as in `static enum { IDLE, RUN } mode;`, where a value shares its name with another at file scope. Rename the value, or name the enum’s type at file scope.
   - A function that returns a struct and has a stray `;` after its body, as in `struct ops make(int n) { … };`. Remove the `;`.
   - A variable with an asm label and a macro that takes an argument, as in `int MY_ALIGN(N) g asm("g_sym");`.
   - A type written on a variable, as in `static struct { int depth; } slot;`. Define the type on its own.
   - A type named but not defined, as in `struct node;`, where warnings are errors.
   - A declaration that starts with a C23 attribute, as in `[[maybe_unused]] static int count;`. Write `static int count __attribute__((unused));`.
   - A type with a macro after its closing brace, as in `struct pk { … } PACKED;`. Write `struct PACKED pk { … };`.
1. A source line can be joined to the line before it in a generated Partial, and the build fails with `stray '#' in program`.
1. A macro that a module retires with `#undef` stays defined in a test file with its Partial. It can collide with another macro of that name.
1. Partials do not support an `#include` inside a function’s body. The `#include` stays out of the Partial’s function. Where the file holds only macros, coverage reports leave the function’s lines out, and Ceedling warns. Where it holds code, the Partial fails to compile. Move the macros’ `#include` to the top of the source file.
1. Two modules that each have a file-scope variable or function of one name fail to link as Partials in one test. A Partial makes those names public.
1. Under fallback preprocessing, a Partial of a module with an `#include` that names a macro fails to compile.
1. `gcov` reports can show a Partial’s function as not covered, or mark the wrong lines, where the function holds a long `#ifdef` block that is off. With Clang, a long comment or a run of blank lines does the same ([#1472](https://github.com/ThrowTheSwitch/Ceedling/issues/1472)).
1. A test build also compiles the original source of a module it tests as a Partial. That compile can warn `'f' used but never defined`, and `-Werror` then fails the build ([#1429](https://github.com/ThrowTheSwitch/Ceedling/issues/1429)).
1. `TEST_PARTIAL_CONFIG()` and its companions warn under `-std=c99 -pedantic` when they name a single function. Add an empty last argument, as in `TEST_PARTIAL_CONFIG(calc, twice, )` ([#1458](https://github.com/ThrowTheSwitch/Ceedling/issues/1458)).

### Resolved in 1.2.0

- A real inline function running in place of its mock where a header beside the mocked one includes it.
- A mocked header that includes `"stat.h"` ahead of `<sys/stat.h>` failing with Clang.
- Partials stopping every build of a project with no `:defines`.
- The missing Bullseye plugin.
- The dependency on the `erb` gem, which security scanners can flag.

### Resolved in 1.2.2

- Most shell characters in a path stopping a test from running.
- `./ceedling` failing in a `--local` project.
- Release builds not relinking a changed library.

### Resolved in 1.2.3

- A Partial misreading a declaration that a C23 attribute leads.
- A Partial failing for a module whose source includes its own header before a header that uses its types.
- A Partial failing for a variable declared together with its type.
- A Partial reproducing a forward declaration such as `struct node;` as an invalid declaration.
- A Partial losing an attribute a macro writes after a type’s closing brace.
- A mock named by a directory below a search path not being found.
- A header only `:files` ↳ `:include` supplies not being mockable.

### Resolved in 1.2.4

- A mock suffix stopping every build with a mock.
- A test named like `test_x_runner.c` not building.
- `TEST_SOURCE_FILE()` compiling a same-named file from another directory.
- Builds missing a header’s changes after a failed build.
- Some comments and strings in C files being misread, and the code beside them lost.
- A Partial defining a module’s types twice.
- A Partial leaving out the header of another Partial’s module.
- A Mock Partial of a module with no header failing.
- `gcov` reports marking the wrong lines of a Partial.
- Warnings from the original source of a Partial’s module.
- A pedantic warning for `TEST_PARTIAL_CONFIG()` with one function.
- `gcovr` reports leaving out sources outside the project.
- `module:stub` failing with FFF.
- `--log` ignoring `--verbosity`.
- The Dependencies plugin failing in a project without a release build.
- Builds leaving out the C files of a dependency’s `:source`.
- A dependency’s globbed `:includes` stopping a build.
- A false warning when a mixin replaces a single value with one of another type, such as `true` with `false`.
- Durations that print `60.0 seconds`.

---

## 1.0.0 — 2025-01-01

1. The new internal pipeline that allows builds to be parallelized and configured per-test-executable can mean a fair amount of duplication of steps. A header file may be mocked identically multiple times. The same source file may be compiled identically multiple times. The speed gains due to parallelization help make up for this. Future releases will concentrate on optimizing away duplication of build steps.
1. While header file search paths are now customizable per executable, this currently only applies to the search paths the compiler uses. Distinguishing test files or header files of the same name in different directories for test runner and mock generation respectively continues to rely on educated guesses in Ceedling code.
1. All header files needed for test compilation must be within the `:includes` path collection. Relative paths in include directives that extend outside the path collection will cause build problems.
1. C locales and non-ASCII characters (e.g. ©️ in a comment block) can cause parsing failures. 
1. System header includes `#include <system.h>` may not be properly distinguished from user includes `#include "user.h"` in many test preprocessing scenarios.
1. Any path for a C file specified with `TEST_SOURCE_FILE(...)` is in relation to **_project root_** — that is, from where you execute `ceedling` at the command line. If you move source files or change your directory structure, many of your `TEST_SOURCE_FILE(...)` calls may need to be updated. A more flexible and dynamic approach to path handling will come in a future update.
1. Ceedling’s many test preprocessing improvements are not presently able to preserve Unity’s special `TEST_CASE()` and `TEST_RANGE()` features. However, preprocessing of test files is much less frequently needed than preprocessing of mockable header files. Test preprocessing can now be configured to enable only one or the other. As such, these advanced Unity features can still be used in even sophisticated projects.
1. The Bullseye code coverage plugin has been temporarily disabled until a license can be procured that will allow updates and improvements.
1. On Windows, a test file whose name contains _install_, _setup_, _update_, or _patch_ can build a test executable that the Installer Detection feature of User Account Control (UAC) will not run without administrator privileges. Toolchains that embed a manifest requesting the invoker’s privileges, such as MSYS2’s MinGW-w64 GCC with its default manifest installed, avoid this. Otherwise, avoid these words in test filenames.
1. A test can't run when its file name or the build root holds a space, an apostrophe, or another character the shell reads, such as `&`, `;`, `(`, or `|`. Every case reports a crash, or the build stops. Paths the Dependencies plugin’s tools name break the same way. Rename the file, or quote the test fixture’s executable: `:tools` ↳ `:test_fixture` ↳ `:executable` ⇒ `'"${1}"'` ([#1373](https://github.com/ThrowTheSwitch/Ceedling/issues/1373)).

### Resolved in 1.1.0

- Test preprocessing losing Unity’s `TEST_CASE()` and `TEST_RANGE()`.
