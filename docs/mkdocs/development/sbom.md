# The SBOM tooling

`tools/sbom/` generates the CycloneDX and SPDX documents published with every release. With no options it describes the Ceedling gem. A build that packages Ceedling inside another gem passes a profile, a YAML file that names the other gem, chooses which gem dependencies to include, adds what else the gem ships, and states the document’s scope. A profile can also name the gem’s [build record][record], which supplies the root’s license and the source it was built from. The tooling lives in the repository only and never ships in the gem.

- [How a document is made](#how-a-document-is-made): the stages, and where a profile enters
- [Gem categories](#gem-categories): runtime and self-test gems, and how each format marks them
- [The license list](#the-license-list): one list per category, and the checks that keep it current
- [Describing another gem](#describing-another-gem): the profile file, every key, and its rules
- [Adding components](#adding-components): plugins, helper programs and their modules, and how each format renders them
- [Reading a build record](#reading-a-build-record): the root’s license and pedigree, and the checks against the record
- [Checking a change](#checking-a-change): the specs, the golden documents, the fuzz specs, and validation

What the published documents contain, and why, is described for users in [Software Bill of Materials][sbom]. How to record a new dependency’s license is part of the [development workflow][licenses].

## How a document is made

Generation runs in four stages, and only the first reads anything. `Sources` reads the gemspec, `Gemfile.lock`, the submodules, the vendored headers and the license files. `Inventory` turns those facts into one component model. The two serializers render that model, so the documents cannot disagree with each other.

```mermaid
flowchart LR
  S[Sources<br/>gemspec, lockfile,<br/>submodules, licenses] --> G[Generator<br/>categories,<br/>license checks]
  P[Profile<br/>optional YAML] -.-> G
  B[Build record<br/>named by profile] -.-> G
  G --> I[Inventory<br/>component model]
  I --> C[CycloneDX 1.6]
  I --> X[SPDX 2.3]
```

A profile changes what the generator asks for, what it adds, and what the documents say about themselves. It never changes how Ceedling’s own components are identified or rendered. With no profile, the generator reads `ceedling.gemspec`, includes runtime gems only, and writes `ceedling-<version>.cdx.json` and `ceedling-<version>.spdx.json`.

```shell
 > rake sbom:build
 > rake sbom:build SBOM_PROFILE=path/to/profile.yml
```

## Gem categories

Gem dependencies fall into two categories, both taken from the gemspec. `runtime` is everything `add_dependency` reaches in `Gemfile.lock`, which `gem install` brings. `selftest` is everything `add_development_dependency` reaches, which are the [self-test gems][selftest] the packaged suites need. A gem both reach counts as runtime, once.

Ceedling’s own documents include runtime gems only. A profile can include the self-test category too. A gem that installs the self-test gems can instead name a gemspec that declares them with `add_dependency`, which makes them runtime gems like any other.

Each format marks a self-test gem its own way, and leaves a runtime gem unmarked:

| Format | A self-test gem carries |
|---|---|
| CycloneDX | The component property `ceedling:dependency-category` with the value `selftest` |
| SPDX | A `TEST_DEPENDENCY_OF` relationship from the gem’s package to the root |

The document’s own statements change to match. `ceedling:selftest-dependencies` says the self-test gems are included, and `ceedling:excluded-development-dependencies` then names only the development gems neither category reaches.

## The license list

`tools/sbom/gem_licenses.rb` records a license for every gem in either category, filed under that category. Gemfile.lock records no license, so the list is the only source the documents have.

A gem keeps its entry whichever category a profile’s gemspec puts it in. A profile can add entries for gems Ceedling’s list lacks, under `gem_licenses`, in the same shape as the list’s own. An entry for a gem Ceedling’s list already records stops generation, so a profile can’t override one of Ceedling’s.

The checks compare the list with Ceedling’s own gemspec on every generation, whatever gemspec a profile names, and in every category, whether or not the document includes it. A stale self-test entry therefore fails Ceedling’s own CI, where the fix belongs, rather than a later build that includes self-test gems. The document’s own gems are then checked against the entries they use, which catches a profile entry nothing uses. The checks report a gem that arrived without an entry, an entry whose gem left, and a version that moved away from the one its entry was verified against. A gem that moves between categories is reported as leaving one and arriving in the other, so its entry is filed again deliberately.

## Describing another gem

A profile is a YAML file of optional keys. An empty file describes Ceedling, exactly as no file does.

```yaml
gemspec: outer.gemspec           # Relative to the repository root. Default ceedling.gemspec
name: outer-product              # The root component, its gem PURL, and the SPDX document name
output: outer                    # Files become outer-<version>.cdx.json and .spdx.json. Default: name
categories: [runtime, selftest]  # runtime is required. Default [runtime]
properties:                      # Document statements, by name
  ceedling:scope: "Describes the outer-product gem as distributed. ..."
  ceedling:plugin-tools: null    # null drops a default statement
build_record: build_info.yml     # Relative to the repository root. See Reading a build record
components: [ ... ]              # See Adding components
gem_licenses:                    # Entries Ceedling's license list lacks, by category
  selftest:
    example: { license: MIT, verified_for: 1.0.0, source: "its gemspec" }
organization: Example Org        # The SPDX document's creator. Default ThrowTheSwitch.org
namespace: https://example.com/spdx  # Where SPDX namespaces begin. Default https://throwtheswitch.org/spdx
```

Each key is checked before anything is read, and a profile with any problem stops generation with a message naming the key:

- `gemspec` is a relative path ending in `.gemspec`.
- `name` and `output` are gem names: letters, digits, `.`, `_` and `-`, with at least one letter.
- `categories` names only `runtime` and `selftest`, and includes `runtime`. Their order in the file does not matter.
- `build_record` is a relative path.
- `organization` is one line of text. `namespace` is an `http` or `https` URL with no query or fragment. A trailing slash is dropped.
- Each property is text, or `null`. A property with the name of a default statement replaces it in place. Any other name is added after the defaults.
- The file is plain YAML. Aliases, tags and Ruby objects are refused.

The version still comes from the gemspec, and the version in it comes from `lib/version.rb`. A build that stamps its own version there gets that version in both documents.

## Adding components

The `components` key lists what the gem ships beside Ceedling. Each entry becomes a top-level component, with its `children` nested inside it. The builds that produce these components know them, and Ceedling does not, so they arrive as data and are only checked here.

```yaml
components:
  - name: example_plugin
    kind: plugin                  # plugin, helper or module
    path: plugins/example_plugin  # Where it sits in the gem. Required
    version: 2.0.0
    purl: pkg:generic/example/example_plugin@2.0.0
    license: null                 # An SPDX expression, or null where none applies
    children:
      - name: example_plugin helper
        kind: helper
        path: plugins/example_plugin/bin
        binaries:                 # One compiled file per platform
          linux-x64: { file: example_plugin_linux_x64, sha256: <64 hex digits> }
        children:
          - { name: stdlib, kind: module, path: "plugins/example_plugin/bin#stdlib",
              purl: pkg:golang/stdlib@1.26.3, license: BSD-3-Clause }
```

Each binary becomes a component of its own, of kind `binary`, inside the helper that lists it. A digest describes one file, and a helper built for four platforms is four files. A binary takes its helper’s version, and its path is the helper’s path plus its file name.

Each kind renders as follows. Nesting is a nested `components` list in CycloneDX, and a `CONTAINS` relationship in SPDX.

| Kind | CycloneDX type | SPDX purpose | Also carries |
|---|---|---|---|
| `plugin` | `library` | `LIBRARY` | |
| `helper` | `application` | `APPLICATION` | |
| `module` | `library` | `LIBRARY` | |
| `binary` | `file` | `FILE` | A SHA-256 hash, and the platform: the property `ceedling:platform` in CycloneDX, the package comment in SPDX |

A list with any problem stops generation with a message naming the entry and key. Names and versions are one line of text. A PURL starts `pkg:`. A license must parse as an SPDX expression, though whether each identifier is on SPDX’s list is left to schema validation. A platform is lower case, such as `linux-x64`, and a digest is 64 lower-case hex digits. Two components with the same kind and path, which would share a reference, also stop it.

## Reading a build record

A profile that names a build record takes three things from it. The record’s first product is the installed gem, the document’s root, and each later product is source that gem was built from.

- **The root’s license** is the first product’s license `id`. A blank `id` leaves the root without one, since Ceedling’s license file says nothing about the other gem. A `LicenseRef-` identifier takes the product’s license summary as its text, which SPDX requires.
- **The root’s pedigree** lists each later product as an ancestor, with a GitHub PURL at the product’s commit, such as `pkg:github/throwtheswitch/ceedling@<sha>`. CycloneDX gives the root a `pedigree`; SPDX relates the root to each ancestor with `VARIANT_OF`. A later product without a GitHub repository stops generation.
- **Checks against the record.** The first product’s version must equal the gemspec’s. When the record lists more than one product, the first product’s plugins must equal the profile’s `plugin` components, name for name and version for version. Any difference stops generation and is named.

The record is read with Ceedling’s own reader, and a record it refuses stops generation.

## Checking a change

`rake sbom:specs` runs every spec in `tools/sbom/spec/`. CI runs them on every pull request, then generates both documents from the repository and validates them.

**The golden documents** hold whole documents still. `tools/sbom/spec/golden/` keeps the output for no profile, for a self-test profile, and for a profile with components and a build record, generated from fixed inputs in `golden/fixture.rb`. Every key, order and identifier is compared, so a change that keeps each fact right while changing what a consumer reads still fails. When a change to the output is intended, regenerate them and review the difference as part of the pull request:

```shell
 > SBOM_GOLDEN_UPDATE=1 bundle exec rspec tools/sbom/spec/golden_spec.rb
```

**The fuzz specs** in `fuzz_spec.rb` try random profiles, components, build records, lockfiles and gem names against properties that must always hold. Their inputs are repeatable. A failure names its seed, and `SBOM_FUZZ_SEED` and `SBOM_FUZZ_RUNS` try other seeds or more runs:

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
[record]: build-record.md

<br/><br/>
