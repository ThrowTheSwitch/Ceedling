# Edits

This directory holds the operations rules use to change a configuration: rename a key, replace a value, remove, insert, move, and rewrite an entry. Each operation returns text edits paired with a declared effect on the data, and changes as few characters as it can, so the comments and layout around a change stay exactly as they were.

Everything that can be done to one token is done to that token alone. Renaming a key or rewriting a scalar replaces only those characters, and a trailing comment on the line is untouched. Removing or moving an entry takes its original lines, with the comments directly above it, and a move re-indents them as a block. Only a restructure writes new YAML for existing content, and it keeps the comments it replaces by moving them above the new block, each marked `# [migrated from line N]`. Comments that leave the file with a removed entry are reported as dropped, so none is lost silently.

## The shape of the code

| File | Class or module | Role |
| --- | --- | --- |
| [`operations.rb`](operations.rb) | `Migration::Operations` | The operations rules make, through `Plan`. Routes edits inside flow collections to `FlowEdits` and moves to `Mover` |
| [`flow_edits.rb`](flow_edits.rb) | `Migration::FlowEdits` | Edits inside `[a, b]` and `{a: 1}`. A one-line flow collection is rewritten whole on its line; one across several lines, or one that would come to hold a `:symbol`, is regenerated in block style |
| [`mover.rb`](mover.rb) | `Migration::Mover` | Moving an entry and its leading comments to a new key path, creating missing parents |
| [`removal.rb`](removal.rb) | `Migration::Removal`, `Migration::Unsupported` | Which lines removing an entry takes, including an emptied parent and stray blank lines, and the error for an edit that cannot be made safely |
| [`placement.rb`](placement.rb) | `Migration::Placement` | Where a new entry goes, writing any missing levels of its path above it |
| [`block_emitter.rb`](block_emitter.rb) | `Migration::BlockEmitter` | Data as YAML lines in Ceedling's house style, fitted to the file: `:symbol:` keys, the file's indentation and booleans, and quoting only where YAML needs it |
| [`reindent.rb`](reindent.rb) | `Migration::Reindent` | Shifting lines of YAML left or right as a block |
| [`edit.rb`](edit.rb) | `Migration::TextEdit`, `Migration::LinesEdit` | A replacement of characters, and a replacement of whole lines; a `LinesEdit` whose last line is one before its first is an insertion |
| [`effects.rb`](effects.rb) | `Migration::Effect` | What a change does to the data (`Set`, `Delete`, `Rename`), applied to loaded data to predict the result |
| [`change_set.rb`](change_set.rb) | `Migration::Change`, `Migration::ChangeSet` | One rule's changes, accepted whole or refused, and applied from the end of the file backward so earlier positions stay valid. Tracks each line's original line number for the log |
| [`operation_support.rb`](operation_support.rb) | `Migration::OperationResult`, `Migration::OperationSupport` | What an operation returns, and the helpers operations share |

## What is refused

An operation raises `Unsupported` rather than make an edit it cannot make safely in text. The cases include an entry that shares its lines with other content, a key with no text of its own, adding to or moving into anchored text that an alias repeats, moving an entry into itself or into a flow collection, moving text that holds an alias or a used anchor, and changing a block scalar that ends a file with no final newline. `ChangeSet` separately refuses a change that overlaps another change, or touches anchored text an alias repeats. In every case the rule's plan reports the configuration as unmigrated and the text stays as it was.

libyaml limits what can be written. It rejects a plain `:symbol` anywhere inside a flow collection, so `BlockEmitter#flowable?` is false for any value holding a Symbol, and such values are always written in block style.
