# Files and Paths

This directory holds the code that spells, collects, places, and finds paths, and the code that reads, writes, and copies files. Everything else in Ceedling reaches the filesystem through it. The shared rules for comparing paths are in [`../paths/`](../paths/README.md).

The pure modules depend on no DIY object or configuration, so the launcher in `bin/` uses them too. The DIY objects are built from `lib/ceedling/objects.yml`, and the launcher builds `FileWrapper` from `bin/objects.yml`. Code requires any file here as `ceedling/filesystem/<name>`. Unit specs mirror this directory in `spec/units/filesystem/`, and specs that need the real disk in `spec/integration/filesystem/`.

Two design documents sit beside the code. [PATH_HANDLING.md](PATH_HANDLING.md) covers path spelling, containment, and build file placement. [FILE_TREE.md](FILE_TREE.md) covers walking and copying file trees without `lstat`.

## Path spelling and placement

Pure modules with no state beyond memos.

| File | Module | Role |
| --- | --- | --- |
| [`project_paths.rb`](project_paths.rb) | `ProjectPaths` | One spelling for every path. Absolute, relative, and canonical forms |
| [`working_dir.rb`](working_dir.rb) | `WorkingDir` | The working directory, read once, and `chdir`, the one way Ceedling code changes it |
| [`build_subpath.rb`](build_subpath.rb) | `BuildSubpath` | A build file's place from its source's path from the project root, with the `_up_`, `_abs_`, `_unc_`, and `_ceedling_` markers, and back. A test build also escapes a directory named like `_t_`, the segment closing a test's name, and a release build doesn't |
| [`build_roots.rb`](build_roots.rb) | `BuildRoots` | Which long configured roots build paths spell by a short `_<name>_<hash>` marker, and each marker |
| [`path_spellings.rb`](path_spellings.rb) | `PathSpellings` | A place's listed and real spellings, and how far one place lies below another |
| [`path_exclusions.rb`](path_exclusions.rb) | `PathExclusions` | What collection leaves out: `-:` entries, excluded places, and reserved places |
| [`path_mirror.rb`](path_mirror.rb) | `PathMirror` | A file's subdirectory below the most specific configured root that contains it |
| [`path_matcher.rb`](path_matcher.rb) | `PathMatcher` | Resolving `..` in a query, and matching a query's trailing segments against a list or a `CollectionIndex` |
| [`destination_collision.rb`](destination_collision.rb) | `DestinationCollision` | Stopping a build when two inputs map to one output |
| [`win_long_paths.rb`](win_long_paths.rb) | `WinLongPaths` | Windows' path length limits, and a probe of whether this Ruby can create and list paths past 260 characters, given a registry query to name the cause of a failure |
| [`win_path_limit.rb`](win_path_limit.rb) | `WinPathLimit` | What `:project` ↳ `:win_path_limit` means once the probe answers: the limit that applies, and the one message saying why |

## Path services

DIY objects that apply the modules above to a project's configuration.

| File | Class | Role |
| --- | --- | --- |
| [`file_path_utils.rb`](file_path_utils.rb) | `FilePathUtils` | Test names and the path of every build file |
| [`test_build_layout.rb`](test_build_layout.rb) | `TestBuildLayout` | Each test's own build directories, `<base>/<name>/_t_`, and which test's a build path lies in |
| [`file_path_collection_utils.rb`](file_path_collection_utils.rb) | `FilePathCollectionUtils` | Collecting `:paths` directories and `:files` revisions, with exclusions applied |
| [`file_finder.rb`](file_finder.rb) | `FileFinder` | Finding a build file's input from the build file's own path |
| [`file_finder_helper.rb`](file_finder_helper.rb) | `FileFinderHelper` | Resolving a query against a collection: its one match, the first of several with a notice, or a report of none |
| [`win_path_prober.rb`](win_path_prober.rb) | `WinPathProber` | Whether Windows long paths are in effect for `:project` ↳ `:win_path_limit`: the probe, run once below the build root, with the registry read through the `:windows_registry_query` tool |

## File I/O

| File | Module or class | Role |
| --- | --- | --- |
| [`file_wrapper.rb`](file_wrapper.rb) | `FileWrapper` | The DIY object most code uses to read, write, list, and copy files. It checks path lengths, retries transient I/O errors, and replaces files whole; this class is mocked for unit testing against |
| [`file_tree.rb`](file_tree.rb) | `FileTree` | A pure module that walks a tree classifying entries by `stat`, and brings a copy up to date, replacing entries of the wrong type. See [FILE_TREE.md](FILE_TREE.md) |
| [`file_system_wrapper.rb`](file_system_wrapper.rb) | `FileSystemWrapper` | Changing the working directory for the length of a block, through `WorkingDir` |
