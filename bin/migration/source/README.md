# Source Text

This directory turns a configuration file's bytes into UTF-8 lines and turns lines back into bytes, so that a file nobody changed writes back byte for byte. Everything else in the migration works on plain lines without line terminators and never sees an encoding, a byte order mark, or a carriage return.

Reading is independent of the platform and locale. Text is decoded as UTF-8, falling back to a legacy encoding only when the bytes are not valid UTF-8, and `Encoding.default_external` plays no part. The file's line ending style is its most common one; lines that ended any other way are recorded so the log can say they were normalized.

| File | Class or module | Role |
| --- | --- | --- |
| [`source_text.rb`](source_text.rb) | `Migration::SourceText` | Bytes to lines, recording the byte order mark, encoding, dominant line ending, lines with other endings, and whether the file ended with a line ending. `with_lines` keeps all of that around edited lines |
| [`text_writer.rb`](text_writer.rb) | `Migration::TextWriter` | Lines back to bytes in the original encoding, line ending, and byte order mark, written to a temporary file and renamed into place so a failure never leaves a partial file |

A file that does not end with a line ending keeps not ending with one. That matters to YAML in one place: a block scalar on the file's last line loads without a trailing newline, so the edit layer refuses changes that would add or remove the line after one.
