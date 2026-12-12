# The SBOM tooling

`tools/sbom/` generates the CycloneDX and SPDX documents published with every release. With no options it describes the Ceedling gem. A build that packages Ceedling inside another gem passes a profile, a YAML file that names the other gem, chooses which gem dependencies to include, and states the document’s scope. The tooling lives in the repository only and never ships in the gem.

- [How a document is made](#how-a-document-is-made): the stages, and where a profile enters
- [Gem categories](#gem-categories): runtime and self-test gems, and how each format marks them
- [The license list](#the-license-list): one list per category, and the checks that keep it current
- [Describing another gem](#describing-another-gem): the profile file, every key, and its rules
- [Checking a change](#checking-a-change): the specs, the golden documents, the fuzz specs, and validation

What the published documents contain, and why, is described for users in [Software Bill of Materials][sbom]. How to record a new dependency’s license is part of the [development workflow][licenses].

## How a document is made

Generation runs in four stages, and only the first reads anything. `Sources` reads the gemspec, `Gemfile.lock`, the submodules, the vendored headers and the license files. `Inventory` turns those facts into one component model. The two serializers render that model, so the documents cannot disagree with each other.

```mermaid
flowchart LR
  S[Sources<br/>gemspec, lockfile,<br/>submodules, licenses] --> G[Generator<br/>categories,<br/>license checks]
  P[Profile<br/>optional YAML] -.-> G
  G --> I[Inventory<br/>component model]
  I --> C[CycloneDX 1.6]
  I --> X[SPDX 2.3]
```

A profile changes what the generator asks for and what the documents say about themselves. It never changes how a component is identified or rendered. With no profile, the generator reads `ceedling.gemspec`, includes runtime gems only, and writes `ceedling-<version>.cdx.json` and `ceedling-<version>.spdx.json`.

```shell
 > rake sbom:build
 > rake sbom:build SBOM_PROFILE=path/to/profile.yml
```

## Gem categories

Gem dependencies fall into two categories, both taken from the gemspec. `runtime` is everything `add_dependency` reaches in `Gemfile.lock`, which `gem install` brings. `selftest` is everything `add_development_dependency` reaches, which are the [self-test gems][selftest] the packaged suites need. A gem both reach counts as runtime, once.

Ceedling’s own documents include runtime gems only. A profile can add the self-test gems, for a gem that installs them.

Each format marks a self-test gem its own way, and leaves a runtime gem unmarked:

| Format | A self-test gem carries |
|---|---|
| CycloneDX | The component property `ceedling:dependency-category` with the value `selftest` |
| SPDX | A `TEST_DEPENDENCY_OF` relationship from the gem’s package to the root |

The document’s own statements change to match. `ceedling:selftest-dependencies` says the self-test gems are included, and `ceedling:excluded-development-dependencies` then names only the development gems neither category reaches.

## The license list

`tools/sbom/gem_licenses.rb` records a license for every gem in either category, filed under that category. Gemfile.lock records no license, so the list is the only source the documents have.

The checks run for every category on every generation, whether or not the document includes it. A stale self-test entry therefore fails Ceedling’s own CI, where the fix belongs, rather than a later build that includes self-test gems. The checks report a gem that arrived without an entry, an entry whose gem left, and a version that moved away from the one its entry was verified against. A gem that moves between categories is reported as leaving one and arriving in the other, so its entry is filed again deliberately.

## Describing another gem

A profile is a YAML file of five optional keys. An empty file describes Ceedling, exactly as no file does.

```yaml
gemspec: outer.gemspec           # Relative to the repository root. Default ceedling.gemspec
name: outer-product              # The root component, its gem PURL, and the SPDX document name
output: outer                    # Files become outer-<version>.cdx.json and .spdx.json. Default: name
categories: [runtime, selftest]  # runtime is required. Default [runtime]
properties:                      # Document statements, by name
  ceedling:scope: "Describes the outer-product gem as distributed. ..."
  ceedling:plugin-tools: null    # null drops a default statement
```

Each key is checked before anything is read, and a profile with any problem stops generation with a message naming the key:

- `gemspec` is a relative path ending in `.gemspec`.
- `name` and `output` are gem names: letters, digits, `.`, `_` and `-`, with at least one letter.
- `categories` names only `runtime` and `selftest`, and includes `runtime`. Their order in the file does not matter.
- Each property is text, or `null`. A property with the name of a default statement replaces it in place. Any other name is added after the defaults.
- The file is plain YAML. Aliases, tags and Ruby objects are refused.

The version still comes from the gemspec, and the version in it comes from `lib/version.rb`. A build that stamps its own version there gets that version in both documents.

## Checking a change

`rake sbom:specs` runs every spec in `tools/sbom/spec/`. CI runs them on every pull request, then generates both documents from the repository and validates them.

**The golden documents** hold whole documents still. `tools/sbom/spec/golden/` keeps the output for no profile and for a self-test profile, generated from fixed inputs in `golden/fixture.rb`. Every key, order and identifier is compared, so a change that keeps each fact right while changing what a consumer reads still fails. When a change to the output is intended, regenerate them and review the difference as part of the pull request:

```shell
 > SBOM_GOLDEN_UPDATE=1 bundle exec rspec tools/sbom/spec/golden_spec.rb
```

**The fuzz specs** in `fuzz_spec.rb` try random profiles, lockfiles and gem names against properties that must always hold. Their inputs are repeatable. A failure names its seed, and `SBOM_FUZZ_SEED` and `SBOM_FUZZ_RUNS` try other seeds or more runs:

```shell
 > SBOM_FUZZ_SEED=7 SBOM_FUZZ_RUNS=2000 bundle exec rspec tools/sbom/spec/fuzz_spec.rb
```

**Validation** checks both documents against their published JSON schemas, then checks the SPDX document with `pyspdxtools`, SPDX’s own validator. The schemas miss some of SPDX’s rules, such as which characters an `SPDXID` may contain. Run the same checks locally from a Python environment:

```shell
 > pip install check-jsonschema spdx-tools
 > check-jsonschema --schemafile https://raw.githubusercontent.com/CycloneDX/specification/1.6/schema/bom-1.6.schema.json ceedling-*.cdx.json
 > check-jsonschema --schemafile https://raw.githubusercontent.com/spdx/spdx-spec/v2.3/schemas/spdx-schema.json ceedling-*.spdx.json
 > pyspdxtools --infile ceedling-*.spdx.json
```

[sbom]: ../project/sbom.md
[licenses]: workflow.md#recording-a-dependencys-license
[selftest]: workflow.md#the-self-test-gems

<br/><br/>
