# Ceedling's specs

Ceedling's own tests are RSpec specs in the three classic tiers: unit, integration, and system. Contract specs are a specialized set of system specs, kept in a directory of their own. A spec goes in the lowest tier that can show what it shows. This file says what each tier may touch and how to keep a spec in its tier. It is written for anyone adding or moving a spec, people and coding agents alike.

| Tier | Directory | Run with | May touch |
|---|---|---|---|
| Unit | `spec/units/` | `rake specs:units` | Nothing outside the Ruby process: no file system, no shell, no child process |
| Integration | `spec/integration/` | `rake specs:integration` | The real file system, in a temporary directory, and a real shell where the behavior under test needs one |
| System | `spec/system/`, `spec/contract/` | `rake specs:system`, `rake specs:contract` | Everything: Ceedling runs whole and builds real projects with real tools |

**Contract specs are system specs.** Each one runs Ceedling whole on a real project, as any system spec does. They ask one narrow question, which file each step of a build uses, so they have a directory and a task of their own: `spec/contract/` and `rake specs:contract`. [The system tier](#the-system-tier) compares the two kinds, and [The contract tier](#the-contract-tier) describes the contract specs.

`rake specs:all` runs the unit, integration, contract, and system specs, in that order.

## The unit tier

A unit spec tests one object, or a few that are too small to test apart, with its collaborators replaced. A unit spec never reads or writes a file, lists a directory, asks whether a path exists, resolves a symlink, changes directory, or runs a command. That holds for files checked into `spec/` too: a unit spec never reads a fixture from disk.

The reasons are speed, and that a unit failure should name the object at fault. A spec that touches the disk or the shell also tests the platform and the machine, so it belongs in the integration tier.

### Keeping a spec off the disk

Ceedling reaches the file system through objects that a spec can replace. Use the first of these that fits.

- **`instance_double('FileWrapper')`**, when the spec is about which file calls are made and in what order. An `instance_double` refuses a method `FileWrapper` does not have, so the spec cannot drift from the real interface. The spec must require `ceedling/filesystem/file_wrapper` for that, since RSpec checks nothing against a class that is not loaded.
- **`InMemoryFileWrapper`** (`spec/support/in_memory_file_wrapper.rb`), when the spec is about what ends up in the files. It keeps files and directories in memory and fails as the disk does, with `ENOENT`, `EISDIR` and the like. `spec/integration/in_memory_file_wrapper_spec.rb` runs the same examples against it and against the real `FileWrapper`, so a difference between them fails there. When an object needs a `FileWrapper` method the fake lacks, add it to the fake, to that spec, and to the fake's own spec, `spec/units/bin/migration/in_memory_file_wrapper_spec.rb`.
- **A stub on the class the code calls**, such as `allow( File ).to receive( :exist? )`, only for code that calls `File`, `Dir` or `FileUtils` directly and cannot take a `FileWrapper`. Prefer passing a `FileWrapper` in, as the objects in `bin/migration/` do.
- **Text in a Ruby support file**, in place of a fixture read from disk. `spec/support/unity_output_examples.rb` and `spec/support/sanitizer_reports.rb` hold the output examples the unit specs read.

`WorkingDir` resolves the working directory's symlinks, which reads the disk. Before each unit example, `spec/support/working_dir_tracking.rb` sets it to the directory as the process names it, through `WorkingDir.remember`. A unit spec that needs the resolving read calls `WorkingDir.forget` and stubs `Dir.pwd` and `File.realpath`, as `spec/units/filesystem/project_paths_spec.rb` does.

### Keeping a spec off the shell

Ceedling runs commands through `SystemWrapper` (`shell_capture3`, `shell_backticks`, `shell_system`) and builds them through `ToolExecutor`. In a unit spec, use `instance_double('SystemWrapper')` or a `ToolExecutor` double and return the output the spec needs. An object that runs a command some other way takes the runner as an argument, as `ConfigChecker` takes `runner:`, so a spec can pass a lambda. To check how a command line is quoted, assert on the string built, or split it with `Shellwords`, rather than running it.

## The integration tier

An integration spec composes real objects and lets them do real work, on the disk and, where needed, in the shell. Here go:

- Behavior that only the disk shows, such as an atomic rename, a directory in the way, or a file held open.
- Several objects cooperating to produce one outcome, such as a migration run from reading the project file to writing the result and its report.
- The real shell, when a spec can only show a behavior by running a command. Run it through the objects Ceedling uses, as `spec/integration/plugins/sanitize_spec.rb` runs a stand-in tool through `Sanitize`, `ToolExecutor` and `SystemWrapper`, rather than calling `system` from the spec.

Build each spec's files in a fresh temporary directory, through `FileTreeHelper#with_tree_root` and `write` (`spec/support/file_tree_helper.rb`), and leave the repository's own files alone. `with_tree_root` honors `CEEDLING_TEST_FS_ROOT`, so CI can run the same specs on other file systems.

Specs about the file system itself live in `spec/integration/filesystem/`. Those tagged `filesystem: true` also run, through `rspec spec/integration/filesystem --tag filesystem`, on the other file systems in CI. See [`lib/ceedling/filesystem/FILE_TREE.md`](../lib/ceedling/filesystem/FILE_TREE.md).

## The system tier

A system spec runs the `ceedling` command on a real project with real tools and checks what a user would see: the exit code, the console output, the test results, and the files a build leaves behind. Only this tier shows that all of Ceedling works together. It is also the slowest tier, so a behavior belongs here when no lower tier can show it. Here go:

- A feature from end to end, such as a delta build, a plugin's reports, or recovery from an interrupted build.
- Installing and upgrading Ceedling, as a gem or as a copy vendored in a project.
- The command line and what Ceedling prints.
- Behavior that depends on a real compiler, coverage tool, or debugger.

System specs come in two kinds. Both run Ceedling whole, and the coverage of both counts as system coverage.

| | Feature specs, in `spec/system/` | Contract specs, in `spec/contract/` |
|---|---|---|
| Ask | Does this feature work for a user? | Which file did each step of the build use, and does the compiler agree? |
| Run Ceedling | As a user installs it: through Bundler, or vendored in a project | Directly, from this checkout's `bin/ceedling` |
| Are written as | Ruby examples | Small projects in YAML files, each checked against its recording |
| Run with | `rake specs:system` | `rake specs:contract` |

Write a contract spec when the question is which file Ceedling picks, or where it puts one. Write a feature spec for anything else that needs a whole build.

### Writing a feature spec

A run has Bundler install this checkout as a gem, once, in a temporary directory that its specs share. Start from the shared context `"a fresh ceedling gem project"` (`spec/support/system/spec_system_helper.rb`), which gives each example a new project. `in_project` runs a block inside that project, and `copy_fixture` copies files into it from `assets/fixtures/`.

A spec that needs a tool the machine may lack includes that tool's context, such as `"requires gcov"` or `"requires valgrind"`. Its examples are then pending where the tool is missing. [Troubleshooting system tests](../docs/mkdocs/development/workflow.md#troubleshooting-system-tests) explains how to keep the projects and logs of failed examples.

Contract specs need none of this. A harness of their own builds the project and compares the results, as the next section explains.

## The contract tier

The contract tier is the part of the system tier that holds Ceedling to its rules about which file each step of a build uses. Its specs are called rows. Each row in `spec/contract/rows/` is a small project. A run builds it with this checkout's Ceedling and compares what happened with the row's recording. It also asks the compiler which file each `#include` enters, so every difference between Ceedling and the compiler is either declared or a failure.

Rows build on the unit and integration tiers and replace nothing in them. The objects that choose files have their own specs there, and those name the object at fault when a choice is wrong. A row shows that the objects together choose rightly in a whole build. So a new or changed path behavior needs both.

The harness has specs too, in `spec/contract/harness/`, and `rake specs:contract` runs them along with the rows. They test spec code and not Ceedling, so they stay beside the rows.

A row's ID starts with a code for the area it covers.

| Code | Area |
|---|---|
| `RES` | Which file an `#include` resolves to |
| `MOCK` | How a mock is named and which header it mocks |
| `PART` | Partials |
| `LINK` | Which sources link into a test, and which source pairs with a header |
| `GEN` | What a generated file is called and where it goes |
| `COL` | Which files the configured paths and globs collect |
| `ISO` | How header copies keep a real header out where a test mocks it |
| `DELTA` | What a delta build redoes |
| `COV` | Coverage plugins |
| `CLI` | Task names, `--project` and the listing tasks |
| `ORC` | How a compiler spells paths in `.d` files and line markers |

Two documents go further.

- [`lib/ceedling/CONTRACTS.md`](../lib/ceedling/CONTRACTS.md) defines the contracts, area by area, with the rows that hold each one.
- [`contract/README.md`](contract/README.md) explains how to run, write and record a row.

## Splitting a spec across tiers

Most objects need both the unit and the integration tier. The unit spec holds the object's logic and the order of its calls with a double or the fake. The integration spec, usually named after the same object, holds what lands on disk. Each says where the other is in its opening comment. `spec/units/bin/migration/source/text_writer_spec.rb` and `spec/integration/migration_text_writer_spec.rb` are one such pair.

## Fuzzing

A unit spec that a change adds or substantially rewrites carries a small fuzz group: examples that draw random but repeatable inputs and check a property that must hold for any of them. An object whose inputs leave nothing to fuzz, such as a value that only holds fields, needs none, and the change says why in one line.

`Fuzz` (`spec/support/fuzz.rb`) holds a group's settings. A group names two variables, its seed and its run count, with defaults sized so the unit tier stays within 2 minutes. `fuzz.random` gives a fresh generator for the seed, and `fuzz.each_run` runs a block once per run. A failure names its seed, its run and the two settings that repeat it. A failure inside `aggregate_failures` keeps RSpec's own message, without them.

```ruby
let(:fuzz) { Fuzz.new( seed_var: 'BUILD_INFO_FUZZ_SEED', seed: 1475, runs_var: 'BUILD_INFO_FUZZ_RUNS', runs: 300 ) }
let(:random) { fuzz.random }

it 'reads back any record it wrote' do
  fuzz.each_run do
    # draw inputs from random, then check the property
  end
end
```

`spec/units/bin/build_info_fuzz_spec.rb` is a full example. Set the variables to try other seeds, or to run many more inputs. A stress run is a local run at a large run count, sometimes with a throwaway generator of richer inputs. Each failure it finds becomes a fixed example in the spec, and the generator is not committed. Stress runs use unit specs only.

## Mutation testing

mutant changes a subject's code one small way at a time and reruns the unit specs that name it. A change that no spec notices points at a spec gap, or at code nothing needs. It is advisory: run it on demand while writing unit specs, and act on what it shows. CI never runs it, no self-test of the installed gem runs it, and no result is recorded.

mutant is declared only in its own Gemfile, `tools/mutation/Gemfile`, which adds it to Ceedling's, so the main Gemfile and its lockfile never name it. `rake mutation:setup` installs it on demand. Its lockfile isn't committed, so setup first seeds it from Ceedling's `Gemfile.lock` whenever that is newer. The copy's `BUNDLED WITH` line lets a newer Bundler, such as Bundler 4, switch to the locked version rather than refuse the `bundler ~> 2.5` mutant's Gemfile inherits, and mutant runs against the gem versions Ceedling's lockfile pins, where mutant's own requirements allow. It needs Ruby 3.3 or later, a non-Windows host, and Ruby's headers for the native extensions of some of its dependencies. `rake "mutation:run[<subject>,<file>]"` runs it. The subject is a mutant expression, such as `CIdentifier`, `CIdentifier.fold` or `Migration*`. The file is what loads it, as Ceedling's own code requires it, such as `ceedling/c_identifier`, or `cli_helper` for a file in `bin/`. A third argument narrows the specs from the default `spec/units`. mutant loads the file before any spec, so the task first loads RSpec and the unit specs' helper, as every unit spec does, and puts `lib/ceedling` on the load path, as the launcher does for code in `bin/`. `rake mutation:specs` runs the task's own specs.

```shell
rake "mutation:run[CIdentifier,ceedling/c_identifier]"
```

mutant selects the example groups whose descriptions name the subject, so a spec written as `describe CIdentifier` is found. A surviving mutation that changes no behavior, such as dropping an explicit `return`, needs no spec.
