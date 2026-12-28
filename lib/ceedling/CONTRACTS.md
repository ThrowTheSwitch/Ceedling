# Contracts

A contract is a rule about files that Ceedling keeps for every project. It says which header an `#include` names, which header a mock replaces, which sources a test links, or where a build file goes. This document states every contract, grouped by area.

Each contract is held by one or more rows of the contract tier, which is part of Ceedling's system specs. A row is a small project that a spec builds with this checkout's Ceedling. The ID at the end of a statement, an area code and a number, names the file in [`spec/contract/rows/`](../../spec/contract/rows/) that holds it. [`spec/contract/README.md`](../../spec/contract/README.md) explains how to write, run and record a row.

This document is for maintainers. It opens with what a contract is and how to read one. One section for each area follows.

## What a contract is

### Why contracts exist

A wrong file is a silent mistake. A project can hold many headers and sources of one name, and Ceedling and the compiler each pick among them. When they pick differently, a test can mock a header its code never includes, or link a source it was not meant to test. It may still pass.

Ceedling has to pick before the compiler does. It generates mocks, Partials and runners, and it chooses the sources to link. It must know which header each `#include` reaches to do any of this. A contract keeps those choices in step with the compiler, and keeps them steady from one release to the next.

### What breaks a contract

A change breaks a contract when a statement here stops being true. The rows show it in three ways.

- Ceedling builds a row differently from its recording.
- Ceedling's answer for an `#include` differs from the compiler's, and the row does not declare the difference.
- Ceedling searches header directories in another order than its configuration gives.

A row also fails when the compiler itself answers differently from its recording. That is a change in the toolchain and not in Ceedling.

A failed row does not always mean a broken contract. A recording holds more than its statement does, such as progress lines and the paths of preprocessed files. Read the statement first. If it still holds, record the row again. If it does not, the change breaks something that users rely on.

A sentence that opens with "Now," records a result and promises nothing about it. Changing that result breaks no contract. The row and its statement change with it.

## The three answers

Each row sets up to three answers side by side.

- **The compiler's answer.** This is the file that the compiler enters for each `#include`. The compiler gives it directly, so no rule in Ruby stands in for it. The compiler has no answer for a link set or for where a build file goes.
- **Ceedling's current answer.** This is what Ceedling does today. It covers the build's outcome, the header behind each `#include`, the search paths, the link set and the place of each build file. It is a record and not a judgment, so a row can record a failed build.
- **The target.** This is what Ceedling is to do instead, where the current answer is not good enough. Most rows have none, because their current answer is the promise.

**A row with a target is a promise not yet met.** The mark **(target)** follows its ID here. Its statement says what Ceedling does now and what the target is. Its target example is pending, and fails once Ceedling meets the target. The target and the mark are then removed.

### The project path

Most targets are one rule about placement. Each file that Ceedling generates from a header stands below its test's own directory, at that header's directory path from the project root. The statements below call that place the header's **project path**. A mock of `src/drivers/foo.h` stands in `src/drivers/` there, whichever text names the mock and whichever search path finds the header.

