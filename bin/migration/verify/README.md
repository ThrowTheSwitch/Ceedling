# Verification

This directory holds the three checks between a migration and the user. The verifier proves each change did to the data exactly what it declared, which blocks any write when it fails. `ceedling check` then runs on the result as Ceedling itself would load it, and its findings are reported but never block. Finally the confidence statement turns everything the run found into one sentence on how likely the result is to be ready to use.

| File | Class or module | Role |
| --- | --- | --- |
| [`verifier.rb`](verifier.rb) | `Migration::Verifier` | Applies a rule's declared effects to the data loaded before its edits, and compares the result with the data loaded from the edited text. Any difference raises `VerificationError`, naming the rule and the first key path that differs |
| [`config_checker.rb`](config_checker.rb) | `Migration::ConfigChecker`, `Migration::CheckResult` | Runs `ceedling check --skip-tool-checks` on the written file in a child process, from the file's directory with decorations off, and collects the errors and warnings it prints |
| [`confidence.rb`](confidence.rb) | `Migration::Confidence` | The confidence tier and its statement |

## Why the check runs in a child process

`ceedling check` loads the configuration the way a build does: mixins merged, defaults applied, plugins loaded, and every value validated. Running it in a separate process keeps that whole load out of the migration's own process, and checks the file exactly as a later `ceedling` command would see it. Tool executables are not checked, since the machine migrating a file is often not the one that builds with it. A file still holding inline Ruby is checked with `--ruby-replacement`. A file without a `:project` section, such as a mixin, is not checked.

## Confidence tiers

The tier is set by the worst condition present, and the statement speaks of likelihood, never certainty. It opens with the result's file, and after a dry run speaks in the conditional (`would very likely be ready to use`).

| Tier | When | Statement |
| --- | --- | --- |
| 🟢 | Every change automatic or answered, and `ceedling check` passed | `<file>` is very likely ready to use as is |
| 🟡 | Items for the user to review, such as defaulted decisions | `<file>` is likely ready to use, after reviewing the items |
| 🟠 | Configuration left unmigrated, warnings, skipped files, or problems from `ceedling check` | `<file>` probably needs manual work |
| 🔴 | An error, or a run that was stopped | `<file>` was not written, or the input could not be migrated when no result was planned |
