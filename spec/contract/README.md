# Contract rows

The contract tier states what Ceedling does with a project's files and configuration, and what the compiler does with the same files. Each row is a small project. A runner builds it with this checkout's own Ceedling and reports what happened at each stage, and an oracle asks the compiler which file each `#include` enters. The two answers sit side by side in the row's recorded file, so a change to path handling shows as a diff of `recorded/`.

Run the tier with `rake specs:contract`, which `rake specs:all` also runs. It needs the compiler as `gcc`, as Ceedling's defaults do.

From a clone, `rake specs:contract:parallel` runs the same rows in several processes at once, as CI does. Each process takes a share of the rows (`Contract::Shard`). Recording works the same either way.

## Coverage

SimpleCov reports Ceedling's coverage in three tiers and a combined total.

- **Units** test one piece of the code with doubles.
- **Integration** runs pieces of the code against the real file system, shell or toolchain.
- **System** runs Ceedling whole against a project.

Each contract row runs `bin/ceedling` whole, so the rows count in the system tier and the combined total. With `CEEDLING_TEST_COVERAGE=system`, the runner loads `spec/support/system/simplecov_boot.rb` in each Ceedling run, and each run writes its own result set under `coverage/raw/`, which `rake coverage:report` merges. The harness's own specs in `spec/contract/harness/` test code under `spec/`, which SimpleCov leaves out. Those that build a project through the runner also run `bin/ceedling`, so those runs count in the system tier too. Coverage needs a checkout path without spaces, since `RUBYOPT` cannot quote one.

## Layout

The tier lives in spec code only, and finds everything through this checkout, so it runs from an installed gem as it does from a clone.

| Path | Holds |
|---|---|
| `spec/contract/rows/<ID>.yml` | One row's inputs and its target column, written by hand |
| `spec/contract/recorded/<ID>.yml` | The row's recorded current and compiler columns, written by the recorder |
| `spec/contract/contract_rows_spec.rb` | One example group per row file |
| `spec/contract/harness/*_spec.rb` | Specs of the harness itself |
| `spec/support/contract/` | The loader, shard splitter, tree writer, runner, report, oracle, normalizer and recorder |
| `spec/support/contract/probe/contract_probe.rb` | The Ceedling plugin the runner enables to observe a build |
| `spec/support/contract/tools/respelling_compiler.rb` | A fake compiler for a row's `:tools`. It runs the real one and prints its messages with each path's directories in upper case, as some Windows compilers print paths in a letter case of their own. The files it writes and its exit status are the real compiler's. |

## Row IDs

A row's ID names a behavior area and a number, such as `ISO-001`. An ID is permanent. It is never renumbered or reused, and a retired row's ID stays retired. The title names the scenario the row builds.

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
| `ORC` | Oracle self-checks |

## The row format

