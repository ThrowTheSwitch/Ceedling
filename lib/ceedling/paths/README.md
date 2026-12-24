# Path Components

This directory holds the code that answers questions about paths for the rest of Ceedling. Code requires a file here as `ceedling/paths/<name>`, and unit specs mirror the directory in `spec/units/paths/`.

| File | Module | Role |
| --- | --- | --- |
| [`matchinator.rb`](matchinator.rb) | `Matchinator` | How one path matches another: its segments, a match of trailing segments, and whether a directory holds a path, and where below it |
| [`mock_naminator.rb`](mock_naminator.rb) | `MockNaminator` | How a mock is named: a mock's name from its header's, the header's name in a mock's, and whether a filename has the form of a mock's |
| [`listed_path.rb`](listed_path.rb) | `ListedPath` | What a list keeps of each path: its text, and the place it names. Two paths with one place are one file |
| [`path_list.rb`](path_list.rb) | `PathList` | An ordered list of files that holds each one once, however it is spelled. Unlike `Rake::FileList`, it compares paths by the place they name, never reads one as a pattern, leaves none out for its name, and is complete as soon as it exists. New code uses it for a list of files. `FileWrapper#path_list` fills one from patterns |

None of these depends on a DIY object or configuration, and none reads the files it names. `Matchinator`, `MockNaminator` and `ListedPath` are pure functions over text, and `PathList` is a class whose lists can change until frozen. So the launcher in `bin/` uses `Matchinator` too, and plugins may use all four. A caller hands `MockNaminator` the project's `:mock_prefix` and `:mock_suffix` each time, and leaving either out is an error.

[PATH_HANDLING.md](../filesystem/PATH_HANDLING.md) covers how Ceedling spells and places paths.
