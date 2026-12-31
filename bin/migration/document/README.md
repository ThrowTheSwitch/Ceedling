# The Configuration Document

This directory builds `ConfigDocument`, one immutable snapshot of a configuration file seen three ways at once: as text lines, as an index of YAML nodes by key path with their positions, and as the data Ceedling would load. Rules read all three. Edits change only the text, and a new snapshot is built from the edited text after every rule, so each rule sees what the one before it produced.

The three views come from two parses. Psych's node API gives the positions of keys and values, and Ceedling's own `YamlWrapper` gives the data, loaded exactly as a build would load it. Psych discards comments, so `CommentMap` finds them in the text, using the index's scalar positions to tell a comment from a `#` inside a value. Lines and columns are 0-based throughout this directory, as Psych reports them; logging converts to 1-based.

| File | Class or module | Role |
| --- | --- | --- |
| [`config_document.rb`](config_document.rb) | `Migration::ConfigDocument` | The snapshot: lines, index, data, comments, and style. Looks up entries and values by key path, and builds the next snapshot from edited lines |
| [`node_index.rb`](node_index.rb) | `Migration::NodeIndex`, `Migration::DocumentRoot` | Every mapping entry and sequence item by key path, merge keys, scalar positions, and the anchored text aliases repeat, which edits must not touch |
| [`entry.rb`](entry.rb) | `Migration::Entry` | One entry or sequence item and where it sits: first line, indent, and where its content really ends |
| [`spans.rb`](spans.rb) | `Migration::Spans` | Where a node's content ends. Psych ends a block collection or block scalar at the next token, past blank lines and comments that belong to whatever follows |
| [`comment_map.rb`](comment_map.rb) | `Migration::CommentMap` | Each line as blank, comment, directive, or content, trailing comment columns, and the comments directly above an entry |
| [`style_profile.rb`](style_profile.rb) | `Migration::StyleProfile` | How the file is written, so added text matches it: indent step, sequence dash placement, and boolean spelling |
| [`key_path.rb`](key_path.rb) | `Migration::KeyPath` | A location as an Array of keys and indexes, rendered as Ceedling's logging writes key paths: `:project ↳ :use_test_preprocessor`, `[2]` for an item |
| [`psych_compat.rb`](psych_compat.rb) | `Migration::PsychCompat` | The one place the migration touches Psych's node API, so differences across the Psych versions Ceedling's Rubies ship stay in one file |

## What a document refuses

A document is built only from a file whose one document is a mapping, or that holds no data at all. A syntax error becomes a `ParseError` carrying the line and column Psych reports. Keys that reach a mapping only through an alias or a `<<:` merge have no text of their own; `ConfigDocument#indirect?` says so, and rules report such keys as unmigrated rather than editing text that is not theirs.