A row file is YAML. The loader rejects any key it does not know, at every level, so a misspelled field fails loudly.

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
target: ~                           # the redesign's promised behavior, when written
```

- **`tree`** holds every file the project needs, so `#include` spellings appear inside sources, headers and test files alike. A path starting `../` lands beside the project, and one starting `%{far}/` lands in a directory far outside it. `%{far}` also expands inside file text and the project configuration, and so does `%{app}`, the project's own directory, which lets a row spell a root absolutely. `%{tools}` expands in the same text and configuration to the absolute path of the harness's own tools directory, `spec/support/contract/tools`, so a row can run a program kept there. A tree path doesn't expand it, since a row writes nothing into this checkout. The oracle expands all three in its own scratch workspace. A backslash in a configured path reads as a separator.
- **`modes`** lists the `:use_test_preprocessor` values the row runs: `none`, `mocks`, `tests` and `all`. Partials force `all`, so a row with `:use_partials` lists only `all`.
- **`project`** is merged over a base project. The base sets the build root to `build`, mocking on with the `mock_` prefix, backtraces off, `:test` paths `test/**`, `:source` paths `src/**`, and `:which_ceedling` to this checkout. Hashes merge key by key. A list replaces the base's list.
- **`steps`** run in order. `build` runs a task and reports it. `write` adds or replaces files, `delete` removes files or directories, and `clobber` runs `ceedling clobber`. A row with steps is a delta-build row, and its report holds one entry per build step.
  - **A build step beyond its task.** A `build` step may also give `args`, `cwd` and `listing`. `args` is a list of Ceedling arguments that go before the task, such as `--project`, and `%{app}`, `%{far}` and `%{tools}` expand in each. `cwd` is the directory the step runs from, written relative to the project, so `..` runs from the directory above it. `listing` records the task's own output lines, for a task that lists and builds nothing. A step runs in the project directory with no arguments unless it says so.
  - **Sections a build step asks for.** A `build` step may also ask its report for more than every report holds. `messages: true` records the build's WARNING and NOTICE lines. `results: true` records each test's results file and its counts. `directories` lists the directories whose every file the report lists, each written as a tree path is. A directory lies in the project, at `..` or below it, or at `%{far}` or below it, since above the workspace lie other processes' files. So a climb above the workspace fails, as does a path written from a root, a drive or `~`, before or after its `.` segments and climbs go, and `%{far}` or `%{app}` anywhere but as the whole first segment. The loader writes each directory without `.` segments, climbs or a trailing `/`, and two spellings of one directory fail, letter case included, since macOS and Windows ignore it. A target lists a step's directories in that spelling. A step that asks for none reports as every other step does, so a row's recording changes only where it asks. § What the runner reports describes each section.
  - A `write`, `delete` or `clobber` step takes none of these keys.
- **`legs`** are separate ways to build the row. A leg may add `plugins`, merge more `project` configuration, replace the row's `steps`, name tools it `requires` and a compiler `cc` the oracle runs, and carry a `note`. A leg whose tool or compiler is absent is skipped, and its recorded section stays as it was.
  - **Coverage summaries.** A coverage leg turns its plugin's summaries off with its own configuration, such as `:gcov` ↳ `:summaries: false`, or leaves them on to show that the summary step succeeds. With them on, `stages` holds each summary heading with no lines, since a summary's text varies with the tool's version and ends no line `...`.
- **`divergences`** declare each resolved entry where Ceedling's answer differs from the compiler's. Each has a `kind`, `defect` for a difference the redesign removes or `convention` for a deliberate rule layered on the compiler, and a plain `note`.

A row expecting a failed build records the failure in its current column. A failure is an observation, not a spec failure.

## What the runner reports

The runner builds each variant, one mode of one leg, in a fresh temporary workspace. It writes the tree and a `project.yml`, then runs `bin/ceedling` in a subprocess with the probe plugin enabled and console decorations off. Every row compiles with `-Werror=implicit-function-declaration` after its own compile flags, since GCC 13 only warns where GCC 14 and Clang reject, and a row's outcome must not depend on the compiler's version. The probe records each compile, link, mock and runner through plugin hooks, each test's pipeline record at stage 5 through `TestInvoker#state`, and the whole record again at `post_test_build`. After each build step the runner turns the probe's record and the build's log into a report.

