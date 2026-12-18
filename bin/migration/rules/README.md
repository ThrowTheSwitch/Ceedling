# Migration Rules

This directory holds the migrations themselves. Each rule is one configuration change Ceedling made in one release, applied to a document through a `Plan`. Rules are grouped into version steps, and a file runs every step from its source era to today, oldest first, then the `final` rules.

Rules are small and must be idempotent. A rule that finds none of the old configuration it looks for does nothing, which is what makes running a step on a file that did not need it harmless. That lets a file of unknown age run every step, and lets a migrated file be migrated again without change.

## The shape of the code

| File | Class or module | Role |
| --- | --- | --- |
| [`rule.rb`](rule.rb) | `Migration::Rule`, `Migration::Step` | A rule names itself with an `ID` constant and does its work in `#apply( plan )`. A step is a version and its rules |
| [`plan.rb`](plan.rb) | `Migration::Plan` | Everything a rule can see and do. Reads the document, asks interview questions, and makes every change, turning each into a text edit with its data effect and an event |
| [`plan_events.rb`](plan_events.rb) | `Migration::PlanEvents` | How a plan records events: original line numbers, the decision in effect, and comments dropped or relocated |
| [`rule_kit.rb`](rule_kit.rb) | `Migration::RuleKit` | Builders for the many rules that are one plain change to one key: `remove`, `rename_key`, `move`, `map_value`, and `rule` for a short block |
| [`registry.rb`](registry.rb) | `Migration::Registry` | The steps in order, the first step each source era needs, and loading a step's rule files only when it runs |
| [`final.rb`](final.rb) | `Migration::Final` | Rules run last whatever the era: updating `:project` ↳ `:ceedling_version` when present, and the provenance header comment |
| `v1_0_0_*.rb` | `Migration::V1_0_0::<Section>` | 0.31.x to 1.0.0, one file per area: project, mixins, paths, defines, flags, tools, environment, runner, and plugins |
| `v1_1_0.rb`, `v1_2_0*.rb`, `v1_2_2.rb`, `v1_2_3.rb` | `Migration::V1_1_0` and so on | Each later release's changes |

The rules implement the changes recorded in `docs/ReleaseNotes.md`, `docs/Changelog.md`, and `docs/BreakingChanges.md`. Each rule's reason text says why the change was made, and its ID is the one the specs and the debug log use.

## Writing a rule

A rule reads through the plan (`value`, `present?`, `keys`, `entry`, `indirect?`) and changes through it (`rename_key`, `rewrite`, `remove`, `move`, `add`, `restructure`). It reports what it cannot or should not change with `notice`, `warning`, and `unmigrated`, each with a reason and, where the user must act, an action. A question goes through `decide`, which records the answer and labels the events made under it DECIDED or DEFAULTED.

A rule never checks whether its change is safe. When an edit cannot be made in the text, or collides with another change, the plan records the configuration as UNMIGRATED with the reason and leaves it as it was. Rules that change behavior rather than syntax ask whether to pin the old behavior, and the safe default when nobody can answer is to take today's behavior and list it as an action item. A setting new in a release is never written into a project: Ceedling's own default applies, and with `--verbose` a notice says what that default does.

A new step is a new file here, added to `Registry::STEP_FILES` and `Registry::STEP_RULES`. A new source era also needs an entry in `Registry::FIRST_STEP` and a fingerprint in `VersionDetector`. Every rule has specs in `spec/units/bin/migration/rules/`, which migrate small documents through `MigrationHelper#migrate_yaml` and check the text, the events, and that a second run changes nothing.
