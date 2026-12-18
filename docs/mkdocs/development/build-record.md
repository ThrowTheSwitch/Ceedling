# The build record

Every released Ceedling gem carries a `build_info.yml` in its root. It names the products in the gem, the commit each was built from, each one’s license in brief, and how the gem was assembled. `ceedling version` reports from it. A build that packages Ceedling inside another product’s gem adds its own entry to the record, so one installation can account for both.

- [What the record is for](#what-the-record-is-for): the problem it solves, and who reads and writes it
- [How `ceedling version` uses it](#how-ceedling-version-uses-it): what is reported with, without, and despite a record
- [Generating a record](#generating-a-record): the Rake task, and where its values come from
- [Packaging Ceedling in another product](#packaging-ceedling-in-another-product): how another build ingests Ceedling’s record
- [Format](#format): an example, every field, and the rules between them
- [Changing the format](#changing-the-format): adding a field, and when to bump the revision

## What the record is for

The record ties an installed gem to the exact source it came from. A version number alone cannot do that, because a pre-release or a repackaged build may be cut from any commit.

Ceedling owns the schema, and everything else depends on it. `bin/build_info.rb` defines and reads the format, and it ships in the gem. `tools/build_info/` generates Ceedling’s own record, and it does not.

A development checkout has no record. `build_info.yml` is generated during a release build and is never committed.

## How `ceedling version` uses it

`ceedling version` lists every product in the record, in order, with its version and abbreviated commit. The first product is the one the user installed. Its name also heads the version report and the list of commands in `ceedling help`. The documentation link at the end of `ceedling help` follows the last product’s version, which is Ceedling’s own.

```text
Welcome to Outer Product!

  Outer Product => 2.0.0-01234567
       Ceedling => 1.2.4-082a272a
  ----------------------
  /path/to/installation/

  Build Frameworks
  ----------------------
       CMock => 2.7.2
       Unity => 2.7.2
  CException => 1.3.5

  Licenses
  ----------------------
  Outer Product => Commercial license
       Ceedling => MIT License

  The SBOM for this release is the definitive license record.
```

The report ends with each product’s license in brief. The wording comes from the record, so each product supplies its own. When a project selects another installation, the licenses are those of the selected one.

A missing or unreadable record never stops the command. The report falls back to Ceedling’s name, its version, and the commit in `GIT_COMMIT_SHA`. Without a usable record there is no license section either, because nothing else states one. A record that exists but cannot be read also adds a line saying why.

```mermaid
flowchart TD
    A[ceedling version] --> B{build_info.yml<br/>in the installation?}
    B -- No --> F[Report Ceedling, its version,<br/>and GIT_COMMIT_SHA]
    B -- Yes --> C{Readable, with a<br/>known format revision?}
    C -- Yes --> D[Report every product<br/>in record order]
    C -- No --> E[Add a line saying why] --> F
```

Vendored copies carry the record too. `ceedling new --local` and `ceedling upgrade` copy `build_info.yml` beside `GIT_COMMIT_SHA`, so a vendored Ceedling reports the same version as its source.

## Generating a record

The release workflow generates Ceedling’s record with a Rake task, after stamping the version and before building the gem. The task takes the name of the tag or branch being built.

```shell
 > rake "build_info:write[v1.2.4]"
 > rake build_info:specs
```

Nearly everything else comes from the checkout, so nobody edits a record by hand.

- **Version** comes from `lib/version.rb`. It is the release version once the release workflow has stamped that file, and a `.dev` version otherwise.
- **Commit** and **plugins** come from Git. Only committed plugins count, so a plugin another build adds to `plugins/` is never listed as Ceedling’s.
- **License** is a constant in `tools/build_info/generator.rb`. A spec fails when its identifier differs from the one in `ceedling.gemspec`.
- **Supported Rubies and platforms** are constants in `tools/build_info/generator.rb`. A spec fails when the Rubies differ from the test matrices in `ci.yml`.

Delete `build_info.yml` after generating one locally. Otherwise your checkout goes on reporting the commit it was generated from.

## Packaging Ceedling in another product

A build that packages Ceedling ingests Ceedling’s record rather than describing Ceedling itself. That leaves Ceedling’s facts with one author, whichever build is running.

1. Run `rake "build_info:write[<ref>]"` in the Ceedling checkout.
1. Read the result with `BuildInfo.read`, from `bin/build_info.rb`.
1. Put one complete entry for the enclosing product ahead of Ceedling’s entries. Copy Ceedling’s entries unchanged and in order.
1. Replace the `build` section with one describing the enclosing build.
1. Check the new record with `BuildInfo#validate!`, and package it as `build_info.yml` in the gem’s root.

## Format

The record is YAML, and every value is text. The reader takes each value as written, since YAML’s own typing would read an unquoted commit of only digits as a number.

This record describes a gem holding an enclosing product and Ceedling. Ceedling’s own releases have only the second entry.

```yaml
format_revision: "1"

products:
  - name: "Outer Product"
    version: "2.0.0"
    repository: ""
    ref: "v2.0.0"
    commit: "0123456789abcdef0123456789abcdef01234567"
    license:
      id: ""
      summary: "Commercial license"
    supported:
      ruby: ["3.3", "3.4"]
      platforms: ["linux-x64", "macos-arm64"]
    plugins:
      - { name: "extra", version: "1.0.0", source: "release", commit: "89abcdef0123456789abcdef0123456789abcdef" }

  - name: "Ceedling"
    version: "1.2.4"
    repository: "https://github.com/ThrowTheSwitch/Ceedling"
    ref: "v1.2.4"
    commit: "082a272a2a6086787c165b00e9a95cd0c88fb64e"
    license:
      id: "MIT"
      summary: "MIT License"
    supported:
      ruby: ["3.0", "3.1", "3.2", "3.3", "3.4", "3.5"]
      platforms: ["linux", "macos", "windows"]
    plugins:
      - { name: "beep", version: "1.2.4", source: "", commit: "" }
      # ...and every other plugin Ceedling ships

build:
  inputs:
    ceedling_ref: "manifest"
    plugin_source: "manifest"
  at: "2026-12-10T19:00:00Z"
  ruby: "3.3.6"
  lockfile_sha256: "a5a9e440b3efe03d54b8e8d4ec86c13411133c59eaad9e51f38bb9abcf435902"
```

### Fields

Every field is required in every entry. One that does not apply is blank, `""` for text and `[]` for a list, so a reader never has to ask whether a field exists. The fields `ceedling version` prints as names and versions are never blank, and must each fit on one line.

| Field | Meaning |
|---|---|
| `format_revision` | The revision of this format |
| `products` | Every product in the gem, in order |
| `products[].name` | The product’s name, as users should see it, in one line of text. Never blank. A record with a product lacking one cannot be read |
| `products[].version` | The product’s version, as published, in one line of text. Never blank |
| `products[].repository` | Where the source is. Blank when it is not public |
| `products[].ref` | The tag or branch built |
| `products[].commit` | The full commit built |
| `products[].license.id` | The license’s SPDX identifier or expression. One that is not on the SPDX list starts with `LicenseRef-`. Blank while a license has no identifier |
| `products[].license.summary` | The license in one line of text, as `ceedling version` prints it. Never blank |
| `products[].supported.ruby` | Supported Ruby series, such as `3.4` |
| `products[].supported.platforms` | Supported platforms, as an OS (`linux`) or an OS and CPU (`linux-arm64`) |
| `products[].plugins` | Plugins this product contributes to the gem |
| `products[].plugins[].name`, `.version` | The plugin’s name and version. A plugin Ceedling ships has Ceedling’s version |
| `products[].plugins[].source`, `.commit` | Where a separately built plugin came from. Blank for a plugin built with its product |
| `build.inputs` | What chose each input to a repackaging build. Blank for Ceedling’s own releases |
| `build.at` | When the gem was built, in UTC |
| `build.ruby` | The Ruby that built the gem |
| `build.lockfile_sha256` | Digest of the `Gemfile.lock` at the commit built |

### Rules

List order carries meaning. The first product is the one the user installed, and each later product is a component of the one before it.

A product supports no more than the product after it. The first product’s supported lists are therefore the ones that apply to the installation. An OS and CPU pair counts as within its OS, so `linux-arm64` is within `linux`. Ruby series must match exactly. A blank list makes no claim, so a product’s list can be blank only when the next product’s is.

A product’s license covers what that product adds to the gem, its listed plugins included. It says nothing about the products after it, so a license on an enclosing product never replaces Ceedling’s.

The record’s licenses are a summary. They leave out the gems Ceedling depends on and the projects vendored inside it, such as Unity and CMock. The SBOM published with a release covers those, and it is the definitive license record.

Facts about one product belong in its entry. Anything about the gem as a whole belongs in a top-level section beside `products`, as `build` does.

## Changing the format

Adding a field is a compatible change. Add it to the schema in `bin/build_info.rb`, the generator, and this page. `BuildInfo#validate!` then requires it of every entry, so a repackaging build fails until it supplies a value for its own product.

`format_revision` changes only when an existing reader would misread the new format, as when a field changes meaning or moves. An older Ceedling refuses a revision it does not know and reports without the record. That matters because one Ceedling often reads another’s record, as when an installed gem reports on a project’s vendored copy.