| Section | Content |
|---|---|
| `outcome` | `pass` or `fail` by exit status, the first error line and the stage it fell under, and `stages`, each stage heading's progress lines. Tool output and guidance text are left out of `stages`, since their wording varies by compiler and release. `tests` counts the tests that ran, passed, failed and were ignored, summed from each executable's Unity summary. It is null when no executable ran, as when the build stopped first or reused cached results. Every row keeps Unity's output on for it, even with a console report plugin enabled, so such a plugin's own report and a row's own `:display_raw_test_results` setting are not observed. A debug log repeats each summary, so a row keeps Ceedling's default verbosity. |
| `resolved` | Ceedling's answer for each test-file `#include` it holds a belief about: a mock's header, a Partial's module header and source, a plain header, and the linked sources sharing that header's stem |
| `search_paths` | Per test, the derived paths and refusals, the search paths and mock search paths at stage 5, and the final paths where isolation changed them. Per object, its compile search paths. Per executable, its link library paths. |
| `placements` | The mocks, stand-ins, header copies, Partials, runners and preprocessed files on disk, each object compiled, each mock's header as Ceedling holds it, isolation copies, what this build generated, and the shortened roots the build root's `build_roots.yml` lists when it exists |
| `link_set` | Each linked executable's objects, mapped back to their sources |
| `entered` | The headers each compiled object's `.d` file lists, and the files each test's directives-only preprocessing entered by its line markers, raw beside normalized. `mocks_read` says whether that preprocessing found a generated mock or a stand-in at each mock's path. |
| `listing` | Only for a `build` step with `listing: true`. The lines the task printed after Ceedling's start-up lines, which end at the `> Working directory:` line, normalized, with blank lines left out and each line trimmed. `files:header` records its heading, one `* <path>` line for each file and its count. `listing` keeps every line after the working-directory line, so a listing row runs a task that prints nothing else, such as `files:*` or `paths:*`. The `summary` task prints only its note that summaries may be out of date while Unity's own output is on, so a row reads it with an `args` mixin, a tree file that turns `:plugins` ↳ `:display_raw_test_results` off and enables a console report plugin. The mixin's own NOTICE and WARNING lines are then listed too. |
| `messages` | Only for a `build` step with `messages: true`. Every line of the whole output that starts `WARNING:` or `NOTICE:`, normalized as text and sorted. Configuration warnings print before setup completes, so the start-up lines count too. Threads log in no fixed order, hence the sort, and a repeated line stays, so its count shows. A message's later lines are left out, since another thread's line may follow it directly. A label printed in the middle of a line is missed, and a tool's own line that starts with one is kept. |
| `results` | Only for a `build` step with `results: true`. For each test the build planned, its results file on disk after the build, its `execution` and its counts, `tested`, `passed`, `failed` and `ignored`. `execution` is `ran` when this build ran the test, `reused` when it reused the cached results, and `none` when it reached neither, as when it stopped first, so the file is an earlier build's. Ceedling removes both of a test's files before it runs the test again, and a `.fail` file is read ahead of a `.pass` file, as Ceedling reads cached results. A test with neither file is `none`. A delta build that reuses cached results prints no Unity summary, so `outcome`'s `tests` is null, and only these files hold its counts. |
| `directories` | Only for a `build` step that lists `directories`. For each directory as the step names it, every file at or below it and each empty directory with a trailing `/`, normalized and sorted, dot files included. A directory holding the project, such as `..`, leaves the project out, since the tree and the other sections show its files. A path that names no directory is `missing`. A directory is named from the project root, as a tree path is, though the step runs elsewhere. |

A resolved entry is keyed by its includer and directive, as `test/test_a.c "a.h"`, `test/test_a.c <a.h>` or `test/test_a.c TEST_PARTIAL_MODULE(a)`. A Partial's source and a header's paired sources add ` source` to the key. Without test preprocessing a plain `#include` holds only its text, so only its paired sources are reported.

A build step run from another directory still reports paths relative to the project root, so a path a build writes relative to that directory is joined to it first. `listing` and `messages` lines are the exception. They are normalized as text, but not joined. A test's own name stays as Ceedling names it, relative to the directory the step ran from. A recorded build holds the step's `args` and `cwd` beside its `task`, each only when the step gave one.

Every path is normalized before it is compared. It is relative to the project root, with forward slashes and no `.` segments. A file beside the project keeps its `../`, a far file starts `%{far}/`, a file in this checkout starts `%{ceedling}/`, whether written absolutely or as a climb from the project, and any other file outside the workspace is `<system>`. A temporary directory name a build makes is `<tmp>`. A marker directory a long root shortens to, `_<name>_<8 hex digits>`, keeps its name and shows `<hash>` for the digits, since a far root's hash follows its temporary path. In log text, times and linker section offsets are masked, typographic quotes become plain ones, and a diagnostic's trailing option tag, such as `[-Wimplicit-function-declaration]`, is dropped.

