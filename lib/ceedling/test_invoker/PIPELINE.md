# The Test Build Pipeline

The test pipeline turns a list of test files into compiled, linked, and executed test results. It carries one record per test file through a fixed sequence of stages. Each stage reads what earlier stages found and adds a little more.

Each test file in a run gets its own `Testable` record, and every `Testable` travels together inside one `PipelineState`. A stage sees a test file only through its `Testable` and the whole run only through `PipelineState`. Early stages find out what a test needs: what it `#include`s, what build directives it carries, what mocks and Partials it uses. Later stages do the work: preprocessing, generating mocks and Partials, compiling, linking, and running the test executable. Every stage is visited on every run, and a stage with nothing to do recognizes it and steps aside.

## The pipeline's shape

Ten classes divide the stages, each owning one concern:

- **`TestInvoker`** owns one test build run from start to finish. It opens the dependency cache before the run and flushes it afterward, and fires the `pre_test_build` and `post_test_build` plugin hooks around it. When anything in the pipeline raises, it catches the exception, logs it, and records the run as a failed build. Once a run finishes, it also answers narrow questions such as which sources a test pulled in, for callers that want dependency information rather than a real build.
- **`TestPipelineManager`** owns the stage sequence: the fixed list of stages below, and the feature toggles and stop points that let a stage decline to run. It knows nothing of how a stage does its work, only whether it runs.
- **`TestBuildSetup`** does each test's groundwork in stages 1–3: build directories, the text scan of the test file's `#include`s and build directives, and the flags, defines, and search paths every later stage uses.
- **`TestIncludesExtractinator`** runs stage 4, which replaces the text scan's `#include`s with what the real preprocessor found. It sequences one class per pass: `TestBareIncludesExtractinator`, `TestIncludesPreprocessinator`, and `TestIncludesReconcilinator`. The last asks `TestIncludePairinator` which `#include`s pair with the header their own line entered.
- **`TestBuildPlanner`** decides what to generate and build: which mocks a test needs, what its runner and Partials will be, and, once everything upstream has run, the final sources, objects, and artifacts to compile and link.
- **`PartialFilesPreprocessinator`** runs stages 6 and 7, which preprocess each Partial's header and source files, one tracked job per file.
- **`PartialsManager`** runs stage 8, which generates each Partial's implementation, interface, and, when needed, types and extras headers. It calls on `Partializer` (`lib/ceedling/partials/`) for the C parsing and extraction.
- **`TestFilePreprocessinator`** runs stage 11, which preprocesses each test file and extracts its `TEST_SOURCE_FILE()` directives.
- **`TestRunnerGeneratinator`** runs stages 12 and 13, which parse test case names and generate each test's Unity runner.
- **`TestBuildExecutor`** does the remaining work the planner decided on: generating mocks, compiling objects, linking executables, and running the test fixtures.

The eight stage classes never call each other. `TestPipelineManager` alone sequences them, calling each stage's method on the shared `PipelineState` in turn.

Four collaborators hold logic more than one stage needs, so the stages cannot drift apart:

- **`TestSearchPaths`** composes a test's search paths in the order the compiler searches them, gives the paths its real headers are found through and the paths mock preprocessing reads a mocked header through, and sets a test's mock search paths (stages 2, 3, 4, and 9).
- **`MockLocator`** finds a test's real headers and places its mocks: a mock's directory below the test's mock root, the folder and root CMock writes it by, and the directory its `#include` as written reaches it from (stages 2, 4, 5, 10, 12, and 13).
- **`StandinHeaderinator`** places stand-in headers for mocks and Partials (stage 4).
- **`TestSourceFileLocator`** finds the file a `TEST_SOURCE_FILE()` entry names (stages 2, 11, and 14).

## `PipelineState` and `Testable`

`PipelineState` exists once for the whole run, and a `Testable` exists once per test file. Between them they hold everything a stage reads or writes:

