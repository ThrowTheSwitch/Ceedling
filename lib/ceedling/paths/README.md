# Path Components

This directory holds the code that answers questions about paths for the rest of Ceedling. Code requires a file here as `ceedling/paths/<name>`, and unit specs mirror the directory in `spec/units/paths/`.

| File | Module | Role |
| --- | --- | --- |
| [`matchinator.rb`](matchinator.rb) | `Matchinator` | How one path matches another: its segments, a match of trailing segments, and whether a directory holds a path, and where below it |

`Matchinator` is pure functions over text. It depends on no DIY object or configuration, so the launcher in `bin/` uses it too. [PATH_HANDLING.md](../filesystem/PATH_HANDLING.md) covers how Ceedling spells and places paths.
