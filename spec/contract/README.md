# Contract rows

Contract rows are system specs that ask one question. Each one runs Ceedling whole on a real project, as the specs in `spec/system/` do. [`spec/README.md`](../README.md#the-system-tier) compares the two kinds.

The contract tier shows which file Ceedling uses at each step of a build, and whether the compiler agrees. A project can hold many headers and sources with the same name. Ceedling and the compiler each pick one, by rules of their own. When the two picks differ, a test can mock, compile or link the wrong file and still pass.

A row holds one such project and records three things about it.

- **The compiler column** says which file the compiler enters for each `#include`.
- **The current column** says what Ceedling does with the same files today.
- **The target** says what Ceedling promises to do, where that differs from what it does today.

Each run builds the row again and compares the live answers with the recorded ones. A change to path handling then fails its rows, and shows as a diff of `recorded/` once the rows are recorded again.

[`lib/ceedling/CONTRACTS.md`](../../lib/ceedling/CONTRACTS.md) defines the contracts themselves. It states what Ceedling promises in each area and names the rows that hold each promise. This file explains how to run, write and record a row.

## Running the rows

`rake specs:contract` runs the tier, and `rake specs:all` includes it. It needs the compiler as `gcc`, as Ceedling's defaults do.

`rake specs:contract:parallel` runs the same rows in several processes at once, as CI does. It works only from a clone, since the gem leaves out `tools/`. Each process takes a share of the rows (`Contract::Shard`). One process starts per processor, and `CEEDLING_SPEC_PROCESSES` sets another number. Recording works the same either way.

RSpec's `-e` runs one row.

```shell
bundle exec rspec spec/contract -e ISO-001
```

The `rake spec:filter:*` tasks don't reach this tier.

These variables change a run.

| Variable | Effect |
|---|---|
| `CONTRACT_RECORD=1` | Records what the run observes. See § Recording |
| `CONTRACT_OUT` | The directory that receives observed reports, logs and timings. The default is `ceedling-contract` in the system temporary directory |
| `CONTRACT_CC` | The compiler the oracle runs. The default is `gcc` |
| `CEEDLING_SPEC_PROCESSES` | The number of processes in a parallel run |
| `CEEDLING_TEST_COVERAGE=system` | Measures coverage. See § Coverage |

## Layout

The tier lives in spec code only. It finds everything through this checkout, so it runs from an installed gem as it does from a clone.

| Path | Holds |
|---|---|
| `spec/contract/rows/<ID>.yml` | One row's inputs and its target, written by hand |
| `spec/contract/recorded/<ID>.yml` | The row's recorded current and compiler columns, written by the recorder |
| `spec/contract/contract_rows_spec.rb` | One example group per row file |
| `spec/contract/harness/*_spec.rb` | Specs of the harness itself, and the spec that compares `CONTRACTS.md` with the rows |
| `spec/support/contract/` | The harness: the loader, shard splitter, tree writer, runner, report, oracle, directive scanner, normalizer and recorder |
| `spec/support/contract/probe/contract_probe.rb` | The Ceedling plugin the runner enables to observe a build |
| `spec/support/contract/tools/respelling_compiler.rb` | A fake compiler for a row's `:tools` |

The fake compiler runs the real one and prints its messages with each path's directories in upper case. Some Windows compilers print paths in a letter case of their own, and this imitates them. The files it writes and its exit status are the real compiler's.

## Row IDs

A row's ID names a behavior area and a three-digit number, such as `ISO-001`. An ID is permanent. It is never renumbered or reused, and a retired row's ID stays retired. The title names the scenario the row builds.

| Area | Behavior |
|---|---|
| `RES` | Include resolution |
| `MOCK` | Mock naming and lookup |
| `PART` | Partials |
| `LINK` | The link set and header-to-source pairing |
| `GEN` | Generated-file identity and placement |
| `COL` | Collection: which files the configured paths and globs gather |
| `ISO` | Header isolation |
| `DELTA` | Delta builds |
| `COV` | Coverage plugins |
| `CLI` | The command line: task names, `--project` and the listing tasks |
| `ORC` | How a compiler spells paths in `.d` files and line markers |

[`CONTRACTS.md`](../../lib/ceedling/CONTRACTS.md) has a section for each area.

## The row format

A row file is YAML. The loader rejects any key it does not know, at every level it reads itself, so a misspelled field fails loudly. The settings under `project` are Ceedling's, and Ceedling checks those.

```yaml
id: ISO-001
title: Sibling isolation for a mocked inline header reached through -I .
platforms: [linux, macos, windows]  # the default
platform_note: ...                  # required when platforms is narrowed
modes: [tests]                      # :use_test_preprocessor values
plugins: []                         # plugins every leg enables
tree:                               # every file, by path
  src/drivers/foo.h: |
    ...
project:                            # merged over the base project file
  :paths:
    :include: [.]
steps:                              # optional; the default is one `build: test:all`
  - build: test:all
legs:                               # optional; the default is one unnamed leg
  gcov:
    plugins: [gcov]
divergences:                        # where Ceedling differs from the compiler, and why
  - at: resolved test/test_helper.c "src/drivers/mock_foo.h"
    kind: convention
    note: A mock include names the mocked header, which the compiler never sees
target: ~                           # the behavior Ceedling promises and does not yet have
```

A row that expects a failed build records the failure in its current column. A failure is an observation, not a spec failure.

### `tree`

`tree` holds every file the project needs. `#include` spellings appear inside sources, headers and test files alike.

A tree path can lie outside the project. One that starts `../` lands beside the project. One that starts `%{far}/` lands in a directory far outside it.

Three placeholders expand inside file text and the project configuration.

| Placeholder | Stands for |
|---|---|
| `%{far}` | The directory far outside the project |
| `%{app}` | The project's own directory, which lets a row spell a root absolutely |
| `%{tools}` | The absolute path of the harness's own tools directory, `spec/support/contract/tools`, so a row can run a program kept there |

A tree path doesn't expand `%{tools}`, since a row writes nothing into this checkout. The oracle expands all three in its own scratch workspace.

### `modes`

`modes` lists the `:use_test_preprocessor` values the row runs: `none`, `mocks`, `tests` and `all`. Partials force `all`, so a row whose `project` sets `:use_partials` lists only `all`.

### `project`

`project` is merged over a base project. Hashes merge key by key. A list replaces the base's list. A backslash in a configured path reads as a separator.

The base project sets these.

- The build root is `build`.
- Mocking is on, with the `mock_` prefix.
- Backtraces are off.
- The `:test` paths are `test/**` and the `:source` paths are `src/**`.
- `:which_ceedling` is this checkout.

### `steps`

`steps` run in order. A row's report holds one entry for each `build` step, so a row with several builds shows a delta build.

| Step | Does |
|---|---|
| `build` | Runs a task and reports it |
| `write` | Adds or replaces files |
| `delete` | Removes files or directories |
| `clobber` | Runs `ceedling clobber`. It takes no value, or `true` |

A `build` step runs in the project directory with no arguments unless it says otherwise. It may give two more settings.

- **`args`** is a list of Ceedling arguments that go before the task, such as `--project`. `%{app}`, `%{far}` and `%{tools}` expand in each.
- **`cwd`** is the directory the step runs from. It is written relative to the project, so `..` runs from the directory above it.

A `build` step may also ask its report for sections that other reports leave out. § What the runner reports describes each.

- **`listing: true`** records the task's own output lines, for a task that lists and builds nothing.
- **`messages: true`** records the build's WARNING and NOTICE lines.
- **`results: true`** records each test's results file and its counts.
- **`directories`** lists the directories whose every file the report lists.

A step that asks for none of these reports as every other step does, so a row's recording changes only where it asks. A `write`, `delete` or `clobber` step takes none of these keys.

#### The directories a step may list

A listed directory lies in the row's own workspace. That is the project, `..` or below it, or `%{far}` or below it. Above the workspace lie other processes' files. Each directory is written as a tree path is.

The loader refuses any other directory.

- A climb above the workspace fails.
- A path written from a root, a drive or `~` fails, before or after its `.` segments and climbs go.
- `%{far}` or `%{app}` fails anywhere but as the whole first segment.
- Two spellings of one directory fail, letter case included, since macOS and Windows ignore it.

The loader writes each directory without `.` segments, climbs or a trailing `/`. A target lists a step's directories in that spelling.

### `legs`

`legs` are separate ways to build the row. A leg can hold these keys, all optional.

- **`plugins`** adds plugins to the row's.
- **`project`** merges more configuration over the row's.
- **`steps`** replaces the row's steps.
- **`requires`** names tools the leg needs.
- **`cc`** names the compiler the oracle runs for the leg. It doesn't change the compiler Ceedling runs, so such a leg also sets Ceedling's tools in its `project`.
- **`note`** says what the leg is for.

A row with `legs` runs only the legs it names. A row that also wants its plain build names a leg for it with no settings, as `preprocessed: {}` does. A leg's name is written in lower-case letters, digits and underscores.

A leg whose tool or compiler is absent is skipped, and its recorded section stays as it was.

A coverage leg decides whether its plugin's summaries run. It turns them off with its own configuration, such as `:gcov` ↳ `:summaries: false`, or leaves them on to show that the summary step succeeds. With them on, `stages` holds each summary heading with no lines, since a summary's text varies with the tool's version and ends no line `...`.

### Variants

A variant is one mode of one leg, and each is built on its own. Its key is the mode alone for the unnamed leg, such as `tests`. For a named leg it is the mode and the leg, such as `none/gcov`. The recorded sections and the target use these keys.

### `divergences`

`divergences` declares each resolved entry where Ceedling's answer differs from the compiler's. Each has a `kind` and a plain `note`.

- **`convention`** is a deliberate rule layered on the compiler's.
- **`defect`** is a difference that Ceedling is to remove.

`at` holds the word `resolved`, then the entry's key as the report writes it.

## What the runner reports

The runner builds each variant in a fresh temporary workspace. It writes the tree and a `project.yml`. Then it runs `bin/ceedling` in a subprocess, with the probe plugin enabled and console decorations off.

The runner adds a compiler flag of its own. Every test compile runs with `-Werror=implicit-function-declaration` after the row's own compile flags. GCC 13 only warns where GCC 14 and Clang reject, and a row's outcome must not depend on the compiler's version. A release compile goes without the flag. So does a row whose `:flags` ↳ `:test` ↳ `:compile` is a mapping of matchers rather than a list, so such a row must not depend on that error.

The probe observes the build through plugin hooks.

- It records each compile, link, mock and runner, and whether each test ran or reused its cached results.
- It records each test's search paths and mock search paths at stage 5, through `TestInvoker#state`.
- It records each test's header copies as the build compiles, since isolation lasts only through stage 15.
- It records every test's whole pipeline record at `post_test_build`.

After each build step the runner turns the probe's record and the build's log into a report. Every report holds these sections.

| Section | Content |
|---|---|
| `outcome` | Whether the build passed, its first error, its progress lines and its test counts |
| `resolved` | The file Ceedling believes each test-file `#include` reaches |
| `search_paths` | The directories each test, object and executable searches |
| `placements` | The files the build generated and where each lies |
| `link_set` | Each linked executable's objects, mapped back to their sources |
| `entered` | The files the compiler and the preprocessor read |

A report holds these sections only when its step asks.

| Section | Content |
|---|---|
| `listing` | The lines the task printed |
| `messages` | The build's WARNING and NOTICE lines |
| `results` | Each test's results file and counts |
| `directories` | Every file below each named directory |

### `outcome`

`outcome` says how the build ended.

- **`status`** is `pass` or `fail`, by exit status.
- **`error`** is the first error line, and **`stage`** is the stage it fell under. A tool's or a test's own error line is preferred to the exception Ceedling raises around it.
- **`stages`** holds each stage heading's progress lines, which end `...`. Tool output and guidance text are left out, since their wording varies by compiler and release.
- **`tests`** counts the tests that ran, passed, failed and were ignored, summed from each executable's Unity summary.

`tests` is null when no executable ran. A release build, a build that stopped first and one that reused cached results all read so.

Every row keeps Unity's output on for these counts, even with a console report plugin enabled. Such a plugin's own report and a row's own `:display_raw_test_results` setting are therefore not observed. A debug log repeats each summary, so a row keeps Ceedling's default verbosity.

### `resolved`

`resolved` holds Ceedling's answer for each test-file `#include` it holds a belief about.

- A mock's entry gives the mocked header.
- A Partial's entries give its module's header and source.
- A plain header's entries give the header, and the linked sources that share its stem.

An entry is keyed by its includer and directive, as `test/test_a.c "a.h"`, `test/test_a.c <a.h>` or `test/test_a.c TEST_PARTIAL_MODULE(a)`. A Partial's source and a header's paired sources add ` source` to the key.

Without test preprocessing a plain `#include` holds only its text, so only its paired sources are reported.

### `search_paths`

`search_paths` has three parts.

- **`tests`** gives each test's derived paths and refusals, its search paths and mock search paths at stage 5, and its final paths where isolation changed them.
- **`compile`** gives each object's compile search paths.
- **`link`** gives each executable's link library paths.

### `placements`

`placements` shows what lies on disk after the build and what this build made.

- It lists the mocks, stand-ins, header copies, Partials, runners and preprocessed files on disk.
- `objects` gives the path of each object this build compiled.
- `mock_headers` gives each mock's header as Ceedling holds it.
- `isolation` gives each test's isolation copies.
- `generated` lists the mocks and runners this build generated.
- `build_roots` gives the shortened roots that the build root's `build_roots.yml` lists, when that file exists.

### `entered`

`entered` shows which files a tool read. Each path is given raw beside normalized, and system headers are left out.

- **`dependencies`** holds the headers each compiled object's `.d` file lists.
- **`markers`** holds the files each test's directives-only preprocessing entered, by its line markers.
- **`mocks_read`** says whether that preprocessing found a generated mock or a stand-in at each mock's path.

### `listing`

`listing` holds the lines the task printed after Ceedling's start-up lines, which end at the `> Working directory:` line. The lines are normalized, blank lines are left out, and each line is trimmed. `files:header` records its heading, one `* <path>` line for each file, its count, and a note that the list comes from the project file alone.

A listing row runs a task that prints nothing else, such as `files:*` or `paths:*`, since `listing` keeps every line after the working-directory line.

The `summary` task needs extra care. It prints only its note that summaries may be out of date while Unity's own output is on. A row reads it with an `args` mixin, a tree file that turns `:plugins` ↳ `:display_raw_test_results` off and enables a console report plugin. The mixin's own NOTICE and WARNING lines are then listed too.

### `messages`

`messages` holds every line of the whole output that starts `WARNING:` or `NOTICE:`, normalized as text and sorted.

- The start-up lines count too, since configuration warnings print before setup completes.
- The lines are sorted, since threads log in no fixed order.
- A repeated line stays, so its count shows.
- A message's later lines are left out, since another thread's line may follow it directly.
- A label printed in the middle of a line is missed.
- A tool's own line that starts with a label is kept.

### `results`

`results` holds one entry for each test the build planned. The entry gives its results file on disk after the build, its `execution`, and its `tested`, `passed`, `failed` and `ignored` counts. A test with no results file is `none`.

`execution` says where the file came from.

- `ran` means this build ran the test.
- `reused` means this build reused the cached results.
- `none` means this build reached neither, as when it stopped first, so the file is an earlier build's.

A delta build needs this section for its counts. One that reuses cached results prints no Unity summary, so `outcome`'s `tests` is null, and only these files hold its counts.

A test has a `.pass` file or a `.fail` file. Ceedling removes both before it runs the test again. The report reads a `.fail` file ahead of a `.pass` file, as Ceedling reads cached results.

### `directories`

`directories` lists, for each directory as the step names it, every file at or below it. Paths are normalized and sorted, and dot files are included. An empty directory is listed with a trailing `/`.

- A directory that holds the project, such as `..`, leaves the project out, since the tree and the other sections show its files.
- A path that names no directory is `missing`.
- A directory is named from the project root, as a tree path is, though the step runs elsewhere.

### Steps that run elsewhere

A build step run from another directory still reports paths relative to the project root. A path the build writes relative to that directory is joined to it first. `listing` and `messages` lines are the exception. They are normalized as text, but not joined. A test's own name stays as Ceedling names it, relative to the directory the step ran from.

A recorded build holds the step's `args` and `cwd` beside its `task`, each only when the step gave one.

### How paths are normalized

Every path is normalized before it is compared, so a recording reads the same on every machine. A normalized path is relative to the project root, with forward slashes and no `.` segments.

A path outside the project shows where it lies.

| File | Written as |
|---|---|
| Beside the project | Keeps its `../` |
| In the far directory | Starts `%{far}/` |
| In this checkout, whether written absolutely or as a climb from the project | Starts `%{ceedling}/` |
| Anywhere else outside the workspace | `<system>` |

Names that change from run to run are masked.

- A temporary directory name a build makes is `<tmp>`.
- A marker directory a long root shortens to, `_<name>_<8 hex digits>`, keeps its name and shows `<hash>` for the digits. A far root's hash follows its temporary path.

Log text is made uniform too.

- Times and linker section offsets are masked.
- Typographic quotes become plain ones.
- A diagnostic's trailing option tag, such as `[-Wimplicit-function-declaration]`, is dropped.
- The headline of Apple's linker for undefined symbols is written one way, since it varies by linker version and architecture.

## The oracle

The oracle answers one question per directive. Given this includer, this spelling and the configured search order, which file does the compiler enter? The compiler answers it, not a rule in Ruby.

### How it asks

The oracle writes the row's files into a scratch workspace, away from the build. For each directive it writes a one-line probe file holding that `#include` into the includer's directory, and runs `gcc -E -H` on it. The first depth-1 `-H` entry is the answer. A missing file is `missing`. The quote rule and the angle-bracket skip come from the compiler unaided.

The oracle asks about the directives of every C file in the tree. A report's `resolved` section covers test files only, so the two are compared where both hold an answer.

The oracle passes a row's `:defines` ↳ `:test` to the compiler when that setting is a list. It passes none from a mapping of matchers.

GCC prints an include that climbs with `..` as it joined the path, and MinGW prints it collapsed. So a `..` after a named directory collapses in the answer.

Unity, CMock, CException and `ceedling.h` includes are left out, since every build supplies them.

### The search order it uses

The oracle gives the compiler `-I` from the `:test`, `:support`, `:include` and `:libraries` paths, in that order. It expands globs as Ceedling documents them.

- A recursive glob lists each directory's parent ahead of the directories below it. So `x/**` over `x/a/b` and `x/c` lists `x`, `x/a`, `x/a/b` and `x/c`.
- A `-:` entry removes the directories it names and those below them.
- A `:test` directory is searched only where it holds a header itself, as Ceedling collects its test paths.
- A glob that starts outside the build root leaves out the directories inside it, as Ceedling does.

That last rule is the only build-root rule the oracle models. Ceedling also never collects its reserved build directories from a glob inside the build root. The oracle leaves that rule out, since user paths inside the build root are unsupported.

### `TEST_INCLUDE_PATH()`

A test file's `TEST_INCLUDE_PATH()` directories come ahead of the configured paths, for the directives the test file itself holds only. The compiler never sees such a directive, so the oracle reads it itself, as it reads an `#include`. It reads a `\` as `/`, as Ceedling does.

Some rows with this directive are not modelled.

- **A header that includes through such a directory.** A real build searches these directories for the includes in the headers the test reaches too.
- **A step that runs from another directory.** The oracle reads these directories from the project root.
- **A directive that the oracle and Ceedling read differently.**

Ceedling's reading differs from the oracle's chiefly in these ways.

- It reads test files only.
- It reads line by line, so a call split over lines without a `\` counts for nothing.
- It keeps the lines of an `#if 0` block.
- It strips a `//` even inside the quotes, and trims spaces inside them.
- It drops every trailing `/`, where the oracle drops one.
- It undoes no C escape, where the oracle does.

### Partials directives

A Partials directive names a module, not a file. The compiler expands the macro with Ceedling's own `ceedling.h` and the row's test defines. The answer is what the expanded `<dir>/<module>.h` resolves to from the includer's directory.

### How it checks itself

The oracle raises an error for an answer that breaks a rule the compiler always keeps. One case is an angle include answered from its includer's directory, which no search path names. The other is a probe with neither an entry nor a missing-file error.

Each variant also checks that the oracle and Ceedling search in the same order. The oracle builds its `-I` list from the project file, apart from Ceedling's configurator. Each build compares that order with each test's search paths at stage 5. The test's own `TEST_INCLUDE_PATH()` directories come first in the oracle's order.

The comparison keeps only the paths that can decide an answer.

- Both sides keep only the directories with a header at or below them, since no other directory can answer an include. `.` counts for `"src/drivers/bar.h"` though it holds no header itself.
- Both sides leave out Ceedling's own paths. These are the ones under `build/`, those in this checkout, which start `%{ceedling}/`, and `<system>`.
- Ceedling's side also leaves out its derived paths.

A difference fails the row and names both orders. Two empty lists fail too, since they would prove nothing. A test whose build stopped before stage 5 has no search paths, so it is skipped.

### Its compiler

`CONTRACT_CC` picks the compiler the oracle runs. The default is `gcc`, which is Apple Clang on macOS and MinGW GCC on Windows. A leg's `cc` overrides it for that leg.

### The directive scanner

The oracle and the report find a row's directives by reading its files as the preprocessor reads directives. The oracle reads `TEST_INCLUDE_PATH()` the same way.

- A `\` at a line's end joins the line to the next.
- Comments become a space, including one that spans lines.
- The lines of an `#if 0` block are skipped up to its `#else`, `#elif` or `#endif`. C23's `#elifdef` and `#elifndef` end the skip too.
- Every other conditional keeps all its branches, since which branch a build takes is not known from the text.

## The three columns

A row has three columns, and each variant checks them with its own examples.

| Example | Checks |
|---|---|
| Matches its recorded current column | The live report against the recording |
| Agrees with the recorded compiler column | The live oracle against the recording |
| Declares every divergence from the compiler | Ceedling's answers against the compiler's |
| Searches its header directories in Ceedling's configured order | The two search orders. See § How it checks itself |
| Meets its target | The live report against the target, only for a row that has one |

### Compiler

The compiler column covers `resolved` only, since the link set, placements and search paths have no compiler answer. It is stored once, not per platform, as one list of answers per build step. Every variant on every platform asserts that its live oracle equals it, so a toolchain that resolves differently fails the row.

A leg may have a compiler column of its own. A leg can resolve differently when it does either of these.

- It writes files through its own steps.
- It changes a setting the oracle reads. These are `:paths`, `:defines` ↳ `:test`, `:extension` ↳ `:header`, `:cmock` ↳ `:mock_prefix` and `:cmock` ↳ `:mock_suffix`.

Where such a leg's answers differ from the row's column, it keeps its own under `compiler_legs`, and its variants assert that. A leg that changes only the compiler never has its own column.

### Current

The current column covers every section. Each platform has its own section in the recorded file, and in it one list of build reports per variant. A variant asserts that its live reports equal its platform's section. A missing section fails.

### Target

The target is the behavior Ceedling promises and does not yet have. A row's `target` maps a variant's key to its promised build reports, one per build. Each report gives only the sections it promises. A row with a target asserts it as pending until a change makes it pass.

- **Promised keys.** Within a section, a mapping promises only the keys it names, at every depth. A list or a value is compared whole. So a target can promise an `outcome`'s `status` without its progress lines, or one object's placement among many.
- **Builds.** Each build is compared by its own promised sections. An empty build report promises nothing for its build, as a delta row's first build may.
- **Executables.** `%{exe}` in a target stands for the executable extension Ceedling's defaults give the running platform. It is `.exe` on Windows and `.out` elsewhere, so one target names a test's executable on every platform.
- **Met targets.** A target the build already meets fails as fixed, since its example is pending. So a target promises only behavior a change has yet to make.

The loader rejects a target that could never be checked.

- It names a key that is no variant, a section no report holds, a section its build's step doesn't ask for, or a directory its step doesn't list.
- It gives an empty list, or a build count other than its steps'.
- It holds an empty mapping inside a section, or promises nothing in any build.

### Divergences

A row must declare each resolved entry where current and compiler both answer and differ. An undeclared difference fails the row.

A declaration that no variant shows fails the row too. That check is skipped where a leg could not run, since its divergences are unknown.

## Adding a row

A new path behavior starts as a row.

1. Write `rows/<ID>.yml` with the next number its area has never used.
2. Run `CONTRACT_RECORD=1 bundle exec rspec spec/contract -e <ID>` to record this platform and the compiler column.
3. Read the recorded file, and check that it shows what the row is meant to show. Declare each divergence the run reports, with a note saying why Ceedling differs.
4. State the row's contract in [`CONTRACTS.md`](../../lib/ceedling/CONTRACTS.md), in its area's section, with the row's ID. An ID can join a statement that already holds for it. Write **(target)** after the ID of a row that has a target. `spec/contract/harness/contracts_document_spec.rb` fails until the document names every row once, in its area's section and with the right mark. It can't tell whether a statement is true.
5. Run the row again without `CONTRACT_RECORD`, and see it pass.
6. Record the other platforms from their own runs or from CI's artifact.

When a change makes a row meet its target, its example fails as fixed. Take what the row now meets out of its `target`, which is `~` when nothing is left. Then record the row again, and remove **(target)** from the document once no target remains.

## Recording

`CONTRACT_RECORD=1 bundle exec rspec spec/contract` rewrites the running platform's sections in each recorded file, and the compiler column.

- A variant that cannot run here keeps what was recorded.
- A section for a variant the row no longer has is dropped on every platform, so no stale section lingers uncompared.
- The current and compiler checks are skipped while recording. The divergence, search order and target checks still run.

Read the diff of `recorded/` before committing it. Recording accepts whatever Ceedling did.

### What a run leaves behind

A run writes its evidence to `$CONTRACT_OUT`, so a mismatch that happens once can still be read afterward.

| File | Written | Holds |
|---|---|---|
| `<ID>.yml` | On a mismatch, or while recording | The row's whole recorded file, with this platform's live sections merged in |
| `<ID>-<variant>-<build>.log` | On a mismatch | Ceedling's output for each build of each variant that ran. It holds the build's stdout, then its stderr, as the runner captured them |
| `timings-<platform>.txt` | On each run | The time per row and the tier's total |

A log's name writes any `/` in the variant as `-`. The row's logs from an earlier run are removed first. A parallel run also leaves one timings file per process, with its number at the end of the name.

### Recording a platform from CI

CI uploads the directory as an artifact on every run of the contract tier, one for each operating system and Ruby version, and keeps it for 7 days. A platform's sections can be recorded from a CI run by copying the artifact's `<ID>.yml` files into `recorded/`. The artifact holds that file only for a row that did not match. A new row with no section for the platform is one of these.

## Coverage

Each contract row runs `bin/ceedling` whole, so the rows count in the system tier of Ceedling's own coverage and in the combined total. SimpleCov reports the three tiers beside that total.

- **Units** test one piece of the code with doubles.
- **Integration** runs pieces of the code against the real file system, shell or toolchain.
- **System** runs Ceedling whole against a project.

`CEEDLING_TEST_COVERAGE=system` turns coverage on. The runner then loads `spec/support/system/simplecov_boot.rb` in each Ceedling run. Each run writes its own result set under `coverage/raw/`, which `rake coverage:report` merges.

The harness's own specs in `spec/contract/harness/` test code under `spec/`, which SimpleCov leaves out. Those that build a project through the runner also run `bin/ceedling`, so those runs count in the system tier too.

Coverage needs a checkout path without spaces, since `RUBYOPT` cannot quote one.
