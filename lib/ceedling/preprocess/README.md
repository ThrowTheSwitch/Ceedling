# Preprocessing

Ceedling runs the real C preprocessor to answer questions about a test file or header, then rebuilds a usable C file from what it learns. It never reimplements preprocessing. A real preprocessor already understands every conditional and macro trick a project uses; an approximation would not.

The subsystem answers two questions and produces one artifact:

- **What does this file include?** A reconciled, categorized list of a file’s own top-level `#include` directives — each tagged user or system, each rendered as it should appear in generated code.
- **What does this file contain once resolved?** The file’s text with conditionals resolved and includes followed, either preserving macro directives (for later text extraction) or fully expanded (to see through a macro hiding a signature).
- **A reconstructed C file** built from that resolved text plus the reconciled include list, ready to compile or to feed a mock/Partial generator.

One class is the entry point: `Preprocessinator` (`preprocessinator.rb`). Every other class in this directory does one piece of the job and is named where that piece is described below. Release builds do not use any of this — a release build only needs true dependencies for staleness tracking, handled by a lighter tool.

## Where This Fits in a Test Build

`Preprocessinator`’s public methods are the whole interface. The test pipeline calls them from `test_invoker/` build stages; this document explains their mechanics, not the stage order (documented alongside the pipeline).

- `preprocess_bare_includes(filepath:, test:, search_paths:, flags:, defines:)` — the bare `#include` list only, for early stand-in generation. Returns `Array<Include>`, or `nil` if the preprocessor failed.
- `generate_directives_only_output(filepath:, test:, flags:, include_paths:, vendor_paths:, defines:)` — runs the accurate pass, strips its comments, compacts it. Returns the raw output’s path, or `nil` if the preprocessor failed.
- `generate_fallback_expansion_output(filepath:, test:, flags:, include_paths:, vendor_paths:, defines:)` — runs a test file’s plain expansion, fallback’s best-effort stand-in for the accurate pass. Returns its path, or `nil` if the preprocessor failed.
- `line_markers(preprocessed_filepath:)` — every line marker of one preprocessor run’s output, for a caller that asks several things of it.
- `preprocess_file_includes_common(test:, filepath:, directives_only_filepath:, fallback:, flags:, vendor_paths:, defines:, include_search:)` — the full extract-reconcile-cache path for a mockable header or a Partial header/source. Returns the reconciled `Array<Include>`.
- `preprocess_mockable_header_file(...)`, `preprocess_partial_file(kind:, ...)`, `preprocess_test_file(...)` — each extracts includes (via the method above, except the test file, which already has its list), then rebuilds the file. `kind` is `:header` or `:source`, and the Partial method also gives back the includes.
- `generate_partial_expansion(filepath:, test:, ...)` — the full-expansion pass for a Partial file, which reconciliation reads. Returns the path of the file’s own expanded lines, or `nil` if the preprocessor failed.
- `store_includes_list(...)` / `load_includes_list(...)` — the per-file YAML cache of a reconciled list.

## Reading a Line Marker

A C preprocessor flattens a file and every header it pulls in into one stream. To record which piece came from which file, it inserts *line markers*:

```
# 6 "src/module.c" 2
```

The integer is a line number in the named file. The trailing integers are flags: `1` = just entered a new file (an `#include`), `2` = just returned to the previous file, `3` = the entered file is a system header (found on a system path), `4` = implicit `extern "C"`. Walking these flags is how Ceedling attributes flattened output back to real files.

`PreprocessinatorLineMarkerIncludesExtractor` (`preprocessinator_line_marker_includes_extractor.rb`) does that walking. `LINE_MARKER_REGEX` matches a marker; it tolerates leading whitespace (`^\s*`), because `-fdirectives-only` gives an indented `#include` an indented marker. The extractor reads in binary mode — GCC output under a non-C locale carries non-ASCII bytes, and Windows `\r\n` must survive to a per-line `chomp`.

