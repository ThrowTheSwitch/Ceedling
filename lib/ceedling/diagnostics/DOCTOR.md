# The Build Step Doctor

The build step doctor explains a failed build step to the test developer. When a test's compilation, assembly or linking fails, the doctor reads the tool's output and the inputs it ran with, recognizes failures with a known cause, and logs guidance beside the tool's own error. The error is still raised, so the guidance only adds to it. The doctor also explains a compile that failed and that the build then got past, where the test's result may not be what its developer expects.

## Example

A test file's `#include` directives tell Ceedling which source files to compile and link into its test executable. For each header a test includes, Ceedling looks for a source file of the same name. A test whose directives leave out a source file it needs can compile cleanly and still fail to link.

This test calls `uart_init()`. The function is declared in `uart_driver.h` and defined in `uart.c`:

```c
// test/test_uart_driver.c
#include "unity.h"
#include "uart_driver.h"   // Ceedling looks for uart_driver.c, and the project has none

void test_init(void) {
  TEST_ASSERT_EQUAL(1, uart_init());
}
```

Nothing in the test file leads Ceedling to `uart.c`, so the executable is linked without it. The linker reports only that `uart_init` is undefined. The doctor recognizes that error and logs the `NOTICE` below ahead of it, with the likely causes and what to do about them. Here the fix is option 4, adding `TEST_SOURCE_FILE("uart.c")` to the test file.

The console output is from a real build, shortened to keep the example brief. Each line in square brackets stands for real lines removed here, and Ceedling logs them all in full.

```shell
 > ceedling test:all

[… earlier build steps]

👟 Building Test Executables
----------------------------
Linking test_uart_driver.out...
ℹ️ NOTICE: The test executable for 'test/test_uart_driver.c' did not link. The linker output appears to report missing symbols.

POSSIBLE CAUSES:
• This test lacks #include statements corresponding to needed source files (see notes below).
• Project file paths omit source files corresponding to #include statements in this test.
[… 1 more cause]

NOTES:
• A test file directs the build of a test executable with #include statements.
• By convention, Ceedling assumes header filenames correspond to source filenames.
[… 1 more note]

OPTIONS:
1. Doublecheck this test's #include statements.
[… 2 more options]
4. If no header file corresponds to the needed source file, use the TEST_SOURCE_FILE() build directive macro in this test to inject a source file into the build.
[… 1 more option]

See the docs on conventions, paths, preprocessing, compilation symbols, and build directive macros.
🧨 EXCEPTION: 'Default Test Linker' (gcc) terminated with exit code [1] and output ⏩️
ld: Undefined symbols:
  _uart_init, referenced from:
      _test_init in test_uart_driver.o
[… 1 more line from the linker]
```

Only the layout of the guidance is fixed. A specialist supplies the text of each section, leaves out a section it has no use for, and can rename a heading. The example's `POSSIBLE CAUSES:` replaces the default `HOW THIS HAPPENS:`. [The mechanism](#the-mechanism) describes how a specialist comes to write guidance, and [Adding a diagnosis](#adding-a-diagnosis) lists each part it can set.

The layout doesn't belong to the doctor. `Reportinator.generate_guidance` builds it, and any code in Ceedling or a plugin can call that method to explain a problem it finds itself, with no doctor or specialist involved. The caller then logs or raises the text. [Writing log messages](../../../docs/mkdocs/development/log-messages.md#layout) says when to use it.

## Why it exists

Some toolchain errors have causes that only Ceedling's conventions explain. A redeclaration error can mean a mocked header's real content reached the compilation a second way. A missing symbol most often means a test's `#include` directives left out a source it needs. A duplicate symbol can mean a mock was linked beside the source it stands in for. An `#include` nested too deeply most often means a header that includes its own filename found itself first. An `#error` in a mocked header can mean the header refuses to be included without a prerequisite header, which the test file's own `#include` directives never reach. The raw error names none of this. A developer reading only the compiler's words may spend a long time finding a cause Ceedling could have pointed to.

Each kind of guidance follows the same pattern:

1. **Match the output.** The failed step's output shows a known error, in any of the wordings different toolchains use.
2. **Examine the case.** The step's inputs, such as the test's mocks, its search paths, the headers its `.d` file lists, or the objects it linked, confirm the cause applies. Each case that applies writes its own guidance, so one failure can draw several.

