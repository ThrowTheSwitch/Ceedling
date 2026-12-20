# Ownership

`OwnershipLedger` records which tests own each artifact. A delta build removes leftovers by that record and never by inference. The ledger never removes a file it did not record.

## Contents

- [Entries](#entries) covers what the ledger records, when, and where it saves.
- [Leftovers](#leftovers) covers which artifacts a build removes, and when.
- [Clean and clobber](#clean-and-clobber) covers the tasks that empty the build tree.
- [Code](#code) lists the file and the interface.

## Entries

An entry maps a placement to its identity, its owners and the stage that writes it. The ledger holds one entry per placement.

- **Ownership alone.** The ledger records identities so it knows each artifact's owners. It never decides whether an artifact is stale, since the dependency cache saves each fingerprint once its artifact is written, as [STAGES.md](STAGES.md#the-dependency-cache) says.
- **Recorded first.** Each stage records every test's planned artifacts in one batch, before it writes any, and stage 4 records each round's stand-ins that way. The load records the vendor copies in one batch before it syncs them, since no stage writes them. The ledger saves once per batch, and only when an entry changed, so a no-op build saves nothing. A run that stops partway leaves no artifact unrecorded.
- **Shared roots.** The roots every build context shares hold mocks, CMock's copies, Partials, routes headers, preprocessed files, runners, stand-ins, isolation copies and vendor copies. They have one ledger per build root, whose owners are each a test in a build context, or the build for a vendor copy. So a shared file a test owns is a leftover only when no test in any context still plans it, and a context that plans fewer mocks never removes a file another context uses.
- **Context-bound roots.** The out, dependencies and results roots sit below one build context, as [PLACEMENT.md](PLACEMENT.md#layout) says. Each context keeps its own ledger for them.
- **Saved** in its own files below `build/cache/`, beside the dependency cache, with a schema version of their own: `.shared.ledger.json` for the shared roots, and `.<context>.ledger.json` for each build context's, `.release.ledger.json` included. Each changed batch saves the whole ledger by a temporary file and a rename, so a run that stops partway leaves the last batch's ledger whole.
- **Origins.** Each entry records its identity's origin, the file it was generated from, such as the header a mock mocks.
- **Plugin records.** A documented plugin-facing call records a generated file under the plugin's build context as owner, so the ledger removes it once the plugin no longer plans it. The plugin docs describe it beside the settings a plugin declares for its fingerprints.
- **Outputs.** Each file an artifact writes beside it, such as CMock's copy, a dependency file, a list file, a map or a coverage notes file, has its own entry under its artifact's identity. An output its artifact no longer writes is a leftover, and an artifact that leaves takes its outputs with it.
- **Several owners.** An entry may list several owners, and it stays while any owner remains.
- **Plugin hooks** receive each mock's placement from the build plan, so they always see the current mocks.

## Leftovers

A leftover is an artifact that no owner in this build plans. The ledger removes it before any later stage can search it.

- **When.** Once a test's plan for an artifact kind is complete, the ledger removes each artifact of that kind the test owned last build and no longer plans. Mocks, CMock's copies, Partials, routes headers, runners, preprocessed files and the isolation copies of headers that stage 5 plans complete at stage 5. Objects and their outputs, executables, source copies, the isolation copies of headers that stage 14 plans, and results complete at stage 14.
- **Gone origins.** When an entry's origin no longer exists, no build context can plan the file again, so the ledger removes it at once, whatever other contexts' last plans hold. Every other shared file waits until no test in any context plans it. So a mock of a header that moved goes at the next build of any context, though a context that hasn't run since still lists it.
- **Untested sources.** gcov and Bullseye compile each untested source with no test, so its object and the object's outputs are owned by the build context, recorded through the plugin call above. They complete once the plugin's list of untested sources is complete.
- **Vendor copies.** The build owns each vendor copy the project's settings use: Unity's always, CMock's with mocks, CException's with exceptions and `ceedling.h`'s with Partials. Its plan for them is complete at the load of a test or release build, whichever it is. A copy the settings no longer use, such as CMock's once mocks are off, is removed then. A build that syncs fewer copies, such as a release, removes none for that, and a command that builds nothing, such as `files:*`, neither syncs nor removes a copy.
- **The release.** A release artifact's owner is the release. Its leftovers are the release artifacts the last release planned and this one doesn't, and the ledger removes them once the release's plan is complete.
- **Stand-ins.** Stage 4's rounds search the stand-ins that earlier rounds wrote, so their removal can't wait for stage 4's plan to complete. When stage 4 runs for a test, it starts by removing every stand-in the test owned last build, and each round writes the stand-ins it plans.
- **Owners that leave.** When the ledger loads, an owner whose test file is no longer in the test collection leaves every entry. The build, a vendor copy's owner, never leaves. An entry with no owner left is removed.
- **Exact names.** A rerun removes a test's results by their placements, never by a glob.
- **Only its own.** The ledger removes only files it recorded. A file it never recorded stays until a clobber.

## Clean and clobber

`ceedling clean` empties the out, dependencies and results roots of each build context, and the release's, with their ledgers. It finds those ledgers by the glob `build/cache/.*.ledger.json`, less `.shared.ledger.json`, so a plugin's build context, an out-of-tree plugin's included, needs no registration. Mocks, Partials, preprocessed files and runners stay, with the shared ledger that records them, so the next build regenerates only what changed. A clobber removes the build root, every ledger included. It also empties `:cmock` ↳ `:mock_path` when that sits outside the build root, since every overlay root lies below it. Files an earlier release wrote were never recorded, so an upgrade needs one clobber.

## Code

- `lib/ceedling/paths/ownership_ledger.rb` holds `OwnershipLedger`, a record that saves in its own files beside the dependency cache.
- `record( identities, stage: )`, `remove_leftovers( owner, kind, planned )` and `leave( owners )` are its interface. The plugin call that records a generated file reaches `record` with the plugin's build context as owner.
- Specs: `spec/units/paths/ownership_ledger_spec.rb`. The contract rows of area `DELTA` build real projects across builds.
