# Configuration Migration

This directory holds `ceedling migrate`, a hidden, beta command that rewrites a project configuration file written for an older Ceedling (0.31.x onward) into the syntax today's Ceedling expects. It keeps the file's comments, layout, and style, logs every change with the line it came from, and leaves anything it cannot convert exactly as it was, saying so.

One idea shapes all of it: the file is handled as text and as YAML at the same time, and the two are made to agree after every change. Rules decide what to change by reading the YAML, but change only the text, editing the fewest characters they can. Every change also declares what it does to the data. After each rule the edited text is parsed again and compared with the data the declarations predict, so an edit that lands in the wrong place is caught before anything is written. That check is what makes editing text in place safe, and editing in place is what keeps the comments.

The command is wired in lightly. `bin/cli.rb` declares the hidden `migrate` command and its hidden options, `bin/cli_handler.rb` turns them into a call, and `bin/objects.yml` builds `Migration::Migrator` with `lib: migration/migrator`. Nothing else in Ceedling depends on this directory, and the migration itself is loaded only when a migration runs. Code here requires its own files as `migration/<path>` and uses `lib/ceedling/interview/` for questions. Unit specs mirror this directory in `spec/units/bin/migration/`.

## The shape of the code

Each subdirectory has its own README.

| Directory | Role |
| --- | --- |
| [`source/`](source/README.md) | Bytes to UTF-8 lines and back, keeping encoding, byte order mark, and line endings exactly |
| [`document/`](document/README.md) | One immutable snapshot of a file as text lines, an index of YAML nodes by key path, and loaded data, plus where its comments are |
| [`edit/`](edit/README.md) | The operations rules make, each as minimal text edits paired with a declared effect on the data |
| [`rules/`](rules/README.md) | The migrations themselves, one small rule per configuration change, grouped into version steps, and the `Plan` every rule works through |
| [`verify/`](verify/README.md) | Proving each change did what it declared, running `ceedling check` on the result, and the confidence statement |
| [`report/`](report/README.md) | Events, the log, the summary, and the `--report` file |

The files at this level run the command.

| File | Class or module | Role |
| --- | --- | --- |
| [`migrator.rb`](migrator.rb) | `Migration::Migrator` | The DIY object `bin/objects.yml` builds. Loads the rest and starts a `Run` |
| [`run.rb`](run.rb) | `Migration::Run` | One `ceedling migrate` from options to exit code. Prints the log and summary whatever happens |
| [`options.rb`](options.rb) | `Migration::Options` | The command line, checked once |
| [`output_planner.rb`](output_planner.rb) | `Migration::OutputPlanner` | Where the output goes, whether it may overwrite, and the write itself |
| [`file_run.rb`](file_run.rb) | `Migration::FileRun` | One file: read, detect its era, migrate, write, check |
| [`follow_run.rb`](follow_run.rb) | `Migration::FollowRun` | `--follow`: the mixin files a configuration enables, migrated too |
| [`file_graph.rb`](file_graph.rb) | `Migration::FileGraph` | The files `:mixins` ↳ `:enabled` names, found the way Ceedling finds them |
| [`version_detector.rb`](version_detector.rb) | `Migration::VersionDetector` | Which Ceedling a file was written for, from `--from` or from fingerprints of old configuration |
| [`file_migrator.rb`](file_migrator.rb) | `Migration::FileMigrator` | Runs version steps' rules over a document, committing and verifying one rule at a time |
| [`file_events.rb`](file_events.rb) | `Migration::FileEvents` | Events about the file rather than its configuration: how it was read, and what `ceedling check` said |
| [`context.rb`](context.rb) | `Migration::App`, `Migration::Context` | The installation running the migration, and what rules may know of it |
| [`errors.rb`](errors.rb) | `Migration::Error` and subclasses | Failures that end a file's migration with nothing written |

## One run

`Run` builds `Options`, then an `OutputPlanner`, which names the output and asks before overwriting anything. `FileRun#prepare` reads the file into a `SourceText`, builds a `ConfigDocument`, and asks `VersionDetector` for the file's era, which picks the version steps from `Registry`. `FileMigrator` runs each step's rules in order. Each rule works through a `Plan`, which turns what the rule asks for into a change and an event. With `--follow`, `FollowRun` migrates every mixin the same way before anything is written. `FileRun#finish` then writes the output, unless this is a dry run, and runs `ceedling check --skip-tool-checks` on it in a child process. Last, the log, the summary, and the optional report file are written.

A failure anywhere ends the work but never the report. Every `Migration::Error`, an interrupt, or the user quitting the interview becomes the report's failure, and the summary is still printed. The exit code is 0 when the run completed, even with items left to the user, 1 for an error, and 2 when the user stopped it. In both failure cases nothing is written.

## Changes that cannot be made

A rule never has to check whether its change is safe. An operation that cannot be made safely in the text raises `Unsupported`, and a change that overlaps another change, or touches anchored text an alias repeats, is refused by the change set. Either way the plan reports the configuration as UNMIGRATED, with the reason and what to do by hand, and leaves it as it was. When a rule's changes fail verification together, `FileMigrator` tries them one at a time and reports only the ones that fail. The migration's output is therefore always a file that loads, holds exactly the changes reported, and leaves everything else alone.

## Adding a migration

A configuration change in a new release becomes a rule in a new or existing step file under `rules/`. Most are a line or two built with `RuleKit`; the rest subclass `Rule` and work through `Plan`. A new step file is added to `Registry::STEP_FILES` and `STEP_RULES`, and a new era to `Registry::FIRST_STEP` and `VersionDetector`. Rules must do nothing when the old configuration they look for is absent, which is what makes running a step on a file that did not need it harmless. See [`rules/README.md`](rules/README.md).

## Testing

Unit specs cover each layer, and `spec/units/bin/migration/fuzz_spec.rb` applies random sequences of edit operations to generated YAML, checking that each result is either refused cleanly or loads, verifies, and keeps every comment not reported dropped. Set `MIGRATION_FUZZ_SEED` and `MIGRATION_FUZZ_ITERATIONS` to explore further. Golden cases in the integration tier migrate whole files and compare the output byte for byte.