The doctor holds that pattern once. Each kind of guidance is a small diagnosis written against it.

## The mechanism

`BuildStepDoctor` (`build_step_doctor.rb`) is the engine. It knows nothing about Ceedling. Specialists hold the knowledge, and the doctor gathers their diagnoses once, in `setup`.

- **`Diagnosis`** is a struct a specialist builds. It has a `name`, the `steps` it covers (`:preprocess`, `:compile`, `:compile_untested`, `:assemble`, `:link`), the `outcomes` it covers (`:failure` by default, `:warning`, or `:repaired` for a failed step that the build got past another way), its `symptoms`, and its `examination`.
- **Symptoms** are a Regexp, or an Array of them with one per toolchain family. Any match makes the case a candidate.
- **The examination** is a callable that takes a `Case` and returns a prescription (a String), several (an Array), or nil when the case turns out not to be its own.
- **`Case`** holds the `step`, the `outcome`, the tool's `output`, the `symptoms` MatchData, and the step's `inputs` Hash.
- **`BuildStepDoctor#diagnose(step:, output:, inputs:, outcome: :failure)`** runs every diagnosis whose steps, outcomes, and symptoms fit, in the order the specialists were composed. It opens each prescription for a failure with the sentence that names the file (see below). It logs each at `Verbosity::ERRORS` with `LogLabels::NOTICE`, and returns them. For `:repaired` it logs at `Verbosity::COMPLAIN`, which gives the message its WARNING label. The output is scrubbed first, since a compiler echoes source lines in their own encoding.
- **`BuildStepDoctor#attend(step:, inputs:) { … }`** runs a step's block. A `ShellException` the block raises goes to `diagnose` with the tool's output, and is then raised again.

An examination that raises is a bug in guidance, never a reason to hide a build's real failure. The doctor logs the error at DEBUG and runs the remaining diagnoses. A step or outcome the doctor doesn't know raises `ArgumentError`, at `setup` or at `diagnose`, so a typo can't silently disable a diagnosis.

`StepOutcome` (`step_outcome.rb`) writes the sentence that says which file failed and how, such as `'src/uart.c' did not compile.` A failed link is named for its test, as in `The test executable for 'test/test_uart.c' did not link.` The names come from the step's `source`, `testable` and `executable` inputs. With no name to give, there is no sentence, and the prescription stands as its specialist wrote it. The outcomes `:repaired` and `:warning` get no sentence, since only the specialist knows what became of the file.

`ToolchainOutput` (`toolchain_output.rb`) reads the header and object paths an output mentions. A path is any token ending in a wanted extension, quoted or not, so one reader serves every location format below. A stray match is harmless, because each specialist compares paths against files it already knows. `first_error` returns the first line that opens with a file and line number and then reports an error. It reads past the color codes that a compiler can print. `missing_file` returns the file that line says is missing, and the one that asked for it. `including_headers` returns the headers of the `#include` chain ahead of that line, innermost first. `clashing_places` returns the file and line number of that error, and those where its text or its notes place an earlier declaration. `first_words` returns the first line that a tool says of itself, or else its first line.

### Specialists

