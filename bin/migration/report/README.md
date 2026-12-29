# Reporting

This directory turns what a migration did into what the user reads: a log of every change with the lines it came from, a summary block of counts, a list of everything left to the user, and a statement of confidence. Everything reported is an `Event`, so the log, the counts, and the action items always agree.

A log line reads `Line(s)  LABEL change (why)`. Line numbers are the original file's, so the log can be read beside the file the user knows, and events are printed in original line order. Text the migration added has a blank line column, and an event about the whole file reads `File`. Labels come from a closed vocabulary, padded to the longest label the log shows so it reads as columns. Key paths are written as Ceedling writes them elsewhere, `:cmock ↳ :unity_helper_path`, and `➡️` marks old to new within a change.

```
Line 6       REMOVED   :project ↳ :use_deep_preprocessor (preprocessing is chosen by :use_test_preprocessor alone now)
Lines 28–31  RENAMED   :command_hooks ↳ :pre_release ➡️ :pre_release_build (the release build hooks were renamed)
             ADDED     Provenance header comment
File         WARNING   ceedling check: Config path :paths >> :test => 'test' does not exist in the filesystem.
```

On a terminal a long line wraps at the terminal's width, under the column its message starts in; action items wrap under their text, and the statement under the text after its glyph. Piped output and the report file keep each line whole.

The summary is a block like Ceedling's test summary, under a banner holding the statement's glyph, then the action items, then the statement, which names the result's file:

```
--------------------
🟢 MIGRATION SUMMARY
--------------------
CHANGES:  3
NOTICES:  1
WARNINGS: 0
ERRORS:   0

Action required: <none>
🟢 project.migration.yml is very likely ready to use as is. All changes were automatic or answered, and Ceedling accepted the result.
```

After `--follow`, an `OVERALL MIGRATION SUMMARY` block under the worst file's glyph gives one line of counts per file, then a statement for each.

## The shape of the code

| File | Class or module | Role |
| --- | --- | --- |
| [`event.rb`](event.rb) | `Migration::Event` | One thing that happened: label, decision, original lines, key paths, change, reason, action, and comments dropped or relocated |
| [`labels.rb`](labels.rb) | `Migration::Labels` | The labels, what each means, and the verbosity each is shown at |
| [`event_format.rb`](event_format.rb) | `Migration::EventFormat` | One event as one log line |
| [`console_reporter.rb`](console_reporter.rb) | `Migration::ConsoleReporter` | A file's heading, its detected era at `--verbose`, and its events in original line order |
| [`unchanged_runs.rb`](unchanged_runs.rb) | `Migration::UnchangedRuns` | At `--verbose`, the lines no event touched, as UNCHANGED events, one per run of lines |
| [`summary.rb`](summary.rb) | `Migration::Summary` | The summary block, action items and statement printed at the end of every run, and the overall summary after `--follow` |
| [`file_report.rb`](file_report.rb) | `Migration::FileReport` | Everything known about one file's migration, gathered as the run goes so the summary can be printed whatever point it reached |
| [`report_log.rb`](report_log.rb) | `Migration::ReportLog` | Where output goes: the console through Loginator, wrapped on a terminal, and a record the report file is written from |
| [`report_file.rb`](report_file.rb) | `Migration::ReportFile` | The `--report` file: the log and summary without glyphs, then the interview transcript, as UTF-8 with LF line endings |
| [`glyphs.rb`](glyphs.rb) | `Migration::Glyphs` | The migration's glyphs, and plain-text stand-ins for consoles without decorations and for the report file |

## Verbosity

The log is complete at normal verbosity: every change, decision, notice, and problem. `--verbose` adds the source era and the evidence for it, the lines that needed nothing, and notices of interest only there: settings new in a release left to Ceedling's default, and mixin files `--follow` would have migrated. The summary counts what the log shows, so those notices count only with `--verbose`. The hidden `--debug` adds each rule's work and the `ceedling check` command line. The summary always ends with its action items, as a Loginator list, and the confidence statement.

## Glyphs and decorations

Loginator writes this directory's text undecorated, and the migration supplies its own glyphs in the summary. Where Loginator's decorations are off, the default on Windows, `ReportLog` strips them with `Glyphs.plain`, so `➡️` becomes `->`, `⇒` becomes `=>`, and a leading emoji disappears. The report file is always written without glyphs.
