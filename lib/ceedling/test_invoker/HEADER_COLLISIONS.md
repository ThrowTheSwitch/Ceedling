# Header Copies and Collision Guidance

A mock or a Partial takes the place of a real header. The real header can still reach a test by another way, and its content then runs beside the substitute or in place of it. `TestBuildExecutor` closes the ways it can by compiling with copies of headers. The build step doctor explains the collisions that remain.

## What bypasses a mock

A real inline function can run in place of its mock when a header beside the mocked one includes it. A compiler looks for a quoted `#include` beside the including file first, and only then in the search paths. A mock depends on the search paths, so such an `#include` never meets it.

Under `:cmock` ↳ `:treat_inlines: :include`, CMock writes a copy of each header it mocks beside the mock, without the bodies of its inline functions. This is the **mock's copy**. An FFF fake writes one too. The mock directories come ahead of the real headers on a test's search paths, so an `#include` that goes to the search paths finds the mock's copy.

The example here is a test that mocks `foo.h`, with `.` as the search path:

```c
// src/drivers/foo.h
static inline int foo_twice(int x) { return 2 * x; }

// src/drivers/helper.h
#include "foo.h"
#include "util.h"

// test/test_helper.c
#include "src/drivers/helper.h"
#include "src/drivers/mock_foo.h"
```

`helper.h` finds the real `foo.h` beside it. The test then calls the real `foo_twice()`, and the mock's expectations go unmet.

The answer is a **header copy**. Ceedling gives the test a copy of `helper.h` in a directory of its own, ahead of every other search path. No `foo.h` stands beside the copy, so its `#include "foo.h"` goes to the search paths and finds the mock's copy.

Only `:treat_inlines: :include` calls for header copies. With other mocks and with Partials, no file of the mocked header's name waits on the search paths, and a header copy would find the real header again. A test that uses Partials gets header copies for the headers CMock mocks, as any test does.

## Which headers get a copy

`TestBuildExecutor#header_copies_by_step` decides this from the `.d` file of the test file's own compile. That file lists every header the compile read. It lists a header even where an include guard skipped the content, and that counts too. Nothing is copied unless the test read the real mocked header. The test file itself and the mocked headers never get a copy.

`HeaderCopySelection` picks the headers in two groups.

**A near header** always gets a copy. It is in one directory with the mocked header, the `.d` file spells both in the same way, and the text of the near header has a quoted `#include` that ends in the mocked header's filename. Any path can stand ahead of that name, and a comment counts too. Such a header is likely to read the real mocked header. Its copy rarely meets the original in one compile, so Ceedling makes it without weighing what it gains. Of two mocked headers with one filename, only the last by the order of the test's mocks has near headers.

**Any other header** gets a copy where all of these hold:

- **One of its quoted `#include`s names the mocked header from the header's own directory.** `#include "../drivers/foo.h"` in `src/app/helper.h` counts.
- **The search paths answer the same text with a mock's copy.** Otherwise the copy would find what the original finds.
- **The mock's copy of the mocked header differs from the header.** CMock left out a function body, or the two share no include guard. `MockHeaderCopy` compares them.
- **The copy leads only to mocks** (see below).
- **A compile can read the copy.** The search paths find the header by some path, or another header with a copy names it from beside itself.

A copy **leads only to mocks** where none of these can go wrong:

- **A mock's copy that misses a neighbor.** `foo.h` may include `port.h` beside it. The mock's copy has no neighbors, so the search paths answer for it. They can find another `port.h`, or none. `HeaderReach#copy_misled?` compares the two, for every mocked header whose mock's copy the header's own copy reads. Finding none is no reason where the compile didn't read the neighbor. Where a macro names an `#include` of the mocked header, every header that the compile read from its directory or one below counts.
- **An `#include` that the header's own copy can't answer for.** That is one that a macro names, or an `#include_next`.

`HeaderReach` answers what an `#include` reaches. `QuotedIncludes` reads the quoted paths of a header as text. It leaves out comments, expands no macro and evaluates no condition, so an `#include` in a branch that is off counts too. `HeaderLookup` holds both and remembers their answers for the whole command, since the tests of a project ask alike.

Mocked headers are told apart by the file their paths name, not by filename or by text (see `ListedPath`). Two mocked headers named `foo.h` stay apart, and `src/drivers/foo.h` and `./src/drivers/foo.h` are one file. A path with a `..` after a linked directory names another file than its text suggests, so `DiskPlaces` asks the disk about those.