| Specialist | Step | Diagnoses |
|---|---|---|
| `HeaderCollisionSpecialist` | compilation | `:substituted_header_collision`: a header the test mocks or Partializes collides with its own real content. `:shared_directory_collision`: a header collides in a directory it shares with other headers, none of them substituted. `:rejected_header_copies`: a compile that failed with header copies and that the build repaired without all or some of them. It covers any error. Where a copied header with `#pragma once` and no include guard appears to be read as a copy and as its original, the guidance names it and gives the include guard and `#include` order that let the mock answer (see `test_invoker/HEADER_COLLISIONS.md`). Where the output reports no error at a line of a file, it says how to get the copies back once the tool works again. `:header_read_twice`: the same double reading of a copied header, in a compile that the build could not repair. It takes the place of the two collision diagnoses. |
| `MissingSymbolSpecialist` | linking | `:missing_symbols`: a symbol no linked object defines. Where a mocked header defines a missing function that its mock leaves out, as CMock does with `extern inline`, the guidance names the function and the two ways to have it mocked. |
| `AssemblyHeaderSpecialist` | assembly | `:assembly_header`: an `#include` in an assembly source, or in a header it reads, that finds no header, where one of that name is beside a header the test mocks. The guidance names each such directory for `:paths` ↳ `:include`. |
| `DuplicateSymbolSpecialist` | linking | `:duplicate_symbols`: a symbol more than one linked object defines. The guidance names a mock linked beside the source it stands in for. |
| `IncludeDepthSpecialist` | preprocessing, compilation | `:include_nested_too_deeply`: `#include` directives nested past the compiler's limit. The guidance names a header that includes its own filename and reaches itself first. It tells an angled `#include`, which the search path order decides, from a quoted one, which reaches its own directory first whatever that order. |
| `PartialNameSpecialist` | compilation | `:partial_local_var` and `:partial_type`: a name that `PARTIAL_LOCAL_VAR()`, or `PARTIAL_TYPE()` or `PARTIAL_LOCAL_TYPE()`, builds and nothing declares, in the test file of a build with Partials. The guidance lists the names the test's generated Partial headers provide. |
| `PrerequisiteHeaderSpecialist` | preprocessing, compilation | `:prerequisite_header_preprocess`: an `#error` in a header being preprocessed to be mocked, which may guard it against inclusion before a prerequisite header. The guidance names the prerequisite the message names, and both settings that resolve it: a `-include` preprocessor flag and `:cmock` ↳ `:includes_h_pre_orig_header`. `:prerequisite_header_compile`: the same `#error` in the compilation of a generated mock, whose guidance names `:includes_h_pre_orig_header` alone. |
| `UntestedSourceSpecialist` | compilation for coverage | `:untested_source`: a source that no test uses and that the Gcov or Bullseye plugin could not compile. It covers any error. The guidance says what such a compile may lack and names the plugin's `:untested_sources` settings. |

`TestSubstitutions` (`test_invoker/test_substitutions.rb`) answers what both header copies and the collision diagnoses ask: which real headers a test substitutes, and which directories hold Ceedling's own generated content.

### Where the doctor is connected

The doctor sees a failure just before it is raised, at six places:

- **`TestBuildExecutor#compile_test_component`**, for a C compilation, with `tool`, `source`, `object`, `search_paths`, `flags`, `defines`, `testable`, and `dependencies`. `dependencies` is the object's own `.d` file, whose paths are the real headers, even when an attempt with header copies produced the failure. `copied` maps each header whose copy the failed compile searched to the path by which the search paths find it. It is empty where a compile without copies opened with the same error. This site calls `diagnose` itself, after every attempt has failed.
- **The same method, for an assembly,** with the inputs of a compilation but `dependencies` and `copied`. The assembly runs under `attend`.
- **`TestBuildExecutor#generate_executable`**, for a link, with `tool`, `objects`, `executable`, `flags`, `lib_args`, `lib_paths`, `testable`, and `mocked_headers`, which maps each header that CMock also copied to that copy and the source of its mock. The link runs under `attend`.
- **`PreprocessinatorFileAssembler`'s full expansions of a test file and of a header to be mocked**, with `tool`, `source`, `search_paths`, `flags`, `defines`, and `role`. `role` is `:mock` for a header to be mocked and `:test` for a test file. Both run under `attend`. Neither has a fallback, so a failure there ends the build.
- **`process_untested_sources` in the Gcov and Bullseye plugins**, for the `:compile_untested` step, with `source` and `plugin`. `plugin` is the plugin's section in the project file, as a Symbol. The plugins' standalone `untested_sources` tasks ask for no guidance, since their user is already working through these failures.

It sees a repaired compile at one more. `TestBuildExecutor#explain_rejected_copies` calls `diagnose` with `outcome: :repaired` once a file has compiled without all or some of the test's header copies, where one of them kept a real inline function out. The output is that of the compile that failed with them. The `inputs` are those of a C compilation and one more. `copied` holds the headers whose copies the build gave up, each with nil where the search paths don't find it. `copies_kept` is true where the test went on with some of them.

Compilation and linking failures are where guidance helps a test developer most. Ceedling runs the preprocessor many times per test. Most of those runs are expected to fail at times and fall back by design, so they aren't connected. A misplaced prescription there would only add noise. The full expansions of a test file and of a header to be mocked are the exception, since their failure stops the build. Release builds aren't connected either. The engine accepts a `:warning` outcome, so connecting more needs only a call site.

### Sharing the doctor without a lock

