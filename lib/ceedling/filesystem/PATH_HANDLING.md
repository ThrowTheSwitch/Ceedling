# Path Handling

Ceedling spells every path one way, compares places by whole directories, and places every build file by its source's path from the project root. Three guarantees follow. No build file lands outside the build root. No two inputs share one build file. A build file's own path leads back to exactly one input.

This document is for developers and coding agents changing code that reads, compares, collects, or places paths. It begins with orientation and ends with detail. The orientation explains why paths need one spelling, the rules that govern them, the modules involved, and the invariants a change must keep. The later sections trace each rule to its methods, data structures, and specs.

## Orientation

### Why paths need one spelling

A project names one place in many spellings. A `:paths` entry may read `src/**`, `./src/**`, `../app/src/**`, `~/sdk/include`, `C:\Keil_v5\Include`, or a path through a symlink. Collection returns files relative to the working directory. Some lookups use absolute paths.

Comparing these spellings as text gives wrong answers in two ways. Two spellings of one place compare unequal. A text prefix also suggests containment where there is none. The text `..` begins `../../../Keil_v5/Include`, yet that directory lies far outside `..`.

An `#include`'s spelling, the text it names a header by, is a separate idea. [Finding a test's headers](../test_invoker/PIPELINE.md#finding-a-tests-headers) defines it.

Placement poses a second challenge. Same-named sources live in many directories. Some lie outside the project or on another drive. Each build file needs a place that belongs to its source alone and still lies inside the build root.

### The rules

Five rules govern path handling. Each later section expands one of them.

1. **One spelling.** Intake spells each path once. The spelling is relative to the working directory, with `~` expanded and the symlinks of its existing part resolved. A path with no relative form stays absolute. `ProjectPaths.canonical` produces it.
2. **Containment by directory.** A path lies within a root only when the root is one of its whole ancestor directories. `Matchinator.contains?` and `Matchinator.subpath_below` answer this. One path's text starting with another's does not. `build2/x` starts with `build` and lies outside it.
3. **Placement by project path.** A build file sits below its build output root at its source's own directory path from the project root. `BuildSubpath.encode` writes that path so it never climbs or goes absolute. `..` becomes `_up_`, another drive goes under `_abs_` or `_unc_`, and Ceedling's own installed files go under `_ceedling_`. A file below a long configured root takes the root's short `_<name>_<hash>` marker in place of the root's location, and keeps its path below the root.
4. **Exact inversion.** `BuildSubpath.decode` turns a build subpath back into the source's path, reading a root marker through the same table of shortened roots. A lookup from a build file therefore finds its source by exact path before it ever falls back to matching by name.
5. **Collection leaves out the build.** Collection never returns the directories Ceedling creates. A glob based above the build root returns nothing from it. Configuration refuses a build root that holds the project.

### The project root

The project root is the working directory. It is where `ceedling` runs, and every relative path in configuration resolves against it. Mixins also search the project file's directory, but resolved paths are still relative to the working directory. `ProjectPaths.working_dir` is that directory with its symlinks resolved.

`WorkingDir` reads the working directory once and remembers it. A build resolves paths against it tens of thousands of times, and each read from the operating system costs tens of microseconds on macOS. Ceedling code changes directory only through `WorkingDir.chdir`, which forgets the remembered directory as it enters its block and again as it leaves. Paths resolved inside the block resolve against the new directory, and paths resolved after it against the old one. The Dependencies plugin's commands and `FileSystemWrapper#cd` go through it. A plain `Dir.chdir` leaves the remembered directory unchanged. The spec suite's `spec/support/working_dir_tracking.rb` forgets it on every `Dir.chdir`, because specs change directory in-process.

### Code organization

The path modules sit in `lib/ceedling/filesystem/`, whose [README](README.md) lists every file there. Most are pure module functions with no DIY dependency, so the launcher in `bin/` can use them too. Paths below are relative to that directory.

| File | Module or class | Role |
| --- | --- | --- |
| `project_paths.rb` | `ProjectPaths` | Spelling, absolute and relative forms |
| `../paths/matchinator.rb` | `Matchinator` | A path's segments, trailing matches, and containment |
| `../paths/listed_path.rb` | `ListedPath` | Which paths are one file: `ProjectPaths.absolute` without its trimming, since a space can begin a filename |
| `../paths/path_list.rb` | `PathList` | An ordered list that holds each file once, by place. Collections of files are of this class, as `../paths/README.md` says |
| `../paths/collection_index.rb` | `CollectionIndex` | The files of one collection, found by name or by place |
| `../paths/collection_indexes.rb` | `CollectionIndexes` | The index of each collection a finder uses, rebuilt when the collection changes |
| `working_dir.rb` | `WorkingDir` | The working directory, read once, and the one way to change it |
| `build_subpath.rb` | `BuildSubpath` | Encoding a directory into a build subpath and back |
| `build_roots.rb` | `BuildRoots` | Which long configured roots build paths shorten, and each one's marker |
| `path_spellings.rb` | `PathSpellings` | A place's listed and real spellings, and distances between places |
| `path_exclusions.rb` | `PathExclusions` | The three kinds of exclusion collection applies |
| `path_mirror.rb` | `PathMirror` | A file's subdirectory below the most specific containing root |
| `path_matcher.rb` | `PathMatcher` | Resolving `..` in a query, and finding a query's matches in a collection |
| `destination_collision.rb` | `DestinationCollision` | Stopping a build when two inputs map to one output |
| `file_path_collection_utils.rb` | `FilePathCollectionUtils` | Collecting `:paths` directories and `:files` revisions |
| `file_path_utils.rb` | `FilePathUtils` | Test names and every build file's path |
| `test_build_layout.rb` | `TestBuildLayout` | Each test's own build directories, and which test's a build path lies in |
| `file_finder.rb` | `FileFinder` | Finding a build file's input from the build file's path |
| `../config/build_root_policy.rb` | `BuildRootPolicy` | What a build root may be, and what Ceedling creates in it |
| `../config/configurator_builder.rb` | `ConfiguratorBuilder` | Building collections with the exclusions applied |
| `../test_invoker/mock_locator.rb` | `MockLocator` | Where a mock is generated and how its test reaches it |

### Invariants

Every change to path code must keep these invariants. Specs pin each one.

- A build file lies below the build root. No subpath holds `..` or begins at a filesystem root.
- Two distinct inputs never share one output. `DestinationCollision` stops the build when they would.
- `BuildSubpath.decode( BuildSubpath.encode( dir, roots: t ), roots: t )` returns `dir` in intake's spelling, for any table `t`, including none.
- A collection holds each place once, however many entries or spellings reach it.
- No test's own build directory lies inside another's. No test name holds `_t_`, so the first `_t_` below a per-test base ends a name.
- `ProjectPaths`, `Matchinator`, `BuildSubpath`, and `BuildRoots` never depend on DIY objects or configuration. A table of roots is passed in.
- A comparison of where files are folds case on Windows only. Stored spellings never change case.

## Spelling paths: `ProjectPaths`

`ProjectPaths` gives every path one spelling. Its functions are pure over strings except where noted. The ones that read the disk say so.

### Functions

| Function | Result | Reads disk |
| --- | --- | --- |
| `working_dir` | `Dir.pwd` with symlinks resolved, remembered by `WorkingDir` | Once |
| `standardize(path)` | Trimmed, `/`-separated, no trailing separator, `~` expanded, `+:`/`-:` decorator kept | No |
| `absolute(path)` | Absolute, with `.` and `..` resolved against `working_dir`, drive letter upper case | No |
| `real_absolute(path)` | `absolute` with the symlinks of its longest existing prefix resolved | Yes |
| `canonical(path)` | `relative( real_absolute( path ) )`, the intake spelling | Yes |
| `relative(absolute)` | Relative to `working_dir`, `.` for the directory itself, absolute when no relative form exists | No |
| `same?(a, b)`, `starts_with?(path, prefix)` | Text comparison that folds case on Windows | No |

### Standardizing

`standardize` is the first step for any path read from configuration or the command line. It trims whitespace and converts backslashes. It drops trailing separators but keeps a bare root such as `/` or `C:/`. It expands `~` and `~/…` to `Dir.home`, also after a `+:` or `-:` decorator. A `~user` path stays literal and names a directory called `~user`. `FilePathUtils.standardize_in_place` applies it across configuration. `bin/path_validator.rb` applies it in the launcher.

### Absolute form and its memo

`absolute` resolves a path without touching the disk. A path that is already clean and absolute returns unchanged through `clean_absolute?`. Any other result is memoized per `[working_dir, Dir.home, path]` and frozen. A build asks for the same few roots thousands of times, so the memo keeps placement and lookup cheap. A `~user` path is prefixed with `./` before `File.expand_path`, so Ruby never reads it as a user's home.

### Canonical form

`canonical` is the spelling intake records. It resolves symlinks only along the longest existing prefix, through the private `real`. A path that does not exist yet keeps its missing tail as written. Collection resolves each entry's base this way. It never resolves every directory a glob yields, since an `#include` reaches a directory by its listed spelling.

## Comparing paths: `Matchinator`

`Matchinator` tells how one path matches another, always by whole segments. Its functions are pure over strings, so a place reached through a symlink matches only by the spelling given.

| Function | Result |
| --- | --- |
| `segments(path)` | Segments split on either separator, `.` and empty segments dropped |
| `trailing?(path, text)` | Whether `path` ends with the segments of `text` |
| `ends_with?(segments, tail)` | The same for paths already split |
| `contains?(dir, path)` | Whether `dir` is `path` or a directory above it |
| `subpath_below(dir, path)` | The path from `dir` down to `path`, `''` for `dir` itself, nil for outside |
| `generated?(path, generated_roots)` | Whether `path` lies in any of the roots, a nil root being none |

### Letter case

Each comparison takes its rule for letter case as `key:`.

- `KEY`, the default, is `PathSpellings.key`, which folds case on Windows only. It suits a question about where a file is.
- `EXACT` keeps case. `PathMatcher` uses it, since a query names a file as the user wrote it.
- `FOLD` drops case everywhere. A Partial's original is recognized by it.

### Containment

`subpath_below` compares absolute forms at a `/` boundary. `src` therefore never contains `src2`. The path it returns never holds `..` and is never absolute. `PathMirror.containing_subdir` builds on it and picks the shortest path, which is the most specific containing root.

### Generated files

`generated?` asks about the roots its caller names, since what counts as generated depends on the question. A preprocessing pass that runs before the mocks and Partials are written leaves out of its dependencies whatever lies below the build root or the test's own mock root, which `:cmock` ↳ `:mock_path` can place outside the build root. A project header kept elsewhere below `:mock_path` stays a dependency.

## Placing build files: `BuildSubpath`

`BuildSubpath` turns a source's directory into the subpath its build files take below a build output root. The subpath is the directory's path from the project root, rewritten so it never climbs and never goes absolute.

### Markers

Marker segments stand for what a relative path cannot hold. One more, `_t_`, closes a test's name in the test's own build directories.

| Marker | Stands for | Example directory | Encoded subpath |
| --- | --- | --- | --- |
| none | A directory inside the project | `src/drv` | `src/drv` |
| `_up_` | One `..` segment | `../shared/src` | `_up_/shared/src` |
| `_abs_` | A path with no relative form, on another Windows drive | `D:/sdk/inc` | `_abs_/D/sdk/inc` |
| `_unc_` | A Windows UNC share | `//server/share/inc` | `_unc_/server/share/inc` |
| `_ceedling_` | A file Ceedling ships, from the running installation, outside the project | `<installation>/plugins/fff/src` | `_ceedling_/plugins/fff/src` |
| `_<name>_<hash>` | A long configured root (see [Shortened roots](#shortened-roots)) | `../../../Keil_v5/ARM/CMSIS/Include/os` | `_Include_3F2A91C0/os` |
| `_t_` | The end of a test's name below a per-test base (see [Each test's own root](#each-tests-own-root-testbuildlayout)). `TestBuildLayout` writes it, and `encode` never does | Test `test/test_c`'s own root | `test/test_c/_t_` |

The project root itself encodes as `''`. Its files sit directly below the output root.

### Shortened roots

A long configured root adds its whole location to every build path below it. A vendor's include directory far outside the project climbs with a chain of `_up_` and then spells its whole path, and a source root nested deep inside the project spells every directory above it. No build step reads that text: nothing compiles or preprocesses a file in an encoded directory, and every tool reads the original source. Only the file's basename must stay literal.

`BuildRoots.table(roots)` decides which roots give way to a marker.

- **The roots** are `collection_build_roots`, the canonical bases of `:paths` ↳ `:source`, `:include`, `:test`, and `:support` with globs stripped, which `ConfiguratorBuilder#collect_build_roots` takes through `collect_mirror_roots`. `TEST_INCLUDE_PATH()` directories, `:files` entries, and the search paths a test's `#include`s imply for `:files` headers are not roots.
- **Outermost only.** A root inside another root is dropped, so a whole tree shares one marker and keeps its structure below it.
- **Shorter only.** A root is shortened only when its marker is shorter than its encoded spelling. A marker is `_`, the root's own directory name with any leading `_` dropped (or `root`), `_`, and 8 upper-case hexadecimal digits of SHA-256 of the root's encoded release spelling, case-folded on Windows. That is 10 characters more than the name, so `src` never shortens, and a climbing or deeply nested root always does. The decision depends only on the root's spelling, so it holds from run to run and changes only when the root does.
- **Collisions.** `BuildRoots.collisions` finds two roots that would share a marker, and `collect_build_roots` stops configuration naming both.
- **Traceability.** `FilePathUtils#publish_build_roots` writes each marker and its root to `<build_root>/build_roots.yml`, or removes the file when no root is shortened. `Setupinator` calls it only for a command that builds, so a command that lists files can run beside a build. Each marker is also logged at DEBUG, which `--debug` shows for any command that loads the project.

`FilePathUtils#build_roots` builds the table once per configured list and passes it to every placement. ReportGenerator's gcov exclusions match each `.gcno` path through `FilePathUtils#expanded_build_path`, which writes each marker back as its root's encoded spelling, so a pattern written against a full build path still matches.

### Choosing a marker

`encode(path, roots:, release:)` decides in a fixed order. It first asks whether the path lies outside the working directory by containment. If so and the path lies in one of `INSTALLED_DIRS`, the file is Ceedling's own and goes under `_ceedling_`. Next, a path below a shortened root of `roots` takes the root's marker, followed by its path below the root. `INSTALLED_DIRS` are the `assets`, `bin`, `lib`, `plugins`, and `vendor` directories of `INSTALLATION_ROOT`, the directory above `lib/`. Otherwise, if the relative form is still absolute, the path takes `_abs_` or `_unc_`, and failing that each `..` becomes `_up_`. Without a table, no root is shortened.

`_ceedling_` keeps Ceedling's own files short and stable. A gem installation can sit many directories away from a project. Without the marker its plugin sources would encode as a long chain of `_up_` segments that changes with every install location. A Ceedling copy vendored inside the project lies within the working directory, so it encodes by its ordinary path. A project may also sit inside a Ceedling checkout, as the system specs' projects do. Its sibling directories lie outside `INSTALLED_DIRS`, so they encode by `_up_` like any other.

### Escaping a marker-named directory

A real directory named like a marker gains one leading `_`. `MARKER_NAMED` matches `_up_`, `_abs_`, `_unc_`, and `_ceedling_`, already led by any number of `_`, in any case. `ROOT_MARKER_NAMED` matches anything shaped like a root marker, `_` led and ending in `_` and 8 hexadecimal digits, such as a date-stamped `_v_20240101`. An escaped name always begins with `__`, and a root marker never does. So `src/_up_/x` encodes as `src/__up_/x`, and `src/__abs_` as `src/___abs_`. `decode` strips one leading `_` from a marker-named segment that begins with `__`. The match ignores case because macOS and Windows file systems fold case, so `_UP_` and `_up_` can name one directory there.

### Test and release spellings

A test build escapes one more name, since `_t_` (`OWN_SEGMENT`) closes a test's name below each per-test base. `encode` and `decode` take `release:`, false by default.

- **A test build** escapes each segment of the release spelling that `OWN_NAMED` matches, `_t_` led by any number of `_`, in any case. A test at `test/_t_/test_c.c` is therefore named `test/__t_/test_c`, and its source `src/_t_/foo.c` builds to `…/_t_/src/__t_/foo.o`. No marker `encode` writes matches `OWN_NAMED`, so the escape is a layer over the release spelling, and `decode` takes it off first. The escape applies wherever `BuildSubpath` places a file. A mock or Partial mirrors its header's directory below the test's root as it is, so its root's `_t_` still comes first.
- **A release build** has no per-test directories and keeps such a directory as it is. `src/_t_/foo.c` builds to `build/release/out/src/_t_/foo.o`. `FilePathUtils` places release objects and dependencies files, and `FileFinder` decodes a release object, with `release: true`.

`BuildRoots` hashes a root's release spelling, so test and release builds, which share one table, give a root one marker.

### Decoding

`decode(subpath, roots:, release:)` inverts `encode` exactly. A leading segment shaped like a root marker (`ROOT_MARKER`) becomes the root the table holds for it, joined with the rest. A marker the table doesn't hold, left by a build with other roots, decodes to nil. A leading `_ceedling_` joins the rest to `INSTALLATION_ROOT` and returns it relative to the working directory. A leading `_unc_` rebuilds `//server/share/…`. A leading `_abs_` rebuilds `D:/…` from its drive segment. Any other subpath maps each `_up_` back to `..` and unescapes the rest.

### Memo

`of_directory(dir, roots:)` memoizes `encode` per working directory, table digest, and directory behind a Mutex. A build places many files from each directory, and build threads share the memo.

## Placement rules: `FilePathUtils`

`FilePathUtils#form_build_subpath(file, generated_roots:)` is the one placement rule. Every object, preprocessed file, dependencies file, and list file takes its subpath from it.

### The rule

The rule has three cases, tried in order.

1. A file below one of the caller's `generated_roots` mirrors below that root. These roots are the test's own mock and Partials roots, from `TestBuildLayout#generated_roots`. A mock's object therefore keeps the mock's own subdirectory below the test's own output root.
2. A file elsewhere below the build root lands flat. These are vendored framework sources and runners, which never share a basename within one test.
3. Any other file lands at `BuildSubpath.of_directory( File.dirname( file ), roots: build_roots )`. That keeps a space that begins a directory's name, as `ListedPath` does, so an object leads back to its own source.

In test `test/drivers/test_uart`, the source `src/drivers/uart.c` builds to `build/test/out/test/drivers/test_uart/_t_/src/drivers/uart.o`. A release builds it to `build/release/out/src/drivers/uart.o`. The source `../shared/crc.c` builds to `…/_up_/shared/crc.o`.

### Forming paths

`build_filepath(file, root:, ext:, generated_roots:)` joins the output root, the subpath, and the basename with the new extension. It checks each formed path's length through `FileWrapper#check_path_length`, which reports a path once however often it is formed.

`mirror_build_objects(files, root:, ext:, generated_roots:)` maps a list of sources at once. It first drops duplicate sources by absolute path, since one file can reach a list under two spellings. It then calls `validate_distinct_build_files!`. That method uses `DestinationCollision.find` and `DestinationCollision.raise_for` to stop the build when two sources would build to one file. The message reads "`a` and `b` would build to the same file `x`. Rename one, or move it to its own directory."

These callers use the rule.

- `form_test_object_filepath` and `form_test_build_objects_filelist` place test objects below `build/test/out/<test name>/_t_/`, the test's own output root.
- `form_release_build_objects_filelist` and `form_release_dependencies_filelist` place release objects and their `.d` files.
- `form_release_dependencies_filepath` mirrors a release object's own subpath below the release dependencies directory.
- `preprocessed_file_subpath` places preprocessed headers and sources below each test's preprocessing directories.
- The gcov and Bullseye plugins call `form_test_object_filepath` with their own context. Their untested sources land below `build/<plugin>/out/` by the same rule.

### Test names

A test's name is its path from the project root without its extension. `form_test_name(filepath)` is `BuildSubpath.encode( filepath.ext( '' ) )`, with no roots table, so a test name never shortens. The name places the test's build output, results, runner, mocks, preprocessing, and logs. Below each per-test base, `_t_` closes the name (see [Each test's own root](#each-tests-own-root-testbuildlayout)). `test/unit/test_foo.c` is named `test/unit/test_foo`. A test at `../tests/test_x.c` is named `_up_/tests/test_x`. `TestBuildValidations` stops the build through `DestinationCollision` when two tests share a name.

### Each test's own root: `TestBuildLayout`

`TestBuildLayout` composes every per-test directory, and is the one place that does. A test's name is a path, so `<base>/<name>` alone can't keep tests apart. `build/test/mocks/test/test_c/test_x/` would be both test `test/test_c/test_x`'s mock directory and the folder `test_x` below test `test/test_c`'s. Each kind of per-test file therefore has a base every test shares, and a test's root of that kind is `<base>/<name>/_t_`. No name holds `_t_`, since a test build's `BuildSubpath` spelling escapes a directory named like it (see [Test and release spellings](#test-and-release-spellings)).

| Kind | Base |
| --- | --- |
| `:mocks` | `:cmock` ↳ `:mock_path`, with mocks enabled |
| `:partials` | `build/test/partials`, with Partials enabled |
| `:preprocess_includes`, `:preprocess_files`, `:build_directives` | `build/test/preprocess/includes`, `…/files`, `…/build_directives` |
| `:out`, `:dependencies` | `<build_root>/<context>/out` and `…/dependencies`, such as `build/gcov/out` |

- `root(kind, name, context:)` gives `<base>/<name>/_t_`, or nil for an empty name or a disabled feature. It checks the root's length once, as a directory's, through `FileWrapper#check_path_length`. Every per-test path gains these 4 characters.
- `file(kind, name, subpath, context:)` gives a file below a root.
- `generated_roots(name)` gives the enabled Partials and mock roots.
- `locate(path, context:)` gives the name of the test whose root holds the path, or nil. Below a base, the first `_t_` ends the name exactly, so no table of test names is needed.
- `subpath(path, kind:, name:)` gives the path below one test's root of a kind with no build context, or nil.

`FilePathUtils` forms each test's directories, its object and dependencies files, its preprocessed files, and its stand-in headers through it. A test's executable and linker map sit in its own output root with its objects. `form_test_build_path( nil, context: )` and `form_test_dependencies_path( nil, context: )` give the context's base, where a plugin's own sources outside any test build. `FileFinder` scopes its mock and Partial searches to a test's roots, and `IncludeFactory` strips a mock `#include`'s leading root through `subpath`. `TestBuildPlanner` asks `FilePathUtils#generated_roots` for the roots a test's mocks and Partials mirror their objects from. Every other stage reads a test's directories from `Testable#paths`. Runners, results, logs, and artifacts are files named by a test's basename below the directories of its name, which can't collide, so they stay outside the layout.

### The Dependencies plugin

The Dependencies plugin places objects by a different root. `Dependencies#prepared_object` takes the source's subdirectory below the dependency's own `:source` path through `Matchinator.subpath_below`. A dependency builds from its own tree, so its project root is that tree.

## Mocks: `MockLocator`

Mocks keep placement relative to their include root, not the project root. CMock's folder semantics need it. The test's search path `-I build/test/mocks/<test>/_t_`, its mock root, must resolve `#include "drv/mock_gpio.h"` as written. A mock's identity, its CMock symbols and runner entries, also comes from that path.

`FileFinder#resolve_mock` finds the mocked header through the test's `HeaderSearch`, joining each search path with the `#include`'s path as the compiler does. It then takes the header's subdirectory below the most specific root of `collection_mirror_roots_headers` through `PathMirror.relative_subdir_from_clean_roots`. Containment is by whole directories, so a header outside every root yields `''`. Its mock then lands flat in the test's mock directory, or at the path its `#include` folder writes, as for a `:files` ↳ `:include` header outside every `:paths` root.

`MockLocator#placement(mocks_root:, subdir:, include_path:)` returns a `MockPlacement` struct with four fields.

- `folder` is the `#include` text's directory when `:cmock` ↳ `:mock_name_include_folder` is on, otherwise nil.
- `directory` is where the mock's files are generated.
- `root` is the mock path CMock is configured with. CMock writes the mock at `folder` below it, which leads to `directory`.
- `reach` is the search path from which the test's `#include` text reaches `directory`.

An `#include` folder that climbs with `..` needs one more step. `written_spot` places the mock below `mocks_root/_up_/…` and sets `reach` to an anchor of `_up_` segments. The `#include` then climbs from that anchor back down to the mock, and the mock never leaves the test's mock directory. `MockLocator#search_directories` gives the test `[directory, reach].uniq` as search paths. `StandinHeaderinator` creates `reach` when it lies outside `directory`.

## Finding inputs from build files: `FileFinder`

A lookup from a build file inverts placement exactly. It finds the input by path before it matches by name, so a same-named file elsewhere never interferes.

Every lookup in one of the project's collections goes through that collection's `CollectionIndex`, so it reads only the files that share the name sought. `FileFinder` and `IncludePathinator` each hold a `CollectionIndexes`. It builds an index at the first lookup, and again when the collection no longer matches the paths its index was built from. An index gives its files in the collection's order, so the first match is the one a read of the whole collection would give. An absolute query, and the listing of one test's own generated files, are still read whole. A name that isn't found is then sought in another letter case, which reads the whole collection. With `:use_assembly` on, a C source's lookup tries an assembly name first, so it makes that read too.

`mirrored_query(filepath, release:, test:, context:)` turns an object path into a source query.

1. A path outside the build root is a source-tree query, from an `#include` or from the lookup by name of a `TEST_SOURCE_FILE()` entry. `header_root_relative_query` handles it. `TestSourceFileLocator` weighs that lookup's answer against the entry's own path (see `test_invoker/PIPELINE.md`).
2. Inside the build root, `placement_root` names the release output root or the test's build path.
3. The subdirectory below that root is decoded by `BuildSubpath.decode` with `FilePathUtils#build_roots`, in the release spelling for a release object, and joined with the basename. The query is marked exact. A marker no root holds falls back to the bare basename.

`find_compiled_input` tries an exact query first through `exact_file`. `exact_file` asks the collection's `CollectionIndex` for the file at the query's absolute path. A tail match by trailing segments follows only when the exact query misses. It also serves a query that is not exact, such as an object below a third-party plugin's build root that placement does not know.

`test_context_of(filepath, context)` recovers a test name from a build file's path through `TestBuildLayout#locate`. A source-tree query, from an `#include` or `TEST_SOURCE_FILE()`, recovers none. The mock and Partial searches look only below a known test's own roots, so such a query never finds another test's generated files.

A name with a mock's form, or with the Partial prefix, may also be a hand-written source's, linked through `TEST_SOURCE_FILE()`. A miss among the test's own generated files therefore falls through to `find_compiled_input`. A miss of both complains of the generated file, by the name the generated search sought.

A generated runner is known by its test. Where a lookup knows the test, only `<test>_runner` names a runner, so a test or a source with a name of that form is found as itself (`runner_name?`). Where it knows none, any name of the form `test_*_runner` does.

`header_root_relative_query(filepath)` correlates a header with the source beside it. Headers and sources often sit below different roots, such as `include/` and `src/`. The query is the header's subdirectory below its root in `collection_mirror_roots_include`, so `include/drv/gpio.h` looks for a source whose path ends in `drv/gpio`. `Partializer` uses the same roots for module sources.

## Collecting paths: `FilePathCollectionUtils`

Collection turns `:paths` entries into directories and `:files` revisions into files. Each place is collected once and spelled through its entry's real base. Exclusions are judged by distance between places, never by text.

### Spellings and distance

`PathSpellings` holds the tools collection compares with. `PathSpellings.of(paths)` is the Set of both spellings of each path, absolute and real, as compared. `PathSpellings.key` folds case on Windows only. `PathSpellings.through_real(paths, base)` respells paths found below `base` through `base`'s real path, so a project reached through a symlink never collects one directory twice. `PathSpellings.nearer(spellings, spelled)` walks up from a place and counts the steps to the nearest place in `spelled`. It returns 0 for the place itself and infinity for none.

### Directories from `:paths`

`collect_paths(paths, exclude:, reserved:)` collects directories in three steps.

1. `named_directories` lists every directory each additive entry names. `entry_directories` globs the entry, adds Ceedling's parent directories for a `/**` or `/*` tail, and respells the results through the entry's real base. A bracket in a path is literal, never glob syntax.
2. Each directory becomes a `Named` struct of `spelled`, `spellings`, and `distance`. `distance` is how far below the nearest base of the entries naming it the directory lies. A directory reached by two entries keeps its first spelling and its smallest distance.
3. A `PathExclusions` decides which directories stay. The kept ones return relative to the working directory.

### The three exclusions

`PathExclusions` is a Struct of three spelling sets, built by `PathExclusions.of(minus, excluded, reserved)`. `keeps?(spellings, distance)` keeps a place only if all three tests pass.

| Set | Source | A place stays when |
| --- | --- | --- |
| `minus` | `-:` entries | It lies strictly nearer its entry's base than any `-:` place above it |
| `excluded` | The build root | It lies no farther from its entry's base than the build root above it |
| `reserved` | `BuildRootPolicy.reserved` | No reserved directory lies at or above it |

The `minus` rule lets `+:src/legacy/keep` survive beside `-:src/legacy`, because its own entry names it more closely. The `excluded` rule lets `../**` or `./**` sweep the project without reaching into `build/`. An entry based at or below the build root, such as `build/gen/**`, still collects there. The `reserved` rule has no override, so no entry collects Ceedling's own output.

### Files from `:files`

`revise_filelist(list, revisions, exclude:, reserved:)` adds and removes files. `revision_files` globs each revision and respells it through its real base. `added_files` keeps an additive revision's file only if `PathExclusions#keeps?` passes. The distance is measured from the revision's own base, so `+:**/*.c` adds nothing from `build/`, and `+:build/gen/*.c` adds what it names. `kept_files` then drops duplicates and subtracted files by `real_key`, which compares a file through its directory's real path. The result is a `PathList`, so no entry is read as a glob again.

### Mirror roots

`collect_mirror_roots(entries)` computes the roots that mocks and header lookups measure against, once, at configuration time. It strips a `/**` or `/*` tail, expands a glob in the middle of an entry into one root per directory, and canonicalizes each. `ConfiguratorBuilder#collect_mirror_roots` stores two lists. `collection_mirror_roots_include` comes from `:paths` ↳ `:include`. `collection_mirror_roots_headers` adds `:test` and `:support`. `collect_build_roots` stores a third, `collection_build_roots`, from `:source`, `:include`, `:test`, and `:support`, for [shortened roots](#shortened-roots).

## The build root: `BuildRootPolicy`

`BuildRootPolicy` says what a build root may be and what in it collection must never return. `clobber` empties the directories Ceedling creates there, so the policy protects the project from them.

- `problem(root)` refuses an empty build root, the project directory, or any directory above it. It compares canonical spellings, so a symlinked spelling of the project is refused too. `ConfiguratorPathsValidator#validate_build_root` logs `message(root, problem)` as an error.
- `entries_within(root, config)` lists each additive `:paths` and `:files` entry whose base lies in the build root. `warnings` turns each into a COMPLAIN message. Such entries collect, but the warning names them.
- `reserved(config)` lists the directories Ceedling creates. It reads the settings in `CREATED`: the artifacts, test, release, vendor, and cache directories, the log path, and the mock path. It adds `<build_root>/<plugin>` for each enabled plugin. An empty setting names nothing, so the project directory is never reserved by accident.

`ConfiguratorBuilder#build_exclusions` passes the build root as `exclude:` and `reserved` as `reserved:` to every `:paths` collection and every `:files` revision. `ConfiguratorBuilder#without_tests` then removes test files from the source collection after revisions, with a warning. It removes them from the release build input without a second warning.

A `-:` entry that matches nothing is never an error. `ConfiguratorPathsValidator#subtracts_nothing` warns of one outside the build root and stays silent below it. Below the build root nothing exists before a first build.

## Other intake points

Several settings reach paths outside `:paths` and `:files`. Each spells its paths through `ProjectPaths` at intake.

- `TestContextExtractor` canonicalizes every `TEST_INCLUDE_PATH()` entry. `IncludePathinator#prioritize` then ranks headers by walking up each header's directories to the nearest search root, with `rank_key` folding case on Windows. `prioritized_header_files` gives Partials the whole collection as `PrioritizedHeaders`, which ranks only the headers a lookup matches, and `collection_candidates` ranks a query's matches when stage 2 derives a search path for a `:files` header.
- `LibraryResolver#search_directories` collects `:paths` ↳ `:libraries` through `collect_paths` and memoizes the result. `search_path_arguments` forms the `-L` arguments from it.
- `ConfiguratorBuilder#set_release_target` standardizes `:release_build` ↳ `:output`. An absolute output names the artifact itself.
- `CliHelper#process_logging_path` applies inline Ruby expansion and `standardize` to the build root before configuration loads. It refuses one that expands to nothing.
- `RakefileComponentResolver.prepare_plugin_load_paths` standardizes `:plugins` ↳ `:load_paths` with the same expander `lib/` uses.
- `DependencySpec` in the Dependencies plugin standardizes each dependency's paths.
- `Setupinator` runs `Configurator#populate_cmock_helpers` after `standardize_paths`, so the Unity helper paths are already standardized.

## Platform differences

Paths behave differently on Windows, macOS, and other POSIX systems. The code handles each difference in one place. `ProjectPaths::WINDOWS` selects the Windows behavior from `RbConfig::CONFIG['host_os']`.

### Windows

- **Case.** A comparison of where files are folds case. `PathSpellings.key` does so, and is `Matchinator`'s default key. `ProjectPaths.same?`, `ProjectPaths.starts_with?`, and `IncludePathinator#rank_key` each fold it themselves. Stored spellings keep their case.
- **Drive letters.** `absolute` upper-cases the drive letter. `ROOTED` requires one for a clean absolute path.
- **`_abs_`.** Only Windows produces `_abs_`. A path on another drive has no relative form, and `Pathname#relative_path_from` raises `ArgumentError`. `relative` then returns the absolute path, and `encode` places it under `_abs_/<drive>/…`.
- **UNC shares.** `unc?` is true only on Windows. `unc_absolute` resolves `..` but never climbs above `//server/share`. A share encodes under `_unc_`.
- **Unclean segments.** `File.expand_path` lengthens a short `~1` name and drops a trailing dot or space. `UNCLEAN` therefore treats `~`, a trailing dot, and a trailing space as unclean, so those paths always pass through `File.expand_path`.
- **Path length.** Placement by project path lengthens build paths. A source far from the project gains one `_up_` per climbing level, unless a shortened root holds it, and `_ceedling_` keeps installed files short. `FileWrapper#check_path_length` measures each path it is given against the remembered working directory, with no system call, and reports it once per process: a warning within 25 characters of the limit, an error at or past it. Only a reported path is recorded, keyed by its `absolute` spelling, so a build's many short paths cost one comparison each and are never remembered.
  - **The limit.** `:project` ↳ `:win_path_limit` picks it. `:classic`, the default, is Windows' classic limit: 260 characters for a file and 248 for a directory that `mkdir` or `mkdir_tmp` creates. `:long_paths` and `:auto` can lift it to 32,767.
  - **The probe.** Long paths need the host's `LongPathsEnabled` and a long-path-aware program, and Ruby before 4.0 can write long paths but not list them. So `WinLongPaths.probe` writes, reads, and lists a file nested past 260 characters below the build root, then removes exactly what it made. `WinPathProber` runs it once per process, under a lock, when `FileWrapper` first sees a path near 260, and only for `:long_paths` or `:auto`. The registry is read only when files fail, to name the cause, through `:tools` ↳ `:windows_registry_query` and `ToolExecutor`. Configuration adds that optional tool only on Windows with one of those two modes.
  - **The answer.** `WinPathLimit.decision` turns the probe's result and the mode into the limit and one message, which `WinPathProber` logs. `:auto` lifts the limit only when listing works too. `:long_paths` lifts it whenever files work, warning once when listing doesn't. Without long path support, either keeps 260 and says why. `FileWrapper` keeps the answer, and the launcher's `FileWrapper`, which has no prober, keeps the classic limits.
- **Real-path casing.** Intake takes a path's on-disk casing from `File.realpath`, along the existing part of the path.

### macOS

- **Symlinked temporary directories.** `/tmp` and `/var` are symlinks into `/private`. `working_dir` and `canonical` resolve them, so `/tmp/proj` and `/private/tmp/proj` compare as one place.
- **Case-insensitive volumes.** APFS and HFS+ usually ignore case, but Ceedling compares places by exact case outside Windows. Two spellings that differ only by case count as two places. `MARKER_NAMED` ignores case so that `_UP_` is still escaped.

### Linux and other POSIX systems

- **Absolute paths.** Every absolute path has a relative form. A header at `/opt/sdk/inc` encodes as a chain of `_up_` segments followed by `opt/sdk/inc`, never as `_abs_`. The chain grows with the project's depth below `/`, unless `/opt/sdk/inc` is a configured root, which then takes its marker.
- **Doubled separators.** A leading `//` is the filesystem root, not a share. `absolute` squeezes it to `/`.

## Changing path code

A change to path code keeps the invariants by following the patterns above. These checks catch the usual mistakes.

- Compare places and trailing segments with `Matchinator`. Never compare path text with `start_with?` or `include?`.
- Spell configured paths with `standardize` at intake and `canonical` where a symlinked spelling matters.
- Place build files through `form_build_subpath` or `build_filepath`. Never join a source's directory under a build root directly.
- Compose a per-test directory only through `TestBuildLayout`, and read a test's directories from `Testable#paths`, or its generated roots from `FilePathUtils#generated_roots`.
- Run a new list of outputs through `DestinationCollision`.
- Add a marker by updating `MARKER_NAMED` (or `ROOT_MARKER_NAMED`), `encode`, and `decode` together, with a round-trip spec.
- Keep `ProjectPaths`, `Matchinator`, `BuildSubpath`, `BuildRoots`, `PathSpellings`, and `PathExclusions` free of DIY objects and configuration.
- Match a pattern written against build paths through `FilePathUtils#expanded_build_path`, so a shortened root never hides text the pattern names.

## Specs

Each tier pins a different layer of this design.

- **Unit.** In `spec/units/paths/`, `matchinator_spec.rb`, `listed_path_spec.rb`, `path_list_spec.rb`, `collection_index_spec.rb`, and `collection_indexes_spec.rb`. In `spec/units/filesystem/`, `project_paths_spec.rb`, `path_spellings_spec.rb`, `build_subpath_spec.rb`, `build_roots_spec.rb`, `path_mirror_spec.rb`, `path_matcher_spec.rb`, `destination_collision_spec.rb`, `test_build_layout_spec.rb`, `file_path_utils_spec.rb`, `file_path_collection_utils_spec.rb`, and `file_finder_spec.rb`, with `spec/units/includes/prioritized_headers_spec.rb`, `spec/units/mock_locator_spec.rb`, `spec/units/library_resolver_spec.rb`, and `spec/units/config/build_root_policy_spec.rb`. Examples that need Windows itself run only there. The rest run anywhere.
- **Integration.** `spec/integration/filesystem/project_paths_spec.rb`, `build_subpath_spec.rb`, and `file_path_collection_utils_spec.rb` hold what reads the disk: symlinked spellings and the installation itself. `spec/integration/library_resolver_spec.rb` and `spec/integration/build_root_policy_spec.rb` hold the globbed and symlinked spellings their unit specs leave to a real disk. `spec/integration/path_scenarios_spec.rb` and `path_intake_scenarios_spec.rb` configure real projects in temporary workspaces through `spec/support/integration/path_scenario_harness.rb`. `expect_collections_outside_build` and `expect_one_spelling_each` assert the invariants.
- **System.** `spec/system/path_handling_probes_spec.rb`, `test_build_layout_spec.rb`, `short_build_paths_spec.rb`, `build_output_mirroring_spec.rb`, `bracket_path_handling_spec.rb`, and `special_path_characters_spec.rb` run full builds.
- **Contract.** The rows in `spec/contract/rows/` are system specs too. Each builds a small project whole and checks which file Ceedling used at each step, against its recording and the compiler. [`CONTRACTS.md`](../CONTRACTS.md) states what the rows promise.
