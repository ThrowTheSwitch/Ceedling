# Reporting

This directory turns what a migration did into what the user reads: a log of every change with the lines it came from, a summary of counts, a list of everything left to the user, and a statement of confidence. Everything reported is an `Event`, so the log, the counts, and the action items always agree.

A log line reads `Line(s)  LABEL  change — why`. Line numbers are the original file's, so the log can be read beside the file the user knows, and events are printed in original line order. Labels come from a closed vocabulary, padded to one width so the log reads as columns. Key paths are written as Ceedling writes them elsewhere, `:cmock ↳ :unity_helper_path`.

## The shape of the code

| File | Class or module | Role |
| --- | --- | --- |
| [`event.rb`](event.rb) | `Migration::Event` | One thing that happened: label, decision, original lines, key paths, change, reason, action, and comments dropped or relocated |
| [`labels.rb`](labels.rb) | `Migration::Labels` | The labels, what each means, and the verbosity each is shown at |
| [`event_format.rb`](event_format.rb) | `Migration::EventFormat` | One event as one log line |
| [`console_reporter.rb`](console_reporter.rb) | `Migration::ConsoleReporter` | A file's heading, its detected era, and its events in original line order |
| [`unchanged_runs.rb`](unchanged_runs.rb) | `Migration::UnchangedRuns` | At `--verbose`, the lines no event touched, as UNCHANGED events, one per run of lines |
| [`summary.rb`](summary.rb) | `Migration::Summary` | The summary printed at the end of every run, and the combined summary after `--follow` |
| [`metrics.rb`](metrics.rb) | `Migration::Metrics` | The summary's figures |
| [`file_report.rb`](file_report.rb) | `Migration::FileReport` | Everything known about one file's migration, gathered as the run goes so the summary can be printed whatever point it reached |
| [`report_log.rb`](report_log.rb) | `Migration::ReportLog` | Where output goes: the console through Loginator, and a record the report file is written from |
| [`report_file.rb`](report_file.rb) | `Migration::ReportFile` | The `--report` file: the log and summary without glyphs, then the interview transcript, as UTF-8 with LF line endings |
| [`glyphs.rb`](glyphs.rb) | `Migration::Glyphs` | The migration's glyphs, and plain-text stand-ins for consoles without decorations and for the report file |

## Verbosity

The log is complete at normal verbosity: every change, decision, notice, and problem. `--verbose` adds the lines that needed nothing and the summary's detailed figures, and the hidden `--debug` adds each rule's work and the `ceedling check` command line. The summary always ends with its action items, as a Loginator list, and the confidence statement.

## Glyphs and decorations

Loginator writes this directory's text undecorated, and the migration supplies its own glyphs in the summary. Where Loginator's decorations are off, the default on Windows, `ReportLog` strips them with `Glyphs.plain`, so `➡️` becomes `->` and a leading emoji disappears. The report file is always written without glyphs.