## The oracle

The oracle answers one question per directive: given this includer, this spelling and the configured search order, which file does the compiler enter? The compiler answers it, not a rule in Ruby.

- It writes the row's files into a scratch workspace, away from the build.
- For each directive it writes a one-line probe file holding that `#include` into the includer's directory. It runs `gcc -E -H` on it with `-I` from the `:test`, `:support`, `:include` and `:libraries` paths, in that order, with globs expanded as Ceedling documents them. A recursive glob lists each directory's parent ahead of the directories below it, so `x/**` over `x/a/b` and `x/c` lists `x`, `x/a`, `x/a/b` and `x/c`. A `:test` directory is searched only where it holds a header itself, as Ceedling collects its test paths. A glob that starts outside the build root leaves out the directories inside it, as Ceedling does. It is the only build-root rule the oracle models. Ceedling also never collects its reserved build directories from a glob inside the build root. The oracle leaves that rule out, since user paths inside the build root are unsupported.
- A test file's `TEST_INCLUDE_PATH()` directories come ahead of the configured paths, for the directives the test file itself holds only. A real build searches them for the includes in the headers the test reaches too, so a row whose header includes through such a directory is not modelled. The oracle reads these directories from the project root. A row that runs from another directory with such a directive is not modelled.
- The compiler never sees a `TEST_INCLUDE_PATH()` directive, so the oracle reads it itself, as it reads an `#include`. It reads a `\` as `/`, as Ceedling does. Ceedling's reading differs in places, chiefly these: it reads test files only and line by line, so a call split over lines without a `\` counts for nothing. It keeps the lines of an `#if 0` block, strips a `//` even inside the quotes, trims spaces inside them, drops every trailing `/` where the oracle drops one, and undoes no C escape, where the oracle does. A row that depends on a difference between the two readings is not modelled.
- The first depth-1 `-H` entry is the answer. A missing file is `missing`. The quote rule and the angle-bracket skip come from the compiler unaided. GCC prints an include that climbs with `..` as it joined the path, and MinGW prints it collapsed, so a `..` after a named directory collapses in the answer.
- A Partials directive names a module, not a file. The compiler expands the macro with Ceedling's own `ceedling.h` and the row's test defines, and the answer is what the expanded `<dir>/<module>.h` resolves to from the includer's directory.
- Unity, CMock, CException and `ceedling.h` includes are left out, since every build supplies them.

The oracle checks its own answers. An angle include answered from its includer's directory, which no search path names, raises an error, as does a probe with neither an entry nor a missing-file error.

The oracle builds its `-I` list from the project file, apart from Ceedling's configurator, so every variant also checks that the two agree. Each build compares the oracle's order, with the test's own `TEST_INCLUDE_PATH()` directories first, with each test's search paths at stage 5. Both keep only the directories with a header at or below them, since no other directory can answer an include. `.` counts for `"src/drivers/bar.h"` though it holds no header itself. Both sides leave out Ceedling's own paths: those under `build/`, those in this checkout (`%{ceedling}`) and `<system>`. Ceedling's side also leaves out its derived paths. A difference fails the row and names both orders, and so do two empty lists, which would prove nothing. A test whose build stopped before stage 5 has no search paths, so it is skipped.

`CONTRACT_CC` picks the compiler. The default is `gcc`, which is Apple Clang on macOS and MinGW GCC on Windows. A leg's `cc` overrides it for that leg.

### The directive scanner

