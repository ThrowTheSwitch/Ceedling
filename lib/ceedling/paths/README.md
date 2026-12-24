# Path Components

This directory holds the code that answers questions about paths for the rest of Ceedling. Code requires a file here as `ceedling/paths/<name>`, and unit specs mirror the directory in `spec/units/paths/`.

| File | Module | Role |
| --- | --- | --- |
| [`matchinator.rb`](matchinator.rb) | `Matchinator` | How one path matches another: its segments, a match of trailing segments, and whether a directory holds a path, and where below it |
| [`mock_naminator.rb`](mock_naminator.rb) | `MockNaminator` | How a mock is named: a mock's name from its header's, the header's name in a mock's, and whether a filename has the form of a mock's |

Both are pure functions over text that depend on no DIY object or configuration. So the launcher in `bin/` uses `Matchinator` too, and plugins may use both. A caller hands `MockNaminator` the project's `:mock_prefix` and `:mock_suffix` each time, and leaving either out is an error.

[PATH_HANDLING.md](../filesystem/PATH_HANDLING.md) covers how Ceedling spells and places paths.
