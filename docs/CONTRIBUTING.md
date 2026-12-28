# Contributing to a ThrowTheSwitch.org Project

👍🎉 _First off, thanks for taking the time to contribute!_ 🎉👍

The following is a set of guidelines for contributing to any of ThrowTheSwitch.org’s projects or the website itself, hosted at throwtheswitch.org or ThrowTheSwitch’s organization on GitHub. These are mostly guidelines, not rules. Use your best judgment, and feel free to propose changes to this document in a pull request.

### Table Of Contents

- [Code of Conduct](#book-code-of-conduct)
- [Asking Questions](#bulb-asking-questions)
- [Opening an Issue](#inbox_tray-opening-an-issue)
- [Feature Requests](#seedling-feature-requests)
- [Triaging Issues](#mag-triaging-issues)
- [Submitting Pull Requests](#repeat-submitting-pull-requests)
- [Writing Commit Messages](#memo-writing-commit-messages)
- [Pull Request Checklist](#white_check_mark-pull-request-checklist)
- [Who Loves Emoji?](#heart-who-loves-emoji)
- [Code Review](#white_check_mark-code-review)
- [Certificate of Origin](#medal_sports-certificate-of-origin)
- [Coding Style](#violin-coding-style)
- [Credits](#pray-credits)

## :book: Code of Conduct

Please review our [Code of Conduct](CODE_OF_CONDUCT.md). It is in effect at all times. We expect it to be honored by everyone who contributes to this project. Be a Good Human!

## :bulb: Asking Questions

> **Note:** Please try to ask questions in our community forum where the community chimes in with helpful advice. Generally speaking, GitHub Issues should be reserved for bug reports and feature requests. That said, sometimes there’s a gray zone. Try your best.

* [ThrowTheSwitch Discourse forum](https://throwtheswitch.discourse.group)

### What should I know before I get started?

ThrowTheSwitch hosts a number of open source projects &mdash; Ceedling is the entrypoint for many users. Ceedling is actually built upon the foundation of Unity Test (a flexible C testing framework) and CMock (a mocking tool for C) and it coordinates many other open source and proprietary tools. Please do your best to focus your ideas and questions at the correct tool. We'll do our best to help you find your way, but there will be times where we'll have to direct your attention to another subtool.

Here are some of the main projects hosted by ThrowTheSwitch.org:

 - [Ceedling](https://www.github.com/throwtheswitch/ceedling) — Build coordinator for testing C applications, especially embedded C (and optionally your release build too!)
 - [CMock](https://www.github.com/throwtheswitch/cmock) — Mocking tool for automatically creating stubs, mocks, and skeletons in C
 - [Unity](https://www.github.com/throwtheswitch/unity) — Unit Testing framework for C, specially embedded C.
 - [MadScienceLabDocker](https://www.github.com/throwtheswitch/madsciencelabdocker) [[Docker Hub](https://hub.docker.com/u/throwtheswitch?page=1&search=madscience)] — Docker image giving you a shortcut to getting running with Ceedling
 - [CException](https://www.github.com/throwtheswitch/cexception) — An exception framework for using simple exceptions in C.

There are many more, but this list should be a good starting point.

## :inbox_tray: Opening an Issue

Before [creating an issue](https://help.github.com/en/github/managing-your-work-on-github/creating-an-issue), check if you are using the latest version of the project. If you are not up-to-date, see if updating fixes your issue first. Consult the [Changelog](Changelog.md), [Known Issues](KnownIssues.md), and [Breaking Changes](BreakingChanges.md).

### :beetle: Bug Reports and Other Issues

A great way to contribute to the project is to send a detailed issue when you encounter a problem. We always appreciate a well-written, thorough bug report. :v:

In short, since you are most likely a developer, **provide a ticket that you would like to receive**.

- **Review [the documentation](https://docs.throwtheswitch.org/Ceedling/)** before opening a new issue.

- **Try not to open a duplicate issue** Search through existing issues to see if your issue has previously been reported. If your issue exists, comment with any additional information you have. You may simply note "I have this problem too", which helps prioritize the most common problems and requests. 

- **Prefer using [reactions](https://github.blog/2016-03-10-add-reactions-to-pull-requests-issues-and-comments/)**, not comments, if you simply want to "+1" an existing issue.

- **Fully complete the bug report form.** [Opening a new issue](https://github.com/ThrowTheSwitch/Ceedling/issues/new/choose) offers a bug report form that requests all the information we need to quickly and efficiently address your issue. Be clear, concise, and descriptive. Provide as much information as you can, including steps to reproduce, stack traces, compiler errors, library versions, OS versions, and screenshots (if applicable).

- **Tell us if a test result was wrong.** A test that passes when it should fail, or a test that silently does not run, is among the most serious problems a test tool can have. The bug report form asks about this directly.

- **[Report security vulnerabilities privately](https://github.com/ThrowTheSwitch/Ceedling/security/advisories/new).** Do not open a public issue for a vulnerability. See the [Security Policy](SECURITY.md).

- **Use [GitHub-flavored Markdown](https://help.github.com/en/github/writing-on-github/basic-writing-and-formatting-syntax).** Especially put code blocks and console outputs in backticks (```). This improves readability.

## :seedling: Feature Requests

Feature requests are welcome! We don't have all the answers, and we truly love the collaborative experience of building software together! That being said, we cannot guarantee your request will be accepted. We want to avoid [feature creep](https://en.wikipedia.org/wiki/Feature_creep). Your idea may be great but also out-of-scope for the project. If accepted, we will do our best to tackle it in a timely manner, but we cannot make any commitments regarding the timeline for implementation and release. However, you are welcome to submit a pull request to help!

- **Please don't open a duplicate feature request.** Search for existing feature requests first. If you find your feature (or one very similar) previously requested, comment on that issue.

- **Fully complete the feature request form.** The feature request form asks for all necessary information for us to begin a productive conversation. 

- Be precise about the proposed outcome of the feature and how it relates to existing features. Include implementation details if possible.

## :mag: Triaging Issues

You can triage issues which may include reproducing bug reports or asking for additional information, such as version numbers or reproduction instructions. Any help you can provide to quickly resolve an issue is very much appreciated!

## :repeat: Submitting Pull Requests

We **love** pull requests! Before [forking the repo](https://help.github.com/en/github/getting-started-with-github/fork-a-repo) and [creating a pull request](https://help.github.com/en/github/collaborating-with-issues-and-pull-requests/proposing-changes-to-your-work-with-pull-requests) for non-trivial changes, it is usually best to first open an issue to discuss the changes, or discuss your intended approach for solving the problem in the comments for an existing issue.

*Note: All contributions will be licensed under the project’s license.*

- **Smaller is better.** Submit **one** pull request per bug fix or feature. A pull request should contain isolated changes pertaining to a single bug fix or feature implementation. **Do not** refactor or reformat code that is unrelated to your change. It is better to **submit many small pull requests** rather than a single large one. Enormous pull requests will take enormous amounts of time to review, or may be rejected altogether. 

- **Coordinate bigger changes.** For large and non-trivial changes, open an issue to discuss a strategy with the maintainers. Otherwise, you risk doing a lot of work for nothing!

- **Prioritize understanding over cleverness.** Write code clearly and concisely. Remember that source code usually gets written once and read often. Ensure the code is clear to the reader. The purpose and logic should be obvious to a reasonably skilled developer, otherwise you should add a comment that explains it.

- **Follow existing coding style and conventions.** Keep your code consistent with the style, formatting, and conventions in the rest of the code base. When possible, these will be enforced with a linter. Consistency makes it easier to review and modify in the future.

- **Include test coverage.** Add unit, integration, and/or system tests when possible. Follow existing patterns for implementing tests (see `spec/` directory and `spec:` tasks among root Rake tasks). A change to which files Ceedling finds or uses also needs a contract spec, a kind of system test. [`spec/README.md`](../spec/README.md) explains every kind of test and which to write.

- **Update the example projects** in `examples/` where one would exercise any new functionality you have added.

- **Add documentation.** Document your changes with code doc comments or in the [documentation site](https://docs.throwtheswitch.org/Ceedling/) source under `docs/mkdocs/`.

- **Leave the Changelog to the maintainers.** Maintainers write the Changelog, Release Notes, and Breaking Changes entries when changes are prepared for release. Describe your change clearly in your pull request so those edits can happen.

- **Use the proper branch.** Branch from and [submit your pull request](https://help.github.com/en/github/collaborating-with-issues-and-pull-requests/creating-a-pull-request-from-a-fork) to `master` for a fix to the latest release, or to `next_version` for the next minor or major release in progress. See [Branching & Releases](https://docs.throwtheswitch.org/Ceedling/latest/development/releases/).

- **[Resolve any merge conflicts](https://help.github.com/en/github/collaborating-with-issues-and-pull-requests/resolving-a-merge-conflict-on-github)** that occur.

- **Promptly address any CI failures**. If your pull request fails to build or pass tests, please push another commit to fix it. Only maintainers merge pull requests, and only once CI passes. 

- **Read the CI summary comment.** Each CI run posts or updates a “sticky” comment on your pull request that collects CI job results and metrics from instrumentation. It lists failing jobs first. It flags any test leg that skips more specs than the same leg on the base branch. It reports test counts, coverage changes against the base branch, and the share of your changed Ruby lines that tests execute. See [`.github/WORKFLOWS.md`](../.github/WORKFLOWS.md) for how CI works.

- When writing comments, use properly constructed sentences, including punctuation.

- Use spaces, not tabs.

## :memo: Writing Commit Messages

Please [write a great commit message](https://chris.beams.io/posts/git-commit/).

1. Separate subject from body with a blank line
1. Limit the subject line to 50 characters
1. Capitalize the subject line
1. Do not end the subject line with a period
1. Wrap the body at _about_ 72 characters
1. Use the body to explain **why**, *not what and how* (the code shows that!)
1. If applicable, prefix the title with the relevant component name or emoji (see below. examples: "[Docs] Fix typo", "[Profile] Fix missing avatar")

```
:palm_tree: Summary of Amazing Feature Here

Add a more detailed explanation here, if necessary. Possibly give 
some background about the issue being fixed, etc. The body of the 
commit message can be several paragraphs. Further paragraphs come 
after blank lines and please do proper word-wrap.

Wrap it to about 72 characters or so. In some contexts, 
the first line is treated as the subject of the commit and the 
rest of the text as the body. The blank line separating the summary 
from the body is critical (unless you omit the body entirely); 
various tools like `log`, `shortlog` and `rebase` can get confused 
if you run the two together.

Explain the problem that this commit is solving. Focus on why you
are making this change as opposed to how or what. The code explains 
how or what. Reviewers and your future self can read the patch, 
but might not understand why a particular solution was implemented.
Are there side effects or other unintuitive consequences of this
change? Here’s the place to explain them.

 - Bullet points are awesome, too

 - A hyphen should be used for the bullet, preceded
   by a single space, with blank lines in between

Note the fixed or relevant GitHub issues at the end:

Resolves: #123
See also: #456, #789
```

## :white_check_mark: Pull Request Checklist

Not all Pull Requests require these things, but [here’s a great list](CeedlingPullRequestChecklist.md) of things to check to see if it makes sense for your situation. The same checklist appears in the description of every new pull request.

## :heart: Who Loves Emoji?

Commit comments, Issues, Feature Requests... they can all use a little sprucing up, right? Consider using the following emoji for a mix of function and :sparkles: dazzle! We encourage loosely following the conventions of [gitmoji](https://gitmoji.dev) for contributing to Ceedling.

  - actions
    - :seedling: `:seedling:` (or other plants) when growing new features. Choose your fav! :cactus: :herb: :evergreen_tree: :palm_tree: :deciduous_tree: :blossom: 
    - :art: `:art:` when improving the format/structure of the code
    - :racehorse: `:racehorse:` when improving performance
    - :non-potable_water: `:non-potable_water:` when plugging memory leaks
    - :memo: `:memo:` when writing docs
    - :bug: `:bug:` (or other insects) when fixing a bug. Maybe :beetle: :ant: or :honeybee: ?
    - :fire: `:fire:` when removing code or files
    - :green_heart: `:green_heart:` when fixing the CI build
    - :white_check_mark: `:white_check_mark:` when adding tests
    - :lock: `:lock:` when dealing with security
    - :arrow_up: `:arrow_up:` when upgrading dependencies
    - :arrow_down: `:arrow_down:` when downgrading dependencies
    - :shirt: `:shirt:` when removing linter warnings

  - platforms
    - :penguin: `:penguin:` when fixing something on Linux
    - :apple: `:apple:` when fixing something on macOS
    - :checkered_flag: `:checkered_flag:` when fixing something on Windows

## :white_check_mark: Code Review

- **Review the code, not the author.** Look for and suggest improvements without disparaging or insulting the author. Provide actionable feedback and explain your reasoning.

- **You are not your code.** When your code is critiqued, questioned, or constructively criticized, remember that you are not your code. Do not take code review personally.

- **Always do your best.** No one writes bugs on purpose. Do your best, and learn from your mistakes.

- Kindly note any violations to the guidelines specified in this document. 

A maintainer reviews and merges every pull request.

## :violin: Coding Style

Consistency is the most important. Following the existing style, formatting, and naming conventions of the file you are modifying and of the overall project. Failure to do so will result in a prolonged review process that has to focus on updating the superficial aspects of your code, rather than improving its functionality and performance.

For example, if all private properties are prefixed with an underscore `_`, then new ones you add should be prefixed in the same way. Or, if methods are named using camelcase, like `thisIsMyNewMethod`, then do not diverge from that by writing `this_is_my_new_method`. You get the idea. If in doubt, please ask or search the codebase for something similar.

When possible, style and format will be enforced with a linter.

### C Styleguide

C code follows the [ThrowTheSwitch Coding Standard](ThrowTheSwitchCodingStandard.md). No C linter is presently run automatically. Style is checked in review.

Continuous integration does dynamically analyze the C that Ceedling generates and builds. One leg of the Linux test matrix builds and runs system tests under `AddressSanitizer` and `UndefinedBehaviorSanitizer`, with leak detection; any finding fails the build.

### Ruby Styleguide

Ruby code is linted with [RuboCop](https://github.com/rubocop/rubocop). Linting covers the Lint, Metrics, Security, and Performance departments. Style, layout, and naming are deliberately not enforced, because this project follows the conventions described above rather than Ruby community defaults.

Run `rake lint:setup` once to install the linting gems, which an ordinary `bundle install` does not fetch. Then run `rake lint` to check the whole project, or `rake lint:changed` to check only what your branch changed. `rake lint:fix` applies the corrections RuboCop can make safely.

Continuous integration runs the same check on every pull request and reports findings as annotations on your diff. Linting does not currently fail the build as the backlog of issues is retired. See Ceedling’s development workflow documentation for the offense backlog recorded in `.rubocop_todo.yml`.

## :medal_sports: Certificate of Origin

*Developer’s Certificate of Origin 1.1*

By making a contribution to this project, I certify that:

> 1. The contribution was created in whole or in part by me and I have the right to submit it under the open source license indicated in the file; or
> 1. The contribution is based upon previous work that, to the best of my knowledge, is covered under an appropriate open source license and I have the right under that license to submit that work with modifications, whether created in whole or in part by me, under the same open source license (unless I am permitted to submit under a different license), as indicated in the file; or
> 1. The contribution was provided directly to me by some other person who certified (1), (2) or (3) and I have not modified it.
> 1. I understand and agree that this project and the contribution are public and that a record of the contribution (including all personal information I submit with it, including my sign-off) is maintained indefinitely and may be redistributed consistent with this project or the open source license(s) involved.

## [No Brown M&M’s](https://en.wikipedia.org/wiki/Van_Halen#Contract_riders)

If you are reading this, bravo dear user and (hopefully) contributor for making it this far! You are awesome. :100: 

To confirm that you have read this guide and are following it as best as possible, **include this emoji at the top** of your issue or pull request: :pineapple: `:pineapple:`

## :pray: Credits

Oringally written by [@jessesquires](https://github.com/jessesquires). Lovingly adapted to ThrowTheSwitch.org by [Mark VanderVoord](https://github.com/mvandervoord) and [Michael Karlesky](https://gihub.com/mkarlesky)

**Please feel free to adopt this guide in your own projects. Fork it wholesale or remix it for your needs.**

*Many of the ideas and prose for the statements in this document were based on or inspired by work from the following communities:*

- [Alamofire](https://github.com/Alamofire/Alamofire/blob/master/CONTRIBUTING.md)
- [CocoaPods](https://github.com/CocoaPods/CocoaPods/blob/master/CONTRIBUTING.md)
- [Docker](https://github.com/moby/moby/blob/master/CONTRIBUTING.md)
- [Linux](https://elinux.org/Developer_Certificate_Of_Origin)

*We commend them for their efforts to facilitate collaboration in their projects.*
