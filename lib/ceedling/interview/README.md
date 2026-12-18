# Command-Line Interviews

This directory holds a small, generic library for asking a person questions at the command line and getting answers back that a consumer can trust and report on. It knows nothing about any one command: the questions, their wording, and what the answers mean all belong to the consumer.

One idea shapes the whole library: every question carries two defaults, and who answers is separate from what is asked. `default` is the recommendation a person takes by pressing Enter. `safe_default` is the cautious answer taken when nobody can answer, such as a run with no terminal, a run told to assume answers, or a person who has had enough of questions. An *answer source* decides who answers, whether a person at a console, the safe defaults, or a script, so one interview runs unchanged at a terminal, in CI, and in tests.

Code requires the whole library as `ceedling/interview/interview`. It uses only Ruby's standard library and the `unicode-display_width` gem Ceedling already depends on, and it is not wired through DIY, so the launcher in `bin/` and Rake-side code can both use it. Unit specs mirror this directory in `spec/units/interview/`.

## The shape of the code

The library divides into questions, answers, sources, a session, and a renderer, each in its own file.

| File | Class or module | Role |
| --- | --- | --- |
| [`interview.rb`](interview.rb) | | The one file a consumer requires. It requires everything else |
| [`question.rb`](question.rb) | `Interview::Question` | What every question shares: an id, a title, context lines, help, and the two defaults. Checks both defaults are valid answers and freezes the question |
| [`confirm.rb`](confirm.rb) | `Interview::Confirm` | A yes-or-no question answered with `true` or `false` |
| [`choice.rb`](choice.rb) | `Interview::Choice` | Pick one of a list of `[value, label]` options. A person picks by number or value; a script names the value |
| [`text_input.rb`](text_input.rb) | `Interview::TextInput` | Free text, optionally checked by a validator that returns `nil` or a reason the text is refused |
| [`answer.rb`](answer.rb) | `Interview::Answer` | One answer: its value, which question it answers, where it came from (`:user`, `:default`, `:scripted`), and whether it was `defaulted?` |
| [`answer_sources.rb`](answer_sources.rb) | `Interview::ConsoleSource`, `Interview::DefaultsSource`, `Interview::ScriptedSource` | Who answers. Each responds to `answer( question, renderer )` and `interactive?` |
| [`session.rb`](session.rb) | `Interview::Session` | One run of questions. Asks through the current source, switches to safe defaults on request, and keeps a transcript |
| [`renderer.rb`](renderer.rb) | `Interview::Renderer`, `Interview::Prompts` | Everything a person reads: titles, context, options, prompts, help, and problems, wrapped to the terminal by display width |
| [`errors.rb`](errors.rb) | `Interview::Aborted` and two internal signals | `Aborted` tells the consumer the interview stopped and why |

## Asking a question

A question passes through the session to its source, and comes back as an `Answer` the session also writes into its transcript.

`Session#ask` hands the question and the renderer to the current source. `ConsoleSource` renders the question, prompts, reads one line, and asks the question to `parse` it. Before its first question it prints a legend of every kind of reply. Each question is a list item in Loginator's style (` • title`), its context and options line up under the title's text, and a blank line follows each question however it ends. A question raises `InvalidInput` for a reply it cannot accept, and the source prints the reason and prompts again. `ScriptedSource` asks the question to `coerce` its scripted value instead, so a script is held to the same rules as a person and a bad value raises `ArgumentError` naming the question. `DefaultsSource` returns the safe default without rendering anything.

The transcript is the consumer's record of what happened. Each entry is a frozen Hash of `id`, `title`, `answer`, `defaulted`, and `source`, and `Session#transcript` returns a frozen copy. A consumer reports decisions from it, and reports defaulted answers as items a person may want to revisit.

## Console controls

A person controls the interview by typing a control instead of an answer, and the prompt names the controls.

- **Enter** takes the question's `default`. The answer counts as the person's choice, so it is not defaulted.
- **`?`** prints the question's help, or says there is none, then prompts again. It never counts as an invalid reply.
- **`d`** takes safe defaults for this question and every one after it. The source raises `DefaultsRequested`, and the session catches it and switches to `DefaultsSource` for the rest of the run. Those answers are defaulted.
- **`q`** raises `Aborted` with reason `:quit`.

Controls are matched case-insensitively and apply to every kind of question, so a text question cannot take a literal `?`, `d`, or `q` as its answer. Replies are read one line at a time with surrounding whitespace removed, so Windows line endings never reach a question.

Three other events also stop an interview with `Aborted`. Closed input raises reason `:eof`, `Ctrl-C` while waiting raises `:interrupt`, and five invalid replies in a row to one question raise `:invalid_input`, which keeps a broken input stream from looping forever. `Aborted#question_id` names the question being asked when the interview stopped.

## When a person is asked

A person is asked only when someone is there to answer. `Session.for_console` uses `ConsoleSource` only when both input and output are terminals and the caller has not asked for a non-interactive run. Otherwise it uses `DefaultsSource`, so a piped or CI run completes with cautious answers instead of waiting on input that never comes.

## Invariants

The library holds a few rules every consumer can rely on.

- Questions are frozen values, so they can be built ahead of time and shared.
- Both defaults are valid answers. A `Choice` refuses a default that is not one of its option values, a `Confirm` refuses one that is not a boolean, and a `TextInput` refuses a default its own validator would refuse.
- A `TextInput` with no `safe_default` answers `nil` when nobody can answer. The consumer decides what no answer means.
- `defaulted?` is true only when a safe default was taken because nobody chose. A missing scripted answer that falls back is reported with source `:default` for the same reason.
- Rendering measures display columns with `Unicode::DisplayWidth`, so emoji, CJK text, and the `↳` arrow wrap and align correctly. Each context line wraps on its own, so a paragraph belongs in one line of `context` and fills the terminal's width; a line break in `context` is kept. A renderer given an explicit `width` never measures the terminal, which is how the specs test layout.

## Using it from a new command

A consumer builds questions, asks them through a session, and handles `Aborted`.

```ruby
require 'ceedling/interview/interview'

session = Interview::Session.for_console( non_interactive: options[:yes] )

question = Interview::Choice.new(
  id:           'defines.test_widget',
  title:        'Where should this define go?',
  context:      [ 'Line 58  :defines ↳ :test_widget', 'It names a single test file.' ],
  help:         'Moving keeps the define scoped to that test; keeping it changes nothing.',
  options:      [ [:move, 'Move it under :test'], [:keep, 'Keep it where it is'] ],
  default:      :move,
  safe_default: :keep
)

begin
  answer = session.ask( question )
  apply( answer.value )
rescue Interview::Aborted => e
  report( e.message, e.reason )
end

session.transcript.select { |entry| entry[:defaulted] }.each { |entry| list_for_review( entry ) }
```

Tests replace the source rather than the terminal: `Interview::Session.new( source: Interview::ScriptedSource.new( answers: { 'defines.test_widget' => 'keep' } ) )` answers from a Hash, and `fallback: :raise` makes a missing answer fail the test instead of quietly taking the safe default.
