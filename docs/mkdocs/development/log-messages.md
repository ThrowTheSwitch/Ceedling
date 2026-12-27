# Writing log messages

Ceedling's log messages speak to developers who know C but not Ceedling's inner workings. Each one says in plain words what went wrong, names everything involved, and gives the fix when it knows one. These rules apply to every message a contribution or plugin adds or changes.

## Who reads them

Ceedling's users are capable software developers, and they understand C. Most have only a loose grasp of how Ceedling, CMock and test runners work. Esoteric issues in preprocessing, C macros and header shadowing are likely beyond many of them as well.

A message therefore gives enough to diagnose the C problem or to find the topic in the docs, and no more. It never explains how Ceedling works inside, and it never prints a Ruby class name.

## What every message says

A message opens with what went wrong. It adds why, and how to fix it, when the code that logs it knows them.

It names every specific it has:

- each file, by its path relative to the project root
- the line, when it is known
- function and symbol names
- an `#include` exactly as written, delimiters and all
- each setting by its key path, as in `:paths` ↳ `:include`, and a tool argument with ➡️, as in `:tools` ↳ `:test_linker` ↳ `:arguments` ➡️ `` `${1}` ``
- a configured entry as written
- the test it applies to

A reader can then search their project and the docs for exactly what the message names.

## Paths

Every path in a message sits in single quotes, so a directory named `src` or `output` never reads as an English word. A directory ends with `/`.

```
#include "uart.h" in 'test/test_comm.c' reaches 'src/hal/uart.h' through the search path 'src/hal/'.
```

- **Everywhere.** A path in a sentence, in a list and in a heading takes the quotes alike.
- **Fragments.** Part of a path that names no directory, such as the end a file's path must match, takes the quotes but no `/`.
- **As written.** An `#include` and a directive keep their own delimiters, as in `#include "uart.h"` and `TEST_SOURCE_FILE("drivers/uart.c")`. They are C text, not paths.
- **Values.** A configured value that is no path takes backticks, as a tool argument does.

## Words

A plain sentence carries the meaning. Precise C words serve as its nouns, such as include text, search path, preprocessor and linker, because a C developer reads them reliably.

A term of Ceedling's own needs more. When a message uses one, such as a Partial or a paired source, a clause beside it says what it means. The reader gets the meaning and the word to search the docs for.

```
For each header a test includes, Ceedling links the source file that implements it, its paired source.
```

An `#include` is quoted as written, so its delimiters show its form. Where the form changes the outcome, the message says how, as in "an `#include` with angle brackets skips the including file's directory". Don't call an include "user" or "system". Either form can reach a project's own header.

## Layout

Guidance is for a failed build, or for a condition that could give an unexpected result. Only those messages use the layout that `Reportinator.generate_guidance()` builds. A notice that only informs is plain sentences, with no headings and no numbered options. No message writes its own `Fix:` line or headings. A lead alone may stay a plain string.

Guidance opens with the outcome. Its first line says what failed, or what may come out wrong, and names the file it happened to. How it happened comes after.

```
'test/test_comm.c' may test the wrong code. TEST_SOURCE_FILE("uart.c") names both 'src/hal/uart.c' and 'src/sim/uart.c', and Ceedling compiles 'src/hal/uart.c'.
```

One fix is a lone option, which reads as a plain sentence:

```ruby
message = Reportinator.generate_guidance(
  lead:    ':tools ↳ :test_compiler ↳ :executable ➡️ `gcc-14` does not exist in system search paths.',
  options: 'Put the directory that holds gcc-14 on your PATH.'
)
```

```
:tools ↳ :test_compiler ↳ :executable ➡️ `gcc-14` does not exist in system search paths.

Put the directory that holds gcc-14 on your PATH.
```

A fix that only makes sense after a short explanation of C or of Ceedling gives the explanation as a cause. Two or more fixes are numbered options. Alternatives count as separate fixes, so "rename or move the directory" becomes two options.

```ruby
message = Reportinator.generate_guidance(
  lead:     %q{'test/test_comm.c' can't build. Its #include "uart.h" reaches no header through this test's search paths.},
  causes:   'A compiler joins quoted include text to the including file\'s directory, then to each search path in order.',
  notes:    ["'src/hal/uart.h'", "'vendor/uart/uart.h'"],
  options:  ['Add the directory of the header you mean to :paths ↳ :include.',
             'Add it to this test alone with TEST_INCLUDE_PATH().'],
  closing:  'See the Ceedling docs on search paths.',
  headings: { notes: "HEADERS NAMED 'uart.h'" }
)
```