Every compilation thread in a test build shares one doctor. That needs no lock, because the doctor fixes its diagnoses in `setup` and `diagnose` only reads them. Specialists keep no state between examinations either. Adding a diagnosis after `setup`, or giving a specialist mutable state, would break this guarantee.

The doctor composes its specialists, rather than each specialist registering itself, because DIY builds an object only when something references it.

## Adding a diagnosis

1. Add a `Diagnosis` to an existing specialist's `diagnoses`, or write a new specialist and compose it into `build_step_doctor` in `objects.yml`.
2. Give it symptoms for each toolchain family you can, ending in a generic net. Err toward matching, since the examination decides whether the case applies.
3. Write its examination against the `Case` inputs. Return nil when the inputs show the cause doesn't apply.
4. Build its prescription with `Reportinator.generate_guidance`, which lays out the shared shape. Pass the text of each part and leave the layout to the formatter:
   - `lead:` what the output reports. The doctor puts the sentence naming the failed file ahead of it, so a lead for a failure neither repeats that sentence nor depends on it. A lead for a `:repaired` step names the file and the outcome itself. The wording is tentative, such as "The linker output appears to report…", since no matcher reads every toolchain perfectly. An Array of lines adds a finding the examination made.
   - `causes:` the C mechanics, mentioning Ceedling only briefly, as `•` bullets under `HOW THIS HAPPENS:`. `headings:` renames a section, as `MissingSymbolSpecialist` does with `POSSIBLE CAUSES:`.
   - `notes:` education that no cause or option carries, as `•` bullets under `NOTES:`.
   - `options:` the ways to resolve the problem, numbered under `OPTIONS:`.
   - `closing:` an optional last line, such as a pointer to the docs.
   - A section with one item collapses to one line: a cause or a note keeps its heading inline, and a lone option stands alone. An empty section is left out.
   - Every line is left-justified, and the formatter never wraps an item, so a narrow terminal wraps it cleanly. The loginator turns `•` into `*` when decorators are off.
   - The prescription adapts to the project, read from the configurator at examination time. A cause tied to a feature, such as mocks, Partials, or test preprocessing, appears only when the project's settings make it possible. Write it as `(text if condition)`, since the formatter drops nil items and numbers only the options present, so no item names its own number. A remedy that mocks or Partializes a header appears either way, and names the setting that turns on a disabled feature (`GuidancePhrases`).
5. Cover it in a unit spec under `spec/units/diagnostics/`, with one case per wording, and in `spec/integration/build_step_doctor_spec.rb` when a real compiler can produce the failure.

## Known toolchain wordings

Each table lists what the symptoms match, family by family. The evidence column states how each wording is known:

- **real toolchain:** produced by a real compiler or linker in `spec/integration/build_step_doctor_spec.rb`, which runs on GCC 14, Apple Clang 15, and CI's compilers;
- **vendor forums:** quoted from build logs posted in vendor support forums;
- **expected:** the toolchain's documented message format, not yet observed in this project.

### Collisions at compilation

| Family | Wordings | Evidence |
|---|---|---|
| GCC | `redefinition of`, `redeclaration of`, `conflicting types for`, `previous definition of`, `previous declaration of`, `redeclared as different kind of symbol` | real toolchain |
| Clang, armclang, Microchip XC8 v2 and later | `redefinition of`, `typedef redefinition with different types`, `previous definition is here`, `conflicting types for` | real toolchain (Clang) |
| IAR | `Error[Pe101]: … has already been declared in the current scope`, `Pe147` `declaration is incompatible with`, `Pe256` `invalid redeclaration of type name` | vendor forums (Pe101), expected (Pe147, Pe256) |
| Arm armcc | `Error: #101: … has already been declared in the current scope` | vendor forums |
| TI, Green Hills | `error #101`, `error #147`, `error #256`, with the EDG texts above | expected |
| MSVC | `C2011` type redefinition, `C2084` function already has a body, `C2370` and `C2371` `redefinition; different` | expected |
| TASKING, SDCC, others | generic: `redefin`, `redeclar`, `already declared`, `already defined`, `duplicate definition`, `duplicate declaration` | expected |

Header paths are read in each location format: `a.h:12:3` (GCC, Clang), `"a.h",12` (IAR), `"a.h", line 12` (Arm armcc, TI, Green Hills), `a.h(12)` (MSVC), and prose such as `declared at line 5 of "a.h"`.