One reconciliation reads an output once. `read_markers` turns it into a list of `LineMarker` structs. Each holds a marker’s line, path and flags, and the count of that file’s lines before the next marker. Every extraction takes the list as `markers:`, and reads the output itself only without one. The preprocessor may write the same file again, so a caller hands the list on and never keeps it.

Nearly everything below depends on line markers, and a preprocessor told to drop them still succeeds. Configuration validation therefore rejects `-P` and `--no-line-commands` wherever they would reach test preprocessing: the `:preprocess` and `:compile` flags of `:test` and plugin build contexts, and the arguments of the full and directives-only preprocessor tools. `LineMarkerSuppressors` (`config/line_marker_suppressors.rb`) finds them, and `ConfiguratorSetup#validate_line_markers` reports each by its configuration path.

## Finding Every Include, Accurately

Knowing a file’s includes, and whether each is a user or system header, is harder than it sounds. An include-guarded header reached a second time through another path never reappears in the stream. So a single line-marker pass cannot be trusted as a complete top-level list.

Ceedling reconciles two things: a **bare list** of what the file depends on (undifferentiated), and an **accurate list** that categorizes each entry user or system but over-reports (it sees deep nesting). `PreprocessinatorIncludesHandler` (`preprocessinator_includes_handler.rb`) runs every pass and hands each pass’s raw output to a parser built for it. `Includes.reconcile` (`includes/includes.rb`) then intersects them. Where two headers share a filename, the line markers also say which one an `#include` entered (see [The header each `#include` entered](#the-header-each-include-entered)).

The bare list has **three contributors**, unioned and deduplicated by filepath. Each catches what the others structurally cannot.

### Bare contributor 1 — the isolated gcc dependency pass

`PreprocessinatorIncludesHandler#extract_bare_includes(test:, filepath:, search_paths:, flags:, defines:)` runs:

```
gcc -E -M -MG -MP -I"build/vendor/ceedling" -D"UNIT_TEST" -DGNU_COMPILER -nostdinc -x c "test_module.c"
```

`-M` (not `-MM`) keeps system headers in the rule, so the later intersection filters them by agreement rather than by the compiler’s guess. `-MG` treats a missing header as a to-be-generated file instead of an error. `-MP` emits a phony rule per dependency. `-nostdinc` and the vendor-only `-I` keep real project headers off the search path. Output is a make rule, not C:

```
test_module.o: test_module.c unity.h module.h \
  mock_dependency.h
```

`PreprocessinatorBareIncludesExtractor.extract_includes(make_rules)` (`preprocessinator_bare_includes_extractor.rb`) turns each phony `header:` line into a plain `Include`. The handler gates on `MAKE_RULE_MATCHER` first. No rule means the tool itself failed, since errors in the file’s own code still leave a rule. The handler then logs the tool’s output at obnoxious verbosity and returns `nil`.

Each caller handles a failure its own way. `preprocess_file_includes_common` treats `nil` as an empty list, so contributor 2’s text scan stands in. Its caller caches that result as it caches any other, so a header’s degraded list can persist until the header changes. That is a best-effort limit. Stage 4 skips caching a test file’s failed run, so the next run tries again.

Restricting search paths is not enough on its own. A preprocessor’s quoted-`#include` resolution *always* also checks the directory of the file being processed. A same-directory sibling header gets opened and recursed into regardless. So `extract_bare_includes` stages a sibling-free copy of the file into a fresh temp directory for the duration of one gcc run (`QuoteIncludeIsolator#within`), which removes the copy afterward. The temp directory is minted inside the test’s own root of preprocessed files, `preprocess/files/<test>/_t_/` (`FilePathUtils#form_test_preprocess_files_path`), and is not named after the file — both keep the path short for Windows' legacy `MAX_PATH`. Each call gets its own directory, so concurrent preprocessing of sibling files never cross-contaminates.

This pass *can* resolve an `#include` whose target is a macro, because a command-line `-D` is visible even to the isolated copy. It *cannot* see a macro another header defines: a conditional gated on `#if SOMETHING_FROM_ANOTHER_HEADER` evaluates against an undefined macro, resolves the wrong way, and drops a real `#include`.

### Bare contributor 2 — the literal text scan (#1223)

`PreprocessinatorIncludesHandler#extract_bare_includes_from_text(filepath:)` scans the file’s own text for anything shaped like an `#include "..."` or `#include <...>` line, evaluating no conditionals at all. It closes the gap above: an `#include` behind a guard the isolated pass can't evaluate still has a literal filename in the text.

The union is safe. `Includes.reconcile` still keeps an entry only if the accurate pass also reports it. The scan can restore an entry both a literal reading and a real preprocessor agree on; it cannot introduce a spurious one.

It has its own blind spot: an `#include` whose target is a macro has no literal filename to find.

### Bare contributor 3 — computed-include correlation (#1267)

`PreprocessinatorIncludesHandler#extract_computed_includes(filepath:, directives_only_filepath:)` covers the case both other contributors miss: a macro-target `#include` *and* a cross-header guard, e.g.

```c
#include "Types.h"                 // defines SOIL_MOISTURE_MAX
#if SOIL_MOISTURE_MAX > 0
#include INCLUDE_DEVICE(types2)    // -> STR(types2.h) -> "types2.h"
#endif
```

The isolated pass can't evaluate the guard; the text scan has no filename. But the accurate `-fdirectives-only` pass *does* open the header and emit an ordinary entering marker for it. The method recovers that resolution:

1. `computed_include_source_lines(filepath)` scans the raw source with `ParsingParcels#code_lines_with_num` (comments stripped, backslash continuations folded). It collects the 1-indexed line of every `#include` directive whose argument matches neither `PATTERNS::USER_INCLUDE_DIRECTIVE_FILENAME` nor `PATTERNS::SYSTEM_INCLUDE_DIRECTIVE_FILENAME` — a bare token, i.e. a macro. The line reported is the directive’s ENDING physical line (`code_lines_with_num`’s 3rd yielded value), not its first: `-fdirectives-only` attributes a consumed multi-line directive’s own entering marker to the last physical line it spans, not the first, so the two must agree on which line that is. For an ordinary single-line directive the start and end line are the same.
2. `PreprocessinatorLineMarkerIncludesExtractor#resolve_computed_includes(preprocessed_filepath:, source_basename:, source_lines:)` walks the line-marker output. It tracks `src_line`, the source line the next non-marker physical line maps to. A marker for the source file at line `n` sets `src_line = n`, and each body line of that file increments it. The file is known by its path, which the first marker with its basename gives. So `drv/sensor.h` keeps its count when it includes `cfg/sensor.h`. The macro-target directive is *replaced* by the entering marker for the header it pulled in, so it never appears as a body line — `src_line` still names that directive’s line when its entering marker (`flag 1`, another file) appears. Body lines and markers of any other file are skipped, so a header’s own nesting can't drift the count. It returns `{ source_line => resolved_path }` for every wanted line that produced an entering marker.
3. Each resolved path becomes a base `Include`.

`preprocess_file_includes_common` unions the result into `bare` right after contributor 2, guarded `unless fallback` — a header in fallback has no line-marker stream to read. The computed include is corroborated in `bare` like a literal one and still gated by the accurate list.

A computed `#include` split across a backslash continuation, of any length, correlates correctly (characterized in the integration suite alongside the single-line shape). The real limitation: computed-include resolution is unavailable for headers and Partials in fallback mode, since there is no line-marker stream to correlate against. A test file in fallback has its plain expansion, read as a best effort (see below).

### The accurate pass — directives-only

`generate_directives_only_output` runs:

```
gcc -E -I"src" -D"UNIT_TEST" -x c -fdirectives-only "test_module.c" -o "raw.c"
```

No `-dD`. Conditionals are resolved and includes followed, but macro directives and comments stay as written, and line markers show provenance:

```
# 1 "test_module.c"
# 1 "unity.h" 1
# 1 "module.h" 1
#define MODULE_LIMIT 10 // upper bound
void module_calculate(int value);
# 2 "test_module.c" 2
```

`PreprocessinatorIncludesHandler` draws two lists from its line markers:

- `extract_user_includes_preprocess(name:, filepath:, preprocessed_filepath:, markers:)` → `PreprocessinatorLineMarkerIncludesExtractor#extract_includes_from_file(path, USER, test: name, markers: markers)`. No depth limit — a user header matters however deeply it nests. `test:` lets the extractor strip the test’s own mock subdirectory off a resolved mock path.
- `extract_system_includes_preprocess(...)` → `extract_includes_from_file(path, SYSTEM, SYSTEM_INCLUDE_MAX_DEPTH, markers: markers)`. `SYSTEM_INCLUDE_MAX_DEPTH` is a literal `5` in the handler — a practical ceiling, since system headers nest deeply through their own wrappers and anything past a handful of levels is noise, not a project dependency. There is no config key for it.

`generate_directives_only_output` also strips the raw output’s comments in place (`PreprocessinatorCommentStripper`) and writes a second, marker-free compacted file (`PreprocessinatorReconstructor`). Line-to-line correspondence with the source survives comment stripping, which is what the computed-include walk depends on.

### Fallback — a plain expansion in its place

Without `-fdirectives-only`, a test file’s accurate list comes from a plain expansion, as a best effort with no guarantees. `generate_fallback_expansion_output` runs `tools_test_file_full_preprocessor` with the test’s full search paths, stand-ins included:

```
gcc -E -I"build/test/mocks/test_module" -I"src" -D"UNIT_TEST" -x c "test_module.c" -o "fallback_expansion/test_module.c"
```

A plain expansion keeps no macro directives and no comments. Its line markers still record every file the preprocessor entered. `extract_user_includes_preprocess` and `extract_system_includes_preprocess` read it exactly as they read directives-only output. Contributor 3 and `extract_entered_includes` read it too. The expansion drops runs of lines it has no use for, but it ends each gap with a `# n` marker for the file, so `src_line` resets. Nothing strips or compacts the expansion, because nothing reads its code.

Two constraints shape where it lives. The output keeps the test file’s basename, since `extract_includes` finds the start of the test file’s own lines by matching that basename against a `# 1` marker. It also sits apart from `full_expansion/`, which stage 11 writes with real mocks in place of stand-ins. Only stage 4’s test-file pass uses this mode. Headers and Partials in fallback still use the text scan described under [Caching and the Fallback Path](#caching-and-the-fallback-path).

### The header each `#include` entered

An `#include`’s text can’t always tell two headers of one filename apart. The line markers can, since an entering marker names the header its own `#include` line entered. `PreprocessinatorIncludesHandler#extract_entered_includes(filepath:, preprocessed_filepath:, markers:, user:, live:, search:)` returns those headers as `{ text => path }`. `Preprocessinator#entered_includes` gives them to reconciliation.

Only a literal `#include` whose filename two or more headers in `user` share is looked into. Mocks don’t count, since a mock’s line enters its stand-in. A file with no such filename is never read. Two questions settle the rest, in turn:

1. **Which header did its line enter?** `resolve_computed_includes` matches the literal lines to entering markers, as it matches contributor 3’s. Where one text stands on several lines, its first marker answers for it.
2. **Which header does the compiler’s search find?** The preprocessor skips a guarded header it has already read, which leaves no marker. The search looks beside the file for a quoted `#include`, then through `search`, the test’s `HeaderSearch`. The first header it finds answers, and only if the preprocessor entered it. An `#include` in a branch that is off has no marker either, so this question is asked only of those in `live`, GCC’s own list.

An `#include` that neither question settles pairs by its text. A test file and a mocked header each bring their test’s `HeaderSearch`. A Partial’s file brings none, so its skipped `#include`s are looked for beside it alone. A header or Partial in fallback has no line markers, so all of its `#include`s pair by text.

### Reconciliation

`Includes.reconcile(bare:, user:, system:, test_filepath:, entered:, &on_ambiguous)`:

- `bare` must be plain `Include` objects only. `user` / `system` are `UserInclude` / `SystemInclude` (or `MockInclude`).
- A **user** entry survives if some bare entry corresponds to it *by path* — segment-wise, honoring whichever side carries less path. Two same-basename project files in different directories stay distinct. An entry that `entered` names a header for has that header as its only candidate, provided it is one of them and no mock (`only_entered`). One that `entered` gives a nil header pairs by its text on purpose, so `on_ambiguous` isn’t called for it. Each bare entry pairs with one candidate (`pair_candidates`). The entry with the fewest candidates claims first, so a pathless `config.h` never takes the header `app/config.h` names. Ties go in bare order, which puts GCC’s entry ahead of the text scan’s. A computed `#include`’s line-marker path claims after every written text, and a repeat of an earlier entry’s path, as `drivers/foo.h` and `./drivers/foo.h` are, claims nothing. An entry takes the candidate its whole path names if that is unclaimed, else its first unclaimed candidate in `user`’s order (real preprocessor-derived priority). One file a preprocessor names two ways, as `drivers/./foo.h`, counts as one candidate. `on_ambiguous` gets the bare path, the choice, and the candidates no entry took, and isn’t called when no other candidate is left.
- A **system** entry survives if some bare entry shares its *filename* (system headers legitimately reach one basename through several real files). The kept entry is rebuilt with `include_path:` recovered from `bare` via `best_bare_match`, so `<sys/stat.h>` renders as written, not collapsed to `<stat.h>`. Entries that would render as the same `#include` line keep only the first. GCC’s own `<stdint.h>`, for one, is a wrapper that does `#include_next <stdint.h>`, so the line-marker walk reports the name at two paths. The first is the header the file named.
- A matched user entry renders filename-only by default. A resolved-fuller-path candidate (`#include "Types.h"` resolving to `src/Types.h`) would not be found through `-Isrc` if rendered verbatim, and a unique basename finds the right file wherever the header's own directory is a search path. A header reached only through a directory below a search path, as `"drivers/foo.h"` is with `-Isrc`, renders filename-only too. The reconciled list records which headers a file includes. A file generated from it includes each one again by a spelling that reaches its header through the test’s search paths (`Include#spelled_by`): a Partial, CMock’s copy of a header under `:treat_inlines: :include`, and the runner. An `#include`’s spelling is the text it names its header by, as [Finding a test’s headers](../test_invoker/PIPELINE.md#finding-a-tests-headers) explains. A header no search path reaches by any spelling is written by its absolute path, which reaches it from wherever the generated file lives. That holds for a header the preprocessor entered, and for the header a text scan's `#include` names beside its file. It is the case for `lib/config.h`, beside `lib/motor.h`, when `config.h` reaches `src/hw/config.h` first. A header in the build root keeps its text instead, since the compiler’s own search paths reach it. When two or more matched user entries in the same reconciliation share a basename — a genuine collision, e.g. `#include "hw/config.h"` and `#include "app/config.h"` in one file — each renders instead with the shortest trailing-path suffix of its own real, resolved `filepath` that’s unique among the colliding group (`disambiguating_user_include_path`), growing past the first directory level only if that’s still ambiguous. This never reaches further than the colliding files' own real containing directories, so it never risks a spelling Ceedling’s own search paths can't find.
- A matched mock entry takes the text of the first bare entry that names it, anchored by `test_filepath` (`as_written`). CMock and the runner name the mock by it. GCC’s entry comes first. It holds the `#include` as written, less a leading `./`, or a macro’s expansion. The candidate is the mock’s place below its mirror root, from the stand-in pass 2 entered, which can carry folders the `#include` never wrote. A bare entry carrying more path than its candidate is a computed `#include`’s line-marker path, which wrote no text, so the candidate stays.
- `test_filepath` anchors a bare entry’s own `..` and names the one file an `on_ambiguous` message should point at.

`Preprocessinator#reconcile_includes(bare:, user:, system:, test_filepath:, entered: {}, search: nil, drop_mocked: true)` is the shared merge step. It calls `Includes.reconcile`, logs a `NOTICE` on each ambiguity through `Loginator#log_once`, and — when `drop_mocked` — runs `Includes.sanitize!` to drop a header whose mock, as `MockNaminator` names it, is also present. The `NOTICE` gives an example `#include`, checked against `search`, the `HeaderSearch` of the file’s compile. A Partial’s file brings none, so its example comes without advice on search paths. Two call sites use it, each owning its own bare source and caching:

- `preprocess_file_includes_common` — mockable headers and Partials. `drop_mocked: true`.
- `test_invoker/test_includes_reconcilinator.rb`, stage 4’s third pass — the test file itself. `drop_mocked: false`, because a test’s own `#include` of a mock is deliberate. Its bare source is stage 4’s own list with the same text and computed supplements (`supplement_with_text_includes`, `supplement_with_computed_includes`), except when its second pass failed, when it is GCC’s list alone. Its accurate lists and its `entered` headers come from directives-only output, or in fallback from the plain expansion.

The reconciled list is also cleaned of any self-reference (`clean_self_reference`, normalized-path comparison). `Includes.sanitize!` keeps a pathless entry beside a same-named one with a folder. In a bare, scanned or reconciled list each is an `#include` as written or the header it reached, and the two can name different headers. Only a Partial’s remapped list drops the pathless one (`Includes.drop_shadowed!`), since fallback can hold an `#include` as written beside the header it resolved to.

## Expanding a File in Full

A separate pass expands every macro in a Partial file, since a project macro can hide a decorator, a call or a type attribute (`#define PRIVATE static`). Partial reconciliation reads the result (see `partials/README.md`). `Preprocessinator#generate_partial_expansion` runs `tools_test_file_full_preprocessor`:

```
gcc -E -I"src" -D"UNIT_TEST" -x c "test_module.c" -o "out.c"
```

The pass writes two files. GCC’s raw output stays whole under `full_expansion/`, since its line markers name every header the file entered, and stage 6 or 7 registers those headers as dependencies. The file’s own lines go under `expanded_code/` as plain code, which reconciliation parses. A nonzero exit doesn’t raise. Both files are removed and the method returns `nil`, so an earlier run’s expansion never passes for this one’s, and reconciliation has nothing to read.

Every stale Partial file gets this pass, with no attempt to detect a hiding macro first. A sound check would fire on nearly every module, since even `bool` from `stdbool.h` is a macro.

All three runs share one private runner, `run_preprocessor(tool, filepath, output, flags:, include_paths:, vendor_paths:, defines:)`. It builds the command for whichever tool the caller names, with the file’s own search paths ahead of vendor paths, and sets `boom: false`. Each caller then handles a failure its own way.

Directives-only output still shows `PRIVATE void module_calculate(void)`; full-expansion output shows `static void module_calculate(void)` with the `#define` gone.

## Putting a File Back Together

Raw preprocessor output is not a self-contained C file. `PreprocessinatorFileAssembler` (`preprocessinator_file_assembler.rb`) runs the invocations above and stitches the output back. For the stitching it uses `PreprocessinatorReconstructor` (`preprocessinator_reconstructor.rb`), which walks the flattened stream by line marker and keeps only lines belonging to the file being reconstructed:

```
# 1 "some/file/we/do/not/want.c" 5
some_text_we_do_not_want();
# 11 "path/do/want.c" 99999
some_text_we_do_want();
# 3 "some/other/file/we/ignore.c" 5
ignored_text();
```

leaves only `some_text_we_do_want();`. `PreprocessinatorFileAssembler` then places the file’s own original `#include` directives — drawn from the reconciled list — back at the top, ahead of the recovered body.

The walk counts the file’s lines between its markers. In full expansion, one source line can come out as several physical lines: GCC re-marks the same line number to continue it, as with a dangling `;` after a system typedef. A line whose count equals the count at the file’s last marker is therefore joined onto the line before it. Two rules keep that join from gluing lines that were never one:

- A directive is never joined to a neighbor. The preprocessor writes each directive it keeps on a line of its own, such as a mid-line `_Pragma()` between two markers for the same source line.
- Directives-only output expands no macros and never wraps a line, so its readers pass `rejoin: false` and nothing is joined.

A reassembled header reuses the original header’s include guard when it has one (`extract_include_guard`), so the copy and the original are recognized as the same header wherever both are reachable. The guard is the first `#ifndef X` followed by `#define X`, searched for in the header’s code alone, comments and blank lines left out, within its first 2,048 bytes (`INCLUDE_GUARD_SCAN_BYTES`). A long license comment ahead of the guard doesn't hide it, and the limit keeps a `#ifndef`/`#define` default deep in a `#pragma once` header from passing for one. A header with no guard gets a generated one.

## Comments and Why They Go First

Later steps read macro definitions and marker macros straight out of preprocessor output. A stray comment that resembles a directive would be mistaken for one. `PreprocessinatorCommentStripper` (`preprocessinator_comment_stripper.rb`) removes comments before any such reading, using `CCommentScanner`. `ParsingParcels` removes comments from the lines it gives. Both find them with `CComments` (`lib/ceedling/c_comments.rb`), one walk from left to right that takes each string and character whole, so a `//` or `/*` inside one never counts as a comment. A removed multi-line comment is replaced by the same number of blank lines, so every later line-number calculation stays correct.

## Finding Where a Snippet Came From

`PreprocessinatorCodeFinder` (`preprocessinator_code_finder.rb`) traces a piece of already-preprocessed text back to its original line. It finds the last line marker ending at or before the text and counts the newlines after it. One read of a file serves every piece searched in it. Ceedling’s Partials feature uses this to point a copied-out function at its true source location.

## Caching and the Fallback Path

Running a real preprocessor is expensive and files rarely change. `PreprocessinatorIncludesHandler` owns a per-file YAML cache of reconciled lists (`write_includes_list` / `load_includes_list`, keyed by test and filepath, guarded by a per-file `Mutex`). A corrupt cache raises a `YamlLoadException` wrapped with a clear message. Callers gate every cache use behind their own `DependencyTracker` staleness check.

When a real pass is impossible — the toolchain lacks `-fdirectives-only` (older Apple Clang releases ignore it and warn), or a specific invocation fails — Ceedling falls back to a text scan of the original file, guided by `CPreprocessorConditionals` (`c_preprocessor_conditionals.rb`), which tracks `#ifdef` / `#ifndef` / `#if` / `#elif` / `#else` / `#endif` well enough to skip text real conditional compilation would exclude. `PreprocessinatorIncludesHandler#extract_{user,system}_includes_from_text(name:, filepath:, defines:)` are the fallback counterparts of the directives-only extractors. Fallback is per file: `generate_directives_only_output` returning `nil` for one file drops that file alone to the text path (`directives_only_filepath.nil?` → `fallback` true), while others use the accurate path. A test file in whole-run fallback reads its plain expansion first (see [Fallback — a plain expansion in its place](#fallback--a-plain-expansion-in-its-place)), and drops to the text path only if that expansion fails. Fallback is a best effort with no guarantees, and computed-include resolution is unavailable on the text path.

## Executable Specification

`spec/integration/includes_extraction_spec.rb` is the executable specification of everything above. Each example lays a small C tree on disk, runs the real Preprocessinator graph against real GCC (no `ceedling` build), and asserts the reconciled, rendered list — across accurate and fallback modes, every guard shape, the mock filter, same-basename collisions, and the computed-include matrix. `spec/integration/test_includes_extractinator_spec.rb` does the same for a test file’s stage 4, running each scenario with directives-only output and again in fallback. The unit specs under `spec/units/preprocess/` cover each parser’s branching in isolation.