```
'test/test_comm.c' can't build. Its #include "uart.h" reaches no header through this test's search paths.

HOW THIS HAPPENS: A compiler joins quoted include text to the including file's directory, then to each search path in order.

HEADERS NAMED 'uart.h':
• 'src/hal/uart.h'
• 'vendor/uart/uart.h'

OPTIONS:
1. Add the directory of the header you mean to :paths ↳ :include.
2. Add it to this test alone with TEST_INCLUDE_PATH().

See the Ceedling docs on search paths.
```

- **Sections.** The lead comes first, then causes as bullets under HOW THIS HAPPENS, notes as bullets under NOTES, numbered OPTIONS and a closing line. `headings:` renames a section, as above.
- **One item.** A lone cause or note keeps its heading on the same line, as the cause above does. A lone option drops its heading and reads as a plain sentence.
- **Conditional items.** A `nil` item drops out, so write a conditional item as `(text if condition)`. An empty section is left out.
- **Lines.** Every line starts at the left margin, and the formatter never wraps an item. Terminals wrap long lines, and indented continuations wrap badly.

## Help toward a fix

Wherever Ceedling can help a user resolve a problem, it should. The help comes from one of two places.

- **Problems Ceedling finds itself.** A configuration check, a scan of a file's text or Ceedling's own logic each knows its cause directly. The code that finds the problem builds the message with `Reportinator.generate_guidance()`, and raises or logs it.
- **Toolchain failures.** A failed compilation, link or preprocessor run reports only in the toolchain's own words. The Build Step Doctor reads that output and its specialists add guidance on known causes. The Doctor writes the first sentence itself, such as "'src/uart.c' did not compile.", so a specialist starts at what the output shows. Since a specialist infers its cause, its lead hedges: "The compiler output appears to report… If so, …". `lib/ceedling/diagnostics/DOCTOR.md` explains how to add a diagnosis.

A message must still read well when the code that builds it doesn't know the file. Leave out the sentence or the words that would name it, and never print an empty name. The Doctor leaves out its first sentence in that case.

## Pointing to the docs

A message names a topic that a search of the documentation site finds easily:

```
See the Ceedling docs on TEST_SOURCE_FILE().
```

A message gives no URL. Pages move, and a reference to a topic outlasts them. Name the topic with words that appear in the docs' own headings, such as a macro name, a setting or a page title.

## Levels and labels

The verbosity level sets who sees a message. The label tells the reader what kind of message it is.

| Message | Level | Label |
| --- | --- | --- |
| A failure | raised as an exception, or logged at `Verbosity::ERRORS` | automatic, `ERROR:` |
| A problem that may give wrong results | `Verbosity::COMPLAIN` | automatic, `WARNING:` |
| Something the user should know, such as a choice Ceedling made for them | `Verbosity::COMPLAIN` | `LogLabels::NOTICE` |
| Detail for a closer look | `Verbosity::OBNOXIOUS` | as needed |

```ruby
@loginator.log( message, Verbosity::COMPLAIN, LogLabels::NOTICE )
```

At `Verbosity::COMPLAIN` the label `WARNING:` is automatic, so pass a label only when it differs, as `LogLabels::NOTICE` does.

## Printing to the console

Log through `@loginator`, never with `puts` or `$stdout`. The loginator prints messages in order, follows the user's verbosity and copies each message to the log file.

Direct printing can also corrupt a test's results on Windows. Ruby starts a program there by pointing its own `$stdout` and `$stderr` at the program for a moment. A line another thread prints in that moment lands in the program's captured output and is missing from the console.

Output that must bypass the loginator goes through `ConsoleWriter`, which prints safely while programs start. The TeamCity plugin uses it, since TeamCity needs each message at once and at any verbosity.

```ruby
require 'ceedling/console_writer'

ConsoleWriter.write( $stdout, "##teamcity[testStarted name='test_add']\n" )
```

## Repeats

Use `log_once` for a warning or notice that several tests can repeat. It shows the first message of a cause at the given verbosity, and each repeat in the same command at `Verbosity::OBNOXIOUS` under the same label. The log file gets them all.

```ruby
@loginator.log_once( message, Verbosity::COMPLAIN, LogLabels::NOTICE, cause: [:source_tie, entry, files] )
```

A `cause:` is any value that is equal for each repeat. Give it the kind of message and the specifics one fix would settle, such as an entry as written and the files it names. Never change the value afterward.

Leave the test out of the cause where one fix serves every test that meets it. The first message then names its test. Keep the test in the cause where the message is about that test alone, as the notice of a header copy is. Name a file in the cause only where the fix is in that file alone, as it is for an `#include` that matches several headers.

Tests build in parallel, so the test that logs first can differ from one run to the next. `log_once` holds a lock while it records a cause and logs the message, so a repeat never comes ahead of the first.

A failure logs each time, since it names the test it stops.