### Missing symbols at link time

| Family | Wordings | Evidence |
|---|---|---|
| GNU ld, Microchip XC16 and XC32 | `undefined reference to` | real toolchain (CI's Linux jobs) |
| Apple ld | `Undefined symbols for architecture`, `symbol(s) not found` | real toolchain |
| LLD | `undefined symbol:` | expected |
| MSVC | `LNK2019`, `LNK2001`, `unresolved external symbol` | expected |
| IAR ILINK | `Error[Li005]: no definition for` | vendor forums |
| Arm armlink | `Error: L6218E: Undefined symbol` | vendor forums |
| TI | `undefined first referenced` table header, `unresolved symbols remain` | vendor forums |
| Green Hills, TASKING, SDCC, others | generic: `undefined global`, `undefined external`, `unresolved external`, `unresolved symbol` | expected |

### Duplicate symbols at link time

| Family | Wordings | Evidence |
|---|---|---|
| GNU ld | `multiple definition of`, `first defined here` | real toolchain (CI's Linux jobs) |
| Apple ld | `duplicate symbol` | real toolchain |
| LLD | `duplicate symbol:` | expected |
| MSVC | `LNK2005` `already defined in`, `LNK1169` | expected |
| IAR ILINK | `Error[Li006]: duplicate definitions for` | vendor forums |
| Arm armlink | `Error: L6200E: Symbol … multiply defined` | vendor forums |
| TI | `error #10056: symbol … redefined: first defined in` | vendor forums |
| Green Hills, TASKING, SDCC, others | generic: `multiple definition`, `multiply defined`, `duplicate symbol`, `duplicate definition`, `already defined` | expected |

### Undeclared names at compilation

A wording alone matches any undeclared name, so `PartialNameSpecialist` also asks for a name its macros build, `partial_…` or `ceedling_partial_…_t`, or for a note naming one of the macros.

| Family | Wordings | Evidence |
|---|---|---|
| GCC, Microchip XC16 and XC32 | `'x' undeclared (first use in this function)`, `unknown type name` | real toolchain |
| Clang, armclang, Microchip XC8 v2 and later | `use of undeclared identifier`, `unknown type name` | real toolchain (Clang) |
| IAR | `Error[Pe020]: identifier "x" is undefined` | expected |
| Arm armcc, TI, Green Hills | `error #20: identifier "x" is undefined` | expected |
| MSVC | `C2065` `undeclared identifier`, `C2061`, `C4430`, `C2146` | expected |
| SDCC | `Undefined identifier` | expected |
| TASKING, others | generic: `undefined identifier`, `not declared`, `unknown type`, `is not a type` | expected |

### Nested includes at preprocessing or compilation

| Family | Wordings | Evidence |
|---|---|---|
| GCC 10 and later | `#include nested depth 200 exceeds maximum of 200`, with the directive quoted as `'#include'` or `‘#include’` in newer releases | real toolchain (GCC 14 unquoted, MSYS2 UCRT GCC quoted) |
| Clang, armclang, GCC before 10 | `#include nested too deeply` | real toolchain (Clang) |
| MSVC | `C1014` `too many include files` | expected |
| IAR, Arm armcc, TI, Green Hills | `#include file … includes itself`, `include file nesting` | expected |
| TASKING, SDCC, others | generic: `include depth`, `include nesting`, `nested include`, `nested too deep`, `too many include` | expected |

### Prerequisite guards at preprocessing or compilation

Any `#error` matches the symptoms, so each diagnosis also asks where the error is. A preprocessed header must be the one to be mocked or reach the error through its `#include` chain, and a compiled source must be a generated mock. The prerequisite is the first header the message names that isn't the guarded header, in phrasings such as `must appear … before`, `must be included before`, and `include X first`. A message that names none leaves the guidance general.

| Family | Wordings | Evidence |
|---|---|---|
| GCC | `file.h:5:6: error: #error "message"`, and unquoted `error: #error message` | real toolchain (GCC 13) |
| Clang | `file.h:5:6: error: "message"`, and unquoted `error: message`, each with the `#error` line echoed beneath, after a `5 |` gutter (Clang 18) or none (Apple Clang 15) | real toolchain (Clang 18, Apple Clang 15) |

Clang writes no `#error` in its message, so only the echoed line tells the directive from any other error. A build that turns off caret diagnostics leaves nothing to match.