A header outside the project has a project path too. [Markers](filesystem/PATH_HANDLING.md#markers) such as `_up_` spell its location, so the file still lies inside the build root.

## Two kinds of difference from the compiler

Ceedling's answer for an `#include` can differ from the compiler's in two ways. A row declares each difference and names its kind.

- **A convention** is a deliberate rule on top of the compiler's. The compiler finds no file for `#include "mock_foo.h"`. Ceedling reads it as a request to mock `foo.h`. A convention is a contract like any other.
- **A defect** is a difference that nobody chose. Ceedling is wrong, and the statement says so. No defect is promised.

A rule with no compiler answer at all is a convention as well. Pairing a header with a source by name is one, and so is the place of an object file.

## `RES`: Include resolution

These contracts promise that Ceedling and the compiler agree on which header an `#include` names. Ceedling needs that answer before it compiles. It decides which mocks to generate, which sources to link and what the generated files include. [Finding a test's headers](test_invoker/PIPELINE.md#finding-a-tests-headers) explains the search.

Several contracts depend on test preprocessing. It is on when `:project` ↳ `:use_test_preprocessor` is `:tests` or `:all`. Otherwise Ceedling scans the test file's text and evaluates no conditional.

### Finding a header by the compiler's rule

- A quoted `#include` reaches a header beside the file that holds it before a same-named header on a search path. `RES-002`
- An angle-bracket `#include` skips the directory of the file that holds it. This holds in a header and in a source file. `RES-003`, `RES-004`
- An `#include` spelled with a directory joins to each search path. The search path need not list that directory itself. `RES-011`
- A search path may lie above the project root. A header there needs no source. `RES-016`
- A quoted `#include` that climbs with `..` reaches its header from the including file's directory. Where that header's own directory is a search path, its source is linked too. `RES-014`
- A quoted `#include` that climbs with `..` to a header in no search path stops the build now, though the compiler finds that header. The target is a build that passes and, with test preprocessing, resolves the `#include` to that header. `RES-015` **(target)**

### Same-named headers

- Headers that share a filename stay distinct when their `#include`s name different directories. The test links the source of each one. `RES-005`
- With test preprocessing, an `#include` pairs with the header its own line enters, where that header's source lies beside it. A same-named header that another header enters first doesn't change the pairing. Now, Ceedling can link the source of another same-named header where headers and sources lie in separate trees, or where each header's own directory is a search path. That result is not a promise. `RES-001`
- The pairing holds where the preprocessor skips a header it has already read, whether by an include guard or by `#pragma once`. `RES-039`, `RES-040`
- A header can include two same-named headers, one by a bare name and one by directory. Each `#include` keeps the header the compiler finds for it. `RES-017`
- Where one path below two search paths names two headers, the first search path listed supplies the header. Now, a text scan also logs a notice of the choice. The build also warns that the project has no header files, since neither listed directory holds a header directly. That warning is not a promise. `RES-008`

### Pairing by name

Ceedling pairs an `#include` with a header to find a source to link. It follows the header the compiler enters wherever it can. In the cases below it pairs by name instead, which is a convention. The compiler still enters the header it finds.

- A header with no source of its own can share its name with a module's header. Ceedling then links the source of the module's header that the test also reads. A test's own `config.h` can so stand in for the project's. `RES-042`, `RES-045`
- With test preprocessing, a header with a source of its own beside it brings only that source. `TEST_SOURCE_FILE()` names a same-named source to link in its place. `RES-044`
- An `#include` in a branch that is off enters no header, so Ceedling pairs it by name. Now, it takes the first same-named header the preprocessor entered and links that header's source. That choice is not a promise. `RES-043`
- Ceedling doesn't read search paths from `:flags`. The compiler can find a header through a `-I` there. Now, the build passes only where the test also reads a same-named header that Ceedling's search paths reach. Ceedling records that header for the `#include` and links its source. Otherwise the build stops. None of this is a promise. `RES-041`

### Finding the header a mock names

A mock's `#include` names the header to mock. The compiler has no such rule, since the generated mock is the only file it sees. [Mocks](filesystem/PATH_HANDLING.md#mocks-mocklocator) explains where the mock goes.

- A mock named by a bare name mocks the first header of that name in search path order. Ceedling logs a notice when it had others to choose from. `RES-006`
- A mock's `#include` can carry a directory. That directory picks among same-named headers, and Ceedling logs no notice. `RES-007`
- A mock's directory joins to a search path as a plain `#include`'s does. The search path need not list that directory itself. `RES-010`
- One test can name a mock by a bare name and another by directory. Both mock the same header, each with its own copy of the mock. `RES-012`
- A test can include a header and its mock. It links the mock and leaves out the header's source. `RES-013`

### Conditional includes

With test preprocessing, an `#include` counts only where the compiler reads it. One exception stands in [Pairing by name](#pairing-by-name). An `#include` in a branch that is off can still bring a source when it shares its name with a header the test reads another way. These contracts hold with a directives-only pass. Most of their rows also record the same results from fallback preprocessing. That is best effort and promises nothing.

- A conditional can depend on a test define or on a macro the test file defines. Ceedling builds the test with the headers in the branches that are on. `RES-025`, `RES-026`
- A conditional can depend on a macro that another included header defines. Ceedling evaluates it as the compiler does. `RES-027`
- Only a mock in a branch that is on is generated and linked. A mock in a branch that is off can name a header that doesn't exist. Without test preprocessing, every mock the text names needs its header, so a missing one stops the build. `RES-018`
- A test can include a real header and name its mock in a branch that is off. It links the real source. Without test preprocessing, it links the mock instead, whatever the conditional says. `RES-019`
- A mock's name must match its header's letter case. A wrong case stops the build, and the message names the header found. With test preprocessing, a wrong case in a branch that is off does no harm. `RES-020`
- A macro in a mocked header can choose which other mocks a test uses. Ceedling reads that macro through the mock, before the mock exists. Without test preprocessing, Ceedling mocks every module the test names, and a missing header stops the build. `RES-022`
- An edit to a mocked header that turns on another mock's branch generates and links that mock in the next build. `RES-023`
- With `:use_test_preprocessor` set to `:all`, an edit to a header can turn on a test case. The next build runs that test case. `RES-035`
- Now, a Partial's module and its test follow test defines in fallback preprocessing too. A mock in a branch that is off is neither generated nor linked. This is best effort. `RES-009`

### Includes a macro names

- With test preprocessing, a test can name a real header by a macro, even one that another header defines. Ceedling links that header's source. Without it, Ceedling sees no such `#include` and links no source, so the link fails. `RES-024`
- With test preprocessing, a test can name a mock by a macro that the test file defines. Ceedling generates the mock and links it. Without it, Ceedling generates no mock, so the compile fails. `RES-021`
- A macro-named `#include` can stand below a conditional on another header's macro. It can use quotes or angle brackets. It can span lines joined by backslashes. Each form builds as the compiler reads it. `RES-028`, `RES-029`

### What generated files include

Ceedling's generated files live in the build directory, away from the files they come from. Each `#include` in them must still reach the original's header.

- A Partial reaches the header its module's source reaches, even where another header enters a same-named one first. `RES-036`
- The same holds for a header that only a `-I` in `:flags` supplies. `RES-037`
- CMock copies a mocked header when `:cmock` ↳ `:treat_inlines` is `:include`. That copy reaches the headers its original reaches, even where another header enters a same-named one first. `RES-038`
- Now, a test runner repeats the test's `#include`s and none of the macros the test defines. A header that needs such a macro stops the build when the runner compiles. This is not a promise. `RES-046`

## `MOCK`: Mock naming and lookup

A mock's `#include` text decides which header Ceedling mocks. These contracts fix how that text names a header, where the mock's files stand and what the mock's functions are called. The compiler never sees the mocked header's name in a test file, so a mock's `#include` always differs from the compiler's answer. That difference is a convention.

Ceedling finds the mocked header as the compiler would find it by the same text without the mock prefix and suffix. [Finding a test's headers](test_invoker/PIPELINE.md#finding-a-tests-headers) describes the search. [Mocks: `MockLocator`](filesystem/PATH_HANDLING.md#mocks-mocklocator) describes placement.

Most targets in this section are one rule, that a mock stands at its header's [project path](#the-project-path). A few statements also record a lookup that does not yet follow the compiler's. Each of those opens with "Now,".

### The mock's name

- A mock's filename is the mocked header's name between the configured mock prefix and mock suffix. A project can set both at once. CMock's mocks and FFF's fakes follow the same rule. `MOCK-001`
- The mock of a Partial takes the configured prefix and suffix too. This holds for the Partials macros with a directory and for those without one. `MOCK-016`

### The folder in the `#include`

- The folder a mock's `#include` writes tells same-named headers apart. One test can mock both. Now, each mock stands at the folder its `#include` writes. The target is the header's project path. `MOCK-002` **(target)**, `MOCK-003` **(target)**
- The folder may share the test's own name. The mock's folder and the test's build directory stay apart. Now, the mock stands at the folder its `#include` writes. The target is the header's project path. `MOCK-004` **(target)**
- With `:cmock` ↳ `:mock_name_include_folder` on, the folder also names the mock's functions, such as `a_mock_foo_Verify()`. Now, the mock stands at its header's path below the `:paths` entry that found it, which can hold more folders than the `#include` writes. The target is the header's project path. `MOCK-011` **(target)**
- Now, Ceedling accepts a mock's `#include` whose text matches the header's path from the project root, even though no search path joined with that text reaches the header. The compiler rejects the same text for the header itself. The target is a failed build. `MOCK-005` **(target)**

### A mock without a folder

- An `#include` without a folder mocks the header that the search paths find by that filename. The answer does not depend on test preprocessing. Now, fallback preprocessing gives it too, which is best effort and no promise. The mock now stands at the header's path below the `:paths` entry that found it. The target is the header's project path. `MOCK-008` **(target)**
- A test can mock one header without a folder and a same-named header with one. The mock without a folder keeps its plain function names. Now, each mock stands at its header's path below the `:paths` entry, which is the mock directory itself for a header at the top of that entry. The target is the header's project path. `MOCK-009` **(target)**, `MOCK-010` **(target)**

### Climbing text and test search paths

- A mock's `#include` that climbs with `..` never puts a file outside the test's mock directory. Now, Ceedling resolves the climb against the test file's directory and looks for what is left of the text on the search paths. The target keeps the text as written, finds the header by it and places the mock at that header's project path. `MOCK-014` **(target)**
- A `TEST_INCLUDE_PATH()` directory comes ahead of the configured paths when Ceedling looks for a mocked header. Now, the mock and its object stand at the folder the `#include` writes, which does not show which header was mocked. The target is the header's project path for both. `MOCK-015` **(target)**

### Mocks the preprocessor decides

- With test preprocessing on, Ceedling makes a mock whose `#include` depends on a macro that another mocked header defines. Now, the mocks stand below the `:paths` entry that found their headers. The target is the header's project path. `MOCK-006` **(target)**
- With test preprocessing on, Ceedling makes no mock for an `#include` in a branch that is off. A missing header there does not stop the build. Now, the test's other mocks stand below the `:paths` entry that found their headers. The target is the header's project path. `MOCK-007` **(target)**
- With test preprocessing on, a macro can name a mock's `#include`. Now, the mock stands below the `:paths` entry that found its header. The target is the header's project path. `MOCK-013` **(target)**

### Rebuilds

- A rebuild after a mock's `#include` drops its folder generates the mock again under its new function names, and the test passes. Now, the mock's place stays the same because the folder was the header's path below its `:paths` entry. The target is the header's project path in both builds. `MOCK-012` **(target)**

## `PART`: Partials

A Partial stands in for part of a module, so that a test reaches its private functions or mocks some of them. These contracts say which module a Partials macro names, how a generated header and a real one can meet in one file, and when a build stops. The [Partials document](partials/README.md) explains how the files are made.

Generated `ceedling_partial_*` files are reached only through the Partials macros. Their names and places are still recorded here, because two modules must never share one.

### The target for names and places

One target covers most of the marked rows in this area. It is called the placement target below. It changes where generated files go and what they are called. By itself it changes no test's result.

- **Now.** Ceedling places a Partial's files in the directory the macro names, or at the top of the test's own directory for a bare module name. The files that CMock generates for a Mock Partial go below the mocks directory. The filename carries only the module's name.
- **The placement target.** Each generated file and its object go to the [project path](#the-project-path) of the module's real header. A module without a header uses its source's path. A Mock Partial's CMock files go below the Partials directory too. The filename of a module named by directory also carries that directory, as in `ceedling_partial_drivers_uart_config_impl.c`.

### A module named by its directory

- An `_AT` macro keeps same-named modules apart. One test can use Test Partials or Mock Partials of both, and each gets its own files. The target is the placement target. `PART-007` **(target)**, `PART-008` **(target)**
- A Partial named by directory reads the source in that directory. A same-named source that comes earlier in `:source` doesn't replace it. `PART-023`
- A bare `#include` in a module's source names the header beside it, not a same-named header elsewhere. The Partial takes that header's types. The target is the placement target. `PART-009` **(target)**
- When a tested module includes the header of a same-named module that the test mocks, Ceedling matches the header by its path. The mock then answers the tested module's calls. The target is the placement target. `PART-010` **(target)**
- An application header that only shares its filename with a Partial's module stays the application's own. Tested code still reads its macros and types. This holds whether the module is tested or mocked. The target is the placement target. `PART-011` **(target)**, `PART-012` **(target)**

### A module named bare

- A bare module name finds a module at any depth, even with its header and its source in separate directory trees. The target is the placement target. `PART-006` **(target)**
- Where a bare name matches several modules with headers, Ceedling takes the header that comes first in the configured search order. The target is the placement target. `PART-018` **(target)**
- Where a bare name matches several modules without headers, Ceedling takes the source that comes first in the collected sources. The target is the placement target. `PART-019` **(target)**
- Now, a build stops when a test names one module bare and a same-named module by directory. The error calls the bare name ambiguous. The target is a build that passes with a separate Partial of each, at the target's names and places. `PART-017` **(target)**

### Finding the module's header and source

- A module may have a source and no header. The compiler finds no header for the macro to name. By convention Ceedling takes the module from its source, for a Test Partial and for a Mock Partial, named bare or by directory. The target is the placement target. `PART-014` **(target)**, `PART-015` **(target)**, `PART-016` **(target)**
- Now, Ceedling misses a module header that the compiler reaches only by joining a directory with a search path, as `src/drivers/sensor.h` is reached through `.`. It builds the Partial from the source alone. This is a defect. The target is to find the header the compiler finds. `PART-001` **(target)**
- Now, a test that misses the header in this way still builds when it includes the real header after the Partial, itself or through another header. The missed header is the same defect. The passing build is not a promise. `PART-027`
- Now, Ceedling can take a different module header from the compiler. The compiler joins the macro's directory with each search path. Ceedling matches the end of each collected header's path, so it can choose a same-named header that the compiler doesn't enter. This is a defect, not a promise. `PART-028`
- Now, a module name that the compiler predefines as a macro, such as `unix` on Linux, stops the build. The compiler expands the name and includes a file named for the expansion, while Ceedling reads the name as text. This is a defect. The target is to read the name as written, bare or with a directory. `PART-002` **(target)**
- A module with a C source and an assembly source side by side becomes a Partial of the C source. Now, the assembly source isn't linked into that test, even when the test includes the module's header. That second part is not a promise. `PART-031`

### Real headers beside generated ones

The compiler can read a module's real header and its generated headers in one file. Ceedling writes each generated header in two forms to allow it. [Two forms of each header](partials/README.md#two-forms-of-each-header) explains them.

- A mocked module's types are defined once, even when its real header arrives first through another header. This holds for tagged and untagged types. The real header needs an `#ifndef` include guard. `PART-003`, `PART-005`
- The real header may arrive first through the mock itself, which includes each header that `:cmock` ↳ `:includes` lists. The test still builds, and builds again after that header stops including the real one. `PART-022`
- The real header may arrive first in the test runner, through another header the test includes. The test still builds, and builds again after it drops that header. `PART-020`
- A mocked module's header may include the header of a module tested in the same test. The mock still sees that module's types, in either order of the two macros. `PART-004`
- A mocked `inline` function stays mocked when its real header arrives through another tested module's header. This holds in either order of the macros, and after the headers' `#include`s change. `PART-033`
- Two modules' headers may share one include guard. A test can use a Partial of one module beside a Partial of the other or beside its real header. `PART-024`
- A Partial supplies its module's types even when `:defines` ↳ `:test` already defines the module header's include guard. This holds where `:defines` ↳ `:preprocess` leaves the guard out. `PART-025`
- A mocked module's types reach the test even when another file includes the real header first with a macro that leaves them out. `PART-026`
- A macro at the end of a module's header doesn't change what the header's own `#include`s declare. This holds in either order of the macros. `PART-030`

### Fallback preprocessing

Fallback preprocessing is best effort and promises nothing. These rows record what Ceedling does with it now.

- A mocked module's types are defined once when its real header arrives first. This holds in either order of the macros, and after the headers' `#include`s change. `PART-021`
- A module's source may name its own header with a `..` path that only a search path resolves. The Partial still takes that header's types. The target is the placement target. `PART-013` **(target)**

### Builds that stop

- A mistake in a test's own code stops the build with the compiler's error at that line. Ceedling adds no warning or notice about the Partials. `PART-029`
- After such an error is fixed, the next build compiles the test and passes. The build after that reuses its results. `PART-034`
- A build stops where a module's real header would give a test a second copy of a variable that the header defines and the tested module changes. The error can name something else, such as an unknown type. The check [misses some cases](partials/README.md#two-forms-of-each-header), such as a variable in a header that the real one includes. `PART-032`

## `LINK`: The link set and header-to-source pairing

A test's link set is the objects its executable is linked from. The compiler has no say in it, since C ties no source to a header. Ceedling chooses the set by convention. It pairs a source with a header by name, follows the test's own `TEST_SOURCE_FILE()` entries, and leaves out what a mock replaces. [Finding the file `TEST_SOURCE_FILE()` names](test_invoker/PIPELINE.md#finding-the-file-test_source_file-names) explains the search for a named source.

### Pairing a header with its source

- A header a test includes brings the source of the same name into the link. The source may lie in another tree that mirrors the header's. The pair holds whether the include root is written plainly, with a leading `./` or as an absolute path. `LINK-002`
- The pair also holds where the source and include roots each have a glob in the middle. `LINK-003`
- A source the test itself includes stays out of the link, even where its header is included too. The test's own object already holds that code. `LINK-020`

### Mocks and the sources they replace

- A mock of a `.h` header takes the source of the same stem out of the link. This holds where the test also includes the mocked header, and where it includes a header of that stem with another extension. `LINK-007`, `LINK-009`
- Now, a mock of a header with another extension, such as `.hpp`, leaves the source of that stem in the link. A test that also includes the `.h` header still links the source. The target is a link without it. `LINK-006` **(target)**
- Now, a `TEST_SOURCE_FILE()` entry that names such a source links it beside the mock. The link fails where both define one function. The target is a link that takes the mock and leaves out the source. That target is at odds with the next one, and is to become a build that stops. `LINK-001` **(target)**
- Now, the build passes with such an entry where the mock and the source define different functions. The target is a build that stops. `LINK-008` **(target)**
- A handwritten source whose name starts with the mock prefix is an ordinary source. A test that names it with `TEST_SOURCE_FILE()` links it. Another test's generated mock of the same name stays in that other test. `LINK-013`

### Unity helpers

- A Unity helper is named by its header in `:cmock` ↳ `:unity_helper_path`. A test that mocks links the source beside that header. `LINK-004`
- A backslash in a Unity helper's path separates directories on every platform. The mock includes the helper's header by its filename alone. `LINK-005`

### Sources a test names

- `TEST_SOURCE_FILE()` adds the source it names to its own test's link. A directory in the entry tells same-named sources apart, so two tests can each link their own. `LINK-011`
- An entry with a `+:` prefix means the same as one without a prefix. `LINK-016`
- An entry with a `-:` prefix removes the source it names from its own test's link, and a NOTICE says so. It removes nothing where the test links another file of that name. `LINK-015`
- An entry that names no file stops the build before any test compiles. A `-:` entry is held to the same rule. `LINK-012`, `LINK-017`
- An entry that climbs with `..` starts at the test file's directory and names one exact source. `LINK-026`
- Now, such a climb may also end at a C file that lies below a `:test` path and no source path, and Ceedling compiles it. The target is a build that stops. `LINK-014` **(target)**

### Entries that match more than one file

- Where an entry names sources below several source directories, Ceedling compiles the first in the order of those directories. A NOTICE names the others. A vendored copy can therefore come ahead of the project's own file. `LINK-010`, `LINK-028`
- That NOTICE appears once per command for one entry and its files, however many tests carry the entry. `LINK-021`
- An entry's extension counts. A C file named by an entry compiles even where another directory holds an assembly file of the same stem. A NOTICE names the assembly file. `LINK-031`
- Every test links every support file. Where an entry could name a support file or a source, Ceedling therefore compiles only the support file, since both could not link together. A NOTICE says which file it left out. `LINK-024`
- Now, the same holds for an entry written from the project root. Such an entry is not a promise in itself. `LINK-025`
- Now, an entry that climbs with `..` to a source links that source beside a support file of the same name. The link fails if both define a function. This result follows from the two rules and is no promise. `LINK-030`

### Entries that Ceedling accepts now and does not promise

- Now, an entry whose path starts at the project root compiles the source there. A NOTICE says that a future release will stop the build. `LINK-023`
- Now, an entry that starts at a header search path finds a source by the end of its path. A NOTICE says that only the end matches. `LINK-029`
- Now, a `-:` entry written from the project root can remove another source of that name, where the test links that one. NOTICEs name the file removed and say that such paths will stop the build in a future release. `LINK-027`
- Now, a release task that names a source by its filename alone compiles one of several sources of that name. A NOTICE names the others. The target is a build that stops. `LINK-022` **(target)**

### A test's own search paths

- A `TEST_INCLUDE_PATH()` directory comes ahead of every configured search path for its own test. A same-named header there wins over one below an include root. An `#include` with a directory in its text still reaches the header it names. `LINK-018`
- A `TEST_INCLUDE_PATH()` directory may be written with a leading `./`, with backslashes, with a trailing slash or as an absolute path. Each spelling names the same directory. `LINK-019`

## `GEN`: Generated-file identity and placement

Each file a build creates belongs to one input, at a path no other input shares. The compiler has no rule for that placement, so it is Ceedling's convention. A generated file's own `#include`s must still reach the headers that the original `#include`s reach in the compiler. [Path Handling](filesystem/PATH_HANDLING.md) describes the placement code.

### Objects follow their sources

- A source's object lies below its output root at the source's own directory path from the project root. Two same-named sources in different directories therefore compile apart and link together, in one test and in one release. This holds for source roots side by side and for one root inside another. `GEN-002`, `GEN-004`, `GEN-005`
- A `.` segment in an `#include` changes neither the header it resolves to nor the paired source and its object. `GEN-007`
- A directory named like one of Ceedling's [marker segments](filesystem/PATH_HANDLING.md#escaping-a-marker-named-directory), such as `_up_`, gains one leading `_` in build paths. Its files stay apart from those the marker stands for. A test build also escapes `_t_`. `GEN-012`
- A release build keeps a directory named `_t_` as it is, since a release has no per-test directories. `GEN-052`

### Mocks and Partials follow their headers

- Two same-named headers mocked in one test get two mocks in two directories. Now, a mock lies below its test's mock root at its header's path below the most specific configured root. Where that path does not end with the folder its `#include` writes, the mock lies at that folder instead. The target is the header's [project path](#the-project-path). `GEN-003` **(target)**
- One layout gives one set of build paths, however its `:paths` entries are spelled. A plain path, `./`, an absolute path and backslashes all agree. Now, the mock path leaves out the configured root's own directory. The target keeps it. `GEN-006` **(target)**
- A bare Partial module name found on two search paths takes the first in the configured order. An entry that starts with `./` or is absolute counts like a plain one. `GEN-008`

### Files outside the project and long roots

- Unless `:cmock` ↳ `:mock_path` places mocks elsewhere, no build file lands outside the build root, even when its header lies above the project or far from it. Now, such a header's mock lands at its path below the configured root alone, with nothing to say where the root lies. The target encodes the header's location, as `_up_` for each climb or as the root's [marker](filesystem/PATH_HANDLING.md#shortened-roots). `GEN-009` **(target)**
- A configured root with a long path takes a short `_<name>_<hash>` marker in object paths. `build_roots.yml` in the build root maps each marker back to its root. Markers are the same from one build to the next, so a repeated build reuses its objects. Now, a mock's path carries no marker. The target gives it one. `GEN-010` **(target)**
- Sources in a sibling directory of the project build inside the build root, and same-named ones build apart. Now, a mock of a header there lies at its path below the configured root. The target places it below the root's marker too. `GEN-011` **(target)**

### The build root

- Ceedling refuses a build root that is the project directory or holds it. The build stops with an error that names the setting. A build root in its own nested directory builds. `GEN-013`
- A build root spelled with `./` gives the same build paths as one without it. A Unity helper path spelled with `./` works the same way, and the helper's source in a support directory is compiled and linked once. `GEN-049`
- Now, Ceedling builds a project whose build root holds its sources, and logs a warning for each `:paths` entry that lies in the build root. This is no promise, since files a user puts inside the build root are unsupported. See [the build root's rules](filesystem/PATH_HANDLING.md#the-build-root-buildrootpolicy). `GEN-050`

### Each test's own files

- Each test has [its own root](filesystem/PATH_HANDLING.md#each-tests-own-root-testbuildlayout) for its objects, mocks, Partials, preprocessed files and dependency files, closed by the segment `_t_`. No test's root lies inside another's, even when one test's name is a directory of the other's path. Now, a mock lies at its header's path below the configured root, or at the folder its `#include` writes where that path does not end with the folder. A Partial lies in the directory its macro names, or at the top for a bare name. The target places both at their headers' project paths. The filename of a Partial named by directory also gains that directory. `GEN-044` **(target)**
- A new test nested below an existing test's name leaves the existing test's files alone. The next build reuses the existing test's results. Now, a mock or Partial in a folder of the new test's name lies at the folder its `#include` or macro gives. The target places both at their headers' project paths. The filename of a Partial named by directory also gains that directory. `GEN-040` **(target)**, `GEN-041` **(target)**
- Two tests can mock same-named headers where one test is nested below the other's name. Each test links its own mock. The target places each mock at its header's project path. `GEN-042` **(target)**
- A coverage build keeps the same separation. Its objects go below the coverage plugin's own output directory, and its mocks stay where a test build puts them. The target places each mock, and the mock's object, at its header's project path. `GEN-043` **(target)**

### Test names

- A test outside the project builds inside the build root. Each `..` of its path becomes `_up_` in its name. `GEN-045`
- A test below a project directory called `_up_` has a different name from a test above the project. Both build in one run. `GEN-046`
- A test's name is its path without its extension. Two test files that differ only in extension would share one name, so the build stops and names both. `GEN-047`

### Runners and framework objects

- Now, a test's runner object and its Unity and CMock objects lie directly in the test's output root. The target places the runner's object beside the test's own object, and each framework object below `_ceedling_` at its path within Ceedling. `GEN-048` **(target)**
- `_runner` is an ordinary ending for a user's file. A module, a test or a paired source whose name ends in it builds and links as any other does. A generated runner is recognized as its own test's, even when a user's file shares its name. `GEN-001`, `GEN-054`, `GEN-055`

### The headers a runner includes

- A runner includes the headers its test file includes, each by a text that reaches the same file. A same-named header on a later search path never takes its place. `GEN-025`
- Where the test file's `#include` text reaches a header through a search path or beside the test, the runner's text reaches it as well. `GEN-026`
- A header beside the test wins over a same-named header on a search path, in the runner as in the test. This is the compiler's quote rule. The rule itself is met. The target concerns the mock in the same project, which goes to its header's project path. `GEN-027` **(target)**
- A runner includes the generated header of each Partial its test uses. Now, a Partial lies at the root of its test's Partials directory. The target places it at its module header's project path, and adds a routes header for the test. `GEN-028` **(target)**

### The headers a Partial includes

A Partial is compiled in the build directory, away from its module. It includes each header by a [spelling that reaches it](test_invoker/PIPELINE.md#finding-a-tests-headers) from there. Each statement below holds now. Its target concerns only the place of the generated files, which go to the project path of their module's header or mocked header. Where the target names a Partial's own files, it also adds a routes header to each test's Partials directory.

- A Partial keeps the path in an `#include` that names a header below a search path. The Partial then compiles where no search path lists that header's own directory. This holds for a Partial under test and for the mock of a Partial. The target places a Partial mock among its test's Partials rather than its mocks. `GEN-020` **(target)**, `GEN-021` **(target)**
- A Partial includes the header beside its module that the module's `#include` entered, though an earlier search path holds a same-named one. Now, fallback preprocessing gives the same result in this case. That is best effort and no promise. `GEN-023` **(target)**
- A Partial, and CMock's copy of a mocked header, include the header the compiler found. They never include another header whose longer path ends in the same text. `GEN-024` **(target)**
- A Partial keeps the directories that tell two same-named headers apart. This holds when the test mocks one of the two. `GEN-029` **(target)**
- A Partial built from a source that includes several same-named headers reaches each of them. This holds for an `#include` that climbs with `..` too. `GEN-039` **(target)**

### The headers a mock includes

A mock includes the header it mocks. With `:cmock` ↳ `:treat_inlines: :include`, CMock also writes a copy of that header, without its inline functions, for the mock to include instead. Each statement below holds now. Its target concerns only the place of the mock and of any copy, which go to the mocked header's project path. An FFF fake follows the same rules as a CMock mock unless a rule says otherwise.

- CMock's copy keeps the path in an `#include` that names a header below a search path. The copy then compiles where no search path lists that header's own directory. `GEN-022` **(target)**
- An FFF fake includes its header through a search path above the header's own directory. `GEN-034` **(target)**
- A mock named through its header's folder builds where a search path lists only the header's own directory. The mock includes the header by the text that does reach it. The compiler could not join the folder with any search path, so this lookup is Ceedling's convention. `GEN-030` **(target)**
- Ceedling adds no search path to reach such a header. A project header in the folder's parent directory, named like a system header, stays out of reach. `GEN-031` **(target)**
- Where the mock's folder and filename reach a header through a search path, the mock is of that header and includes it. A same-named header that only matches by its trailing path does not take its place. `GEN-032` **(target)**
- A CMock mock includes its header through the project's `:cmock` ↳ `:orig_header_include_fmt`. A format that adds its own text around the header's name is kept as written. An FFF fake ignores the format. `GEN-033` **(target)**

### Preprocessed headers for mocking

Each statement below holds now. Its target concerns only the place of the mock and of CMock's copy, which go to the mocked header's project path.

- A mocked header keeps all of its declarations when it opens with a long comment and defines an empty macro. Its functions are all available to the test as mocks. `GEN-035` **(target)**
- A mocked header keeps both of two same-named `#include`s, one bare and one with a folder. It keeps their order. `GEN-036` **(target)**
- A mocked header's bare `#include` of a header beside it reaches that header, though an earlier search path holds a same-named one. This holds when the mocked header also includes the other one by its folder. `GEN-037` **(target)**
- Now, fallback preprocessing reaches the header beside the mocked one too. That is best effort and no promise. `GEN-038` **(target)**

### Guidance on Windows

- Guidance recognizes a header on Windows when the compiler prints its directories in another letter case. It names the mocked header in a type conflict, and the prerequisite that an `#error` asks for. Now, a notice about an `#error` prints the path as the compiler wrote it. `GEN-053`

## `COL`: Collection

Collection turns the entries of `:paths` and `:files` into lists of directories and files. Every search path, source and release object starts from those lists. The rules are Ceedling's own, since the compiler sees only their result. [Collecting paths](filesystem/PATH_HANDLING.md#collecting-paths-filepathcollectionutils) explains them.

### What entries leave out

- A `-:` entry in `:paths` leaves out its directory and everything below it. Another entry that names a directory below it more closely still adds that directory. `COL-001`
- A `-:` entry that matches no directory leaves the build as it is. Outside the build root it draws a WARNING, since it is a likely typing error. Below the build root it is silent, since nothing exists there before a first build. `COL-009`
- A test file never counts as a source. This holds for a `:files` ↳ `:source` glob that reaches the tests and for a source root that holds them. `COL-006`, `COL-007`

### The build root

- A `:files` glob based above the build root collects nothing from inside it. `COL-003`
- An include root above the build root adds no directory of the build root to the search paths. Now, a mock of a header found through such a root also carries the project directory's own name in its path. The target is the header's [project path](#the-project-path). `COL-002` **(target)**
- Collection never returns the directories Ceedling creates in the build root, even to an entry based there. Now, such an entry does collect other files from the build root. Files that a user puts there are unsupported, so this is no promise. `COL-004`

### One file, one place

- Sources that only `:files` ↳ `:source` names compile as other sources do. Two of the same name keep separate objects in a release. `COL-005`
- One root written under several spellings at once collects each file once. Each source compiles once and links once. `COL-008`

## `ISO`: Header isolation

Header isolation keeps a mocked header's real inline functions out of a test. A compiler looks for a quoted `#include` beside the including file first, so a header that stands beside a mocked header reaches the real one and bypasses the mock. Ceedling then compiles the test with a copy of that neighboring header, which is called a header copy. This is a convention on top of the compiler's quote rule, and it applies under `:cmock` ↳ `:treat_inlines: :include`.

[Header Copies and Collision Guidance](test_invoker/HEADER_COLLISIONS.md) explains the mechanism and its limits.

Every target in this section is one placement rule, and no test's result depends on it. Now, header copies stand in a temporary directory of the test's build output, and a mock stands at the folder its `#include` writes or at its header's path below a `:paths` entry. The target places each mock, CMock's copy of the mocked header and each header copy below the test's mock directory, at the original header's [project path](#the-project-path).

### Which headers are copied

See [Which headers get a copy](test_invoker/HEADER_COLLISIONS.md#which-headers-get-a-copy).

- A header that includes a mocked header beside it gets a header copy. The test then calls the mock and not the real inline function. This holds where the test reaches both headers by paths below `-I .`. The target puts the header copy at its original's project path. `ISO-001` **(target)**
- The rule holds where a header the test itself never includes leads to that neighbor. A mocked header can lead there, and so can a chain of headers in another directory. A chain that starts beside the mocked header [can still reach the real one](test_invoker/HEADER_COLLISIONS.md#what-stays-unfixed). The target puts the mocks and the header copy at their headers' project paths. `ISO-003` **(target)**, `ISO-006` **(target)**
- Ceedling copies only headers that include the mocked header. Unrelated headers that share another directory get no copy. The target puts the mocks and the header copy at their headers' project paths. `ISO-008` **(target)**
- A test that never reaches the real mocked header gets no header copies, and its file compiles once. The target puts the mocks at their headers' project paths. `ISO-007` **(target)**
- Header copies also repair a test file that does not compile without them, as where the real inline function needs a symbol that only the target hardware's headers define. `ISO-009`
- Isolation works on Windows with MinGW GCC and with Clang, which writes `\` between directories in its `.d` file. `ISO-002`

### Where a copy is found

See [Where a copy stands](test_invoker/HEADER_COLLISIONS.md#where-a-copy-stands).

- Where several search paths reach one header by different texts, its copy answers all of them. `ISO-010`
- Two mocked headers with one filename stay apart. Each neighbor's copy reaches the mock of the header beside its own original. `ISO-011`

### What a copy reads

See [What a copy says](test_invoker/HEADER_COLLISIONS.md#what-a-copy-says).

- A header copy reads the same neighbors as its original, where a quoted `#include` names each neighbor. A same-named header elsewhere on the search paths does not take a neighbor's place, even where its directory comes first. A neighbor that a macro names is not covered. This also holds for a header that reaches the mocked header by a text that climbs with `..`. `ISO-013`, `ISO-014`

### When a copy does not compile

A header copy and its original are two files to `#pragma once`, so a compile that reads both can fail. Ceedling then tries fewer copies before it lets the build fail. See [The steps back](test_invoker/HEADER_COLLISIONS.md#the-steps-back).

- A copy that stops a compile does not cost the test its other copies. The mock that needs another copy still works. The build warns that the test may call real inline functions. `ISO-016`
- Where no header copies let the test file compile, Ceedling builds the whole test without them. The build passes with a warning that the test may call real inline functions. Ceedling makes no promise that the mock answers in such a test. `ISO-017`
- Where one source under test compiles only without header copies, only that source gives them up. The test file and its mocks keep theirs, and the test still calls the mock. The build warns that the test may call real inline functions, and names the source. `ISO-015`

### Rebuilds

A header copy is never a dependency. See [What the next build keeps](test_invoker/HEADER_COLLISIONS.md#what-the-next-build-keeps).

- An unchanged project compiles nothing in its next build, even though the first build used header copies. The target puts the mocks and the header copy at their headers' project paths in both builds. `ISO-004` **(target)**
- Copies whose filenames start alike, such as `foo.h` and `foo.hpp`, are told apart in the recorded dependencies. An unchanged project compiles nothing in its next build. `ISO-012`
- An edit to a copied header's original recompiles the objects that read its copy and no others. The new build makes the copy again. The target puts the mocks and the header copy at their headers' project paths in both builds. `ISO-005` **(target)**
- An unchanged project also compiles nothing after a build that gave up header copies. This holds whether the test file or a source gave them up, and for a test with a Partial. `ISO-018`, `ISO-019`, `ISO-020`

## `DELTA`: Delta builds

A delta build redoes the work that a change affects and nothing else. These contracts say what a second build makes again after an edit, a move or an update of Ceedling. The compiler has no answer here beyond the header each `#include` reaches in each build. Rows of other areas also build twice, where their own rule must survive a rebuild.

### What a second build reuses

- When nothing changes, the next build generates, compiles, links and runs nothing, and it reuses the cached results. This holds where `:cmock` ↳ `:mock_path` puts mocks outside the build root. `DELTA-005`
- A new mock in a test that uses a Partial leaves the Partial's generated source and object alone. The build generates the new mock and compiles the test file again. This holds where the new mock's directory is already one of the test's mock search paths. `DELTA-004`
- Now, a new mock that adds a mock search path makes Ceedling generate the test's Partials again, though none of their inputs changed. The target is a build that keeps them. In the target, test preprocessing also reads a stand-in for every mock, and never a mock that an earlier build generated. `DELTA-001` **(target)**

### What a second build must redo

- Now, moving a mocked header from the top of a configured root to a directory below it stops the next build. The old mock stays at the top of the test's mock directory, where the compiler finds it before the new one. The target removes the old mock. A test that calls the moved header's new function then passes. A test that calls a function the header no longer declares still fails to compile. `DELTA-002` **(target)**
- Now, a new header can shadow one that a mocked header includes, and Ceedling does not notice. It reuses the mock, the objects and the test's cached result. The target is a mock generated again from the header the compiler now finds. `DELTA-003` **(target)**

### Ceedling's own cache

- A dependency cache from an earlier cache version is not trusted. The build warns, rebuilds everything once and runs every test. `DELTA-006`

## `COV`: Coverage plugins

A coverage plugin builds a project a second time with its own compiler settings. This contract says that its files keep the same separation as a test build's. The compiler has no answer for where they go.

### Untested sources

- With `:untested_sources` set to `:compile`, a coverage plugin compiles the sources that no test links. Each object goes below the plugin's own output directory at its source's path from the project root, so two sources of one name stay apart. This holds for Gcov and for Bullseye. `COV-001`

## `CLI`: The command line

A task's argument is a path that Ceedling matches to a file, and `--project` decides where every other path starts. These contracts say which file an argument names, what happens when it names several or none, and what the listing tasks print. The compiler has no part in this, so every rule here is a convention.

### Naming one test

- A test task's argument matches the end of a test file's path. Enough of the path names one test among several of the same name, and only that test runs. The test file prefix may be left out. `CLI-002`
- An argument that matches several tests stops the build. The error names each of them. `CLI-001`
- An argument that climbs with `..` and matches no test stops the build. The error repeats the argument, with the source extension added where the argument has none. `CLI-008`

### Running every test

- `test:all` runs each test, however many share a filename. The results stay apart, and the `summary` task counts all of them. `CLI-003`
- This holds for a test at the top of a test directory with others of its name below it. A coverage task runs them all as well. `CLI-004`
- It also holds where one `:test` entry lies inside another, and where two test directories have the same layout. `CLI-005`, `CLI-006`

### Naming one release source

- A `release:compile:` argument with enough of a source's path compiles that source alone, though another source shares its filename. `CLI-007`

### Running from another directory

- `--project` names a project file from any working directory. The paths inside the project file still start at the working directory, and not at the project file's own directory. `CLI-009`

### Listing files and paths

- Each `files:` task prints the files that the configuration collects for one kind, and their count. The kinds are assembly, header, source, support and test. The header list includes headers in support directories. A list of source files leaves out tests and support files. A kind with no files prints `None`. `CLI-010`
- Each `paths:` task prints the directories that one `:paths` list comes to, and their count. The kinds are include, source, support and test. `CLI-011`

## `ORC`: What compilers write

Ceedling learns which headers a file entered from two things a compiler writes, the `.d` dependency file and the line markers of preprocessed text. These rows record how the compilers spell paths in each. Ceedling reads every spelling below as the same file, so other areas can rely on what the compiler wrote.

### Path spellings

- With `.` as a search path, GCC and Clang write a leading `./` in line markers and none in the `.d` file. Both name one file. `ORC-001`
- On Windows, Clang writes backslashes between directories in the `.d` file, and MinGW GCC writes forward slashes. Both name one file. `ORC-002`
