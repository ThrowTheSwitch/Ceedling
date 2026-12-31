---
toc_depth: 2
---

# Plugin Option 3: Rake Tasks

This plugin type adds custom Rake tasks to your project that can be run with `ceedling <custom_task>`.

Naming and location conventions: `<plugin_name>/<plugin_name>.rake`

!!! warning "Rake will be fully deprecated in the future"
    The Ceedling project is working towards fully removing Rake as a runtime dependency.

## Example Rake task

```ruby
# Only tasks with description are listed by `ceedling -T`
desc "Print hello world to console"
task :hello_world do
  sh "echo Hello World!"
end
```

Resulting, example command line:

```shell
 > ceedling hello_world
 > Hello World!
```

## Running a test build from a Rake task

A Rake task can trigger a full test build itself by calling
`@ceedling[:test_invoker].setup_and_invoke`. Pass a context symbol unique to
your plugin. Ceedling uses this context to distinguish build pipelines. It
also keeps your build’s delta build state separate from ordinary test builds.
See [Delta Builds](../../getting-started/builds.md) for how this tracking works.

Define the task within a `namespace`. Ceedling recognizes a task that runs tests by
its namespace, and then copies Unity and CMock into the build directory ahead of it.
On a clean build directory, a task outside any namespace stops with ``Found no file
`unity.c` in search paths``.

```ruby
namespace :my_plugin do
  desc 'Run every test through my plugin'
  task all: [:prepare] do
    @ceedling[:test_invoker].setup_and_invoke( tests: COLLECTION_ALL_TESTS, context: :my_plugin )
  end
end
```

A plugin whose reports read the original source of a Test Partial adds
`:partial_originals` to `options:`, as in `setup_and_invoke( tests: tests,
context: :my_plugin, options: [:partial_originals] )`. The build then compiles
each original, which a plain test build
[never does](../../testing-guide/partials/overview.md#what-becomes-of-the-original-source).
The gcov and Bullseye plugins do this.

## Example Rake plugin layout

Project configuration file:

```yaml
:plugins:
  :load_paths:
    - support/plugins
  :enabled:
    - hello_world
```

Ceedling project directory structure:

```
project/
├── project.yml
└── support/
    └── plugins/
        └── hello_world/
            └── hello_world.rake
```

<br/><br/>