- **Identity**: a `Testable`'s `filepath` and `name`, set in the first stage and never changed. The name is the test's path from the project root without its extension (`FilePathUtils#form_test_name`), unique in every build, and it keys `PipelineState#testables` and places every per-test directory. A path outside the project writes each `..` as `_up_`, so no name reaches outside the build directory. `FileFinder` maps a name back to its test file exactly, never by search.
- **Paths and preprocessing scratch state**: where this test's build output, mocks, Partials, and preprocessed files live, and the bookkeeping preprocessing needs along the way. These stay plain Hashes because their keys are sparse and conditional. A project with mocking disabled has no `:mocks` path at all, which a Hash tolerates better than a struct field with no meaningful default.
- **Flags, defines, and search paths**: the compiler, linker, and preprocessor arguments resolved once per test and reused by every stage that runs a tool. `mock_search_paths` holds the part of `search_paths` that points at this test's mirrored mock directories (see [Mock search paths](#mock-search-paths)), so a stage can take them back out when it needs the ordering without them. `derived_search_paths` holds the directories the test's `#include`s imply for headers no search path lists, which end `search_paths`, and `search_path_refusals` explains each header refused one (see [Finding a test's headers](#finding-a-tests-headers)).
- **Generated-content records**: `runner` (a `RunnerInfo`), each resolved mock in `mocks` (a `MockDetails`), and `partials` (a `TestablePartials`, holding a config map and the two lists of module names Partials generation has produced so far). These have a fixed shape every instance shares, which is what a struct is for: a mistyped field name fails loudly instead of silently doing nothing.
- **Build artifacts and results**: the final sources, objects, and executable path a test resolves to, and where its results are written.
- **`header_isolation`**: the header copies this test compiles with (see `HEADER_COLLISIONS.md`), and nil when it has none. Stage 15 sets it as the test's own file compiles or is skipped, and clears it where that file compiles only without copies. It holds the copies' directory, each copy's original, and the reason for each copy. Later objects use it to keep the copies out of their dependencies, and stage 15 reads it once more at its end to know what to clean up.
- **`executable_rebuilt`**: set by stage 16 and read by stage 17. It is carried rather than re-derived because by the time stage 17 asks, the dependency tracker has already been told the executable is fresh, and asking it again would always answer "no."

`PipelineState` carries the run's list of tests, the Hash of every `Testable`, the run's context and options, a `Mutex` guarding concurrent writes, and four accumulator lists: `partials_headers`, `partials_sources`, `mocks_list`, and `objects_list`. These exist so later stages can hand every Partial file, mock, or object across every test to the parallelism machinery as one flat batch instead of one nested loop per test. Each item in them (`PartialWork`, `MockWork`, `ObjectWork`) is a small struct, for the same reason `RunnerInfo` and `MockDetails` are.

## A test's two `#include` lists

Which mocks, sources, and runner includes a test gets depends on its `#include`s, and the pipeline knows them in two forms. Which one drives a test's build depends on the project's preprocessing.

- **The text-scan list**, from stage 2, reads every `#include` line as written. It strips comments but evaluates no `#if`, so it can't tell that a branch is off, and it can't see an `#include` that a macro names.
- **The reconciled list**, from the end of stage 4, is what the real preprocessor found, following the test file's `#include`s into the headers they name, so a macro a header defines decides an `#if` as it will at compile time. Stage 4 replaces the stored text-scan list with it.

The text-scan list drives the build when test preprocessing is off, with `:use_test_preprocessor` set to `:none` or `:mocks`. Otherwise, from stage 5 on, every stage reads the reconciled list. That includes whole-run fallback mode, when the preprocessor lacks `-fdirectives-only` or `:test_build` ↳ `:preprocess_force_fallback` is set. Stage 4 reconciles there too, but against a plain expansion, and only as a best effort (see [Stage 4's three passes](#stage-4s-three-passes)).

Stages 2 and 3 run before stage 4, so anything they derive from the `#include`s comes from the text-scan list. Anything a later stage relies on must hold for the reconciled list too, and mock search paths are the case that needs care.

## The stages, in order

**Context collection (stages 1-4)** finds out what a test needs, without generating or compiling anything.

- **Stage 1** names each test, creates its build directories, and creates its `Testable`. It first stops a build that includes a test whose name another test maps onto, which only two paths differing in extension alone, or a path outside the project mapping onto a real `_up_` or `_abs_` directory, can cause.
- **Stage 2** scans the test file as text: its `#include`s, its include path build directives (cached between runs), and its Partials configuration. With test preprocessing off, it also scans `TEST_SOURCE_FILE()` directives and test case names, since nothing later will, and checks this test's `TEST_SOURCE_FILE()` entries. It checks that the test uses mocks or Partials only where the project enables them. From the text-scan list it then derives search paths for headers no search path lists. A test that names one header's mock two ways, as `mock_task.h` and `drivers/mock_task.h` both do for `src/drivers/task.h` under `src/**`, keeps one of them, the `#include` with the most path (`MockLocator#one_per_header`). Two mocks of one header can't both link, and a pathless `#include` reaches the mock the other names. Stage 2 then collects the test's first mock search paths.
- **Stage 3** resolves the flags, defines, and search paths every later tool call for this test uses.
- **Stage 4** runs only with test preprocessing on. It extracts the test file's `#include`s through the real preprocessor in three passes, described below, ends by replacing the text-scan list with the reconciled one, and narrows the mock search paths to the mocks that remain.

**Planning (stage 5)** is where `TestBuildPlanner` decides what this test needs generated: which of its includes are mocks and where each one's real header resolves, what its Partials configuration looks like, and where its runner will live. It checks that every header the test includes exists, and it fires the `pre_test` plugin hook. Nothing is generated yet.

**Partials (stages 6-8)** run only when the project uses Partials and this run has any. A transform first flattens every test's Partials configuration into two lists, one of Partial header files and one of Partial source files. Stages 6 and 7 hand each list to `PartialFilesPreprocessinator`, which preprocesses every Partial file across every test as one parallel batch. Stage 8 then generates each Partial's implementation and interface from that output. It writes each `#include` a Partial carries as the test's search paths reach the header, as the runner does. A generated header can hold two forms, and stage 15 tries the second where the first doesn't compile (see `partials/README.md`). A Partial whose implementation and interface are already fresh is passed over without extraction.

Each Partial file is one job of three preprocessor runs, each feeding a later step:

1. A directives-only run keeps the file's macros and records every file it entered. Fallback has no such run.
2. A bare-includes run, reconciled against the first run's output, yields the file's `#include`s. Assembly then writes the copy stage 8 extracts from.
3. A full `-E` expansion shows what a macro hides, such as the `static` that `#define PRIVATE static` supplies. Its own lines are what stage 8 reconciles the extracted code with (see `partials/README.md`).

A job is skipped when nothing it read has changed. The project headers named in the raw expansion's line markers are among its dependencies, so editing the header that defines `PRIVATE` reruns it. A job whose full expansion fails leaves no expansion behind and stays stale, so the next run tries again. A file whose directives-only run fails is preprocessed its fallback way, and its record says so for stage 8.

**Mocks (stages 9-10)** run only when the project uses mocks and this run has any. A transform flattens every test's planned mocks into one list, as the Partials transform does. Stage 9, with mock preprocessing on (`:mocks` or `:all`), preprocesses each header to be mocked. It searches the test's Partial directories, then its header paths, so a mocked header reaches a header stage 8 generated. The mock root and the mock directories are left out, since they hold CMock's copies of headers, which stage 10 brings up to date only after this stage. The project headers named in its full expansion's line markers are among its dependencies, so editing a header the mocked header includes reruns it. Under `:cmock` ↳ `:treat_inlines: :include`, CMock copies that preprocessed header beside the mock, so its `#include`s are written as the test's search paths reach each header too. A Partial mock is left out, since CMock reads its generated interface header itself. Stage 10 generates each mock's source and header with CMock, into a directory that mirrors its real header's location below the test's mock root. Each mock's record holds CMock's configuration, less its verbosity, which changes only what CMock prints, and the class that writes the mock, which a plugin such as FFF replaces. A mock generated again first loses any copy of its header an earlier `:include` generation left beside it. An FFF fake writes the same copy under `:include`. A test's mock root stays on its search paths even with no mocks left in it, so a copy that outlives its mock would shadow its header in the test's own compile. A copy is a header with its mock beside it, since no build removes a mock. Before stage 9, a transform removes each copy no current mock writes, so the test's compile reads each real header. With test preprocessing, another transform before stage 4 first sets every copy aside under a name no search finds, since stage 4 preprocesses the test through its mock root before any mock is planned and must read each real header. It sets each copy's mock aside too, since the mock may include its header by a text only the copy reaches, and stage 4 places a stand-in in its place, as on a first build. The transform before stage 9 then puts back every mock and the copies current mocks write. A mock under `:include` whose copy is gone is generated again. The `:mocking` stop point ends the run here.

Two same-named headers mocked by directory stay distinct through `:cmock` ↳ `:mock_name_include_folder`, on by default. CMock names a mock's include guard and lifecycle functions by the folder its `#include` names, and the runner names its calls by the same `#include`, so the two always agree. `MockLocator#placement` decides where each mock goes, and generation, the planner's mock sources, the stand-ins, and the mock search paths all use it. When the folder ends the header's mirrored subdirectory, the mock stays in the mirrored directory. An `#include` spelling more path than the mirror holds puts its mock at the written path below the test's mock root instead, and one climbing with `..` stays below the mock root with an `_up_` directory for each `..`. The directory the `#include` as written reaches the mock from joins the mock search paths.

**Test file preprocessing and runners (stages 11-13)** work on the test file itself. Stages 11 and 12 run only with test preprocessing on. Stage 11 preprocesses the test file, extracts its `TEST_SOURCE_FILE()` directives from the result, and checks them. Each test checks only its own entries, once, under its own name. Stage 12 parses test case names from that output. Stage 13 always runs and generates the Unity test runner, from the preprocessed test file when there is one and the original otherwise. The runner includes each of the test's headers by the text the test's search paths find it through, its filename whenever that does. The `:test_runner` stop point ends the run here.

Each of these stages is skipped when nothing its output is built from has changed, which takes in more than the test file. Stage 11's full expansion reads every header the test reaches, so the headers named in its line markers are among stage 11's dependencies, as the project's own are for stage 4's second pass. The expansion may read a header's text from a generated file instead: CMock's copy of a mocked header under `:treat_inlines: :include`, an FFF fake's copy, or a Partial. The line markers then name only that file, so stage 11 depends on generated files too. An edit that leaves their text unchanged, as one to a function's body leaves a Partial's header, doesn't rerun it. Editing the macro in a header that enables a test case therefore reruns stage 11. When stage 11 is skipped, its `TEST_SOURCE_FILE()` directives are recalled from a cache. Stages 12 and 13 check one runner target. It depends on the test file, the file test case names are parsed from, the runner and Unity configuration, and the test's mock and include lists. With test preprocessing, those lists come from stage 4's reconciliation, so a header that changes which mocks a test has regenerates its runner although the test file is unchanged.

**Artifacts, build, and execution (stages 14-17)** close out the run. Stage 14 resolves each test's final sources, objects, executable path, and results paths. A transform flattens every test's objects into one list so stage 15 can compile them all as a parallel batch. That batch runs in two sequential passes: each test's own file first, fully complete before any other object in that test starts. A test's own compile is where header copies (see `HEADER_COLLISIONS.md`) may go first on the test's search paths, and every other object must see them there. [Compiling an object](#compiling-an-object) describes one compile. Stage 16 links each test's executable, and stage 17 runs each test fixture and collects its results.

A module a Partial has taken over, its original, never links into a test executable, since the Partial's generated source is what links for that module. A build compiles the original only when it asks, through the `:partial_originals` option, so a plain test build compiles the Partial and nothing more. Stage 14 picks out the originals by their sources with one predicate, `TestPipelineHelpers#partials_source_object?`, and forms their objects as it forms every object. Each original is the source stage 5 resolved the module to, since a lookup by filename alone could find another module's. Where another file compiles into the same object, as `copy.s` does beside `copy.c`, that file stands for the source, so a `TEST_SOURCE_FILE()` entry that leaves it out finds it. Only a module that resolved to no source is looked up by filename. Stage 14 leaves the originals out of the compile list unless the build asks for them, and stage 16 leaves exactly those objects out of the link. The compile hook asks the same predicate of each source. No stage asks it of an object, since a shortened source root keeps an object's path from mirroring its source's. The original stays in the testable's sources either way, since the coverage reports and the untested-source scans read them. The `gcov` plugin asks for originals because ReportGenerator reads each original's `.gcno` for coverage of headers the Partial doesn't carry, and gcovr merges that data too. It compiles an original with `-w`, since the object never links and the Partial's own compile still reports any real warning in the code it carries. A function the Partial leaves out compiles only in the original, so its warnings show in no build. The Bullseye plugin asks for originals as well, since covc registers every function it compiles, so a function a Partial leaves out reports at 0% instead of vanishing. Stage 7 registers the original and the headers it reads as inputs of the Partial's preprocessing, so no build needs the compile for dependency tracking.

## Stage 4's three passes

Stage 4 gets a test file's `#include`s from the real preprocessor, and its three passes build on each other. Each of the first two runs a real preprocessor process and is skipped when the dependency tracker reports nothing relevant changed.

1. **Bare includes** (`TestBareIncludesExtractinator`). GCC runs with `-M -MG` on an isolated copy of the test file, listing the `#include`s it reaches with the test's defines applied. `-MG` lets it list a mock that doesn't exist yet. The list is cached between runs.

   A run that writes no make rule failed as a tool, since errors in the file's own code still leave a rule. Its result is `nil`, logged at obnoxious verbosity with the tool's output. Stage 4 doesn't cache it, so the next run tries again, and an empty list stands in meanwhile.

   The isolated copy can't open any other header, so an `#include` guarded by a macro another header defines evaluates false there and drops out. The test file's literal `#include` lines are therefore added to GCC's list as candidates, as they are for a mockable header (`Preprocessinator#supplement_with_text_includes`). A candidate survives only if the second pass confirms it.

   Stand-ins are placed for every candidate mock and Partial (see [Stand-in headers](#stand-in-headers)), each by its `#include` anchored to the test file's directory, as the text scan anchors it. A climbing `../x/mock_foo.h` is placed as `x/mock_foo.h`, where stages 5 and 10 place its mock. A mock on GCC's list must have a real header. A mock only the text scan found may sit in a branch that is off and name a header that doesn't exist, so it gets no stand-in then. The test's mock search paths are then set from the candidates' mocks. Both lists then keep one mock per real header, as stage 2's does, so reconciliation keeps one mock. Every spelling keeps its stand-in, since the test file still includes each. The cache keeps GCC's list as it came.
2. **Preprocessed includes** (`TestIncludesPreprocessinator`). The preprocessor runs over the test file with `-fdirectives-only`, using the test's full search paths. This pass follows `#include`s, through the stand-ins into the headers they name, so it sees what the compile will see. Its output records which `#include`s came from the test file itself. Because the output depends on every file the pass read, the project files its line markers show it entered are registered as its dependencies, as a compile registers its `.d` file, so editing a header the test reaches reruns it. Files Ceedling generates, such as stand-ins and mocks, are left out. They lie below the build root or the test's own mock root.
3. **Reconciliation** (`TestIncludesReconcilinator`). The user and system `#include`s from pass 2 are checked against the candidates plus any `#include` a macro names, as resolved by pass 2's output (`Preprocessinator#supplement_with_computed_includes`). The result replaces the stored text-scan list, and the mock search paths narrow to the mocks that remain.

   Each bare entry pairs with one candidate, the most constrained entry first, so a pathless `config.h` never takes the header `app/config.h` names (see `preprocess/README.md`). A mock keeps the text of its `#include`, since CMock and the runner name the mock by it. The text comes from the first bare entry that names the mock, anchored to the test file's directory as the text scan anchors it. Pass 1's entry comes first. It holds the `#include` as the test wrote it, less a leading `./`, or the text a macro the isolated copy sees expands to. Pass 2 found the mock at its place below its mirror root, which can carry folders the `#include` never wrote. A mock that only a computed `#include`'s line-marker path names keeps that place, since no text names it.

   Where two headers share a filename, an `#include` pairs with the header its own line entered. Pass 2's line markers name it. Where the preprocessor skipped a header it had already read, the test's `HeaderSearch` names it (see [The header each `#include` entered](../preprocess/README.md#the-header-each-include-entered)). `TestIncludePairinator` leaves two kinds of header out, and their `#include`s pair by text:

   - **A header none of the test's search paths reaches.** A `-I` in `:flags` can lead the preprocessor to one, and stage 5's check of the test's headers would stop the build over it.
   - **A stand-in header.** It has no source of its own, and another header the test read, which the `#include`'s text matches too, leads to a different source. A `test/config.h` can stand in for `src/config.h`. The test still links `src/config.c`, which only the text leads to. Where the text matches one other header, and every source of the filename lies beside another header of that name, none is likely the stand-in's. Pairing by text is then settled, and reconciliation doesn't call it ambiguous. Otherwise the choice is a guess, and reconciliation logs its notice.

   Where every header the text matches leads to the same source, or to none, the choice changes nothing the test links. The `#include` then pairs with the header its line entered.

   A header's own source is the one beside it, as `src/net/config.c` is for `src/net/config.h`. The lookup of a header's source can go by filename alone, and so find another module's. Folders of the same names prove nothing either. `port/net/config.h` can hold macros alone while `lib/net/config.c` goes with `lib/net/inc/config.h`. So with headers and sources in separate trees, such an `#include` pairs by text, and the notice shows how to write more of its path. Where that doesn't lead to the source either, `TEST_SOURCE_FILE()` names it, and the notice says so.

   If pass 2 failed for one file, that file's text-scan includes take its place, checked against GCC's list alone. The candidates hold those same text-scan includes, so checking against them would keep every one, including mocks in branches that are off. GCC's list still evaluated those branches. If GCC's list is empty too, nothing is left to check the text scan against. Stage 2's list then stands as it is, the Partial headers its configuration added included. That is a best effort, and mocks in branches that are off stay with it.

   Reconciliation never replaces a non-empty text-scan list with an empty one. An empty result while the test file's text names `#include`s means preprocessing found none it should have. Ingesting it would replace the test's header and source `#include`s at once. Stage 2's list stands instead, and a warning at default verbosity names the file. Configuration validation rejects the usual cause in advance: `-P` and `--no-line-commands`, which drop the line markers pass 2 is read through (see `preprocess/README.md`).

Whole-run fallback mode reconciles as a best effort, with no guarantee that the result matches what the compile will see. Without `-fdirectives-only`, pass 2 runs the full preprocessor tool instead, a plain `-E` expansion (`Preprocessinator#generate_fallback_expansion_output`). A plain expansion keeps no macros, but its line markers still name every file it entered. Pass 3 reads those markers as it reads directives-only output, for computed `#include`s and for the header each `#include` entered too. The expansion is cached and tracked as directives-only output is.

A few details keep the two modes apart. The `MODES` table in `TestIncludesPreprocessinator` holds what differs: tool, output path, generator, and testable key. The expansion lives under the test's `fallback_expansion/` directory, apart from stage 11's own full expansion. It keeps the test file's name, since the line-marker reader finds where the test file's own lines begin by that name. Its path is recorded in `testable.preprocess[:fallback_expansion]`, while `[:directives_only]` stays nil, so stage 11 still preprocesses the test file its fallback way. A test file whose expansion fails takes the per-file path above.

One shape still escapes: an `#include` of a mock that a macro from another header names. Neither pass 1 nor the text scan can find its file name, so no stand-in exists for it, and pass 2 fails on it.

### Stand-in headers

A stand-in is a file placed where a test's mock or Partial header will later be generated. The preprocessor needs something to find at each mocked or Partialized `#include` before stage 8 or stage 10 has produced the real file. A stand-in sits exactly where the real file will: a mock's mirrors its real header's directory below the test's mock root, a Partial mock's follows its own `#include`'s path below that root, and a Partial's follows the directory its generated `#include` names.

A mock's stand-in includes the mock's real header, the line CMock opens the generated mock with (`:orig_header_include_fmt` around the text the mock includes the header by). A macro the header defines is then visible to pass 2 through the stand-in, as it will be through the real mock. A Partial's stand-in is blank. Every stand-in starts with a marker line that tells it apart from a real mock.

Pass 1 places stand-ins whether its list was just extracted or recalled from cache, since a cached list says nothing about whether its stand-ins survived. A real mock or Partial already at a stand-in's path is left alone, as is a stand-in that is already current. Mock generation tracks the file at a mock's path as an input, so rewriting one would invalidate the mock for no reason. A stand-in that is out of date, such as a blank one an earlier version wrote, is rewritten.

### Mock search paths

A mock is generated into a directory mirroring its real header's location, and the compiler finds it only if that directory is on the search path. C's `#include` resolution has no recursive search path. So each test's search paths carry each mock's directory, and the directory its `#include` reaches it from when that differs, after the flat mock root. `mock_search_paths` records which entries those are.

Where the paths come from follows which `#include` list drives the build:

- **Stage 2** collects them from the text-scan list. With test preprocessing off, that list is the build's own, and a mock whose header doesn't exist stops the build. With test preprocessing on, a scanned mock may sit in a branch the preprocessor discards, so one without a header is skipped.
- **Stage 4's first pass** replaces them with the directories of the candidates' mocks. Reconciliation draws only on the candidates, so these cover every mock the build will use, including one only the preprocessor sees, such as one a macro names. The paths must be settled here, not later, because pass 2 already needs them to find the stand-ins.
- **Stage 4's third pass** narrows them to the reconciled list's mocks, dropping directories for candidates the preprocessor discarded.

Every stage that resolves a mock's header does so through `MockLocator`, so stages 2, 4, and 5 resolve each mock identically (see [Finding a test's headers](#finding-a-tests-headers)).

## Finding a test's headers

A test's real headers are found as its compiler finds them. `MockLocator#header_search` builds a `HeaderSearch` (`lib/ceedling/includes/header_search.rb`) over the test's header paths, `TestSearchPaths#header_paths`. Those are the test's search paths without the directories its mocks and Partials are generated in, which hold no real headers. CMock's copy of a header under `:treat_inlines: :include` sits in a mock directory, so it is never taken for the real one.

`HeaderSearch#header_candidates` gives the headers a query names, the compiler's choice first. It tries three ways in turn and stops at the first that finds anything:

1. **Join.** Each search path in order, joined with the query's path. A bare name joins to a search path's own listing, so it finds exactly what a flat listing of every search path holds. A query that climbs with `..`, is absolute, or holds a glob character is never joined.
2. **Trailing match.** A header directly in a search path whose trailing path is the query. A mock that only a computed `#include`'s line-marker path names takes its place below its mirror root as its `#include` at stage 4, and that place need not join to a search path.
3. **The query itself.** A header the query names that lies below a search path. A plain `#include` after stage 4 carries the path GCC found it by, such as `src/drivers/foo.h` for `"drivers/foo.h"` with `-Isrc`.

A mock reconciled from a preprocessed test file keeps the text of its `#include`, so stage 4's third pass and stage 5 find its header as without test preprocessing, the join first. `HeaderSearch#joins?` checks a join alone, as the compiler's `-I` does.

An `#include`'s **spelling** is the text it names its header by, between its quotes or angle brackets. One header can have several spellings. With `src` and `src/drivers` both search paths, `foo.h` and `drivers/foo.h` both name `src/drivers/foo.h`. A spelling **reaches** a header when the compiler, joining it with each search path in order, finds that header first. A file Ceedling generates lives in the build directory, away from the file it comes from, so it reaches a header only through the search paths. It includes each header by a spelling that reaches it or, where no spelling reaches it, by its absolute path. A **respelling** replaces a text that reaches another header, or none. A path's spelling, in `lib/ceedling/filesystem/PATH_HANDLING.md`, is a separate idea: the form one path to a place is written in.

`HeaderSearch#spelling` gives a spelling that reaches a header. Stage 13 writes it into the runner, and stages 8 and 9 into the files they generate (`Include#spelled_by`). Each spells the header the compiler found. A preprocessed file's `#include` holds that header's path, which names the header itself (`HeaderSearch#at`), since a later search path joined with it could name another. A text scan's holds the `#include` as written, which names a header beside its file first. An `#include` keeps its text wherever that already reaches the header. An `#include` of a header no search path reaches by any spelling is written by that header's absolute path, which reaches it from the build directory too. That holds for a preprocessed file's `#include` and for a text scan's of the header beside its file. A header in the build root, such as a generated Partial's, keeps its text instead, since the compiler's own search paths reach it. Build files are temporary, so the absolute path costs nothing. A text scan's `#include` with no header beside its file is spelled by the header the search paths find, which the compiler finds from the build directory. One whose header isn't found keeps its text. `HeaderSearch#hint_files` lists every header a search looked at, so a header missing only by letter case is named.

Each search lists a directory once and indexes its headers by filename. Behind it, `IncludePathinator#header_listing` keeps a directory outside the build root listed for the whole test build: the build never writes there, and every stage asks for the same directories for every test. A directory under the build root, such as a vendor path, is listed afresh for each search, since a plugin or the build itself can write headers there as it runs. Stage 5 builds one search per test and shares it across the test's mocks, its `#include` validation and its Partials' headers. `TestInvoker` forgets the listings at the start of each test build, after the `pre_test_build` hook.

A header whose own directory no search path lists, as is usual for one that only `:files` ↳ `:include` supplies, is out of the compiler's reach. Stage 2's `TestDerivedSearchPaths` walks the text-scan list for an `#include` whose text joins to nothing, and finds its header among the search paths' or the collection's headers. When no search path lists that header's own directory, the test gets the directory its `#include` implies: the header's path with the compiled `#include` text taken off its end (`PathMatcher.strip_tail`). For a mock that text is the one the mock writes, its folder and header name, or the name alone without `:mock_name_include_folder`. Each directory is logged as a NOTICE once a build, naming the first test that needed it, and stored in `derived_search_paths`. `TestSearchPaths#compose` puts them after every configured path, so they never shadow a configured header, and stage 4's stand-ins, stage 9's mock preprocessing, and every compile reach the header through them.

CMock includes a mock's real header by the folder the test named the mock by and the header's filename, as `drivers/foo.h` for `drivers/mock_foo.h`. A search path listing only the header's own directory, as `src/drivers/**` does, joins no such folder. Stage 5 then records a respelling, the spelling the search paths reach the header by (`MockLocator#header_respelling`), here `foo.h`, in the mock's `MockDetails#header_include`. Stage 10 records it so a change regenerates the mock. An FFF fake includes the header by it. CMock writes it into `:orig_header_include_fmt` only where the format's text is the whole operand, between quotes or angle brackets (`MockLocator#respellable_format?`). Under `:cmock` ↳ `:treat_inlines: :include` CMock keeps its own text, which reaches the copy of the header it writes beside the mock. CMock's text, and a fake's, stays wherever it reaches a header, even a same-named one the mock wasn't located by, since the compiler includes that one. It stays for a folder that climbs with `..` too. A stand-in includes the header by the respelling wherever the format takes one (`MockLocator#header_include`), even under `:include`, since CMock's copy doesn't exist when stage 4 writes the stand-in. Stage 2 derives no search path for that folder. One could hold a project header named like a system one, such as `string.h`, which `-I` puts ahead of the system's.

Some `#include`s get no derived directory. One that climbs with `..`, including one the scan rewrote against the test file's directory (`Include#directory_relative?`), resolves without a search path, and so does an absolute one. A header below the build root is Ceedling's own. A bare name for a header outside the working directory would give the header's own directory, which can hold forwarding headers such as glibc's `sys/`. Stage 2 records a refusal for it in `search_path_refusals` instead, under each name the header's failed lookup can report: a mock's query, or a plain `#include`'s query with each configured header extension, since `FileFinder#find_header_file` reports the last it tries. Every stage looks a test's mocks up first, so a mock's refusal explains a name it shares with a plain `#include`. The test's `HeaderSearch` carries the refusals, so the header's failed lookup raises an error that explains the refusal and suggests an `#include` that references the parent folder (`HeaderSearch#refusal`). An `#include` that test preprocessing removes is never looked up, so its refusal never shows.

## Finding the file `TEST_SOURCE_FILE()` names

A `TEST_SOURCE_FILE()` entry is a path below a `:paths` ↳ `:source` directory. `TestSourceFileLocator` finds its file for `TestSourceFileDirectiveResolver`, which checks a test's entries in stage 2 or 11 and resolves them in stage 14. Three classes serve the locator:

- **`TestSourceFileAnswers`** decides which file an entry comes to, and why. It logs nothing, so advice can be checked by asking it what an entry would come to.
- **`TestSourceFileNotices`** writes the message for each reason.
- **`TestSourceFileAdvice`** writes the fix in a message, and leaves out one that wouldn't give the file it promises.

`FileFinder`'s lookup by name is looser than the entry's own path. It drops a header root from the front of the entry, so it can find a file the entry never named. Projects rely on some of what it finds. An entry therefore comes to the first of these files:

1. The file the lookup by name finds, if its path ends with the whole entry.
2. The same file, if it is a support file, the entry adds a file, and rule 3, 4 or 5 finds another. Every test links every support file, so a second file with the same functions would not link.
3. The source at the entry's place below a source directory, in their order. The directories are those of `:paths` ↳ `:source`, then that of each source only `:files` ↳ `:source` adds.
4. The source at the entry's place from the project root.
5. Any file a test build compiles whose path ends with the entry.
6. The file the lookup by name finds.

An entry that climbs with `..`, or an absolute one, names one exact place. The file a test build compiles there is the answer. The lookup by name answers where there is none.

An object's name carries no source extension, so a file named like the entry's but for its extension can compile in its place. Where rule 3, 4 or 5 or an exact place names such a file, the one that would compile is the answer. Rule 2 comes first, since the support file and that one would not link together either.

An entry that names one source, below a source directory, logs nothing, and neither does an exact place whose file compiles. Any other answer has a notice, which gives its reason:

| Notice | Reason |
|---|---|
| `:tie` | Another source also lies at the entry's place, below a source directory or the project root |
| `:project_root` | Only the project root leads to the file |
| `:path_end` | The file is no source at the entry's place, and its path ends with the entry |
| `:support` | Rule 2 kept a support file |
| `:neighbor` | A file with another extension compiles in place of the one named |
| `:name_alone` | Only the lookup by name found a file |

The locator logs a notice through `log_once`. Its cause is the reason, the entry and the files. All `:project_root` notices share one cause, since a project tends to write every path that way.

A second notice can follow. The lookup by name takes an assembly file ahead of any other, so where an entry names `src/crc.c`, it can find `lib/crc.s`. The two can define the same function, and a test links with either. The locator names both, since only the test's results would tell them apart. An excluding entry compiles nothing, and gets no such notice.

A `-:` entry has a second file to remove, the one the lookup by name finds. `TestSourceFileDirectiveResolver#remove_subtracted` removes the first of the two that the test links. Where another entry adds the named file, the `-:` entry was written for a different one, so only the second counts. It compares text, so the locator gives each file as `collection_existing_test_build_input` spells it. An entry that comes to no file stops the build.

## Compiling an object

Every C compile in stage 15 goes through `CompilationRetryinator`, which can try a file more than one way. Its caller gives a list of attempts. It runs them in order and stops at the first that compiles. An attempt is a name, the compile arguments it changes, and the verbosity of its progress line.

An object's last compile is removed before a new one, with its `.d` file. A compile that fails writes a `.d` file that names only the headers it got to. An old object kept beside that file could look up to date to the next build, whatever had changed in a header the file lacks. A plugin's `pre_compile_execute` hook doesn't find the old object either.

`TestBuildExecutor` chooses the attempts. It also owns the `.d` file, the copies on disk, and the hand-off to the build step doctor. `HEADER_COLLISIONS.md` explains the header copies and a source's isolated copy:

| File | Attempts |
|---|---|
| The test's own file | As it stands. If its `.d` file shows headers to copy, then with every copy, with the near copies alone, with those found by their filenames alone, and with none |
| A source beside a mocked header it includes, under `:treat_inlines: :include` | An isolated copy, then the same without the test's header copies |
| Any other C source | As it stands, then without the test's header copies |

An attempt that would repeat an earlier one is left out. A test with no header copies has none to leave out, and a test file that failed as it stands isn't tried again that way.

In a test with Partials, each of those attempts is followed by a second with the second form of the generated headers (`Partials::TwoForms.attempts`). A test file with headers to copy differs in two ways. If its first compile fails, it goes straight to the header copies, in both forms, and tries the second form without copies last. If it compiled only with the second form, the compiles that follow use that form alone.

- **Every C file of the test gets both,** since any of them may include a generated header through others. Each object settles its form for itself.
- **Each object starts with the first form, and no file records which one compiled.** An object's form follows from the files alone, never from an earlier build. A file that needs the second form therefore compiles twice each time it's out of date, and not at all when nothing changed.
- **The first form's failure stands when both fail,** so a plain mistake in a test costs one more compile and shows its own message.
- **The second form writes a `.d` file of its own.** What it names is added to the object's once that form compiles, and dropped if it fails. A first form with header copies also writes its own, which is added with the second's. The object's `.d` file then names what both forms read, since a change to a header that failed the first form may let it compile. What the attempts with header copies read is added for the same reason.
- **The second form can reach further headers to copy.** Each compile of a test file in that form is followed by another look, and by another compile where the look finds more. A test file that has given up its copies gets no further look.
- **The second form's progress line is logged at OBNOXIOUS,** so it adds no line to the console at the default verbosity. A plugin's compile hooks see both attempts.

A test file that compiles as it stands can still hold a mocked header's real inline functions. When it has headers to copy, its object is removed and it is compiled again with the copies, as a list of its own. That list ends with the compile that worked, without the copies, so a test file that compiles as it stands still builds where every copy fails.

The list is read one attempt at a time, so a caller can work out the next attempt from what the last left on disk. The headers to copy come from the object's `.d` file, which holds what the forms tried so far read.

A failure can end the list early. The caller's `final:` says which do, and that failure stands. `TestBuildExecutor` ends it where a test has header copies and the compiler was stopped, as by a signal or a full disk (`InterruptedTool`). The copies weren't judged then, so a compile without them would give them up for no reason.

When no attempt compiles, one failure stands. It is the first, unless the caller's `report:` names another attempt that ran. A test file names its last attempt with copies, whose failure is the one left to fix. `TestBuildExecutor` gives the failure that stands to the doctor and raises it. A failure that a later attempt repairs is never raised. It reaches the doctor only where the file failed with header copies and compiled without all or some of them (see [Guidance from failed build steps](#guidance-from-failed-build-steps)).

Only a failure that stands sets the exit status Ceedling ends with, which every thread shares. `CompilationRetryinator` runs each attempt with `record_failure: false`, so `Generator#generate_object_file_c` raises a failure and leaves the status alone. The message, the log and the plugins' `post_compile_execute` hook still get the compiler's own exit code. A repaired compile therefore leaves a passing build passing, and can't hide another thread's failure.

## Stop points

A run can stop early by including one of four mutually exclusive Symbols in `PipelineState#options`. Each names a different place to stop, so supplying more than one is rejected.

| Option | Effect | Used by |
|---|---|---|
| `:mocking` | Stops after stage 10 | `gen:mocks` tasks |
| `:test_runner` | Stops after stage 13 | `gen:test_runner` tasks |
| `:sources_only` | Skips stages 15-17, running only enough to fill in each test's sources | callers wanting dependency information, such as the gcov plugin |
| `:build_only` | Skips stage 17, so tests compile and link but never run | `test:build_only` |

A fifth option, `:refresh_dependencies`, is not a stop point, and no stage reads it. `TestInvoker` reads it to decide whether the dependency cache should prune entries for targets this run never touched.

There is no "stop the pipeline" signal. Every stage is still visited, and each carries a condition that checks `PipelineState#options` and skips the stage when there is nothing to do. A `:mocking` run doesn't end the loop after stage 10; stages 11 through 17 are visited and each declines to run. Feature toggles work the same way: with Partials disabled, stages 6-8 skip by the same mechanism.

The three Partials stages and the two mock stages carry a second check. A project can enable Partials or mocking while a particular run has none of that work, such as a `test:pattern` run over files that use neither. The stage then declines to run as if the feature were off, but logs one line at OBNOXIOUS verbosity saying there was nothing to do, so a narrow run isn't left with headings that have nothing under them. Stage 9 also declines when every mock in the run is a Partial's.

## Guidance from failed build steps

A failed compilation, assembly or link in stages 15 and 16 gets an explanation, where Ceedling can offer one, before its error is raised. `TestBuildExecutor` hands the tool's output and the inputs it ran with to `BuildStepDoctor` (see `diagnostics/DOCTOR.md`). Specialists recognize failures whose cause lies in Ceedling's conventions: a header colliding with its own substitute, headers colliding in a shared directory, an assembly source that finds no header, a missing symbol, or a symbol defined twice. Each one that applies logs a notice, so one failure can draw several. The tool's error is still raised.

A compile that worked only without header copies gets an explanation too, as a warning, since its test may call real inline functions in place of their mocks. `TestBuildExecutor` hands the doctor the failure with copies that `CompilationRetryinator` kept. The build goes on. A compile that worked with them draws a warning of its own where a mock's copy of a header kept a default that a setting should have replaced.

A compilation is diagnosed with the object's own `.d` file, whose paths are the real headers, even when an attempt with header copies produced the failure. Preprocessing is connected only where a failure stops the build: the full expansions of a test file and of a header to be mocked. Ceedling's other preprocessor runs are expected to fail at times and fall back, so their failures yield little useful guidance.

Stage 15's compilation threads share one doctor without a lock. The doctor fixes its diagnoses when it is built and only reads them afterward.

## Parallelism

Most stages hand their per-test or per-item work to `Batchinator`, which runs the given block once per item on a pool of worker threads sized from the project's thread count. That is why so much pipeline code sits in a block passed to `@batchinator.exec`, guarded by `PipelineState#lock.synchronize` wherever it writes into the shared `testables` Hash, an accumulator list, or a `Testable` another thread may read. Ruby's collections aren't safe for concurrent writes without that guard. Each stage holds the lock only for the write itself, never for the real work, such as preprocessing or compiling, that produced it.

A test's header copies are written without that lock. Stage 15 changes `search_paths` and `header_isolation` only as it handles a test's own file, and every such file is finished before any other object starts (see `HEADER_COLLISIONS.md`). The order of the two passes makes these writes safe, so the passes can't be merged. `HeaderLookup` keeps what headers say of one another for every thread, behind a lock of its own, and `HeaderCopyPlan` has one thread write a test's copies while the others wait.