## Where a copy stands

A copy stands where the search paths would have found its original. The test's `#include "src/drivers/helper.h"` finds the original through `.`, so the copy is `src/drivers/helper.h` below the copies' directory. The same `#include` then finds the copy, since that directory comes first.

A header that several paths find gets one copy and a **stand-in** for each other path. With the search paths `src/` and `src/drivers/`, both `drivers/helper.h` and `helper.h` find the header:

```
<copies' directory>/drivers/helper.h    the copy
<copies' directory>/helper.h            #include "<copies' directory>/drivers/helper.h"
```

The copy takes the path that the first search path gives. A stand-in holds one line, which includes the copy by its full path. It is no relation of the stand-in headers of stage 4. The compiler then reads one file whichever way it comes, so a `#pragma once` in the copy still works.

A near header's copy also answers to its **filename**, whatever the search paths find by it. `foo.h` may say `#include "helper.h"` for the file beside it, and a mock's copy of `foo.h` has no such neighbor. A source that compiles from [a copy of its own](#a-source-beside-a-mocked-header) has lost its neighbors too. Both go on to the search paths, and the filename is all they have. Of two near headers with one filename, the last by the order of the test's mocks gets it.

A near header answers to its filename alone in these cases, and the test's `#include "src/drivers/helper.h"` then reads the original:

- **The copy gains nothing.** No mock's copy that it reads differs from the mocked header.
- **The copy could do harm.** It could lead to more than mocks. Or it reads a mock's copy that is worse than the mocked header, which is one that doesn't differ from it and that CMock made from preprocessed text (see [What a copy says](#what-a-copy-says)).
- **The copy names a neighbor's copy that could do harm.** The harm is then its own.

Any other copy without a path stands apart, as `<copies' directory>/_/1/helper.h`, where no `#include` of a project looks. Only the copy of a header beside it reads it, by its full path.

`HeaderCopyPlan` works out these places, and `QuoteIncludeIsolator#write_copies` writes the files, just ahead of the first compile that searches them. A build that compiles nothing writes none. The copies' directory has a new name each time. It lies in the test's build directory.

## What a copy says

A copy has the text of its original with some `#include` paths changed. No line moves. It opens with a `#line` directive that names the original, so compiler messages, `__FILE__`, debug information and coverage data do too. This is the copy of `helper.h`, in a project at `/work/app`:

```c
#line 1 "src/drivers/helper.h"
#include "foo.h"
#include "src/drivers/util.h"
```

A copy has none of its original's neighbors, so it names each by a path that finds it from anywhere. This holds for the path of each quoted `#include`, `#import` and `#embed`, and of each quoted `__has_include` and `__has_embed`:

- **A mocked header keeps its text.** The search paths answer it with the mock's copy. Where they would answer with another mock's copy, or another header's copy is in the way, the text becomes the full path of the right mock's copy.
- **A mocked header is named itself where its mock's copy doesn't differ from it.** Such a copy gains nothing. It can also lack a setting where `:use_test_preprocessor` has CMock read preprocessed text. That text comes from `foo.h` alone, while the project may always read `foo_conf.h` ahead of it.
- **A neighbor is named by the path that the search paths find it by.** `__FILE__` in the neighbor then stays what it is without a copy. Where they don't find it, the text becomes its full path. Where the neighbor has a copy of its own, the text names that copy, unless that one could do harm.
- **Any other path stays as it is,** since the search paths find it for the copy as for the original. It changes only where another header's copy would answer in its place.

An absolute path, a bracketed one and one a macro gives also stay as they are.

**The copy of a near header is an exception.** It reads the mock's copy of every mocked header, and it names the copy of every neighbor that has one. It answers to its filename, and by that name the test, its sources and its mocks should all read the same text.

## The steps back

A compile can fail with header copies and work without them, so Ceedling tries fewer copies before it lets the build fail. A header that is read once as a copy and once as its original is two files to `#pragma once`, and its types are then defined twice. For the test's own file, the steps are:

1. **`:every_copy`** holds each header that meets the conditions above.
2. **`:near_copies`** holds only the near headers.
3. **`:near_copies_by_name`** holds them again, each found by its filename alone. A test that reads a near header by a longer path and from beside it then meets the original both times.
4. **`:no_copies`** holds none.

A step with nothing to copy is left out, and so is one that puts the same copies in the same places as the next. Each step is an attempt for `CompilationRetryinator` (see [Compiling an object](PIPELINE.md#compiling-an-object)).

The test file first compiles as it stands, which writes the `.d` file that the steps read. The copies come next whether that compile worked or not. They may repair a failure, and an object that did compile holds the real inline functions. When every step fails, the failure of `:near_copies_by_name` is reported if that step ran, and otherwise the first failure.

A compiler that was stopped ends the list, and its failure is the one reported. A signal, a full disk, no memory or no license says nothing about the copies, so stepping back would be a guess. `InterruptedTool` tells such a failure from a rejected source. An error at a line of the source is a rejection, whatever the exit code, unless it is a fatal one that names the machine's trouble. Without such an error, an exit code from 124 up or a message about the machine is a stop. A test with no header copies has no step to guard, so nothing ends its list.

The step that compiles settles the copies for the whole test. Every other object of the test compiles with them, so `stage_build_objects` finishes every test's own file before any other object starts. `Testable#header_isolation` holds the copies, and the copies' directory is first in the test's search paths.

Any other C source of the test has two steps, the test's copies and then none. Stepping back there changes that one object only. An assembly source reads the originals, since it calls no inline function. It finds a near header by its filename only where the project's search paths do.

## What the next build keeps

A copy is never a dependency. Its directory is removed when the compile stage ends, and dependency tracking knows only the originals. A build with nothing changed therefore compiles nothing, and an edit to an original rebuilds what read its copy. Four things make this work:

- **The `.d` file of the test file as it stands** is the one that is kept. A compile with copies writes its own beside it, `test_helper.d.isolated_retry`, which is never registered. The kept file then takes in whatever else those compiles read, the rejected ones among them. When a header made the compiler reject a copy and is then corrected, the test compiles again, and the copies come back. With Partials, what the second form of their headers read is added when that form is the one that compiled.
- **The `.d` file of any other object** is rewritten before it is registered. `QuoteIncludeIsolator#restore_dependencies` names the original for each copy and stand-in, and gives a neighbor named in full the path its original gives it. It replaces whole paths only, so `foo.h` never matches the start of `foo.hpp`. It reads escaped spaces, and `\` between directories.
- **An object's staleness** weighs its search paths without the copies' directory, and the list of copied originals under `isolated:`. A change to which headers are copied rebuilds the object.
- **The step that compiled** is kept in a `.isolation` file beside the `.d` file, as `test_helper.d.isolation`. It is written only after a step back. Without it, the step is `:every_copy`.

A build that doesn't compile the test file reads that step and makes the same copies again. The test's other objects then see the same search paths and copies as before, whether or not they compile. A new compile of the test file removes the `.isolation` file and starts from the first step.

A step back is kept only where the source caused it. Some failures have no error at a line of the source, as when a compile server can't be reached. Others name a missing file, which no `.d` file lists. Either can pass with nothing on record changed. The object is then left out of date, so the next build tries the copies again. `ToolchainOutput.blames_source?` decides this.

The second such failure in the same words settles it, or a header that is missing for good would have that object compile in every build. `RejectionRecord` keeps a digest of what the compiler said beside the `.d` file, as `test_helper.d.rejection`. Words that hold a digit are left out, since a process ID or a temporary file's name changes each time. When the next build's output matches, the object is recorded as up to date. The record also names each file that the compiler missed. Once such a file comes to a search path, or beside a file that the `.d` file lists or the one that asked for it, the object compiles again. A build with no such failure removes the record.

A failure that names no missing file stays settled until a file on record changes. That takes a machine's trouble that stops the compiles with copies, twice, and lets the one without them through.

## The messages

A build says when it used a copy, and warns when it had to give one up.

**A NOTICE** names each test and header whose copy put a mock in use. The compile must have read the mock's copy ahead of the real mocked header, if it read that at all, and the runner's compile doesn't count. `log_once` shows it once for each. A build that compiles nothing logs none.

```
NOTICE: 'test/test_helper.c' builds with a copy of 'src/drivers/helper.h', so that its #include "foo.h" reaches this test's mock of 'src/drivers/foo.h' and not the real header beside it.
```

**A WARNING** names each test and file that compiled only after a step back, since the test may then call real inline functions. Only the copies given up count. A copy that is now found by its filename alone is one of them, unless the compile that worked used it. For a source, they are those that the `.d` file of its failed compile names. A compiler that misses a file may write none. Then they are the copies of the headers that the source read without them. No WARNING is logged where CMock left no function body out of any mocked header they lead to, since nothing is lost. The build goes on. `HeaderCollisionSpecialist` writes the text from the output of the compile that failed, as the build step doctor's `:repaired` outcome (see `diagnostics/DOCTOR.md`).

```
WARNING: 'test/test_helper.c' may call real inline functions in place of their mocks. 'test/test_helper.c' does not compile with the header copies that keep them out of this test, so Ceedling built it without the copies.
```

The lead ends "without some of the copies" where a step with near copies compiled. The cause quotes the compiler's first error. Where a copied header with `#pragma once` and no include guard appears to be read twice, the text also names that header and says how to guard and include it so that the mock answers. It gives the path that the search paths find the header by, in angle brackets, since a quoted `#include` can read the original from the file's own directory. A header that they don't find gets no such advice. Where the output reports no error at a line of a file, the text quotes the first line that the tool says of itself and says how to build with the copies again, since a compile server that was down is no fault of the source.

**A second WARNING** names a setting that a mock's copy of a header did not take. `LostSettings` looks for one in each compile that used a copy, where CMock read the header as preprocessed text. `SettledDefaults` finds the header's defaults that the mock's copy holds outright. `LostSettings` then follows the `#include`s of the files that the compile read, in the compiler's order, up to the mocked header. Another value that a macro has by then draws the WARNING. `log_once` shows it once for each header and macro, since an entry in `:defines` serves every test. The text gives the entry whole where its value means the same in every file, and the macro alone where the value uses another name.

This is a reading of text and can be wrong both ways:

- No branch is evaluated, so a value set in a branch that is off can draw a WARNING. So can one value written as two expressions, such as `1024` and `(1 << 10)`. Two integers are compared by value.
- A setting that no listed file makes draws none, as one from a system header. Neither does a macro with parameters, nor a default that depends on another macro. Nor does a setting that follows an `#include` of the mocked header in a branch that is off.
- Where a macro names the file of an `#include`, that file is taken to be one that no other `#include` names. Where none does, such a file is taken to come first, as one that a compiler flag forces in. In a test with both, a setting can go unseen.

```
WARNING: 'test/test_app.c' may use the wrong value of BUFFER_SIZE.
```

**A NOTICE** explains a failure that stops the build and that may come from the copies. The build step doctor writes it beside the tool's own error:

- **A header read twice,** as a copy and as its original, in a compile that fails without the copies too. The text gives the advice of the first WARNING. Only the first error counts. It must find a name declared either twice at one line of one header, or in a mocked header and in that header's own mock, where a copied header brought the real one in. Output that places no error in a file counts too.
- **A function missing at link time** that the mocked header defines and its mock leaves out, as CMock does with `extern inline`.
- **An assembly source that finds no header** where one of that name is beside a mocked header. The text names each such header.

## A source beside a mocked header

A source under test can itself include a mocked header that is beside it. It then calls the real inline functions, and no header copy helps, since the source is no header. Ceedling compiles such a source from a copy of its own.

`TestBuildExecutor#inline_mocked_sibling_header` decides this before any compile. The test must mock a header in the source's own directory under `:treat_inlines: :include`, and `QuoteIncludeIsolator#includes_by_name?` must find that filename in a quoted `#include` of the source. A Partial's mock doesn't count, and neither does the test file.

`compile_isolated_source` puts the copy alone in a new directory (`QuoteIncludeIsolator#within`). Only the header search sees the difference:

- The copy opens with a `#line` directive that names the original.
- The original's directory follows all other search paths. The source's other quoted `#include`s still resolve, and the mock directories stay ahead of it. A header beside the source that the test has a copy of is found ahead of all of them, by its filename (see [Where a copy stands](#where-a-copy-stands)).
- `restore_dependencies` names the original in the `.d` file.
- `Generator#generate_object_file_c` receives the copy as `compile_source:`. Plugins and logs keep the original, as `:source`.

The copy lasts for that object's compile alone, every attempt included. The test's header copies are on its search paths too, and are left out where the source doesn't compile with them. A NOTICE names the source and the mocked header.

`PreprocessinatorIncludesHandler` finds a file's own `#include`s with `QuoteIncludeIsolator#within` as well (see `preprocess/README.md`).

## What stays unfixed

Some `#include`s still reach a real mocked header. The real inline function then runs, and a test that expects a call to the mock fails.

- **A chain.** `a.h` includes `helper.h` beside it, and `helper.h` includes the mocked `foo.h`. Only `helper.h` names the mocked header, so only it gets a copy. `a.h` still finds the original `helper.h` beside it.
- **A source or test file beside the header.** `src/drivers/mod.c` includes `helper.h`, which is beside it, and reads the original. The source's own copy doesn't help, since it is made only where the source names the mocked header itself.
- **A header whose copy could lead to more than mocks** (see [Which headers get a copy](#which-headers-get-a-copy)). A near header is then found by its filename alone, and any other gets no copy. That holds even for an `#include` in a branch that is off, since no condition is evaluated. A new file of a neighbor's name can change the answer, and only a compile of the test file asks again.
- **A near header that also names a mocked header without inline functions,** where `:use_test_preprocessor` is `:mocks` or `:all`. The copy of the near header is found by its filename alone, since the mock's copy of that mocked header can lack a setting (see [Where a copy stands](#where-a-copy-stands)). A test that reads the near header by a longer path meets the original. Its directory in the search paths, and an `#include` by its filename, bring in the copy.
- **An `#include` that a macro names,** and an `#include_next`. `QuotedIncludes` reads no path in either, so one that reaches the mocked header goes unseen.
- **A file that compiles only after a step back.** The WARNING names it. Copies that compile can reach further headers to copy, and the compile with those can fail. The test then goes back to fewer copies or to none, even where the first copies would do.
- **A header read by its original first.** Its include guard then leaves the copy empty. This happens where a test includes a chain ahead of the header itself.

A copy can also change what a test reads, in ways no step back repairs:

- **A near header's filename.** `#include "helper.h"` finds the near header's copy, though the search paths may list another `helper.h` first. A longer path, such as `lib/helper.h`, tells them apart. Copies that compile can reach a further mocked header, and a near header beside that one can take the filename from the first.
- **A neighbor that the check for wrong files doesn't see.** A mock's copy can then get another file of its name. This takes a mocked header that asks for its neighbor with `__has_include`, or that names it by a macro. A macro does no harm where the neighbor is in the mocked header's directory and the test's own compile reads it.
- **A source that reads one `#pragma once` header twice,** as a copy and as its original. The source then compiles without any copy. A near header's filename finds the original, another file or nothing.
- **A default that comes from a header read ahead.** `foo.h` holds `#ifndef SIZE` and defines `SIZE` as 8, and a header that the test includes first defines it as 16. With `:use_test_preprocessor:` `:mocks` or `:all`, CMock reads `foo.h` alone, so the mock's copy holds 8. This can happen to a mocked header with an inline function, and to a mocked header that such a one includes. It can also happen where a source beside the mocked header reads it through a near header. The source and the test can then hold different values. A WARNING names the setting where the build can see it.
- **A `#pragma once` header that is meant to be read once** and can be read twice without an error, as macros that test themselves with `#ifdef` can. One read is of the copy and one of the original.
- **`__INCLUDE_LEVEL__`,** which is one higher in a copy that is read through a stand-in.

## Collisions that copies can't prevent

A Partial's module can collide with its own real header, and no copy prevents that. Partials generates files with names of their own, so a header copy would find no substitute on the search paths. When the generated content and the real header both reach one compile, the compiler reports a redeclaration, conflicting types or a previous definition.

A Partial's own headers resolve such a collision where they can. Each except the extras header is generated in two forms, and a file that doesn't compile with the first is compiled again with the second. The second gives the module's types only where the real header hasn't already (see [Two Forms of Each Header](../partials/README.md#two-forms-of-each-header)). It needs an include guard Ceedling can read in the real header. Without one, or where the second form stops for safety, the first form's error stands.

`HeaderCollisionSpecialist` (`lib/ceedling/diagnostics/`) explains a collision that remains. When a test's compile fails in every attempt, `TestBuildExecutor` hands its output and inputs to the build step doctor. The specialist matches the wordings of many toolchains, then examines the case two ways. Each logs a notice at `ERRORS` verbosity before the compiler's error is raised:

- **A substituted header colliding with its real content.** The output names a real header this test mocks or Partializes. The notice explains how the real content can arrive through a second `#include` chain, and how to break it.
- **A collision in a shared directory.** The output names a header whose directory holds other headers this test reaches, none of them substituted and none of them Ceedling's own. The object's own `.d` file decides what the test reaches. A toolchain that writes no `.d` file leaves the directory's listing instead. One notice is logged per such directory, naming only the headers the compiler named. It explains the quote-include rule, isolation's limits, and how to make each declaration arrive once.

Both read the same failure, so one compile can draw both notices. Neither is logged where a copied header read twice explains it.