The oracle and the report find a row's directives by reading its files as the preprocessor reads directives. The oracle reads `TEST_INCLUDE_PATH()` directives the same way, which differs from Ceedling's reading as § The oracle says. Comments become a space, including one that spans lines, and the lines of an `#if 0` block are skipped up to its `#else`, `#elif` or `#endif`. Every other conditional keeps all its branches, since which branch a build takes is not known from the text.

## The three columns

A row has three columns, and each example checks one of them for one variant.

- **Compiler** covers `resolved` only, since the link set, placements and search paths have no compiler answer. It is stored once, not per platform, as one list of answers per build step. Every variant on every platform asserts that its live oracle equals it, so a toolchain that resolves differently fails the row.
  - **Per leg.** A leg that writes files through its own steps, or changes a setting the oracle reads (`:paths`, `:defines` ↳ `:test`, `:extension` ↳ `:header`, or `:cmock` ↳ `:mock_prefix` or `:mock_suffix`), may resolve differently. Where its answers differ from the row's column, it keeps its own under `compiler_legs`, and its variants assert that. A leg that changes only the compiler never has its own column.
- **Current** covers every section. Each platform has its own section in the recorded file, and in it one list of build reports per variant. A variant asserts its live reports equal its platform's section. A missing section fails.
- **Target** is the behavior the redesign promises. A row's `target` maps a variant key to its promised build reports, one per build, each giving only the sections it promises. A row with a target asserts it as pending until a change makes it pass.
  - **Promised keys.** Within a section, a mapping promises only the keys it names, at every depth, and a list or a value is compared whole. So a target can promise an `outcome`'s `status` without its progress lines, or one object's placement among many.
  - **Builds.** Each build is compared by its own promised sections. An empty build report promises nothing for its build, as a delta row's first build may.
  - **Executables.** `%{exe}` in a target stands for the executable extension Ceedling's defaults give the running platform, `.exe` on Windows and `.out` elsewhere. So one target names a test's executable on every platform.
  - **Loading.** The loader rejects a key that names no variant, an empty list, a section no report holds, a section a build's step doesn't ask for, a directory its step doesn't list, a build count other than its steps', an empty mapping inside a section and a target whose every build promises nothing.
  - **Met targets.** A target the build already meets fails as fixed, since its example is pending. So a target promises only behavior a change has yet to make.

Recording drops a section for a variant the row no longer has, on every platform, so no stale section lingers uncompared.

Where current and compiler both answer a resolved entry and differ, the row must declare it in `divergences`. An undeclared difference fails the row, and so does a declaration no variant shows.

## Recording

`CONTRACT_RECORD=1 bundle exec rspec spec/contract` rewrites the running platform's sections in each recorded file, and the compiler column. Variants that cannot run here keep what was recorded. While recording, the current and compiler checks are skipped, and the divergence checks still run.

On a mismatch, or while recording, a row also writes its whole recorded file, with this platform's live sections merged in, to `$CONTRACT_OUT/<ID>.yml`. On a mismatch it also writes Ceedling's output for each build of each variant that ran to `$CONTRACT_OUT/<ID>-<variant>-<build>.log`, with any `/` in the variant written as `-`. Each log holds the build's stdout, then its stderr, as the runner captured them. The row's logs from an earlier run are removed first. A mismatch that happens once can then still be read from the run's artifact. Each run writes the time per row and the tier's total to `$CONTRACT_OUT/timings-<platform>.txt`. A parallel run also leaves one such file per process, with its number at the end of the name. `CONTRACT_OUT` defaults to `ceedling-contract` in the system temporary directory. CI uploads it as an artifact on every run, so a platform's sections can be recorded from a CI run by copying its files into `recorded/`.

## Adding a row

A new path behavior starts as a row.

1. Write `rows/<ID>.yml` with the next free number in its area.
2. Run `CONTRACT_RECORD=1 bundle exec rspec spec/contract -e <ID>` to record this platform and the compiler column.
3. Read the recorded file. Declare each divergence the run reports, with a note saying why Ceedling differs.
4. Record the other platforms from their own runs or from CI's artifact.
